import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zahi_karigar/core/clock.dart';
import 'package:zahi_karigar/data/database.dart';
import 'package:zahi_karigar/services/base.dart';
import 'package:zahi_karigar/services/services.dart';

int _n = 0;

/// Opens a fresh in-memory database with every service wired up and an
/// owner logged in. The clock is fixed at 10:00 Karachi time on 2026-12-12.
Future<Services> openTestServices({FixedClock? clock, String? path}) async {
  sqfliteFfiInit();
  final c = clock ?? FixedClock(DateTime.utc(2026, 12, 12, 5, 0));
  final db = await AppDatabase.open(databaseFactoryFfi, path ?? inMemoryDatabasePath, clock: c);
  final s = Services(db, databaseFactoryFfi, clock: c, deviceCode: () async => 'TEST-DEVC-0000-0001', trustedKeys: {});
  final ownerId = await s.auth.createOwner(username: 'owner${_n++}', displayName: 'Sajjad', password: 'Strong#Pass1', pin: '4321');
  s.ctx.session = Session(
      userId: ownerId, userName: 'Sajjad', roleCode: 'owner', permissions: await s.auth.effectivePermissions(ownerId));
  return s;
}

String key() => 'k${_n++}';

/// Rupees to paisa.
int rs(num v) => (v * 100).round();
