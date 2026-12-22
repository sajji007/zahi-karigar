import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/main.dart';
import 'package:zahi_karigar/services/invoice_service.dart';
import 'package:zahi_karigar/services/job_service.dart';
import 'package:zahi_karigar/services/payment_service.dart';
import 'package:zahi_karigar/services/services.dart';
import 'package:zahi_karigar/ui/app_state.dart';
import 'package:zahi_karigar/ui/screens/customers_screen.dart';
import 'package:zahi_karigar/ui/screens/dashboard_screen.dart';
import 'package:zahi_karigar/ui/screens/inventory_screen.dart';
import 'package:zahi_karigar/ui/screens/invoices_screen.dart';
import 'package:zahi_karigar/ui/screens/jobs_screen.dart';
import 'package:zahi_karigar/ui/customer/customer_app.dart';
import 'package:zahi_karigar/ui/customer/customer_requests.dart';
import 'package:zahi_karigar/ui/screens/login_screen.dart';
import 'package:zahi_karigar/ui/screens/search_screen.dart';
import 'package:zahi_karigar/ui/screens/setup_wizard.dart';
import 'package:zahi_karigar/ui/screens/welcome_screen.dart';
import 'package:zahi_karigar/ui/shell.dart';
import 'package:zahi_karigar/ui/theme.dart';

import 'helpers.dart';
import 'new_ui_test.dart' show FakeOnline;

/// Saves pictures of the main screens, with sample data, for looking at the
/// design. Runs only when ZK_SHOTS names a folder.
void main() {
  final out = Platform.environment['ZK_SHOTS'];
  if (out == null) {
    test('screen pictures (set ZK_SHOTS to a folder)', () {}, skip: 'ZK_SHOTS not set');
    return;
  }
  late Services s;
  late AppState app;
  late Map<String, String> ids;
  final frame = GlobalKey();

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final tmp = await Directory.systemTemp.createTemp('zk_shots');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final f in manifest) {
      final loader = FontLoader(f['family'] as String);
      for (final a in f['fonts'] as List) {
        loader.addFont(rootBundle.load(a['asset'] as String));
      }
      await loader.load();
    }
  });

  Future<void> boot(WidgetTester t) async {
    await t.runAsync(() async {
      s = await openTestServices();
      await s.settings.putMany({'business_name': 'Akram Cooling & Electric', 'mobile': '03001234567', 'setup_done': '1', 'mode': 'business'});
      final people = <String>[];
      for (final p in const [
        ['Ahmed Raza', '03001234567', 'House 12, Main Bazaar'], ['Bilal Hussain', '03012223344', 'Chak 40'],
        ['Rana Traders', '03215556677', 'Hasilpur Road'], ['Shabana Bibi', '03339988776', 'Mohalla Islampura'],
        ['Master Yousaf', '03451112233', 'Railway Road'],
      ]) {
        people.add(await s.customers.create(name: p[0], phone: p[1], address: p[2], city: 'Khairpur Tamewali'));
      }
      final item = await s.inventory.saveItem(name: 'AC Capacitor 35uF', purchasePriceMinor: rs(400), salePriceMinor: rs(900), openingQtyMilli: 5000);
      await s.inventory.saveItem(name: 'Copper pipe 1/4', purchasePriceMinor: rs(650), salePriceMinor: rs(850), openingQtyMilli: 12000);
      await s.inventory.saveItem(name: 'Fan bearing 6202', purchasePriceMinor: rs(120), salePriceMinor: rs(200), openingQtyMilli: 0);
      final tech = await s.staff.save(name: 'Usman', specialization: 'AC');
      Future<String> job(int c, String eq, String fault, num labour, {String? due, String? at, String type = JobType.visit, String pr = 'normal'}) =>
          s.jobs.create(JobInput(customerId: people[c], jobType: type, equipmentName: eq, reportedFault: fault, labourMinor: rs(labour), locationText: 'Main Bazaar',
              technicianId: tech, expectedDate: due, scheduledAt: at, priority: pr));
      final j1 = await job(0, 'Split AC', 'Not cooling, gas leak', 3000, due: '2026-12-12', at: '2026-12-12T11:00');
      await s.jobs.issuePart(j1, itemId: item, qtyMilli: 1000);
      final j2 = await job(1, 'Ceiling fan', 'Makes noise', 500, due: '2026-12-10', type: JobType.workshop);
      await job(2, 'UPS 1000W', 'Battery not charging', 1500, due: '2026-12-13', pr: 'urgent');
      final j4 = await job(3, 'Fridge', 'Gas filling', 4500, due: '2026-12-12', type: JobType.workshop);
      await s.jobs.changeStatus(j4, JobStatus.completed);
      final inv = await s.invoices.createFromJob(j4);
      await s.payments.receiveFromCustomer(customerId: people[3], amountMinor: rs(2000), method: PayMethod.cash, invoiceId: inv, idempotencyKey: key());
      await s.invoices.create(customerId: people[4], lines: [LineInput(kind: 'service', description: 'House wiring', unitPriceMinor: rs(18500))]);
      await s.bookings.save(customerId: people[0], technicianId: tech, title: 'AC service', start: '2026-12-12T11:00', end: '2026-12-12T12:00', location: 'House 12');
      await s.bookings.save(customerId: people[2], technicianId: tech, title: 'UPS check', start: '2026-12-13T16:00', end: '2026-12-13T17:00', location: 'Hasilpur Road');
      ids = {'customer': people[0], 'job': j1, 'job2': j2, 'invoice': inv, 'item': item};
      final fake = FakeOnline();
      s.marketplace.clientFactory = () => fake.client;
      await s.settings.putSystem('market_url', 'https://karigar.test');
      await s.customerMarket.signUp(name: 'Bilal', email: 'bilal@example.com', phone: '03002223344', password: 'customer-pass-1');
      app = AppState()
        ..services = s
        ..loading = false;
      await app.reloadSettings();
      await s.license.startTrialIfNeeded();
      app.license = await s.license.refresh();
    });
  }

  Future<void> snap(WidgetTester t, String name) async {
    expect(t.takeException(), isNull, reason: name);
    await t.runAsync(() async {
      final b = frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 1.25);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png').create(recursive: true).then((f) => f.writeAsBytes(d!.buffer.asUint8List()));
    });
  }

  Widget wrap(Widget child, String lang, bool dark) => RepaintBoundary(
        key: frame,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<AppState>.value(value: app),
            ChangeNotifierProvider<ShellController>(create: (_) => ShellController()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ZkTheme.build(dark: dark, urdu: lang == 'ur'),
            locale: Locale(lang),
            supportedLocales: const [Locale('en'), Locale('ur')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: child,
          ),
        ),
      );

  for (final (size, tag, lang, dark) in const [
    (Size(390, 844), 'phone', 'en', false),
    (Size(390, 844), 'phone', 'ur', false),
    (Size(390, 844), 'dark', 'en', true),
    (Size(1366, 768), 'pc', 'en', false),
  ]) {
    testWidgets('pictures $tag $lang', (t) async {
      debugDisableShadows = false;
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await boot(t);
      L10n.lang = lang;
      app.lang = lang;
      app.themeMode = dark ? ThemeMode.dark : ThemeMode.light;
      final pre = '$tag-$lang';
      await t.pumpWidget(RepaintBoundary(
          key: frame, child: ChangeNotifierProvider<AppState>.value(value: app, child: const ZahiKarigarApp())));
      await settle(t);
      await snap(t, '$pre-shell-home');
      final shell = t.element(find.byType(AppShell));
      expect(shell.mounted, isTrue);
      if (tag != 'pc') {
        await t.tap(find.text(tr('More')));
        await settle(t);
        await snap(t, '$pre-shell-more');
      }
      // The new job form for a customer, and the home screen scrolled down.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(wrap(Builder(builder: (c) => Center(child: TextButton(
          onPressed: () => openJobForm(c, customerId: ids['customer']!), child: const Text('open')))), lang, dark));
      await settle(t);
      await t.tap(find.text('open'));
      await settle(t);
      await settle(t);
      await snap(t, '$pre-job-form');
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(wrap(const DashboardScreen(), lang, dark));
      await settle(t);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -700));
      await settle(t);
      await snap(t, '$pre-home-2');
      final pages = <String, Widget>{
        for (final n in navItems) n.id: n.build(),
        'job-detail': JobDetail(id: ids['job']!),
        'customer-detail': CustomerDetail(id: ids['customer']!),
        'invoice-detail': InvoiceDetail(id: ids['invoice']!),
        'item-detail': ItemDetail(id: ids['item']!),
        'search': const SearchScreen(),
        'login': const LoginScreen(),
        'wizard': const SetupWizard(),
        'customer-home': CustomerShell(onLoggedOut: () {}),
        'customer-request': const RequestDetailScreen(id: 'b1'),
        'welcome': const WelcomeScreen(),
      };
      for (final e in pages.entries) {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(wrap(e.value, lang, dark));
        await settle(t);
        await snap(t, '$pre-${e.key}');
      }
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => s.ctx.db.close());
      L10n.lang = 'en';
      debugDisableShadows = true;
    });
  }
}
