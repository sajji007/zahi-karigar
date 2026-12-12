import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zahi_karigar/core/clock.dart';
import 'package:zahi_karigar/data/database.dart';
import 'package:zahi_karigar/data/schema.dart';

/// Upgrading an existing customer database to a newer app version.
void main() {
  sqfliteFfiInit();
  final clock = FixedClock(DateTime.utc(2026, 12, 12, 5));
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('zk_mig'));
  tearDown(() async => dir.delete(recursive: true));

  Future<String> oldDatabaseWithData() async {
    final path = p.join(dir.path, 'zk.db');
    final v1 = await AppDatabase.open(databaseFactoryFfi, path, clock: clock, migrationsForTest: [migrations[0]]);
    await v1.db.insert('customers', {
      'id': 'c1', 'code': 'CUS-00001', 'name': 'Ahmed', 'phone': '03001234567', 'customer_type': 'home',
      'created_at': '2026-01-01T00:00:00Z', 'updated_at': '2026-01-01T00:00:00Z',
    });
    await v1.close();
    return path;
  }

  test('upgrade adds the change, keeps data, and saves a copy first', () async {
    final path = await oldDatabaseWithData();
    final next = [...migrations.take(1), ['ALTER TABLE customers ADD COLUMN loyalty_points INTEGER NOT NULL DEFAULT 0']];
    final db = await AppDatabase.open(databaseFactoryFfi, path,
        clock: clock, preMigrationBackupDir: p.join(dir.path, 'safety'), migrationsForTest: next);
    expect((await db.db.rawQuery('PRAGMA user_version')).first.values.first, 2);
    final c = (await db.db.query('customers')).single;
    expect(c['name'], 'Ahmed');
    expect(c['loyalty_points'], 0);
    final versions = await db.db.query('app_versions', orderBy: 'installed_at');
    expect(versions.last['note'], contains('migrated from schema 1'));
    final copies = Directory(p.join(dir.path, 'safety')).listSync();
    expect(copies, hasLength(1));
    await db.close();
  });

  test('a failing upgrade changes nothing and keeps the safety copy', () async {
    final path = await oldDatabaseWithData();
    final broken = [...migrations.take(1), ['ALTER TABLE customers ADD COLUMN x INTEGER', 'THIS IS NOT SQL']];
    await expectLater(
        AppDatabase.open(databaseFactoryFfi, path,
            clock: clock, preMigrationBackupDir: p.join(dir.path, 'safety'), migrationsForTest: broken),
        throwsA(isA<MigrationFailure>().having((e) => e.backupPath, 'backupPath', isNotNull)));
    // still the old version, column not half-added, data intact
    final db = await AppDatabase.open(databaseFactoryFfi, path, clock: clock, migrationsForTest: [migrations[0]]);
    expect((await db.db.rawQuery('PRAGMA user_version')).first.values.first, 1);
    final cols = (await db.db.rawQuery('PRAGMA table_info(customers)')).map((r) => r['name']);
    expect(cols, isNot(contains('x')));
    expect((await db.db.query('customers')).single['name'], 'Ahmed');
    await db.close();
  });
}
