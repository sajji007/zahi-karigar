import 'dart:convert';

import 'package:test/test.dart';
import 'package:zahi_license/zahi_license.dart';

void main() {
  late dynamic kp;
  late String kid, pub;

  setUpAll(() async {
    kp = await SigningKeys.generate();
    pub = await SigningKeys.publicKeyBase64(kp);
    kid = await SigningKeys.keyId(pub);
  });

  LicenseData lic({String type = LicenseType.annual, DateTime? exp, String device = 'AAAA-BBBB-CCCC-DDDD'}) => LicenseData(
      licenseId: 'L1', licensee: 'Ali Electric', type: type, features: ['*'], deviceCode: device,
      issuedAt: DateTime.utc(2026, 1, 1), validFrom: DateTime.utc(2026, 1, 1),
      expiresAt: type == LicenseType.lifetime ? null : (exp ?? DateTime.utc(2027, 1, 1)));

  test('sign and verify round trip', () async {
    final file = await signLicense(lic(), kp, kid);
    final d = await verifyLicense(file, {kid: pub});
    expect(d.licensee, 'Ali Electric');
    expect(d.expiresAt, DateTime.utc(2027, 1, 1));
  });

  test('tampered payload is rejected', () async {
    final file = await signLicense(lic(), kp, kid);
    final j = jsonDecode(file) as Map<String, dynamic>;
    final payload = jsonDecode(utf8.decode(base64Decode(j['payload']))) as Map<String, dynamic>;
    payload['expires_at'] = '2099-01-01T00:00:00.000Z';
    j['payload'] = base64Encode(utf8.encode(jsonEncode(payload)));
    expect(() => verifyLicense(jsonEncode(j), {kid: pub}), throwsA(isA<LicenseException>()));
  });

  test('licence signed by another key is rejected', () async {
    final other = await SigningKeys.generate();
    final otherPub = await SigningKeys.publicKeyBase64(other);
    final file = await signLicense(lic(), other, kid); // pretends to be our kid
    expect(() => verifyLicense(file, {kid: pub}), throwsA(isA<LicenseException>()));
    expect(otherPub == pub, isFalse);
  });

  test('unknown key id rejected; garbage rejected', () async {
    final file = await signLicense(lic(), kp, 'deadbeef');
    expect(() => verifyLicense(file, {kid: pub}), throwsA(isA<LicenseException>()));
    expect(() => verifyLicense('hello', {kid: pub}), throwsA(isA<LicenseException>()));
  });

  test('non-lifetime licence must have expiry', () async {
    final bad = LicenseData(licenseId: 'x', licensee: 'x', type: LicenseType.annual, features: ['*'], deviceCode: '*',
        issuedAt: DateTime.utc(2026), validFrom: DateTime.utc(2026));
    expect(() => signLicense(bad, kp, kid), throwsA(isA<LicenseException>()));
  });

  group('evaluate', () {
    const dev = 'AAAA-BBBB-CCCC-DDDD';
    test('trial active then expired read-only', () {
      final start = DateTime.utc(2026, 12, 1);
      final s1 = evaluateLicense(license: null, currentDeviceCode: dev, now: DateTime.utc(2026, 12, 10), lastSeen: null, trialStartedAt: start);
      expect(s1.state, 'trial');
      expect(s1.readOnly, isFalse);
      expect(s1.daysLeft, 21);
      final s2 = evaluateLicense(license: null, currentDeviceCode: dev, now: DateTime.utc(2027, 1, 5), lastSeen: null, trialStartedAt: start);
      expect(s2.state, 'expired');
      expect(s2.readOnly, isTrue);
    });
    test('active, warning, grace, expired', () {
      final l = lic(exp: DateTime.utc(2027, 1, 1));
      expect(evaluateLicense(license: l, currentDeviceCode: dev, now: DateTime.utc(2026, 6, 1), lastSeen: null, trialStartedAt: null).state, 'active');
      final warn = evaluateLicense(license: l, currentDeviceCode: dev, now: DateTime.utc(2026, 12, 28), lastSeen: null, trialStartedAt: null);
      expect(warn.showWarning, isTrue);
      expect(evaluateLicense(license: l, currentDeviceCode: dev, now: DateTime.utc(2027, 1, 2), lastSeen: null, trialStartedAt: null).state, 'grace');
      final ex = evaluateLicense(license: l, currentDeviceCode: dev, now: DateTime.utc(2027, 1, 10), lastSeen: null, trialStartedAt: null);
      expect(ex.state, 'expired');
      expect(ex.readOnly, isTrue);
    });
    test('lifetime never expires', () {
      final s = evaluateLicense(license: lic(type: LicenseType.lifetime), currentDeviceCode: dev, now: DateTime.utc(2040), lastSeen: null, trialStartedAt: null);
      expect(s.active, isTrue);
    });
    test('wrong device is read-only', () {
      final s = evaluateLicense(license: lic(device: 'ZZZZ-ZZZZ-ZZZZ-ZZZZ'), currentDeviceCode: dev, now: DateTime.utc(2026, 6, 1), lastSeen: null, trialStartedAt: null);
      expect(s.state, 'wrong_device');
      expect(s.readOnly, isTrue);
    });
    test('clock set back is detected', () {
      final s = evaluateLicense(license: lic(), currentDeviceCode: dev, now: DateTime.utc(2026, 3, 1), lastSeen: DateTime.utc(2026, 6, 1), trialStartedAt: null);
      expect(s.state, 'clock_tampered');
      final ok = evaluateLicense(license: lic(), currentDeviceCode: dev, now: DateTime.utc(2026, 6, 1, 1), lastSeen: DateTime.utc(2026, 6, 1, 10), trialStartedAt: null);
      expect(ok.state, 'active', reason: 'small differences (time zone, NTP) are tolerated');
    });
  });

  test('device code is stable and well formed', () async {
    final a = await deviceCodeFrom('machine-guid-123');
    final b = await deviceCodeFrom('machine-guid-123');
    expect(a, b);
    expect(isValidDeviceCode(a), isTrue);
    expect(await deviceCodeFrom('other'), isNot(a));
  });

  test('encrypted private key export/import; wrong passphrase fails', () async {
    final file = await SigningKeys.exportEncrypted(kp, 'correct horse battery');
    expect(file.contains(pub), isTrue);
    final (kp2, kid2, pub2) = await SigningKeys.importEncrypted(file, 'correct horse battery');
    expect(pub2, pub);
    expect(kid2, kid);
    final signed = await signLicense(lic(), kp2, kid2);
    expect((await verifyLicense(signed, {kid: pub})).licenseId, 'L1');
    expect(() => SigningKeys.importEncrypted(file, 'wrong passphrase!'), throwsArgumentError);
  });
}
