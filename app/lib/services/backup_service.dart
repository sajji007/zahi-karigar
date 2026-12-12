import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipEncoder, GZipDecoder;
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';

import '../core/errors.dart';
import '../core/ids.dart';
import '../core/permissions.dart';
import '../data/schema.dart';
import 'base.dart';
import 'settings_service.dart';

/// Information read from a backup without restoring it.
class BackupPreview {
  final Map<String, Object?> header;
  final Map<String, int> counts;
  final String lastActivity;
  final bool integrityOk;
  final String tempDbPath;
  BackupPreview(this.header, this.counts, this.lastActivity, this.integrityOk, this.tempDbPath);
}

/// Encrypted, compressed, checksummed backup files (.zkbak).
///
/// File layout: line 1 "ZKBAK1", line 2 JSON header, then the AES-256-GCM
/// ciphertext of the gzip-compressed SQLite file. The key is derived from the
/// business's Backup Recovery Key with PBKDF2-SHA256. Without that key a
/// backup cannot be opened — write it down and keep it safe.
class BackupService extends Service {
  final SettingsService settings;
  final DatabaseFactory factory;
  final String dbPath;
  BackupService(super.ctx, this.settings, this.factory, this.dbPath);

  static const magic = 'ZKBAK1';
  static const ext = '.zkbak';
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String generateRecoveryKey() {
    final r = Random.secure();
    final s = List.generate(20, (_) => _alphabet[r.nextInt(_alphabet.length)]).join();
    return [for (var i = 0; i < 20; i += 5) s.substring(i, i + 5)].join('-');
  }

  static String normalizeKey(String k) => k.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// Shows the recovery key. Only users allowed to restore may see it, except
  /// during first setup when no user exists yet.
  Future<String> recoveryKey() async {
    final users = (await db.rawQuery('SELECT COUNT(*) c FROM users')).first['c'] as int;
    if (users > 0) require(Perm.restore);
    return _recoveryKey();
  }

  /// Creates the recovery key on first use and returns it (internal use).
  Future<String> _recoveryKey() async {
    var k = await settings.get('backup_recovery_key');
    if (k == null || k.isEmpty) {
      k = generateRecoveryKey();
      await settings.putSystem('backup_recovery_key', k);
    }
    return k;
  }

  static Future<SecretKey> _kdf(String key, List<int> salt, int iterations) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(normalizeKey(key))), nonce: salt);

  String _stamp() {
    final n = clock.nowLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}${two(n.second)}';
  }

  /// Writes a backup into [dir]. [kind]: manual, auto, safety, pre_migration.
  /// Returns the file path.
  Future<String> create(String dir, {String kind = 'manual', bool checkPermission = true}) async {
    if (checkPermission) require(Perm.backup); // backups are allowed even in read-only mode
    final tmpDir = await Directory.systemTemp.createTemp('zkb');
    final snapshot = p.join(tmpDir.path, 'snapshot.db');
    try {
      // Make sure the key exists first, so the backup carries the same key.
      final recovery = await _recoveryKey();
      await db.execute('VACUUM INTO ?', [snapshot]);
      final plain = await File(snapshot).readAsBytes();
      final sha = await Sha256().hash(plain);
      final compressed = GZipEncoder().encode(plain);
      final rnd = Random.secure();
      final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
      const iterations = 120000;
      final key = await _kdf(recovery, salt, iterations);
      final box = await AesGcm.with256bits().encrypt(compressed, secretKey: key);
      final business = (await settings.get('business_name')) ?? 'Business';
      final header = {
        'format': magic,
        'app': 'zahi_karigar',
        'schema': latestSchemaVersion,
        'created_at': now,
        'kind': kind,
        'business': business,
        'kdf': 'pbkdf2-sha256',
        'iterations': iterations,
        'salt': base64Encode(salt),
        'nonce': base64Encode(box.nonce),
        'mac': base64Encode(box.mac.bytes),
        'sha256': base64Encode(sha.bytes),
        'size': plain.length,
        'counts': await _counts(db),
      };
      await Directory(dir).create(recursive: true);
      final safeName = business.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      final file = p.join(dir, 'ZahiKarigar_${safeName}_${kind}_${_stamp()}$ext');
      final out = BytesBuilder()
        ..add(utf8.encode('$magic\n'))
        ..add(utf8.encode('${jsonEncode(header)}\n'))
        ..add(box.cipherText);
      final tmpOut = '$file.part';
      await File(tmpOut).writeAsBytes(out.toBytes(), flush: true);
      await File(tmpOut).rename(file); // never leave a half-written backup behind
      await _history(kind, dir, p.basename(file), plain.length, base64Encode(sha.bytes), 'ok', null);
      await settings.putSystem('last_backup_at', now);
      await settings.putSystem('last_backup_file', file);
      return file;
    } catch (e) {
      await _history(kind, dir, null, null, null, 'failed', '$e');
      await settings.putSystem('last_backup_error', '$now $e');
      rethrow;
    } finally {
      await tmpDir.delete(recursive: true);
    }
  }

  Future<Map<String, int>> _counts(DatabaseExecutor ex) async {
    final out = <String, int>{};
    for (final t in ['customers', 'jobs', 'invoices', 'payments', 'items', 'journal_entries', 'staff', 'suppliers']) {
      out[t] = (await ex.rawQuery('SELECT COUNT(*) c FROM $t')).first['c'] as int;
    }
    return out;
  }

  Future<void> _history(String kind, String dest, String? file, int? size, String? sha, String status, String? msg) async {
    await db.insert('backup_history', {
      'id': newId(), 'at': now, 'kind': kind, 'destination': dest, 'file_name': file, 'size_bytes': size,
      'sha256': sha, 'status': status, 'message': msg,
    });
  }

  static Map<String, Object?> readHeader(Uint8List bytes) {
    final first = bytes.indexOf(10);
    if (first < 0 || utf8.decode(bytes.sublist(0, first)) != magic) throw BusinessException('Not a Zahi Karigar backup file');
    final second = bytes.indexOf(10, first + 1);
    return jsonDecode(utf8.decode(bytes.sublist(first + 1, second))) as Map<String, Object?>;
  }

  /// Decrypts and verifies a backup into a temporary database and reads its
  /// contents for preview. Nothing in the live database is touched.
  Future<BackupPreview> preview(String file, {String? key}) async {
    final bytes = await File(file).readAsBytes();
    final header = readHeader(bytes);
    if ((header['schema'] as int) > latestSchemaVersion) {
      throw BusinessException('Backup is from a newer version of Zahi Karigar. Update the app first.');
    }
    final second = bytes.indexOf(10, bytes.indexOf(10) + 1);
    final cipher = bytes.sublist(second + 1);
    final sk = await _kdf(key ?? await _recoveryKey(), base64Decode(header['salt'] as String), header['iterations'] as int);
    List<int> compressed;
    try {
      compressed = await AesGcm.with256bits().decrypt(
          SecretBox(cipher, nonce: base64Decode(header['nonce'] as String), mac: Mac(base64Decode(header['mac'] as String))),
          secretKey: sk);
    } on SecretBoxAuthenticationError {
      throw BusinessException('Wrong recovery key, or the backup file is damaged');
    }
    final plain = GZipDecoder().decodeBytes(compressed);
    final sha = base64Encode((await Sha256().hash(plain)).bytes);
    if (sha != header['sha256']) throw BusinessException('Backup checksum does not match: file is damaged');
    final tmp = await Directory.systemTemp.createTemp('zkr');
    final path = p.join(tmp.path, 'restore.db');
    await File(path).writeAsBytes(plain, flush: true);
    final tdb = await factory.openDatabase(path, options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      final ic = await tdb.rawQuery('PRAGMA integrity_check');
      final ok = ic.isNotEmpty && ic.first.values.first == 'ok';
      final counts = await _counts(tdb);
      final last = (await tdb.rawQuery('SELECT MAX(created_at) m FROM journal_entries')).first['m'] as String? ?? '-';
      return BackupPreview(header, counts, last, ok, path);
    } finally {
      await tdb.close();
    }
  }

  /// Verifies a backup file end-to-end (decrypt + checksum + integrity).
  Future<bool> verify(String file, {String? key}) async {
    final pv = await preview(file, key: key);
    await File(pv.tempDbPath).parent.delete(recursive: true);
    return pv.integrityOk;
  }

  /// Restores [file]. Always makes a safety backup of the current data first
  /// into [safetyDir]. The caller must close and reopen the database; this
  /// method only replaces the file once the backup has been fully verified.
  /// [confirmation] must be the word RESTORE typed by the user.
  Future<String> restore(String file, {required String confirmation, required String safetyDir, String? key,
      required Future<void> Function() closeDatabase}) async {
    require(Perm.restore);
    if (confirmation.trim().toUpperCase() != 'RESTORE') throw ValidationException('Type RESTORE to confirm');
    final pv = await preview(file, key: key);
    if (!pv.integrityOk) throw BusinessException('Backup failed the integrity check; nothing was restored');
    final safety = await create(safetyDir, kind: 'safety', checkPermission: false);
    await audit(db, 'backup.restore', 'backup', p.basename(file), {'safety_backup': p.basename(safety)});
    await closeDatabase();
    // Replace the live file atomically-ish: copy next to it, then rename.
    final staged = '$dbPath.restoring';
    await File(pv.tempDbPath).copy(staged);
    for (final suffix in ['-wal', '-shm']) {
      final f = File('$dbPath$suffix');
      if (await f.exists()) await f.delete();
    }
    await File(staged).rename(dbPath);
    await File(pv.tempDbPath).parent.delete(recursive: true);
    return safety;
  }

  /// Keeps the newest [keep] automatic backups in [dir]; manual and safety
  /// backups are never deleted automatically.
  Future<int> applyRetention(String dir, int keep) async {
    final d = Directory(dir);
    if (!await d.exists()) return 0;
    final autos = (await d.list().toList())
        .whereType<File>()
        .where((f) => f.path.endsWith(ext) && p.basename(f.path).contains('_auto_'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    var removed = 0;
    for (final f in autos.skip(keep)) {
      await f.delete();
      removed++;
    }
    return removed;
  }

  /// Runs an automatic backup if the last one is older than [every].
  Future<String?> autoBackupIfDue(String dir, {Duration every = const Duration(hours: 24), int keep = 14}) async {
    final last = await settings.get('last_backup_at');
    if (last != null && clock.nowUtc().difference(DateTime.parse(last)) < every) return null;
    final f = await create(dir, kind: 'auto', checkPermission: false);
    await applyRetention(dir, keep);
    return f;
  }

  Future<List<Map<String, Object?>>> history() => db.query('backup_history', orderBy: 'at DESC', limit: 100);

  /// Preferred backup folder on Windows: E:\ZahiKarigar Backups when an E:
  /// drive exists (keeps backups off the system drive), else Documents.
  static String defaultWindowsDir(String documentsDir) {
    if (Platform.isWindows && Directory('E:\\').existsSync()) return 'E:\\ZahiKarigar Backups';
    return p.join(documentsDir, 'ZahiKarigar Backups');
  }
}
