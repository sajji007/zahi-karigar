import 'package:material_ui/material_ui.dart';

class ZkTheme {
  ZkTheme._();
  static const blue = Color(0xFF1565C0);

  static ThemeData build({required bool dark, required bool urdu}) {
    final scheme = ColorScheme.fromSeed(seedColor: blue, brightness: dark ? Brightness.dark : Brightness.light,
        primary: dark ? const Color(0xFF90CAF9) : blue, surface: dark ? null : Colors.white);
    final base = ThemeData(colorScheme: scheme, useMaterial3: true, fontFamily: urdu ? 'NotoNaskh' : null,
        fontFamilyFallback: const ['NotoNaskh', 'DejaVu'], visualDensity: VisualDensity.standard);
    // Larger text for non-technical users; Urdu Naskh needs extra height.
    // ThemeData.textTheme carries no sizes until it is localized, so merge the
    // Material 3 sizes in first, then scale them.
    final sized = Typography.material2021().englishLike.merge(base.textTheme);
    final text = sized.apply(
        fontSizeFactor: urdu ? 1.12 : 1.05,
        heightFactor: urdu ? 1.15 : 1.0,
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface);
    return base.copyWith(
      textTheme: text,
      appBarTheme: AppBarTheme(backgroundColor: dark ? null : blue, foregroundColor: dark ? null : Colors.white, centerTitle: false),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: false),
      cardTheme: const CardThemeData(margin: EdgeInsets.symmetric(vertical: 4, horizontal: 0)),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 48))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48))),
      listTileTheme: const ListTileThemeData(minVerticalPadding: 10),
    );
  }
}
