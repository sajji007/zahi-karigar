import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:zahi_license/zahi_license.dart';

/// The generator's working folder on Zahi Tech's own computer:
///   zahi_signing.zkkey      encrypted Ed25519 private key (passphrase protected)
///   issued_licenses.jsonl   register of every licence issued
///   issued/                 a copy of every .zkl file issued
/// Nothing here is ever shipped inside Zahi Karigar.
class Vault {
  final Directory dir;
  Vault(this.dir);

  static const keyFileName = 'zahi_signing.zkkey';
  static const minPassphrase = 10;

  File get keyFile => File(p.join(dir.path, keyFileName));
  File get registerFile => File(p.join(dir.path, 'issued_licenses.jsonl'));
  Directory get issuedDir => Directory(p.join(dir.path, 'issued'));

  bool get hasKey => keyFile.existsSync();

  static String? checkPassphrase(String pass, String repeat) {
    if (pass.length < minPassphrase) return 'Passphrase must be at least $minPassphrase characters';
    if (pass != repeat) return 'The two passphrases do not match';
    return null;
  }

  /// Creates a brand-new signing key. Refuses to overwrite an existing one,
  /// because licences already issued with it would stop being trusted.
  Future<SigningKey> createKey(String passphrase) async {
    if (hasKey) throw LicenseException('A signing key already exists in this folder. It was not replaced.');
    if (passphrase.length < minPassphrase) throw LicenseException('Passphrase must be at least $minPassphrase characters');
    await dir.create(recursive: true);
    final kp = await SigningKeys.generate();
    final text = await SigningKeys.exportEncrypted(kp, passphrase);
    final tmp = File('${keyFile.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(keyFile.path);
    return unlock(passphrase);
  }

  /// Copies an existing encrypted key file (for example from the USB backup)
  /// into this folder after checking the passphrase opens it.
  Future<SigningKey> importKey(String keyFileText, String passphrase) async {
    if (hasKey) throw LicenseException('A signing key already exists in this folder. It was not replaced.');
    final key = await _open(keyFileText, passphrase);
    await dir.create(recursive: true);
    await keyFile.writeAsString(keyFileText, flush: true);
    return key;
  }

  Future<SigningKey> unlock(String passphrase) async => _open(await keyFile.readAsString(), passphrase);

  Future<SigningKey> _open(String text, String passphrase) async {
    try {
      final (kp, kid, pub) = await SigningKeys.importEncrypted(text, passphrase);
      return SigningKey(kp, kid, pub);
    } on LicenseException {
      rethrow;
    } catch (_) {
      throw LicenseException('Wrong passphrase, or this is not a Zahi Tech key file');
    }
  }

  /// Writes a backup copy of the encrypted key file (still passphrase protected).
  Future<File> backupKeyTo(String folder) async {
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    final out = File(p.join(folder, 'zahi_signing-backup-$stamp.zkkey'));
    if (out.existsSync()) throw LicenseException('${out.path} already exists. It was not replaced.');
    return keyFile.copy(out.path);
  }

  List<LicenseData> register() => registerFile.existsSync() ? readRegistry(registerFile.readAsStringSync()) : [];

  /// Signs, self-verifies, saves the file into issued/ and logs it.
  Future<IssuedLicense> issue(SigningKey key, IssueRequest r, {DateTime? now}) async {
    final err = r.validate();
    if (err != null) throw LicenseException(err);
    final at = (now ?? DateTime.now()).toUtc();
    final from = (r.validFrom ?? at).toUtc();
    final data = LicenseData(
      licenseId: newLicenseId(now: at),
      licensee: r.licensee.trim(),
      phone: r.phone.trim().isEmpty ? null : r.phone.trim(),
      type: r.type,
      features: r.features.contains(LicenseFeature.all) || r.features.isEmpty ? const [LicenseFeature.all] : r.features.toList(),
      deviceCode: r.deviceCode.trim().toUpperCase(),
      issuedAt: at,
      validFrom: from,
      expiresAt: r.type == LicenseType.lifetime ? null : (r.expiresAt?.toUtc() ?? expiryFor(r.type, from, days: r.days)),
      maxUsers: r.maxUsers,
      supersedes: r.supersedes.trim().isEmpty ? null : r.supersedes.trim(),
      note: r.note.trim().isEmpty ? null : r.note.trim(),
    );
    final text = await signLicense(data, key.keyPair, key.keyId);
    // Self-check: the file must verify with this key before it is handed out.
    final back = await verifyLicense(text, {key.keyId: key.publicKey});
    if (back.licenseId != data.licenseId) throw LicenseException('Self-check failed. Nothing was saved.');
    await issuedDir.create(recursive: true);
    final file = File(p.join(issuedDir.path, '${safeFileName(data.licensee)}-${data.licenseId}.zkl'));
    await file.writeAsString(text, flush: true);
    await registerFile.writeAsString('${registryLine(data, keyId: key.keyId)}\n', mode: FileMode.append, flush: true);
    return IssuedLicense(data, text, file);
  }

  static String safeFileName(String s) {
    final t = s.trim().replaceAll(RegExp(r'[^A-Za-z0-9؀-ۿ]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return t.isEmpty ? 'licence' : (t.length > 40 ? t.substring(0, 40) : t);
  }
}

class SigningKey {
  final SimpleKeyPair keyPair;
  final String keyId;
  final String publicKey;
  SigningKey(this.keyPair, this.keyId, this.publicKey);

  /// The value to pass to Zahi Karigar builds: --dart-define=ZK_LICENSE_PUBKEYS=...
  String get buildValue => '$keyId:$publicKey';
}

class IssueRequest {
  String licensee = '';
  String phone = '';
  String deviceCode = '';
  String type = LicenseType.annual;
  int? days;
  DateTime? validFrom;
  DateTime? expiresAt;
  Set<String> features = {LicenseFeature.all};
  int maxUsers = 0;
  String supersedes = '';
  String note = '';

  String? validate() {
    if (licensee.trim().isEmpty) return 'Customer or business name is required';
    final dc = deviceCode.trim().toUpperCase();
    if (!isValidDeviceCode(dc)) return 'Device code must look like ABCD-EFGH-JKLM-NPQR (from the customer\'s Licence screen)';
    if (!LicenseType.all.contains(type)) return 'Choose a licence type';
    if ((type == LicenseType.trial || type == LicenseType.timed) && expiresAt == null && (days == null || days! < 1 || days! > 3650)) {
      return 'Number of days must be between 1 and 3650';
    }
    if (maxUsers < 0 || maxUsers > 999) return 'Maximum users must be between 0 and 999';
    if (expiresAt != null && validFrom != null && !expiresAt!.isAfter(validFrom!)) return 'Expiry must be after the start date';
    return null;
  }
}

class IssuedLicense {
  final LicenseData data;
  final String text;
  final File file;
  IssuedLicense(this.data, this.text, this.file);
}

/// Pretty JSON of a licence for display.
String describe(LicenseData d) => const JsonEncoder.withIndent('  ').convert(d.toJson());
