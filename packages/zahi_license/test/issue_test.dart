import 'dart:convert';

import 'package:test/test.dart';
import 'package:zahi_license/zahi_license.dart';

void main() {
  final from = DateTime.utc(2026, 1, 31, 10);

  test('licence ids look right and differ', () {
    final a = newLicenseId(now: from), b = newLicenseId(now: from);
    expect(RegExp(r'^ZKL-2026-[0-9A-F]{8}$').hasMatch(a), isTrue);
    expect(a, isNot(b));
  });

  test('expiry per type', () {
    expect(expiryFor(LicenseType.lifetime, from), isNull);
    expect(expiryFor(LicenseType.annual, from), DateTime.utc(2027, 1, 31, 23, 59));
    // Month overflow: Jan 31 + 1 month rolls into early March, never earlier than Feb end.
    expect(expiryFor(LicenseType.monthly, from)!.isAfter(DateTime.utc(2026, 2, 28)), isTrue);
    expect(expiryFor(LicenseType.trial, from), from.add(const Duration(days: 14)));
    expect(expiryFor(LicenseType.timed, from, days: 90), from.add(const Duration(days: 90)));
  });

  test('register round trip skips damaged lines', () async {
    final kp = await SigningKeys.generate();
    final kid = await SigningKeys.keyId(await SigningKeys.publicKeyBase64(kp));
    final d = LicenseData(
        licenseId: newLicenseId(), licensee: 'Ali Electric', type: LicenseType.annual, features: const ['*'],
        deviceCode: 'K7QM-2HXA-9PZT-4RBC', issuedAt: from, validFrom: from, expiresAt: expiryFor(LicenseType.annual, from));
    final text = '${registryLine(d, keyId: kid)}\nnot json\n\n${registryLine(d, keyId: kid)}\n';
    final back = readRegistry(text);
    expect(back.length, 2);
    expect(back.first.licensee, 'Ali Electric');
    expect(back.first.expiresAt, d.expiresAt);
  });

  test('damaged or changed files give a clear licence error, never a crash', () async {
    final kp = await SigningKeys.generate();
    final pub = await SigningKeys.publicKeyBase64(kp);
    final kid = await SigningKeys.keyId(pub);
    final d = LicenseData(
        licenseId: newLicenseId(), licensee: 'Ali Electric', type: LicenseType.lifetime, features: const ['*'],
        deviceCode: 'K7QM-2HXA-9PZT-4RBC', issuedAt: from, validFrom: from);
    final text = await signLicense(d, kp, kid);
    final j = (jsonDecode(text) as Map).cast<String, Object?>();
    final trusted = {kid: pub};
    final changedPayload = base64Encode(utf8.encode(utf8.decode(base64Decode(j['payload'] as String)).replaceFirst('Ali', 'Bob')));
    final bad = [
      '',
      'hello',
      '[1,2]',
      jsonEncode({...j, 'payload': '${j['payload']}A'}),
      jsonEncode({...j, 'sig': 'not base64!'}),
      jsonEncode({...j, 'sig': base64Encode([1, 2, 3])}),
      jsonEncode({...j, 'payload': changedPayload}),
      jsonEncode({...j, 'payload': base64Encode(utf8.encode('{"x":1}'))}),
      jsonEncode({...j, 'kid': 7}),
    ];
    for (final b in bad) {
      await expectLater(verifyLicense(b, trusted), throwsA(isA<LicenseException>()), reason: b);
    }
    expect((await verifyLicense(text, trusted)).licensee, 'Ali Electric');
  });
}
