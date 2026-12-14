import 'package:flutter/foundation.dart' show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'l10n/strings.dart';
import 'ui/app_state.dart';
import 'ui/customer/customer_app.dart';
import 'ui/screens/login_screen.dart';
import 'ui/screens/setup_wizard.dart';
import 'ui/screens/welcome_screen.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _registerFontLicences();
  final state = AppState();
  state.start();
  runApp(ChangeNotifierProvider.value(value: state, child: const ZahiKarigarApp()));
}

class ZahiKarigarApp extends StatelessWidget {
  const ZahiKarigarApp({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final urdu = app.lang == 'ur';
    return MaterialApp(
      title: 'Zahi Karigar',
      debugShowCheckedModeBanner: false,
      theme: ZkTheme.build(dark: false, urdu: urdu),
      darkTheme: ZkTheme.build(dark: true, urdu: urdu),
      themeMode: app.themeMode,
      locale: Locale(app.lang),
      supportedLocales: const [Locale('en'), Locale('ur')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Any touch or key press counts as activity for the auto-lock.
      builder: (context, child) => Listener(
        onPointerDown: (_) => app.touch(),
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, _) {
            app.touch();
            return KeyEventResult.ignored;
          },
          child: child!,
        ),
      ),
      home: const _Root(),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (app.startupError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.error_outline, size: 64, color: Colors.red),
              const SizedBox(height: 12),
              Text(tr('Zahi Karigar could not open its data.'), style: const TextStyle(fontSize: 20)),
              const SizedBox(height: 8),
              SelectableText('${app.startupError}'),
              const SizedBox(height: 8),
              Text(tr('Your data has not been deleted. A safety copy is made before every update. Contact Zahi Tech support.')),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => SystemNavigator.pop(), child: Text(tr('Close'))),
            ]),
          ),
        ),
      );
    }
    if (app.appRole == null) return const WelcomeScreen();
    if (app.appRole == 'customer') return const CustomerApp();
    if (!app.setupDone) return const _KarigarStart();
    if (app.session == null) return const LoginScreen();
    if (app.locked) return const LoginScreen(lockMode: true);
    return const AppShell();
  }
}

/// A karigar on a fresh device: set up a new shop, or bring one back from
/// the online backup.
class _KarigarStart extends StatefulWidget {
  const _KarigarStart();
  @override
  State<_KarigarStart> createState() => _KarigarStartState();
}

class _KarigarStartState extends State<_KarigarStart> {
  bool wizard = false;
  @override
  Widget build(BuildContext context) => wizard
      ? SetupWizard(onBack: () => setState(() => wizard = false))
      : KarigarStartScreen(onNewShop: () => setState(() => wizard = true));
}

/// Bundled fonts are not Dart packages, so their licences are added by hand
/// to the "Open source licences" page.
void _registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Noto Naskh Arabic'], await rootBundle.loadString('assets/fonts/NotoNaskhArabic-OFL.txt'));
    yield LicenseEntryWithLineBreaks(['Inter'], await rootBundle.loadString('assets/fonts/Inter-OFL.txt'));
    yield LicenseEntryWithLineBreaks(['DejaVu Sans'], await rootBundle.loadString('assets/fonts/DejaVu-LICENSE.txt'));
  });
}
