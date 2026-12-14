import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

import '../core/errors.dart';
import '../core/permissions.dart';
import 'backup_service.dart';
import 'base.dart';
import 'marketplace_service.dart';
import 'settings_service.dart';

/// Keeps copies of the encrypted backup files (.zkbak) on the Zahi Karigar
/// server, under the owner's online account (email login). Files are
/// encrypted on this device with the Backup Recovery Key before upload, so
/// the server only stores locked files.
///
/// The recovery key itself can also be saved online, locked with the online
/// account password, so a new phone or computer can restore with just the
/// email and password.
class CloudBackupService extends Service {
  final SettingsService settings;
  final MarketplaceService market;
  final BackupService backup;
  CloudBackupService(super.ctx, this.settings, this.market, this.backup);

  static const partBytes = 512 * 1024;
  static const _kLast = 'cloud_backup_last', _kAuto = 'cloud_backup_auto';
  static const _wrapIterations = 120000;

  Future<Map<String, dynamic>> _call(String method, String path, {Object? body}) =>
      market.callAs('market_token', method, path, body: body);

  Future<bool> available() => market.isConnected();
  Future<String?> lastUpload() => settings.get(_kLast);
  Future<bool> autoEnabled() async => (await settings.get(_kAuto)) != '0';
  Future<void> setAuto(bool on) => settings.putSystem(_kAuto, on ? '1' : '0');

  Future<Map<String, dynamic>> list() async {
    require(Perm.backup);
    return _call('GET', '/me/backups');
  }

  static String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  /// Largest file the free online server takes (5 MB). The server keeps the
  /// newest [keep] backups of each account.
  static const maxBytes = 5 * 1024 * 1024;
  static const keep = 2;

  /// Uploads one backup file. Returns the server's record of it.
  Future<Map<String, dynamic>> upload(String file, {String? device, bool checkPermission = true}) async {
    if (checkPermission) require(Perm.backup);
    final bytes = await File(file).readAsBytes();
    if (bytes.length > maxBytes) {
      throw BusinessException('This backup is larger than 5 MB, so it cannot go online. Keep it on this device or your own drive.');
    }
    final sha = _hex((await Sha256().hash(bytes)).bytes);
    final start = await _call('POST', '/me/backups', body: {
      'file_name': p.basename(file), 'size_bytes': bytes.length, 'sha256': sha, 'device': ?device,
    });
    final id = start['id'] as String;
    final parts = (start['parts'] as num).toInt();
    for (var i = 0; i < parts; i++) {
      final end = min((i + 1) * partBytes, bytes.length);
      await _call('PUT', '/me/backups/$id/parts/$i', body: {'data': base64Encode(bytes.sublist(i * partBytes, end))});
    }
    final fin = await _call('POST', '/me/backups/$id/finish', body: {});
    await settings.putSystem(_kLast, DateTime.now().toIso8601String());
    return (fin['backup'] as Map).cast<String, dynamic>();
  }

  /// Downloads a backup into [dir] and checks it arrived whole. Returns the file path.
  Future<String> download(Map<String, dynamic> b, String dir) async {
    require(Perm.backup);
    final out = BytesBuilder(copy: false);
    final parts = (b['parts'] as num).toInt();
    for (var i = 0; i < parts; i++) {
      final r = await _call('GET', '/me/backups/${b['id']}/parts/$i');
      out.add(base64Decode(r['data'] as String));
    }
    final bytes = out.takeBytes();
    if (_hex((await Sha256().hash(bytes)).bytes) != b['sha256']) {
      throw BusinessException('The downloaded backup is damaged. Please try again.');
    }
    await Directory(dir).create(recursive: true);
    final name = p.basename(b['file_name'] as String);
    final path = p.join(dir, name.endsWith(BackupService.ext) ? name : '$name${BackupService.ext}');
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  /// Makes a backup now and uploads it.
  Future<Map<String, dynamic>> backupNow(String localDir, {String? device}) async {
    require(Perm.backup);
    final f = await backup.create(localDir, kind: 'cloud');
    return upload(f, device: device);
  }

  /// After the daily automatic backup: upload it too when online backup is on.
  Future<bool> uploadIfDue(String file, {String? device}) async {
    if (!await available() || !await autoEnabled()) return false;
    final last = DateTime.tryParse(await lastUpload() ?? '');
    if (last != null && DateTime.now().difference(last) < const Duration(hours: 20)) return false;
    await upload(file, device: device, checkPermission: false);
    return true;
  }

  // ---- Recovery key saved online, locked with the account password ----

  static Future<SecretKey> _kdf(String password, List<int> salt) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: _wrapIterations, bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);

  /// Locks [recoveryKey] with [password]. Format: zkw1.salt.nonce.cipher+mac (base64).
  static Future<String> wrap(String recoveryKey, String password) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final box = await AesGcm.with256bits().encrypt(utf8.encode(recoveryKey), secretKey: await _kdf(password, salt));
    return 'zkw1.${base64Encode(salt)}.${base64Encode(box.nonce)}.${base64Encode([...box.cipherText, ...box.mac.bytes])}';
  }

  static Future<String> unwrap(String wrapped, String password) async {
    final parts = wrapped.split('.');
    if (parts.length != 4 || parts[0] != 'zkw1') throw BusinessException('The saved backup key is damaged');
    final salt = base64Decode(parts[1]), nonce = base64Decode(parts[2]), all = base64Decode(parts[3]);
    try {
      final clear = await AesGcm.with256bits().decrypt(
          SecretBox(all.sublist(0, all.length - 16), nonce: nonce, mac: Mac(all.sublist(all.length - 16))),
          secretKey: await _kdf(password, salt));
      return utf8.decode(clear);
    } on SecretBoxAuthenticationError {
      throw BusinessException('Password is wrong for the saved backup key');
    }
  }

  /// Saves this device's recovery key online, locked with the account password.
  Future<void> saveKeyOnline(String password) async {
    require(Perm.backup);
    if (password.isEmpty) throw ValidationException('Required');
    final key = await backup.recoveryKey();
    await _call('PUT', '/me/backup-key', body: {'wrapped': await wrap(key, password)});
  }

  /// Reads the recovery key saved online. Null when none was saved.
  Future<String?> keyFromOnline(String password) async {
    require(Perm.backup);
    final r = await _call('GET', '/me/backup-key');
    final w = r['wrapped'] as String?;
    if (w == null) return null;
    return unwrap(w, password);
  }
}
