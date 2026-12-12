import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zahi_karigar/core/clock.dart';
import 'package:zahi_karigar/core/errors.dart';
import 'package:zahi_karigar/core/permissions.dart';
import 'package:zahi_karigar/data/database.dart';
import 'package:zahi_karigar/data/schema.dart';
import 'package:zahi_karigar/services/base.dart';
import 'package:zahi_karigar/services/booking_service.dart';
import 'package:zahi_karigar/services/invoice_service.dart';
import 'package:zahi_karigar/services/job_service.dart';
import 'package:zahi_karigar/services/message_service.dart';
import 'package:zahi_karigar/services/payment_service.dart';
import 'package:zahi_karigar/services/services.dart';
import 'package:zahi_license/zahi_license.dart';

import 'helpers.dart';

Future<String> roleId(Services s, String code) async =>
    (await s.ctx.db.query('roles', where: 'code = ?', whereArgs: [code])).first['id'] as String;

void main() {
  group('Login and permissions', () {
    late Services s;
    setUp(() async => s = await openTestServices());
    tearDown(() async => s.ctx.db.close());

    test('password and PIN login, lockout after 5 wrong tries', () async {
      final users = await s.auth.users();
      final owner = users.first;
      expect(await s.auth.hasAnyUser(), isTrue);
      final sess = await s.auth.login(owner['username'] as String, 'Strong#Pass1');
      expect(sess.roleCode, 'owner');
      expect((await s.auth.loginWithPin(owner['id'] as String, '4321')).userId, owner['id']);
      for (var i = 0; i < 5; i++) {
        await expectLater(s.auth.login(owner['username'] as String, 'wrong'), throwsA(isA<BusinessException>()));
      }
      // locked now, even with the right password
      await expectLater(s.auth.login(owner['username'] as String, 'Strong#Pass1'), throwsA(isA<BusinessException>()));
      (s.ctx.clock as FixedClock).advance(const Duration(minutes: 6));
      expect((await s.auth.login(owner['username'] as String, 'Strong#Pass1')).roleCode, 'owner');
      // stored hash is not the password
      final row = (await s.ctx.db.query('users', where: 'id = ?', whereArgs: [owner['id']])).first;
      expect(row.values.whereType<String>().any((v) => v.contains('Strong#Pass1')), isFalse);
    });

    test('technician cannot see money or other technicians\' jobs; receptionist cannot see reports', () async {
      final cust = await s.customers.create(name: 'Zubair', phone: '03001112233');
      final t1 = await s.staff.save(name: 'Tech One');
      final t2 = await s.staff.save(name: 'Tech Two');
      final j1 = await s.jobs.create(JobInput(customerId: cust, technicianId: t1));
      final j2 = await s.jobs.create(JobInput(customerId: cust, technicianId: t2));
      await s.invoices.create(customerId: cust, lines: [LineInput(kind: 'service', description: 'x', unitPriceMinor: rs(100))]);
      final techUser = await s.auth.createUser(
          username: 'tech1', displayName: 'Tech One', password: 'Tech#Pass12', roleId: await roleId(s, 'technician'), staffId: t1);
      s.ctx.session = await s.auth.login('tech1', 'Tech#Pass12');
      expect(s.ctx.session!.userId, techUser);
      expect((await s.jobs.get(j1))['id'], j1);
      await expectLater(s.jobs.get(j2), throwsA(isA<PermissionDenied>()));
      final jobs = await s.jobs.list(filter: 'all');
      expect(jobs.map((e) => e['id']), [j1]);
      await expectLater(s.payments.receiveFromCustomer(customerId: cust, amountMinor: rs(100), method: PayMethod.cash, idempotencyKey: key()),
          throwsA(isA<PermissionDenied>()));
      await expectLater(s.reports.build('profit_loss', '2026-12-01', '2026-12-12'), throwsA(isA<PermissionDenied>()));
      final dash = await s.dashboard.load();
      expect(dash.availableCash, isNull);
      expect(dash.pendingJobs, 1);
    });

    test('owner can customise a role; last owner is protected', () async {
      final rec = await roleId(s, 'receptionist');
      final perms = await s.auth.rolePermissions(rec);
      expect(perms.contains(Perm.financeView), isFalse);
      await s.auth.setRolePermissions(rec, {...perms, Perm.financeView});
      expect((await s.auth.rolePermissions(rec)).contains(Perm.financeView), isTrue);
      final ownerId = s.ctx.session!.userId;
      await expectLater(s.auth.updateUser(ownerId, active: false), throwsA(isA<BusinessException>()));
    });
  });

  group('License', () {
    test('trial, read-only on expiry (data kept), activation with signed file', () async {
      final keys = await SigningKeys.generate();
      final pub = await SigningKeys.publicKeyBase64(keys);
      final kid = await SigningKeys.keyId(pub);
      final trusted = {kid: pub};
      final clock = FixedClock(DateTime.utc(2026, 12, 12, 5));
      sqfliteFfiInit();
      final db = await AppDatabase.open(databaseFactoryFfi, inMemoryDatabasePath, clock: clock);
      final s = Services(db, databaseFactoryFfi, clock: clock, deviceCode: () async => 'ABCD-EFGH-JKLM-NPQR', trustedKeys: trusted);
      final owner = await s.auth.createOwner(username: 'own', displayName: 'Owner', password: 'Strong#Pass1');
      s.ctx.session = Session(userId: owner, userName: 'Owner', roleCode: 'owner', permissions: Perm.all.toSet());
      await s.license.startTrialIfNeeded();
      expect((await s.license.refresh()).state, 'trial');
      final cust = await s.customers.create(name: 'Trial Customer', phone: '03005556667');

      clock.advance(const Duration(days: 31));
      final st = await s.license.refresh();
      expect(st.readOnly, isTrue);
      await expectLater(s.customers.create(name: 'Blocked', phone: '03005556668'), throwsA(isA<ReadOnlyModeException>()));
      // data is still there and can be read and exported
      expect((await s.customers.get(cust))!['name'], 'Trial Customer');
      expect((await s.reports.build('customer_outstanding', '2026-01-01', '2027-12-31')).toCsv(), isNotEmpty);

      // wrong device is rejected
      final wrong = await signLicense(LicenseData(licenseId: 'L1', licensee: 'Shop', deviceCode: 'ZZZZ-ZZZZ-ZZZZ-ZZZZ',
          type: LicenseType.annual, issuedAt: clock.nowUtc(), validFrom: clock.nowUtc(), expiresAt: clock.nowUtc().add(const Duration(days: 365)),
          features: [LicenseFeature.all]), keys, kid);
      await expectLater(s.license.install(wrong), throwsA(isA<BusinessException>()));
      // forged file is rejected
      await expectLater(s.license.install(wrong.replaceFirst('Shop', 'Shoq')), throwsA(isA<BusinessException>()));

      final good = await signLicense(LicenseData(licenseId: 'L2', licensee: 'Shop', deviceCode: 'ABCD-EFGH-JKLM-NPQR',
          type: LicenseType.annual, issuedAt: clock.nowUtc(), validFrom: clock.nowUtc(), expiresAt: clock.nowUtc().add(const Duration(days: 365)),
          features: [LicenseFeature.all]), keys, kid);
      final after = await s.license.install(good);
      expect(after.state, 'active');
      expect(after.readOnly, isFalse);
      await s.customers.create(name: 'Now Allowed', phone: '03005556669');

      // clock moved back far → read-only until the clock is corrected
      clock.advance(const Duration(days: -10));
      expect((await s.license.refresh()).state, 'clock_tampered');
      clock.advance(const Duration(days: 10, minutes: 1));
      expect((await s.license.refresh()).state, 'active');
      await db.db.close();
    });
  });

  group('Backup and restore', () {
    test('only users allowed to restore can see the recovery key', () async {
      final s = await openTestServices();
      expect((await s.backup.recoveryKey()).length, greaterThan(10));
      final owner = s.ctx.session!;
      s.ctx.session = Session(userId: owner.userId, userName: 'Reception', roleCode: 'receptionist', permissions: {Perm.backup});
      await expectLater(s.backup.recoveryKey(), throwsA(isA<PermissionDenied>()));
      // Making a backup does not need to see the key.
      final dir = await Directory.systemTemp.createTemp('zkk');
      expect((await s.backup.create(dir.path)).endsWith('.zkbak'), isTrue);
    });

    test('encrypted backup, preview, wrong key, restore with safety backup', () async {
      final dir = await Directory.systemTemp.createTemp('zkt');
      final dbPath = p.join(dir.path, 'zahi.db');
      var s = await openTestServices(path: dbPath);
      await s.customers.create(name: 'Before Backup', phone: '03001231231');
      final file = await s.backup.create(p.join(dir.path, 'backups'));
      expect(file.endsWith('.zkbak'), isTrue);
      // contents are not readable without the key
      final raw = await File(file).readAsBytes();
      expect(String.fromCharCodes(raw).contains('Before Backup'), isFalse);
      expect(await s.backup.verify(file), isTrue);
      await expectLater(s.backup.preview(file, key: 'AAAAA-BBBBB-CCCCC-DDDDD'), throwsA(isA<BusinessException>()));
      final pv = await s.backup.preview(file);
      expect(pv.counts['customers'], 1);

      await s.customers.create(name: 'After Backup', phone: '03001231232');
      await expectLater(
          s.backup.restore(file, confirmation: 'yes', safetyDir: p.join(dir.path, 'safety'), closeDatabase: () async {}),
          throwsA(isA<ValidationException>()));
      final safety = await s.backup.restore(file, confirmation: 'RESTORE', safetyDir: p.join(dir.path, 'safety'),
          closeDatabase: () => s.ctx.db.close());
      expect(File(safety).existsSync(), isTrue);

      sqfliteFfiInit();
      final reopened = await AppDatabase.open(databaseFactoryFfi, dbPath);
      final names = (await reopened.db.query('customers')).map((e) => e['name']).toList();
      expect(names, ['Before Backup']);
      await reopened.db.close();

      // tampered file is detected
      final bytes = await File(file).readAsBytes();
      bytes[bytes.length - 5] ^= 0xFF;
      final bad = p.join(dir.path, 'bad.zkbak');
      await File(bad).writeAsBytes(bytes);
      s = await openTestServices();
      await expectLater(s.backup.preview(bad, key: (await _keyOf(dbPath))), throwsA(isA<BusinessException>()));
      await dir.delete(recursive: true);
    });

    test('automatic backup keeps only the newest copies', () async {
      final dir = await Directory.systemTemp.createTemp('zkt');
      final s = await openTestServices(path: p.join(dir.path, 'z.db'));
      final clock = s.ctx.clock as FixedClock;
      for (var i = 0; i < 5; i++) {
        await s.backup.autoBackupIfDue(p.join(dir.path, 'auto'), keep: 3);
        clock.advance(const Duration(hours: 25));
      }
      expect(await s.backup.autoBackupIfDue(p.join(dir.path, 'auto'), keep: 3), isNotNull);
      expect(await s.backup.autoBackupIfDue(p.join(dir.path, 'auto'), keep: 3), isNull); // not due yet
      expect(Directory(p.join(dir.path, 'auto')).listSync().length, 3);
      await s.ctx.db.close();
      await dir.delete(recursive: true);
    });
  });

  group('Database safety', () {
    test('reopening keeps data and does not re-seed or re-migrate', () async {
      final dir = await Directory.systemTemp.createTemp('zkt');
      final path = p.join(dir.path, 'z.db');
      final s = await openTestServices(path: path);
      await s.customers.create(name: 'Persisted', phone: '03004445556');
      final cats = (await s.ctx.db.query('service_categories')).length;
      await s.ctx.db.close();
      final again = await AppDatabase.open(databaseFactoryFfi, path);
      expect((await again.db.query('customers')).single['name'], 'Persisted');
      expect((await again.db.query('service_categories')).length, cats);
      expect(await again.db.getVersion(), latestSchemaVersion);
      await again.db.close();
      await dir.delete(recursive: true);
    });

    test('a failed operation leaves no half-written records (transaction rollback)', () async {
      final s = await openTestServices();
      final cust = await s.customers.create(name: 'Rollback', phone: '03007778889');
      final before = (await s.ctx.db.query('journal_lines')).length;
      // invoice with a stock line for an item that does not exist must fail as a whole
      await expectLater(
          s.invoices.create(customerId: cust, lines: [
            LineInput(kind: 'service', description: 'ok', unitPriceMinor: rs(100)),
            LineInput(kind: 'part', description: 'ghost', itemId: 'missing', unitPriceMinor: rs(100)),
          ]),
          throwsA(anything));
      expect((await s.ctx.db.query('journal_lines')).length, before);
      expect(await s.ctx.db.query('invoices'), isEmpty);
      await s.ctx.db.close();
    });

    test('database from a newer app version is refused', () async {
      final dir = await Directory.systemTemp.createTemp('zkt');
      final path = p.join(dir.path, 'z.db');
      final s = await openTestServices(path: path);
      await s.ctx.db.setVersion(latestSchemaVersion + 1);
      await s.ctx.db.close();
      await expectLater(AppDatabase.open(databaseFactoryFfi, path), throwsA(anything));
      await dir.delete(recursive: true);
    });
  });

  group('Bookings, warranty, messages', () {
    late Services s;
    setUp(() async => s = await openTestServices());
    tearDown(() async => s.ctx.db.close());

    test('technician double booking is detected', () async {
      final t = await s.staff.save(name: 'Ali');
      await s.bookings.save(technicianId: t, title: 'Fridge repair', start: '2026-12-13T10:00', end: '2026-12-13T11:00');
      await expectLater(s.bookings.save(technicianId: t, title: 'Washing machine', start: '2026-12-13T10:30', end: '2026-12-13T11:30'),
          throwsA(isA<BookingConflict>()));
      await s.bookings.save(technicianId: t, title: 'Washing machine', start: '2026-12-13T11:00', end: '2026-12-13T12:00');
      expect((await s.bookings.upcoming()).length, 2);
    });

    test('warranty claim opens a repeat job; expired warranty cannot be claimed', () async {
      final cust = await s.customers.create(name: 'Hina', phone: '03015556667');
      await s.invoices.create(customerId: cust, lines: [
        LineInput(kind: 'service', description: 'Motor rewinding', unitPriceMinor: rs(3500), warrantyDays: 90),
      ]);
      final w = (await s.warranty.list(customerId: cust)).single;
      await s.warranty.claim(w['id'] as String, issue: 'Motor noisy again');
      final jobs = await s.jobs.list(filter: 'open');
      expect(jobs.single['priority'], 'high');
      (s.ctx.clock as FixedClock).advance(const Duration(days: 91));
      await expectLater(s.warranty.claim(w['id'] as String, issue: 'again'), throwsA(isA<BusinessException>()));
    });

    test('WhatsApp message in Urdu opens wa.me with the right number, no automation', () async {
      await s.settings.putMany({'business_name': 'Zahi Electric', 'business_phone': '03001234567'});
      final text = await s.messages.build('payment_received', 'ur', {'customer': 'احمد', 'amount': 'Rs 2,000', 'doc_no': 'RCP-000001'});
      expect(text, contains('احمد'));
      final uri = MessageService.whatsappUri('0300-7654321', text)!;
      expect(uri.host, 'wa.me');
      expect(uri.path, '/923007654321');
    });
  });
}

Future<String> _keyOf(String dbPath) async {
  final db = await databaseFactoryFfi.openDatabase(dbPath);
  final r = await db.query('settings', where: "key = 'backup_recovery_key'");
  await db.close();
  return r.first['value'] as String;
}
