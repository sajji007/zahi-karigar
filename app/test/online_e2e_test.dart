import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:zahi_karigar/services/services.dart';

import 'helpers.dart';

/// The whole online flow against a real copy of the server, the same code that
/// runs on Cloudflare. Runs only when ZK_E2E_URL is set, for example:
///
///   cd marketplace/server && node dev/server.mjs 8799 /tmp/zk-e2e.db
///   ZK_E2E_URL=http://127.0.0.1:8799 flutter test test/online_e2e_test.dart
void main() {
  final url = Platform.environment['ZK_E2E_URL'];
  final setupKey = Platform.environment['ZK_E2E_SETUP_KEY'] ?? 'local-setup-key-123456';
  final stamp = DateTime.now().millisecondsSinceEpoch % 10000000;
  String phone(int n) => '0300${(stamp + n).toString().padLeft(7, '0')}';

  Future<Map<String, dynamic>> raw(String method, String path, Map<String, dynamic>? body, {String? token}) async {
    final req = http.Request(method, Uri.parse('$url/api$path'));
    req.headers['content-type'] = 'application/json';
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await req.send());
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  test('karigar signs up by email, customer books, cloud backup moves the shop to a new device', () async {
    // ---- Karigar: new online account from inside the app ----
    final shop = await openTestServices();
    await shop.settings.putMany({'business_name': 'Akram Electric', 'setup_done': '1'});
    final meta = await shop.marketplace.meta(url: url);
    final cat = ((meta['categories'] as List).first as Map)['id'] as String;
    final area = ((meta['areas'] as List).first as Map)['id'] as String;
    final kEmail = 'akram$stamp@example.com';
    await shop.marketplace.registerKarigar(
        url: url!, name: 'Akram', email: kEmail, phone: phone(1), password: 'karigar-pass-1', businessName: 'Akram Electric',
        categoryIds: [cat], areaIds: [area], experienceYears: 6, visitFee: '500', bio: 'Fans, wiring and UPS');
    expect(await shop.marketplace.accountEmail(), kEmail);
    final me = await shop.marketplace.me();
    expect((me['profile'] as Map)['status'], 'pending');

    // ---- Zahi Karigar team approves it ----
    await raw('POST', '/admin/bootstrap', {'setup_key': setupKey, 'name': 'Team', 'phone': '03119990000', 'password': 'admin-pass-123'});
    final adm = await raw('POST', '/auth/login', {'role': 'admin', 'phone': '03119990000', 'password': 'admin-pass-123'});
    final ok = await raw('POST', '/admin/karigars/${me['id']}', {'action': 'approve'}, token: adm['token'] as String);
    expect(ok['error'], isNull, reason: '$ok');

    // ---- Customer: email account, search, request ----
    final home = await openTestServices();
    final cust = home.customerMarket;
    await home.settings.putSystem('market_url', url);
    final cEmail = 'bilal$stamp@example.com';
    await cust.signUp(name: 'Bilal', email: cEmail, phone: phone(2), password: 'customer-pass-1');
    await cust.logOut();
    await cust.logIn(login: cEmail, password: 'customer-pass-1');
    expect(await cust.isLoggedIn(), isTrue);
    final found = await cust.search(category: cat, area: area);
    final k = found.firstWhere((x) => x['id'] == me['id']);
    final detail = await cust.karigar(k['id'] as String);
    expect((detail['karigar'] as Map)['business_name'], 'Akram Electric');
    final b = await cust.sendRequest(
        karigarId: k['id'] as String, categoryId: cat, areaId: area, address: 'House 5, Main Bazaar', problem: 'Fan makes noise',
        preferredTime: 'Today', offerRupees: '1200');
    expect(b['status'], 'requested');

    // Karigar sends a rate, customer agrees, then phone numbers show.
    final list = await shop.marketplace.bookings(filter: 'open');
    expect(list.map((x) => x['id']), contains(b['id']));
    await shop.marketplace.act(b['id'] as String, 'quote', rupees: '1500');
    final quoted = await cust.request(b['id'] as String);
    expect(quoted['can'], contains('accept_quote'));
    expect((quoted['karigar'] as Map)['phone'], isNull);
    await cust.act(b['id'] as String, 'accept_quote');
    final agreed = await cust.request(b['id'] as String);
    expect(agreed['status'], 'confirmed');
    expect((agreed['karigar'] as Map)['phone'], isNotNull);
    await cust.sendMessage(b['id'] as String, 'Please come after Asr');
    await shop.marketplace.act(b['id'] as String, 'start');
    await shop.marketplace.act(b['id'] as String, 'complete', rupees: '1500');
    await cust.review(b['id'] as String, 5, 'Very good work');
    final done = await cust.request(b['id'] as String);
    expect(done['reviewed'], isTrue);

    // ---- Cloud backup of the shop, then restore on a new device ----
    await shop.customers.create(name: 'Ahmed Raza', phone: '03001234567', city: 'Lahore');
    final key = await shop.backup.recoveryKey();
    await shop.cloudBackup.saveKeyOnline('karigar-pass-1');
    final dir = await Directory.systemTemp.createTemp('zk_e2e');
    final up = await shop.cloudBackup.backupNow(dir.path, device: 'Test');
    expect(up['size_bytes'], greaterThan(0));
    final listed = await shop.cloudBackup.list();
    expect(listed['has_key'], isTrue);
    expect((listed['backups'] as List).first['id'], up['id']);

    final Services phone2 = await openTestServices();
    await phone2.marketplace.connect(url: url, email: kEmail, password: 'karigar-pass-1');
    final online = await phone2.cloudBackup.list();
    final file = await phone2.cloudBackup.download(((online['backups'] as List).first as Map).cast<String, dynamic>(), dir.path);
    expect(await phone2.cloudBackup.keyFromOnline('karigar-pass-1'), key);
    final pv = await phone2.backup.preview(file, key: key);
    expect(pv.integrityOk, isTrue);
    expect(pv.header['business'], 'Akram Electric');
  }, skip: url == null ? 'Set ZK_E2E_URL to run against a local server' : false, timeout: const Timeout(Duration(minutes: 2)));
}
