import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/main.dart';
import 'package:zahi_karigar/services/job_service.dart';
import 'package:zahi_karigar/services/services.dart';
import 'package:zahi_karigar/ui/app_state.dart';
import 'package:zahi_karigar/ui/cards.dart';
import 'package:zahi_karigar/ui/screens/customers_screen.dart';
import 'package:zahi_karigar/ui/screens/jobs_screen.dart';
import 'package:zahi_karigar/ui/shell.dart';
import 'package:zahi_karigar/ui/theme.dart';

import 'helpers.dart';

/// The 1.4.0 interface: forms can really be filled in, a job goes through its
/// steps with the big button, search finds things, and small phones fit.
void main() {
  late Services s;
  late AppState app;
  late String customer, job;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('zk_iface');
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });

  Future<void> boot(WidgetTester t, {Size size = const Size(360, 640), String lang = 'en'}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      s = await openTestServices();
      await s.settings.putMany({'business_name': 'Akram Cooling and Electric Works', 'setup_done': '1', 'mode': 'business'});
      customer = await s.customers.create(name: 'Muhammad Ahmed Raza Qureshi', phone: '03001234567', address: 'House 12', city: 'KPT');
      job = await s.jobs.create(JobInput(customerId: customer, equipmentName: 'Split AC', reportedFault: 'Not cooling and leaking water',
          labourMinor: rs(3000), expectedDate: '2026-12-10', priority: 'urgent'));
      app = AppState()
        ..services = s
        ..loading = false;
      await app.reloadSettings();
      await s.license.startTrialIfNeeded();
      app.license = await s.license.refresh();
    });
    L10n.lang = lang;
    app.lang = lang;
    addTearDown(() => L10n.lang = 'en');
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

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => s.ctx.db.close());
  }

  Widget opener(Future<void> Function(BuildContext) go) =>
      Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => go(c), child: const Text('open')))));

  for (final lang in const ['en', 'ur']) {
    testWidgets('a new customer can be typed in and saved: $lang', (t) async {
      await boot(t, lang: lang);
      await t.pumpWidget(wrap(opener((c) => openCustomerForm(c)), lang));
      await t.tap(find.text('open'));
      await settle(t);
      expect(t.takeException(), isNull);
      // The fields must be on the page and reachable, not hidden behind the Save bar.
      final field = find.widgetWithText(TextFormField, tr('Customer name'));
      expect(field.hitTestable(), findsOneWidget);
      expect(t.getSize(find.byType(Form)).height, greaterThan(350));
      await t.enterText(field, 'Naya Gahak');
      await t.enterText(find.widgetWithText(TextFormField, tr('Mobile number')), '03017778899');
      await t.tap(find.text(tr('Save')));
      await settle(t);
      final rows = await t.runAsync(() => s.customers.search('Naya'));
      expect(rows!.single['phone'], contains('7778899'));
      await close(t);
    });

    testWidgets('a new job from ready choices, small phone: $lang', (t) async {
      await boot(t, lang: lang);
      await t.pumpWidget(wrap(opener((c) => openJobForm(c, customerId: customer)), lang));
      await t.tap(find.text('open'));
      await settle(t);
      expect(t.takeException(), isNull);
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text(tr('Makes noise')), 120, scrollable: list);
      await t.ensureVisible(find.text(tr('Makes noise')));
      await t.pump();
      await t.tap(find.text(tr('Makes noise')));
      await t.scrollUntilVisible(find.text(tr('Tomorrow')), 120, scrollable: list);
      await t.ensureVisible(find.text(tr('Tomorrow')));
      await t.pump();
      await t.tap(find.text(tr('Tomorrow')));
      await t.pump();
      await t.scrollUntilVisible(find.text(tr('More details (optional)')), 120, scrollable: list);
      await t.ensureVisible(find.text(tr('More details (optional)')));
      await t.pump();
      await t.tap(find.text(tr('More details (optional)')));
      await settle(t);
      expect(t.takeException(), isNull);
      await t.tap(find.text(tr('Save')));
      await settle(t);
      final rows = await t.runAsync(() => s.jobs.list(filter: 'open'));
      final made = rows!.firstWhere((r) => r['id'] != job);
      expect(made['reported_fault'], tr('Makes noise'));
      expect(made['expected_date'], '2026-12-13');
      await close(t);
    });

    testWidgets('big button takes a job from start to finished: $lang', (t) async {
      await boot(t, lang: lang);
      await t.pumpWidget(wrap(JobDetail(id: job), lang));
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.byType(JobSteps), findsOneWidget);
      Future<String> status() async => (await t.runAsync(() => s.jobs.get(job)))!['status'] as String;
      await t.ensureVisible(find.text(tr('Start work')));
      await t.pump();
      await t.tap(find.text(tr('Start work')));
      await settle(t);
      expect(await status(), JobStatus.inProgress);
      await t.ensureVisible(find.text(tr('Work is finished')));
      await t.pump();
      await t.tap(find.text(tr('Work is finished')));
      await settle(t);
      expect(await status(), JobStatus.completed);
      expect(find.text(tr('Make the bill')), findsOneWidget);
      // Once the bill is made, the last step is handing over.
      await t.runAsync(() => s.invoices.createFromJob(job));
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(wrap(JobDetail(id: job), lang));
      await settle(t);
      await t.ensureVisible(find.text(tr('Hand over to customer')));
      await t.pump();
      await t.tap(find.text(tr('Hand over to customer')));
      await settle(t);
      expect(await status(), JobStatus.delivered);
      expect(t.takeException(), isNull);
      await close(t);
    });

    testWidgets('home, search and menu fit a small phone: $lang', (t) async {
      await boot(t, lang: lang);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: app, child: const ZahiKarigarApp()));
      await settle(t);
      expect(t.takeException(), isNull);
      await t.tap(find.text(tr('Search customer, job or bill')));
      await settle(t);
      await t.enterText(find.byType(TextField), 'Ahmed');
      await settle(t);
      expect(find.byType(JobCard), findsOneWidget);
      expect(find.text('Muhammad Ahmed Raza Qureshi'), findsWidgets);
      expect(t.takeException(), isNull);
      await t.enterText(find.byType(TextField), 'zzzz');
      await settle(t);
      expect(find.text(tr('Nothing found')), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      await t.tap(find.text(tr('More')));
      await settle(t);
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text(tr('Suppliers')));
      await t.pump();
      await t.tap(find.text(tr('Suppliers')));
      await settle(t);
      expect(find.text(tr('No suppliers yet')), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);
    });
  }
}
