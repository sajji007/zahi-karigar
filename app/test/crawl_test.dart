import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/services/invoice_service.dart';
import 'package:zahi_karigar/services/job_service.dart';
import 'package:zahi_karigar/services/payment_service.dart';
import 'package:zahi_karigar/services/services.dart';
import 'package:zahi_karigar/ui/app_state.dart';
import 'package:zahi_karigar/ui/common.dart';
import 'package:zahi_karigar/ui/kit.dart';
import 'package:zahi_karigar/ui/screens/customers_screen.dart';
import 'package:zahi_karigar/ui/screens/inventory_screen.dart';
import 'package:zahi_karigar/ui/screens/invoices_screen.dart';
import 'package:zahi_karigar/ui/screens/jobs_screen.dart';
import 'package:zahi_karigar/ui/screens/quotations_screen.dart';
import 'package:zahi_karigar/ui/screens/search_screen.dart';
import 'package:zahi_karigar/ui/screens/staff_screen.dart';
import 'package:zahi_karigar/ui/screens/suppliers_screen.dart';
import 'package:zahi_karigar/ui/shell.dart';
import 'package:zahi_karigar/ui/theme.dart';

import 'helpers.dart';

/// Presses every button, menu entry and row on every screen, on a small phone,
/// one at a time from a fresh page. Nothing may crash or overflow, and every
/// form that opens must show its fields.
void main() {
  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('zk_crawl');
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });

  late Services s;
  late AppState app;
  late Map<String, Widget Function()> pages;

  Future<void> boot(String lang) async {
    s = await openTestServices();
    await s.settings.putMany({'business_name': 'Akram Cooling and Electric Works', 'mobile': '03001234567', 'setup_done': '1', 'mode': 'business'});
    final c = await s.customers.create(name: 'Muhammad Ahmed Raza Qureshi', phone: '03001234567', address: 'House 12', city: 'KPT');
    final sup = await s.suppliers.save(name: 'Bahawalpur Electric Store', phone: '03017776655');
    final item = await s.inventory.saveItem(name: 'AC Capacitor 35uF', purchasePriceMinor: rs(400), salePriceMinor: rs(900), openingQtyMilli: 5000);
    final tech = await s.staff.save(name: 'Usman', specialization: 'AC');
    final j = await s.jobs.create(JobInput(customerId: c, technicianId: tech, equipmentName: 'Split AC', reportedFault: 'Not cooling',
        labourMinor: rs(3000), expectedDate: '2026-12-12', warrantyDays: 30));
    final j2 = await s.jobs.create(JobInput(customerId: c, technicianId: tech, equipmentName: 'Fridge', labourMinor: rs(4500), warrantyDays: 30));
    await s.jobs.issuePart(j2, itemId: item, qtyMilli: 1000);
    await s.jobs.changeStatus(j2, JobStatus.completed);
    final inv = await s.invoices.createFromJob(j2);
    await s.payments.receiveFromCustomer(customerId: c, amountMinor: rs(1000), method: PayMethod.cash, invoiceId: inv, idempotencyKey: key());
    final q = await s.quotations.save(customerId: c, lines: [LineInput(kind: 'service', description: 'House wiring', unitPriceMinor: rs(18500))]);
    await s.bookings.save(customerId: c, technicianId: tech, title: 'AC service', start: '2026-12-12T11:00', end: '2026-12-12T12:00');
    app = AppState()
      ..services = s
      ..loading = false;
    await app.reloadSettings();
    await s.license.startTrialIfNeeded();
    app.license = await s.license.refresh();
    app.lang = lang;
    L10n.lang = lang;
    pages = {
      for (final n in navItems) n.id: n.build,
      'job': () => JobDetail(id: j),
      'job done': () => JobDetail(id: j2),
      'customer': () => CustomerDetail(id: c),
      'invoice': () => InvoiceDetail(id: inv),
      'quotation': () => QuotationDetail(id: q),
      'item': () => ItemDetail(id: item),
      'supplier': () => SupplierDetail(id: sup),
      'staff member': () => StaffDetail(id: tech),
      'search': () => const SearchScreen(),
    };
  }

  Future<void> settle(WidgetTester t, [int n = 4]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  bool pressable(Widget w) =>
      (w is ButtonStyleButton && w.onPressed != null) ||
      (w is IconButton && w.onPressed != null) ||
      (w is FloatingActionButton && w.onPressed != null) ||
      (w is GradButton && w.onPressed != null) ||
      (w is InkWell && w.onTap != null) ||
      w is PopupMenuButton;

  String nameOf(WidgetTester t, Finder f) {
    final w = t.widget(f);
    if (w is IconButton && w.tooltip != null) return '[${w.tooltip}]';
    final texts = find.descendant(of: f, matching: find.byType(Text)).evaluate().map((e) => (e.widget as Text).data).whereType<String>();
    return '${w.runtimeType} ${texts.take(2).join(' / ')}';
  }

  for (final lang in const ['en', 'ur']) {
    testWidgets('every button on every screen: $lang', (t) async {
      t.view.physicalSize = const Size(360, 2400); // tall, so everything is built
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(() => L10n.lang = 'en');
      final problems = <String>[];
      final forms = <String>{};
      var pressed = 0;

      Future<void> open(String page) async {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<AppState>.value(value: app),
            ChangeNotifierProvider<ShellController>(create: (_) => ShellController()),
          ],
          child: MaterialApp(
            theme: ZkTheme.build(dark: false, urdu: lang == 'ur'),
            locale: Locale(lang),
            supportedLocales: const [Locale('en'), Locale('ur')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: pages[page]!(),
          ),
        ));
        await settle(t);
      }

      void check(String where) {
        final e = t.takeException();
        if (e != null) problems.add('$where: ${e.toString().split('\n').take(3).join(' ')}');
        final form = find.byType(FormPage);
        if (form.evaluate().isNotEmpty) {
          forms.add((t.widget(form.first) as FormPage).title);
          if (t.getSize(find.descendant(of: form.first, matching: find.byType(Form)).first).height < 300) {
            problems.add('$where: the form shows no fields');
          }
        }
      }

      await t.runAsync(() => boot(lang));
      for (final page in pages.keys.toList()) {
        // Fresh data for every page, because the buttons really work.
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          await s.ctx.db.close();
          await boot(lang);
        });
        await open(page);
        check(page);
        final count = find.byWidgetPredicate(pressable).evaluate().length;
        for (var i = 0; i < count; i++) {
          if (i > 0) await open(page);
          final all = find.byWidgetPredicate(pressable);
          if (all.evaluate().length <= i) break;
          final f = all.at(i);
          final what = '$page > ${nameOf(t, f)}';
          if (f.hitTestable().evaluate().isEmpty) continue;
          await t.tap(f, warnIfMissed: false);
          pressed++;
          await settle(t);
          check(what);
          final menu = find.byWidgetPredicate((w) => w is PopupMenuItem && w.enabled);
          final n = menu.evaluate().length;
          for (var m = 0; m < n; m++) {
            if (m > 0) {
              await open(page);
              if (all.evaluate().length <= i) break;
              await t.tap(all.at(i), warnIfMissed: false);
              await settle(t);
            }
            if (menu.evaluate().length <= m) break;
            final label = nameOf(t, menu.at(m));
            await t.tap(menu.at(m), warnIfMissed: false);
            pressed++;
            await settle(t);
            check('$what > $label');
          }
        }
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
      await t.runAsync(() => s.ctx.db.close());
      // ignore: avoid_print
      print('CRAWL $lang: pressed $pressed, forms ${forms.length}: ${forms.join(', ')}');
      expect(problems.toSet().toList(), isEmpty, reason: problems.toSet().join('\n'));
      expect(pressed, greaterThan(150));
    }, timeout: const Timeout(Duration(minutes: 12)));
  }
}
