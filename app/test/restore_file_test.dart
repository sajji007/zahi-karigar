import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/services/job_service.dart';
import 'package:zahi_karigar/ui/app_state.dart';
import 'package:zahi_karigar/ui/screens/welcome_screen.dart';
import 'package:zahi_karigar/ui/theme.dart';

import 'helpers.dart';

/// Moving a shop with a backup file: old phone -> file and key -> fresh install.
void main() {
  for (final lang in const ['en', 'ur']) {
    testWidgets('a fresh install brings the shop back from a backup file: $lang', (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(() => L10n.lang = 'en');
      late Directory tmp;
      late String file, key;
      late AppState app;
      await t.runAsync(() async {
        tmp = await Directory.systemTemp.createTemp('zk_file_restore');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
        final old = await openTestServices();
        await old.settings.putMany({'business_name': 'Akram Electric', 'setup_done': '1', 'mode': 'business'});
        final c = await old.customers.create(name: 'Ahmed Raza', phone: '03001234567', city: 'KPT');
        await old.jobs.create(JobInput(customerId: c, equipmentName: 'Split AC', labourMinor: rs(3000)));
        key = await old.backup.recoveryKey();
        file = await old.backup.create('${tmp.path}/shared');
        await old.ctx.db.close();
        app = AppState();
        await app.start();
        await app.setLanguage(lang);
      });
      expect(app.setupDone, isFalse);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
          value: app,
          child: MaterialApp(theme: ZkTheme.build(dark: false, urdu: lang == 'ur'), home: FileRestoreScreen(pick: () async => file))));
      Future<void> settle([int n = 6]) async {
        for (var i = 0; i < n; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      await settle();
      await t.tap(find.text(tr('Choose the backup file')));
      await settle();
      expect(find.text('Akram Electric'), findsOneWidget);

      Future<void> restoreWith(String k) async {
        await t.enterText(find.byType(TextFormField), k);
        await t.ensureVisible(find.text(tr('Restore this backup')));
        await t.pump();
        await t.tap(find.text(tr('Restore this backup')));
        for (var i = 0; i < 100; i++) {
          await settle(1);
          if (app.setupDone || find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        }
        await settle();
      }

      // A wrong key changes nothing and can be tried again.
      await restoreWith('AAAAA-AAAAA-AAAAA-AAAAA');
      expect(app.setupDone, isFalse);
      await restoreWith(key);
      expect(t.takeException(), isNull);
      expect(app.setupDone, isTrue);
      expect(app.businessName, 'Akram Electric');
      expect(app.appRole, 'karigar');
      final counts = await t.runAsync(() async => (
            (await app.s.ctx.db.query('customers')).length,
            (await app.s.ctx.db.query('jobs')).length,
          ));
      expect(counts, (1, 1));
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => app.s.ctx.db.close());
      app.dispose();
    });
  }
}
