import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/services/services.dart';
import 'package:zahi_karigar/ui/app_state.dart';
import 'package:zahi_karigar/ui/screens/market_screen.dart';
import 'package:zahi_karigar/ui/shell.dart';
import 'package:zahi_karigar/ui/theme.dart';

import 'helpers.dart';
import 'market_fake.dart';

/// The optional "Online orders" screen, connected to a fake online server,
/// in English and Urdu on phone and desktop sizes.
void main() {
  late Services s;
  late AppState app;
  late FakeMarket fake;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await t.pump(const Duration(milliseconds: 50));
    }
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

  for (final size in const [Size(1366, 768), Size(400, 860)]) {
    for (final lang in const ['en', 'ur']) {
      testWidgets('online orders: $lang ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.runAsync(() async {
          s = await openTestServices();
          await s.settings.putMany({'business_name': 'Akram Electric', 'setup_done': '1', 'mode': 'individual'});
          fake = FakeMarket();
          s.marketplace.clientFactory = () => fake.client;
          app = AppState()
            ..services = s
            ..loading = false;
          await app.reloadSettings();
          await s.license.startTrialIfNeeded();
          app.license = await s.license.refresh();
        });
        L10n.lang = lang;
        app.lang = lang;

        // Not connected: explains and offers to connect, nothing goes online.
        await t.pumpWidget(wrap(const MarketScreen(), lang));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.text(tr('Connect online account')), findsOneWidget);
        expect(fake.calls, isEmpty);

        await t.runAsync(() => s.marketplace.connect(url: 'https://karigar.test', phone: '03001112233', password: 'good-pass-1'));
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(wrap(const MarketScreen(), lang));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.text(tr('Available for new work')), findsOneWidget);
        expect(find.textContaining('ZK-1001'), findsOneWidget);
        expect(find.text(tr('Alerts for new requests')), findsOneWidget);
        expect(find.text('${tr('New')} (1)'), findsNothing, reason: 'no alert check has run on Linux');

        // Share: the QR code of the profile link.
        await t.tap(find.text(tr('QR code')));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.text(tr('My profile QR code')), findsOneWidget);
        expect(find.text('https://karigar.test/k/u-k'), findsOneWidget);
        await t.tap(find.text(tr('Close')));
        await settle(t);

        // Ask for an area that is not in the list.
        await t.tap(find.text(tr('Ask for a new area')));
        await settle(t);
        expect(t.takeException(), isNull);
        await t.enterText(find.widgetWithText(TextFormField, tr('Area, mohalla or village')), 'Basti Nau');
        await t.tap(find.text(tr('Ask to add this area')));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(fake.areaRequests.single['name'], 'Basti Nau');
        expect(find.text('Basti Nau · Khairpur Tamewali'), findsOneWidget);

        // Booking page: accept the customer's rate, then add it to my jobs.
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(wrap(const MarketBookingPage(id: 'b1'), lang));
        await settle(t);
        expect(t.takeException(), isNull);
        expect(find.text(tr('The phone number shows once the booking is confirmed.')), findsOneWidget);
        await t.tap(find.text(tr('Accept rate')));
        await settle(t);
        await t.tap(find.text(tr('Yes')));
        await settle(t);
        expect(fake.booking['status'], 'confirmed');
        expect(find.text('+923004445566'), findsOneWidget);
        await t.scrollUntilVisible(find.text(tr('Add to my jobs')), 150, scrollable: find.byType(Scrollable).first);
        await t.pump();
        await t.tap(find.text(tr('Add to my jobs')));
        await settle(t);
        expect(t.takeException(), isNull);
        final jobs = await t.runAsync(() => s.ctx.db.query('jobs'));
        expect(jobs, hasLength(1));
        expect(find.text(tr('Added to my jobs')), findsWidgets);

        await t.pumpWidget(const SizedBox());
        await t.runAsync(() => s.ctx.db.close());
        L10n.lang = 'en';
      });
    }
  }
}
