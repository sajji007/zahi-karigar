import 'package:zahi_license/zahi_license.dart';

import '../core/errors.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'settings_service.dart';

/// Trusted Zahi Tech public keys. Production keys are passed at build time:
///   flutter build apk `--dart-define=ZK_LICENSE_PUBKEYS=KID:BASE64`
/// Several keys may be separated by ';' (for key rotation). Only PUBLIC
/// keys go here; the private key never leaves the License Generator.
Map<String, String> trustedLicenseKeys() {
  const raw = String.fromEnvironment('ZK_LICENSE_PUBKEYS');
  final out = <String, String>{};
  for (final part in raw.split(';')) {
    final i = part.indexOf(':');
    if (i > 0) out[part.substring(0, i).trim()] = part.substring(i + 1).trim();
  }
  return out;
}

class LicenseService extends Service {
  final SettingsService settings;
  final Future<String> Function() deviceCodeProvider;
  final Map<String, String> trustedKeys;
  LicenseService(super.ctx, this.settings, this.deviceCodeProvider, {Map<String, String>? trustedKeys})
      : trustedKeys = trustedKeys ?? trustedLicenseKeys();

  LicenseStatus? _status;
  LicenseStatus get status => _status ?? LicenseStatus(active: false, readOnly: true, state: 'none', message: 'Not checked');
  String? _deviceCode;
  Future<String> deviceCode() async => _deviceCode ??= await deviceCodeProvider();

  bool get configured => trustedKeys.isNotEmpty;

  bool hasFeature(String f) {
    final s = status;
    if (s.state == 'trial') return true;
    return s.license?.hasFeature(f) ?? false;
  }

  Future<void> startTrialIfNeeded() async {
    if (await settings.get('trial_started_at') == null) {
      await settings.putSystem('trial_started_at', clock.nowUtc().toIso8601String());
      await _event('trial_started');
    }
  }

  /// Re-evaluates the licence, records the latest time seen (clock guard),
  /// and installs the read-only guard into the app context.
  Future<LicenseStatus> refresh() async {
    final now = clock.nowUtc();
    final lastSeenStr = await settings.get('license_last_seen');
    final lastSeen = lastSeenStr == null ? null : DateTime.parse(lastSeenStr);
    final trialStr = await settings.get('trial_started_at');
    LicenseData? lic;
    final file = await settings.get('license_file');
    if (file != null && file.isNotEmpty) {
      try {
        lic = await verifyLicense(file, trustedKeys);
      } on LicenseException catch (e) {
        await _event('stored_license_invalid', e.message);
      }
    }
    final st = evaluateLicense(
      license: lic,
      currentDeviceCode: await deviceCode(),
      now: now,
      lastSeen: lastSeen,
      trialStartedAt: trialStr == null ? null : DateTime.parse(trialStr),
    );
    if (st.state != 'clock_tampered' && (lastSeen == null || now.isAfter(lastSeen))) {
      await settings.putSystem('license_last_seen', now.toIso8601String());
    }
    if (st.state == 'clock_tampered' && _status?.state != 'clock_tampered') await _event('clock_tampered', now.toIso8601String());
    _status = st;
    ctx.writeBlockReason = () => _status!.readOnly ? _status!.message : null;
    return st;
  }

  /// Installs a licence file received from Zahi Tech (renewal, upgrade,
  /// device transfer). An older licence cannot replace a newer one.
  Future<LicenseStatus> install(String fileText) async {
    require(Perm.license); // allowed even in read-only mode: this is how you renew
    if (!configured) throw BusinessException('This build has no Zahi Tech licence key configured');
    final LicenseData data;
    try {
      data = await verifyLicense(fileText, trustedKeys);
    } on LicenseException catch (e) {
      await _event('install_rejected', e.message);
      throw BusinessException(e.message);
    }
    final code = await deviceCode();
    if (data.deviceCode != '*' && data.deviceCode != code) {
      throw BusinessException('This licence is for device ${data.deviceCode}. This device is $code.');
    }
    final current = await settings.get('license_file');
    if (current != null && current.isNotEmpty) {
      try {
        final old = await verifyLicense(current, trustedKeys);
        if (data.issuedAt.isBefore(old.issuedAt) && data.supersedes != old.licenseId) {
          throw BusinessException('This licence is older than the one already installed');
        }
      } on LicenseException {
        // old one unreadable: allow replacement
      }
    }
    await settings.putSystem('license_file', fileText.trim());
    await _event('installed', '${data.licenseId} ${data.type} until ${data.expiresAt?.toIso8601String() ?? 'lifetime'}');
    await audit(db, 'license.install', 'license', data.licenseId);
    return refresh();
  }

  Future<void> _event(String event, [String? details]) =>
      db.insert('license_events', {'at': now, 'event': event, 'details': details});

  Future<List<Map<String, Object?>>> events() => db.query('license_events', orderBy: 'id DESC', limit: 100);
}
