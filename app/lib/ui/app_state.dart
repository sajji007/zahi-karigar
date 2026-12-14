import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/errors.dart';
import '../core/permissions.dart';
import '../data/database.dart';
import '../l10n/strings.dart';
import '../platform/platform.dart';
import '../services/base.dart';
import '../services/services.dart';
import 'market_alerts.dart';
import 'notifications.dart';
import 'package:zahi_license/zahi_license.dart';

/// App-wide state: open database, logged-in user, language, theme, lock.
class AppState extends ChangeNotifier {
  Services? services;
  Object? startupError;
  bool loading = true;
  bool setupDone = false;
  /// 'customer' or 'karigar', chosen on the first screen. Null until chosen.
  String? appRole;
  bool locked = false;
  String? lockedUserId;
  ThemeMode themeMode = ThemeMode.light;
  String lang = 'en';
  bool individual = false;
  String businessName = 'Zahi Karigar';
  LicenseStatus? license;
  int autoLockMinutes = 5;
  DateTime _lastActivity = DateTime.now();
  Timer? _timer;
  String? lastBackupInfo;

  /// Online orders: requests waiting for an answer, and a counter that goes
  /// up when something changed online, so the Online orders screen reloads.
  int marketWaiting = 0;
  int marketVersion = 0;
  MarketAlerts? _marketAlerts;

  Services get s => services!;
  Session? get session => services?.ctx.session;
  bool can(String p) => session?.can(p) ?? false;

  Future<void> start() async {
    try {
      final factory = PlatformInfo.databaseFactory();
      final path = await PlatformInfo.databasePath();
      final backupDir = await PlatformInfo.defaultBackupDir();
      final db = await AppDatabase.open(factory, path, preMigrationBackupDir: backupDir);
      services = Services(db, factory, deviceCode: PlatformInfo.deviceCode);
      await reloadSettings();
      await services!.license.startTrialIfNeeded();
      license = await services!.license.refresh();
      _timer = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    } catch (e) {
      startupError = e;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> reloadSettings() async {
    final st = s.settings;
    setupDone = await st.isSetupDone();
    appRole = await st.get('app_role');
    // Installs from before the customer side existed are karigar shops.
    if (appRole == null && setupDone) appRole = 'karigar';
    individual = await st.isIndividual();
    lang = await st.get('language') ?? 'en';
    L10n.lang = lang;
    themeMode = (await st.get('theme')) == 'dark' ? ThemeMode.dark : ThemeMode.light;
    businessName = await st.get('business_name') ?? 'Zahi Karigar';
    autoLockMinutes = int.tryParse(await st.get('auto_lock_minutes') ?? '') ?? 5;
    notifyListeners();
  }

  Future<void> setLanguage(String l) async {
    lang = l;
    L10n.lang = l;
    await s.settings.putSystem('language', l);
    notifyListeners();
  }

  /// Sets who uses this app: 'customer', 'karigar', or null to go back to the first screen.
  Future<void> chooseRole(String? role) async {
    appRole = role;
    await s.settings.putSystem('app_role', role);
    notifyListeners();
  }

  /// Restores a backup on a new phone or computer, before any shop is set
  /// up here. Nothing local can be lost, so no owner login is needed.
  Future<String> restoreOnNewDevice(String file, String key) async {
    if (setupDone || await s.auth.hasAnyUser()) throw BusinessException('This device already has a shop. Use Backup & Restore.');
    s.ctx.session = Session.system({Perm.restore, Perm.backup, Perm.settings});
    try {
      return await restoreBackup(file, confirmation: 'RESTORE', key: key);
    } finally {
      services?.ctx.session = null;
    }
  }

  Future<void> setTheme(ThemeMode m) async {
    themeMode = m;
    await s.settings.putSystem('theme', m == ThemeMode.dark ? 'dark' : 'light');
    notifyListeners();
  }

  /// Background work after login: automatic backup (Windows) and licence.
  Future<void> afterLogin() async {
    license = await s.license.refresh();
    locked = false;
    touch();
    notifyListeners();
    unawaited(_autoBackup());
    unawaited(Reminders.init().then((_) => rescheduleReminders(s)));
    restartMarketAlerts();
  }

  /// Starts (or restarts after a settings change) the online order checks.
  void restartMarketAlerts() {
    _marketAlerts?.stop();
    _marketAlerts = MarketAlerts(s, onChange: (w) {
      marketWaiting = w;
      marketVersion++;
      notifyListeners();
    })
      ..start();
  }

  Future<void> _autoBackup() async {
    try {
      final enabled = (await s.settings.get('auto_backup')) ?? (PlatformInfo.isDesktop ? '1' : '0');
      final cloud = await s.cloudBackup.available() && await s.cloudBackup.autoEnabled();
      if (enabled != '1' && !cloud) return;
      final dir = await s.settings.get('backup_dir') ?? await PlatformInfo.defaultBackupDir();
      final keep = int.tryParse(await s.settings.get('backup_keep') ?? '') ?? 14;
      String? f;
      if (enabled == '1') {
        f = await s.backup.autoBackupIfDue(dir, keep: keep);
        if (f != null) lastBackupInfo = f;
      } else {
        // Phone with only the online backup on: make a fresh file once a day for upload.
        final last = DateTime.tryParse(await s.cloudBackup.lastUpload() ?? '');
        if (last == null || DateTime.now().difference(last) > const Duration(hours: 20)) {
          f = await s.backup.create(dir, kind: 'auto', checkPermission: false);
          await s.backup.applyRetention(dir, 3);
        }
      }
      if (f != null && cloud) {
        try {
          await s.cloudBackup.uploadIfDue(f, device: PlatformInfo.deviceLabel);
        } catch (_) {
          // No internet now: the next automatic backup tries again.
        }
      }
    } catch (e) {
      lastBackupInfo = 'failed: $e';
      notifyListeners();
    }
  }

  void login(Session session) {
    s.ctx.session = session;
    afterLogin();
  }

  void logout() {
    _marketAlerts?.stop();
    marketWaiting = 0;
    s.ctx.session = null;
    locked = false;
    notifyListeners();
  }

  void lock() {
    if (session == null) return;
    lockedUserId = session!.userId;
    locked = true;
    notifyListeners();
  }

  void touch() => _lastActivity = DateTime.now();

  void _tick() {
    if (session == null || locked || autoLockMinutes <= 0) return;
    if (DateTime.now().difference(_lastActivity).inMinutes >= autoLockMinutes) lock();
  }

  /// Restores a backup: makes a safety backup, closes the database, replaces
  /// it, then reopens everything. The user must log in again afterwards.
  Future<String> restoreBackup(String file, {required String confirmation, String? key}) async {
    final safetyDir = await s.settings.get('backup_dir') ?? await PlatformInfo.defaultBackupDir();
    final old = s;
    final safety = await old.backup.restore(file,
        confirmation: confirmation, safetyDir: safetyDir, key: key, closeDatabase: () => old.database.close());
    _timer?.cancel();
    services = null;
    loading = true;
    locked = false;
    notifyListeners();
    await start();
    return safety;
  }

  void setLicense(LicenseStatus st) {
    license = st;
    notifyListeners();
  }

  bool get readOnly => license?.readOnly ?? false;
  bool get canFinance => can(Perm.financeView);

  @override
  void dispose() {
    _marketAlerts?.stop();
    _timer?.cancel();
    super.dispose();
  }
}
