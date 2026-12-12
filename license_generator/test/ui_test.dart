import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zahi_license/zahi_license.dart';
import 'package:zahi_license_generator/main.dart';
import 'package:zahi_license_generator/src/vault.dart';

/// Lets real async work (key derivation, file IO) finish, until [until] shows.
Future<void> settle(WidgetTester t, [Finder? until]) async {
  for (var i = 0; i < 300; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(milliseconds: 50));
    if (until != null ? until.evaluate().isNotEmpty : i >= 10) return;
  }
}

void main() {
  testWidgets('create key, issue a licence, see it in the register, lock', (t) async {
    await t.binding.setSurfaceSize(const Size(1280, 900));
    final dir = Directory.systemTemp.createTempSync('zkgenui');
    addTearDown(() => dir.deleteSync(recursive: true));
    await t.pumpWidget(GeneratorApp(vaultDir: dir));
    await settle(t, find.text('Create new signing key'));
    expect(find.text('Create new signing key'), findsOneWidget);

    await t.enterText(find.byKey(const Key('pass')), 'short');
    await t.enterText(find.byKey(const Key('repeat')), 'short');
    await t.tap(find.text('Create new signing key'));
    await t.pump();
    expect(find.textContaining('at least 10'), findsWidgets);

    await t.enterText(find.byKey(const Key('pass')), 'zahi tech secret 1');
    await t.enterText(find.byKey(const Key('repeat')), 'zahi tech secret 1');
    await t.tap(find.text('Create new signing key'));
    await settle(t, find.text('Issue a licence'));
    expect(find.text('Issue a licence'), findsOneWidget);

    await t.tap(find.text('Sign and save licence'));
    await t.pump();
    expect(find.text('Customer or business name is required'), findsOneWidget);

    await t.enterText(find.byKey(const Key('licensee')), 'Ali Electric');
    await t.enterText(find.byKey(const Key('device')), 'K7QM-2HXA-9PZT-4RBC');
    await t.ensureVisible(find.text('Sign and save licence'));
    await t.tap(find.text('Sign and save licence'));
    await settle(t, find.text('Licence issued'));
    expect(find.text('Licence issued'), findsOneWidget);

    final v = Vault(dir);
    final reg = v.register();
    expect(reg.single.licensee, 'Ali Electric');
    final files = v.issuedDir.listSync().whereType<File>().toList();
    final k = await t.runAsync(() => v.unlock('zahi tech secret 1'));
    final d = await t.runAsync(() => verifyLicense(files.single.readAsStringSync(), {k!.keyId: k.publicKey}));
    expect(d!.deviceCode, 'K7QM-2HXA-9PZT-4RBC');

    await t.tap(find.text('Issued licences'));
    await t.pump();
    expect(find.textContaining('Ali Electric'), findsWidgets);

    await t.tap(find.text('Signing key'));
    await t.pump();
    expect(find.textContaining('ZK_LICENSE_PUBKEYS='), findsOneWidget);

    await t.tap(find.text('Check a file'));
    await t.pump();
    expect(find.text('Check a licence file'), findsOneWidget);

    await t.tap(find.byTooltip('Lock'));
    await t.pump();
    expect(find.text('Unlock'), findsOneWidget);
    await t.enterText(find.byKey(const Key('pass')), 'not the passphrase');
    await t.tap(find.text('Unlock'));
    await settle(t, find.textContaining('Wrong passphrase'));
    expect(find.textContaining('Wrong passphrase'), findsOneWidget);
  });
}
