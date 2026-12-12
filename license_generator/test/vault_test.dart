import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zahi_license/zahi_license.dart';
import 'package:zahi_license_generator/src/vault.dart';

void main() {
  late Directory dir;
  late Vault vault;
  const pass = 'correct horse battery';
  const device = 'K7QM-2HXA-9PZT-4RBC';

  setUp(() {
    dir = Directory.systemTemp.createTempSync('zkgen');
    vault = Vault(Directory('${dir.path}/vault'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  IssueRequest req({String type = LicenseType.annual}) => IssueRequest()
    ..licensee = 'Ali Electric'
    ..phone = '0300 1234567'
    ..deviceCode = device.toLowerCase()
    ..type = type;

  test('passphrase rules', () {
    expect(Vault.checkPassphrase('short', 'short'), isNotNull);
    expect(Vault.checkPassphrase('long enough pass', 'different pass!'), isNotNull);
    expect(Vault.checkPassphrase(pass, pass), isNull);
  });

  test('create, lock, unlock, wrong passphrase, never overwrite', () async {
    final k = await vault.createKey(pass);
    expect(vault.hasKey, isTrue);
    expect(k.buildValue, '${k.keyId}:${k.publicKey}');
    // The key file holds no plain private key material.
    final fileText = vault.keyFile.readAsStringSync();
    expect(fileText.contains('ZKKEY1'), isTrue);
    final again = await vault.unlock(pass);
    expect(again.publicKey, k.publicKey);
    await expectLater(vault.unlock('wrong passphrase'), throwsA(isA<LicenseException>()));
    await expectLater(vault.createKey(pass), throwsA(isA<LicenseException>()));
    expect(vault.keyFile.readAsStringSync(), fileText);
  });

  test('issued licence verifies, activates on the right device only, and is logged', () async {
    final k = await vault.createKey(pass);
    final now = DateTime.utc(2026, 12, 1, 9);
    final out = await vault.issue(k, req(), now: now);
    expect(out.file.existsSync(), isTrue);
    expect(out.file.path.endsWith('.zkl'), isTrue);
    expect(out.data.deviceCode, device);
    expect(out.data.expiresAt, DateTime.utc(2027, 12, 1, 23, 59));

    final d = await verifyLicense(out.file.readAsStringSync(), {k.keyId: k.publicKey});
    expect(d.licensee, 'Ali Electric');
    final good = evaluateLicense(license: d, currentDeviceCode: device, now: now, lastSeen: null, trialStartedAt: null);
    expect(good.active, isTrue);
    final other = evaluateLicense(license: d, currentDeviceCode: 'AAAA-BBBB-CCCC-DDDD', now: now, lastSeen: null, trialStartedAt: null);
    expect(other.active, isFalse);

    // Changing one character breaks the signature.
    final tampered = out.text.replaceFirst('"payload": "', '"payload": "A');
    await expectLater(verifyLicense(tampered, {k.keyId: k.publicKey}), throwsA(isA<LicenseException>()));

    final reg = vault.register();
    expect(reg.single.licenseId, out.data.licenseId);
  });

  test('a different key is not trusted', () async {
    final k = await vault.createKey(pass);
    final other = await Vault(Directory('${dir.path}/other')).createKey(pass);
    final out = await vault.issue(k, req(type: LicenseType.lifetime));
    expect(out.data.expiresAt, isNull);
    await expectLater(verifyLicense(out.text, {other.keyId: other.publicKey}), throwsA(isA<LicenseException>()));
  });

  test('form validation', () async {
    final k = await vault.createKey(pass);
    await expectLater(vault.issue(k, req()..licensee = ' '), throwsA(isA<LicenseException>()));
    await expectLater(vault.issue(k, req()..deviceCode = 'ABC'), throwsA(isA<LicenseException>()));
    await expectLater(vault.issue(k, req(type: LicenseType.timed)..days = 0), throwsA(isA<LicenseException>()));
    final t = await vault.issue(k, req(type: LicenseType.timed)..days = 90, now: DateTime.utc(2026, 1, 1));
    expect(t.data.expiresAt, DateTime.utc(2026, 4, 1));
    final f = await vault.issue(k, req()..features = {LicenseFeature.inventory, LicenseFeature.reports});
    expect(f.data.hasFeature(LicenseFeature.inventory), isTrue);
    expect(f.data.hasFeature(LicenseFeature.staff), isFalse);
    expect(vault.register().length, 2);
  });

  test('key import from backup and backup never overwrites', () async {
    final k = await vault.createKey(pass);
    final backupDir = Directory('${dir.path}/usb')..createSync();
    final b = await vault.backupKeyTo(backupDir.path);
    await expectLater(vault.backupKeyTo(backupDir.path), throwsA(isA<LicenseException>()));
    final fresh = Vault(Directory('${dir.path}/newpc'));
    await expectLater(fresh.importKey(b.readAsStringSync(), 'wrong passphrase'), throwsA(isA<LicenseException>()));
    expect(fresh.hasKey, isFalse);
    final imported = await fresh.importKey(b.readAsStringSync(), pass);
    expect(imported.publicKey, k.publicKey);
    expect(fresh.hasKey, isTrue);
  });

  test('file names are safe', () {
    expect(Vault.safeFileName('Ali / Electric: <Shop>'), 'Ali_Electric_Shop');
    expect(Vault.safeFileName('زاہی کاریگر'), 'زاہی_کاریگر');
    expect(Vault.safeFileName('***'), 'licence');
  });
}
