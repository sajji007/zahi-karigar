import 'dart:io';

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
import 'package:zahi_karigar/ui/shell.dart';
import 'package:zahi_karigar/ui/theme.dart';
import 'package:zahi_karigar/services/report_service.dart';
import 'package:zahi_karigar/ui/screens/accounts_screen.dart';
import 'package:zahi_karigar/ui/screens/customers_screen.dart';
import 'package:zahi_karigar/ui/screens/inventory_screen.dart';
import 'package:zahi_karigar/ui/screens/invoices_screen.dart';
import 'package:zahi_karigar/ui/screens/jobs_screen.dart';
import 'package:zahi_karigar/ui/screens/quotations_screen.dart';
import 'package:zahi_karigar/ui/screens/reports_screen.dart';
import 'package:zahi_karigar/ui/screens/settings_screen.dart';
import 'package:zahi_karigar/ui/screens/staff_screen.dart';
import 'package:zahi_karigar/ui/screens/suppliers_screen.dart';

import 'helpers.dart';

/// Opens every screen of the app, in English and in Urdu (right to left),
/// on a desktop-sized window and on a phone-sized window, with real data in
/// the database. Fails on any layout overflow or thrown exception.
void main() {
  late Services s;
  late AppState app;
  late Map<String, String> ids;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('zk_ui');
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });

  Future<void> boot(WidgetTester t) async {
    await t.runAsync(() async {
      s = await openTestServices();
      await s.settings.putMany({'business_name': 'Zahi AC Services', 'mobile': '03001234567', 'setup_done': '1', 'mode': 'business'});
      final c = await s.customers.create(name: 'Ahmed Raza', phone: '03001234567', address: 'House 12', city: 'Lahore');
      final item = await s.inventory.saveItem(name: 'Capacitor', purchasePriceMinor: rs(400), salePriceMinor: rs(900), openingQtyMilli: 5000);
      final tech = await s.staff.save(name: 'Usman', specialization: 'AC');
      final job = await s.jobs.create(JobInput(
          customerId: c, jobType: JobType.visit, equipmentName: 'Split AC', reportedFault: 'Not cooling', labourMinor: rs(3000), technicianId: tech));
      await s.jobs.issuePart(job, itemId: item, qtyMilli: 1000);
      await s.jobs.changeStatus(job, JobStatus.completed);
      final inv = await s.invoices.createFromJob(job);
      await s.payments.receiveFromCustomer(
          customerId: c, amountMinor: rs(1000), method: PayMethod.cash, invoiceId: inv, idempotencyKey: key());
      await s.invoices.create(customerId: c, lines: [LineInput(kind: 'service', description: 'Fridge gas', unitPriceMinor: rs(2500))]);
      final sup = await s.suppliers.save(name: 'Hafeez Spare Parts', phone: '03211234567');
      final q = await s.quotations.save(customerId: c, lines: [LineInput(kind: 'service', description: 'AC installation', unitPriceMinor: rs(6000))]);
      ids = {'customer': c, 'job': job, 'invoice': inv, 'item': item, 'staff': tech, 'supplier': sup, 'quotation': q};
      app = AppState()
        ..services = s
        ..loading = false;
      await app.reloadSettings();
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
          themeMode: ThemeMode.light,
          locale: Locale(lang),
          supportedLocales: const [Locale('en'), Locale('ur')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: child,
        ),
      );

  for (final size in const [Size(1366, 768), Size(400, 860)]) {
    for (final lang in const ['en', 'ur']) {
      testWidgets('every screen opens: $lang ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await boot(t);
        L10n.lang = lang;
        app.lang = lang;
        for (final n in navItems) {
          await t.pumpWidget(wrap(n.build(), lang));
          await settle(t);
          expect(t.takeException(), isNull, reason: 'screen ${n.id}');
          expect(find.byType(Scaffold), findsWidgets, reason: 'screen ${n.id}');
        }
        // Detail and settings pages.
        final pages = <String, Widget>{
          'customer': CustomerDetail(id: ids['customer']!),
          'job': JobDetail(id: ids['job']!),
          'invoice': InvoiceDetail(id: ids['invoice']!),
          'quotation': QuotationDetail(id: ids['quotation']!),
          'item': ItemDetail(id: ids['item']!),
          'staff': StaffDetail(id: ids['staff']!),
          'supplier': SupplierDetail(id: ids['supplier']!),
          'business': const BusinessProfilePage(),
          'documents': const DocumentSettingsPage(),
          'categories': const CategoriesPage(),
          'users': const UsersPage(),
          'roles': const RolesPage(),
          'expense categories': const ExpenseCategoriesPage(),
          for (final k in ReportService.keys) 'report $k': ReportView(reportKey: k),
        };
        for (final e in pages.entries) {
          await t.pumpWidget(wrap(e.value, lang));
          await settle(t);
          expect(t.takeException(), isNull, reason: 'page ${e.key}');
        }
        // The whole app: shell, sidebar or drawer, dashboard.
        await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const ZahiKarigarApp()));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.byType(AppShell), findsOneWidget);
        if (lang == 'ur') {
          final dir = Directionality.of(t.element(find.byType(AppShell)));
          expect(dir, TextDirection.rtl);
        }
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() => s.ctx.db.close());
      });
    }
  }
}
