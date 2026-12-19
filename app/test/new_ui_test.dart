import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/main.dart';
import 'package:zahi_karigar/services/services.dart';
import 'package:zahi_karigar/ui/app_state.dart';
import 'package:zahi_karigar/ui/customer/customer_requests.dart';
import 'package:zahi_karigar/ui/screens/backup_screen.dart';
import 'package:zahi_karigar/ui/screens/market_account.dart';
import 'package:zahi_karigar/ui/screens/setup_wizard.dart';
import 'package:zahi_karigar/ui/screens/welcome_screen.dart';
import 'package:zahi_karigar/ui/shell.dart';
import 'package:zahi_karigar/ui/theme.dart';

import 'helpers.dart';

/// A small online server for the customer app and cloud backup screens.
class FakeOnline {
  final calls = <http.Request>[];
  static const cat = {'id': 'cat-electrician', 'name_en': 'Electrician', 'name_ur': 'الیکٹریشن'};
  static const area = {'id': 'area-kpt', 'city': 'Khairpur Tamewali', 'name_en': 'Khairpur Tamewali (city)', 'name_ur': 'خیرپور ٹامیوالی'};
  static const karigar = {
    'id': 'k1', 'name': 'Akram', 'business_name': 'Akram Electric', 'bio': 'Fans, wiring and UPS.', 'experience_years': 6,
    'visit_fee_minor': 50000, 'verified': true, 'available': true, 'rating': 4.8, 'rating_count': 12, 'jobs_done': 40,
    'categories': ['cat-electrician'], 'areas': ['area-kpt'],
  };
  Map<String, dynamic> booking = {
    'id': 'b1', 'booking_no': 'ZK-1001', 'status': 'quoted', 'category': cat, 'area': area,
    'address': 'House 5, Main Bazaar', 'problem': 'Fan makes noise', 'preferred_time': 'Today',
    'customer_offer_minor': 120000, 'karigar_quote_minor': 150000, 'agreed_minor': null, 'final_minor': null,
    'created_at': '2026-12-14T08:00:00.000Z', 'customer': {'id': 'c1', 'name': 'Bilal', 'phone': null},
    'karigar': {'id': 'k1', 'name': 'Akram', 'business_name': 'Akram Electric', 'phone': null, 'whatsapp': null},
    'reviewed': false, 'can': ['accept_quote', 'counter', 'cancel'],
    'messages': [
      {'id': 1, 'sender_id': 'k1', 'body': 'I can come at 5 PM', 'at': '2026-12-14T08:10:00.000Z'},
    ],
  };

  http.Response _j(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

  Map<String, dynamic> get user => {'id': 'c1', 'role': 'customer', 'name': 'Bilal', 'phone': '+923002223344', 'email': 'bilal@example.com'};

  late final MockClient client = MockClient((req) async {
    calls.add(req);
    final path = req.url.path;
    if (path == '/api/meta') return _j({'categories': [cat], 'areas': [area], 'support_whatsapp': ''});
    if (path == '/api/karigars') return _j({'karigars': [karigar]});
    if (path == '/api/karigars/k1') {
      return _j({'karigar': karigar, 'reviews': [{'stars': 5, 'comment': 'Very good work', 'customer_name': 'Asad', 'created_at': '2026-12-01'}]});
    }
    if (path == '/api/auth/register' || path == '/api/auth/login') return _j({'token': 'tok_customer_0123456789abcdefghij', 'user': user}, 201);
    if (path == '/api/me') return _j({'user': {...user, 'profile': {'business_name': 'Akram Electric', 'status': 'approved', 'available': true}}});
    if (path == '/api/bookings' && req.method == 'GET') return _j({'bookings': [booking]});
    if (path == '/api/bookings/b1') return _j({'booking': booking});
    if (path == '/api/me/backups') {
      return _j({'backups': [
        {'id': 'cb1', 'file_name': 'ZahiKarigar_x_cloud_1.zkbak', 'size_bytes': 48213, 'sha256': 'a' * 64, 'parts': 1, 'device': 'Android',
          'created_at': '2026-12-14T07:00:00.000Z'},
      ], 'keep': 2, 'max_bytes': 5242880, 'has_key': false});
    }
    if (path == '/api/me/updates') return _j({'now': '2026-12-14T10:00:00Z', 'waiting': 0, 'items': []});
    return _j({'error': 'not_found'}, 404);
  });
}

void main() {
  late Services s;
  late AppState app;
  late FakeOnline fake;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('zk_new_ui');
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });

  Future<void> boot(WidgetTester t, {bool setup = false}) async {
    await t.runAsync(() async {
      s = await openTestServices();
      if (setup) await s.settings.putMany({'business_name': 'Akram Electric', 'setup_done': '1', 'mode': 'individual'});
      fake = FakeOnline();
      s.marketplace.clientFactory = () => fake.client;
      await s.settings.putSystem('market_url', 'https://karigar.test');
      app = AppState()
        ..services = s
        ..loading = false;
      await app.reloadSettings();
      await s.license.startTrialIfNeeded();
      app.license = await s.license.refresh();
    });
  }

  Widget wrap(Widget child, String lang) => MultiProvider(
        providers: [
          ChangeNotifierProvider<AppState>.value(value: app),
          ChangeNotifierProvider<ShellController>(create: (_) => ShellController()),
        ],
        child: MaterialApp(
          theme: ZkTheme.build(dark: false, urdu: lang == 'ur'),
          locale: Locale(lang),
          supportedLocales: const [Locale('en'), Locale('ur')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: child,
        ),
      );

  Future<void> page(WidgetTester t, Widget w, String lang, String name) async {
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(wrap(w, lang));
    await settle(t);
    expect(t.takeException(), isNull, reason: name);
  }

  for (final size in const [Size(1366, 768), Size(400, 860), Size(360, 640)]) {
    for (final lang in const ['en', 'ur']) {
      testWidgets('start, customer app and cloud backup: $lang ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final old = FlutterError.onError;
        FlutterError.onError = (d) {
          if (Platform.environment['ZK_DUMP'] != null) FlutterError.dumpErrorToConsole(d, forceReport: true);
          old?.call(d);
        };
        addTearDown(() => FlutterError.onError = old);
        await boot(t);
        L10n.lang = lang;
        app.lang = lang;

        // A new install asks: customer or karigar?
        expect(app.appRole, isNull);
        await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const ZahiKarigarApp()));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.text(tr('Welcome! Who are you?')), findsOneWidget);
        await t.tap(find.text(tr('I am a Customer')));
        await settle(t);
        expect(app.appRole, 'customer');
        // Customers look around first; an account is asked for only with the first request.
        expect(find.text('Akram Electric'), findsWidgets);
        await t.tap(find.text(tr('My requests')).last);
        await settle(t);
        expect(find.text(tr('Your requests will show here')), findsOneWidget);
        expect(t.takeException(), isNull);
        final meta0 = {'categories': [FakeOnline.cat], 'areas': [FakeOnline.area]};
        await page(t, RequestFormScreen(karigar: Map<String, dynamic>.from(FakeOnline.karigar), meta: meta0, problem: 'fan noise'),
            lang, 'request form, no account yet');
        final about = find.text(tr('About you (free account, made with this request)'));
        await t.scrollUntilVisible(about, 250, scrollable: find.byType(Scrollable).first);
        expect(about, findsOneWidget);

        // Customer signs up; home, requests and account open.
        await t.runAsync(() => s.customerMarket.signUp(name: 'Bilal', email: 'bilal@example.com', phone: '03002223344', password: 'customer-pass-1'));
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const ZahiKarigarApp()));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.text('Akram Electric'), findsWidgets);
        await t.tap(find.text(tr('My requests')).last);
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.textContaining('ZK-1001'), findsOneWidget);
        await t.tap(find.text(tr('Account')).last);
        await settle(t);
        expect(t.takeException(), isNull);

        final meta = {'categories': [FakeOnline.cat], 'areas': [FakeOnline.area]};
        await page(t, KarigarDetailScreen(id: 'k1', meta: meta), lang, 'karigar profile');
        expect(find.text(tr('Send request')), findsOneWidget);
        await page(t, RequestFormScreen(karigar: Map<String, dynamic>.from(FakeOnline.karigar), meta: meta), lang, 'request form');
        await page(t, const RequestDetailScreen(id: 'b1'), lang, 'request detail');
        expect(find.textContaining(tr('Accept')), findsWidgets);
        await t.scrollUntilVisible(find.text('I can come at 5 PM'), 250, scrollable: find.byType(Scrollable).first);
        expect(find.text('I can come at 5 PM'), findsOneWidget);

        // Karigar on a new device: new shop or bring it back from the cloud.
        await t.runAsync(() => app.chooseRole('karigar'));
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const ZahiKarigarApp()));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.text(tr('Set up my shop')), findsOneWidget);
        await t.tap(find.text(tr('Set up my shop')));
        await settle(t);
        expect(find.textContaining(tr('Step {n} of 5').replaceAll('{n}', '1')), findsOneWidget);
        await t.tap(find.text(tr('Next')));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.textContaining(tr('Step {n} of 5').replaceAll('{n}', '2')), findsOneWidget);
        await page(t, const SetupWizard(), lang, 'wizard');
        await page(t, const CloudRestoreScreen(), lang, 'restore from cloud');

        // Online account pages and the cloud backup card.
        await page(t, const MarketConnectPage(), lang, 'connect');
        await page(t, const KarigarSignupPage(), lang, 'karigar sign up');
        final elec = find.text(lang == 'ur' ? 'الیکٹریشن' : 'Electrician');
        await t.scrollUntilVisible(elec, 250, scrollable: find.byType(Scrollable).first);
        expect(elec, findsOneWidget);
        await page(t, const BackupScreen(), lang, 'backup, not connected');
        expect(find.text(tr('Cloud backup')), findsOneWidget);
        await t.runAsync(() => s.marketplace.connect(url: 'https://karigar.test', email: 'akram@example.com', password: 'karigar-pass-1'));
        await page(t, const BackupScreen(), lang, 'backup, connected');
        expect(find.text(tr('Upload backup now')), findsOneWidget);
        expect(find.text(tr('Save key online')), findsOneWidget);

        await t.pumpWidget(const SizedBox());
        await t.runAsync(() => s.ctx.db.close());
        L10n.lang = 'en';
      });
    }
  }

  testWidgets('phone menu: bottom bar with new job button and the More sheet', (t) async {
    t.view.physicalSize = const Size(400, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await boot(t, setup: true);
    await t.runAsync(() async {
      final session = await s.auth.login((await s.auth.loginUsers()).first['username'] as String, 'Strong#Pass1');
      app.login(session);
    });
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const ZahiKarigarApp()));
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.byType(AppShell), findsOneWidget);
    await t.tap(find.text(tr('More')));
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
    expect(find.text(tr('Backup & Restore')), findsWidgets);
    await t.ensureVisible(find.text(tr('Backup & Restore')).last);
    await settle(t);
    await t.tap(find.text(tr('Backup & Restore')).last);
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.byType(BackupScreen), findsOneWidget);
    await t.scrollUntilVisible(find.text(tr('Cloud backup')), 250, scrollable: find.byType(Scrollable).first);
    expect(find.text(tr('Cloud backup')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => s.ctx.db.close());
  });
}
