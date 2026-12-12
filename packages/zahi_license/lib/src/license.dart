import 'dart:convert';

import 'package:cryptography/cryptography.dart';

class LicenseType {
  static const trial = 'trial';
  static const lifetime = 'lifetime';
  static const timed = 'timed';
  static const monthly = 'monthly';
  static const annual = 'annual';
  static const all = [trial, lifetime, timed, monthly, annual];
}

/// Feature keys a licence can unlock. "*" means everything.
class LicenseFeature {
  static const all = '*';
  static const inventory = 'inventory';
  static const staff = 'staff';
  static const multiUser = 'multi_user';
  static const reports = 'reports';
  static const driveBackup = 'drive_backup';
  static const quotations = 'quotations';
  static const list = [inventory, staff, multiUser, reports, driveBackup, quotations];
}

class LicenseData {
  final String licenseId;
  final String product; // "zahi_karigar"
  final String licensee;
  final String? phone;
  final String type;
  final List<String> features;
  final String deviceCode; // "*" = any device (not recommended)
  final DateTime issuedAt;
  final DateTime validFrom;
  final DateTime? expiresAt; // null = lifetime
  final int maxUsers;
  final String? supersedes; // licence id this one replaces (device transfer / renewal)
  final String? note;

  LicenseData({
    required this.licenseId,
    this.product = 'zahi_karigar',
    required this.licensee,
    this.phone,
    required this.type,
    required this.features,
    required this.deviceCode,
    required this.issuedAt,
    required this.validFrom,
    this.expiresAt,
    this.maxUsers = 0,
    this.supersedes,
    this.note,
  });

  bool hasFeature(String f) => features.contains(LicenseFeature.all) || features.contains(f);

  Map<String, Object?> toJson() => {
        'license_id': licenseId,
        'product': product,
        'licensee': licensee,
        'phone': phone,
        'type': type,
        'features': features,
        'device_code': deviceCode,
        'issued_at': issuedAt.toUtc().toIso8601String(),
        'valid_from': validFrom.toUtc().toIso8601String(),
        'expires_at': expiresAt?.toUtc().toIso8601String(),
        'max_users': maxUsers,
        'supersedes': supersedes,
        'note': note,
      };

  factory LicenseData.fromJson(Map<String, Object?> j) => LicenseData(
        licenseId: j['license_id'] as String,
        product: j['product'] as String? ?? 'zahi_karigar',
        licensee: j['licensee'] as String,
        phone: j['phone'] as String?,
        type: j['type'] as String,
        features: (j['features'] as List).cast<String>(),
        deviceCode: j['device_code'] as String,
        issuedAt: DateTime.parse(j['issued_at'] as String),
        validFrom: DateTime.parse(j['valid_from'] as String),
        expiresAt: j['expires_at'] == null ? null : DateTime.parse(j['expires_at'] as String),
        maxUsers: (j['max_users'] as num?)?.toInt() ?? 0,
        supersedes: j['supersedes'] as String?,
        note: j['note'] as String?,
      );
}

class LicenseException implements Exception {
  final String message;
  LicenseException(this.message);
  @override
  String toString() => message;
}

const licenseFormat = 'ZKL1';

/// Signs [data] with an Ed25519 private key (generator side only).
Future<String> signLicense(LicenseData data, SimpleKeyPair keyPair, String keyId) async {
  if (!LicenseType.all.contains(data.type)) throw LicenseException('Unknown licence type');
  if (data.type != LicenseType.lifetime && data.expiresAt == null) {
    throw LicenseException('Only lifetime licences may have no expiry date');
  }
  final payload = utf8.encode(jsonEncode(data.toJson()));
  final sig = await Ed25519().sign(payload, keyPair: keyPair);
  return const JsonEncoder.withIndent('  ').convert({
    'format': licenseFormat,
    'kid': keyId,
    'payload': base64Encode(payload),
    'sig': base64Encode(sig.bytes),
  });
}

/// Verifies a licence file against trusted public keys (kid -> base64 key).
/// Throws [LicenseException] if the file is malformed, unsigned, signed by
/// an unknown key, altered, or for another product.
Future<LicenseData> verifyLicense(String fileText, Map<String, String> trustedPublicKeys) async {
  Map<String, Object?> outer;
  try {
    outer = (jsonDecode(fileText.trim()) as Map).cast<String, Object?>();
  } catch (_) {
    throw LicenseException('This is not a Zahi licence file');
  }
  if (outer['format'] != licenseFormat) throw LicenseException('Unsupported licence format');
  final kid = outer['kid'] is String ? outer['kid'] as String : null;
  final pub = trustedPublicKeys[kid];
  if (pub == null) throw LicenseException('Licence was signed by an unknown key');
  final List<int> payload, sigBytes;
  try {
    payload = base64Decode(outer['payload'] as String? ?? '');
    sigBytes = base64Decode(outer['sig'] as String? ?? '');
  } catch (_) {
    throw LicenseException('Licence file is damaged');
  }
  final bool ok;
  try {
    ok = await Ed25519().verify(payload,
        signature: Signature(sigBytes, publicKey: SimplePublicKey(base64Decode(pub), type: KeyPairType.ed25519)));
  } catch (_) {
    throw LicenseException('Licence signature is invalid (file was changed or is fake)');
  }
  if (!ok) throw LicenseException('Licence signature is invalid (file was changed or is fake)');
  final LicenseData data;
  try {
    data = LicenseData.fromJson(jsonDecode(utf8.decode(payload)) as Map<String, Object?>);
  } catch (_) {
    throw LicenseException('Licence file is damaged');
  }
  if (data.product != 'zahi_karigar') throw LicenseException('Licence is for another product');
  return data;
}

/// Result of evaluating a licence at a moment in time.
class LicenseStatus {
  final bool active; // full read/write use
  final bool readOnly;
  final String state; // trial, active, grace, expired, wrong_device, clock_tampered, none
  final String message;
  final int? daysLeft;
  final LicenseData? license;
  LicenseStatus({required this.active, required this.readOnly, required this.state, required this.message, this.daysLeft, this.license});

  bool get showWarning => state == 'grace' || (daysLeft != null && daysLeft! <= 7);
}

/// Pure evaluation logic so it can be unit tested.
///
/// Clock protection: the app stores the latest time it has ever seen. If
/// the device clock is now more than [tamperTolerance] behind that, the app
/// goes read-only until the clock is corrected. This stops simple "set the
/// date back" tricks but cannot defeat a determined attacker on an offline
/// device (documented limitation).
LicenseStatus evaluateLicense({
  required LicenseData? license,
  required String currentDeviceCode,
  required DateTime now,
  required DateTime? lastSeen,
  required DateTime? trialStartedAt,
  int trialDays = 30,
  int graceDays = 3,
  Duration tamperTolerance = const Duration(hours: 48),
}) {
  if (lastSeen != null && now.isBefore(lastSeen.subtract(tamperTolerance))) {
    return LicenseStatus(active: false, readOnly: true, state: 'clock_tampered', license: license,
        message: 'Your device date/time is behind the last time the app was used. Please correct the date and time.');
  }
  if (license == null) {
    if (trialStartedAt == null) {
      return LicenseStatus(active: false, readOnly: true, state: 'none', message: 'No licence installed');
    }
    final end = trialStartedAt.add(Duration(days: trialDays));
    final left = end.difference(now).inHours;
    if (left > 0) {
      return LicenseStatus(active: true, readOnly: false, state: 'trial', daysLeft: (left / 24).ceil(),
          message: 'Trial: ${(left / 24).ceil()} day(s) left');
    }
    return LicenseStatus(active: false, readOnly: true, state: 'expired',
        message: 'Trial has ended. Your data is safe and can be viewed and exported. Contact Zahi Tech to activate.');
  }
  if (license.deviceCode != '*' && license.deviceCode != currentDeviceCode) {
    return LicenseStatus(active: false, readOnly: true, state: 'wrong_device', license: license,
        message: 'This licence belongs to another device ($currentDeviceCode is this device). Contact Zahi Tech for a transfer.');
  }
  if (now.isBefore(license.validFrom.subtract(tamperTolerance))) {
    return LicenseStatus(active: false, readOnly: true, state: 'clock_tampered', license: license,
        message: 'Licence starts on a later date than your device clock shows. Please correct the date and time.');
  }
  final exp = license.expiresAt;
  if (exp == null) {
    return LicenseStatus(active: true, readOnly: false, state: 'active', license: license, message: 'Lifetime licence');
  }
  final hoursLeft = exp.difference(now).inHours;
  if (hoursLeft > 0) {
    final d = (hoursLeft / 24).ceil();
    return LicenseStatus(active: true, readOnly: false, state: 'active', license: license, daysLeft: d,
        message: d <= 7 ? 'Licence expires in $d day(s). Renew to avoid interruption.' : 'Licence active');
  }
  if (now.isBefore(exp.add(Duration(days: graceDays)))) {
    return LicenseStatus(active: true, readOnly: false, state: 'grace', license: license, daysLeft: 0,
        message: 'Licence has expired. You have a short grace period; renew now.');
  }
  return LicenseStatus(active: false, readOnly: true, state: 'expired', license: license,
      message: 'Licence expired. Your data is safe: you can view and export it. Renew to continue adding records.');
}
