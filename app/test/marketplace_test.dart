import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zahi_karigar/core/errors.dart';
import 'package:zahi_karigar/services/marketplace_service.dart';
import 'package:zahi_karigar/services/services.dart';

import 'helpers.dart';
import 'market_fake.dart';

void main() {
  late Services s;
  late FakeMarket fake;
  late MarketplaceService m;

  setUp(() async {
    s = await openTestServices();
    fake = FakeMarket();
    m = s.marketplace..clientFactory = () => fake.client;
  });
  tearDown(() => s.ctx.db.close());

  test('is off until the owner connects, and makes no network calls', () async {
    expect(await m.isConnected(), isFalse);
    await expectLater(m.bookings(), throwsA(isA<MarketplaceException>().having((e) => e.code, 'code', 'unauthorized')));
    expect(fake.calls, isEmpty);
  });

  test('connect logs in as a karigar and keeps the session', () async {
    await expectLater(m.connect(url: 'http://example.com', phone: '03001112233', password: 'good-pass-1'),
        throwsA(isA<ValidationException>()));
    await expectLater(m.connect(url: 'https://karigar.test/', phone: '03001112233', password: 'bad'),
        throwsA(isA<MarketplaceException>().having((e) => e.code, 'code', 'wrong_login')));
    expect(await m.isConnected(), isFalse);
    await m.connect(url: 'https://karigar.test/', phone: '03001112233', password: 'good-pass-1');
    final login = fake.calls.last;
    expect(login.url.toString(), 'https://karigar.test/api/auth/login');
    expect(jsonDecode(login.body)['role'], 'karigar');
    expect(await m.isConnected(), isTrue);
    expect(await m.serverUrl(), 'https://karigar.test');
    expect(await m.accountName(), 'Akram');
    expect((await m.bookings()).single['booking_no'], 'ZK-1001');
  });

  test('a session ended on the server is forgotten here', () async {
    await m.connect(url: 'https://karigar.test', phone: '03001112233', password: 'good-pass-1');
    fake.token = 'tok_other_other_other_other_other_x';
    await expectLater(m.me(), throwsA(isA<MarketplaceException>().having((e) => e.code, 'code', 'unauthorized')));
    expect(await m.isConnected(), isFalse);
  });

  test('no internet gives a friendly error', () async {
    await m.connect(url: 'https://karigar.test', phone: '03001112233', password: 'good-pass-1');
    fake.down = true;
    await expectLater(m.bookings(), throwsA(isA<MarketplaceException>().having((e) => e.code, 'code', 'network')));
    expect(await m.isConnected(), isTrue);
  });

  test('actions send the right request', () async {
    await m.connect(url: 'https://karigar.test', phone: '03001112233', password: 'good-pass-1');
    await m.act('b1', 'quote', rupees: '1,800', note: ' ');
    final r = fake.calls.last;
    expect(r.method, 'POST');
    expect(r.url.path, '/api/bookings/b1/action');
    expect(r.headers['authorization'], 'Bearer ${fake.token}');
    expect(jsonDecode(r.body), {'action': 'quote', 'amount': '1800'});
    await expectLater(m.act('b1', 'pay'), throwsA(isA<ValidationException>()));
  });

  test('a confirmed booking becomes a local customer and visit job once', () async {
    await m.connect(url: 'https://karigar.test', phone: '03001112233', password: 'good-pass-1');
    await expectLater(m.addToMyJobs(await m.booking('b1')), throwsA(isA<BusinessException>()));
    final b = await m.act('b1', 'accept');
    expect(b['status'], 'confirmed');
    final existing = await s.customers.create(name: 'Bilal Ahmed', phone: '0300 4445566');
    final jobId = await m.addToMyJobs(b);
    final job = (await s.ctx.db.query('jobs', where: 'id = ?', whereArgs: [jobId])).single;
    expect(job['customer_id'], existing, reason: 'same phone reuses the customer');
    expect(job['job_type'], 'visit');
    expect(job['estimated_minor'], 150000);
    expect(job['reported_fault'], 'Fan not working');
    expect(job['customer_instructions'], contains('ZK-1001'));
    final cat = (await s.ctx.db.query('service_categories', where: 'id = ?', whereArgs: [job['category_id']])).single;
    expect(cat['name_en'], 'Electrician');
    expect(fake.booking['local_job_ref'], job['job_no']);
    expect(await m.addToMyJobs(b), jobId, reason: 'adding twice keeps one job');
    expect((await s.ctx.db.query('jobs')).length, 1);
  });

  test('a new phone number makes a new customer', () async {
    await m.connect(url: 'https://karigar.test', phone: '03001112233', password: 'good-pass-1');
    final b = await m.act('b1', 'accept');
    await s.customers.create(name: 'Bilal', phone: '03119998877');
    final jobId = await m.addToMyJobs(b);
    final job = (await s.ctx.db.query('jobs', where: 'id = ?', whereArgs: [jobId])).single;
    final c = (await s.ctx.db.query('customers', where: 'id = ?', whereArgs: [job['customer_id']])).single;
    expect(c['phone_norm'], '3004445566');
  });

  test('disconnect works even when the server cannot be reached', () async {
    await m.connect(url: 'https://karigar.test', phone: '03001112233', password: 'good-pass-1');
    fake.down = true;
    await m.disconnect();
    expect(await m.isConnected(), isFalse);
  });
}
