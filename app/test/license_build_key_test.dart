// Checks a real licence file from the License Generator against the public
// key compiled into the app with --dart-define, exactly as a release build does.
// Runs only when both defines are given, for example:
//   flutter test test/license_build_key_test.dart \
//     --dart-define=ZK_LICENSE_PUBKEYS=KID:BASE64 --dart-define=ZK_TEST_LICENSE_FILE=/path/file.zkl
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zahi_karigar/core/clock.dart';
import 'package:zahi_karigar/core/permissions.dart';
import 'package:zahi_karigar/data/database.dart';
import 'package:zahi_karigar/services/license_service.dart';
import 'package:zahi_karigar/services/services.dart';
import 'package:zahi_karigar/services/base.dart';
import 'package:zahi_license/zahi_license.dart';

const _file = String.fromEnvironment('ZK_TEST_LICENSE_FILE');

void main() {
  final configured = trustedLicenseKeys().isNotEmpty && _file.isNotEmpty;
  test('generator licence activates with the build-time public key', () async {
    final text = File(_file).readAsStringSync();
    final data = await verifyLicense(text, trustedLicenseKeys());
    sqfliteFfiInit();
    final clock = FixedClock(data.validFrom.add(const Duration(hours: 1)));
    final db = await AppDatabase.open(databaseFactoryFfi, inMemoryDatabasePath, clock: clock);
    // No trustedKeys passed: the service must use the compiled-in key.
    final s = Services(db, databaseFactoryFfi, clock: clock, deviceCode: () async => data.deviceCode);
    expect(s.license.configured, isTrue);
    final owner = await s.auth.createOwner(username: 'own', displayName: 'Owner', password: 'Strong#Pass1');
    s.ctx.session = Session(userId: owner, userName: 'Owner', roleCode: 'owner', permissions: Perm.all.toSet());
    final st = await s.license.install(text);
    expect(st.state, 'active');
    expect(st.license!.licensee, data.licensee);

    // Same file on another device is refused.
    final db2 = await AppDatabase.open(databaseFactoryFfi, inMemoryDatabasePath, clock: clock);
    final s2 = Services(db2, databaseFactoryFfi, clock: clock, deviceCode: () async => 'ZZZZ-ZZZZ-ZZZZ-ZZZZ');
    final o2 = await s2.auth.createOwner(username: 'own', displayName: 'Owner', password: 'Strong#Pass1');
    s2.ctx.session = Session(userId: o2, userName: 'Owner', roleCode: 'owner', permissions: Perm.all.toSet());
    await expectLater(s2.license.install(text), throwsA(anything));
  }, skip: configured ? false : 'Pass ZK_LICENSE_PUBKEYS and ZK_TEST_LICENSE_FILE to run');
}
