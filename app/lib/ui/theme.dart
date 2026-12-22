import 'package:material_ui/material_ui.dart';

/// Colours of the app: orange to red-orange, white cards on a soft warm page.
class ZkColors {
  final Color bg, card, ink, sub, field, fieldLine, line;
  final bool dark;
  const ZkColors._(this.bg, this.card, this.ink, this.sub, this.field, this.fieldLine, this.line, this.dark);

  static const orange = Color(0xFFFF7A00);
  static const pink = Color(0xFFFF2D6F);
  static const green = Color(0xFF00B868);
  /// Darker green and amber, readable as text on white.
  static const green2 = Color(0xFF00894E);
  static const amber2 = Color(0xFFC66900);
  static const blue = Color(0xFF2979FF);
  static const red = Color(0xFFE53935);
  static const amber = Color(0xFFFFA000);
  static const grad = LinearGradient(colors: [Color(0xFFFF8A00), Color(0xFFF4511E)], begin: Alignment.topLeft, end: Alignment.bottomRight);

  static const light = ZkColors._(Color(0xFFF7F5F3), Colors.white, Color(0xFF1C2033), Color(0xFF646B84), Color(0xFFF4F5F9),
      Color(0xFFE8EAF0), Color(0xFFEDEFF4), false);
  static const darkSet = ZkColors._(Color(0xFF12131A), Color(0xFF1E202B), Color(0xFFF2F3F7), Color(0xFFA3A8BD), Color(0xFF262836),
      Color(0xFF33364A), Color(0xFF2A2C3A), true);

  static ZkColors of(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? darkSet : light;

  /// [c] made lighter on dark pages, so coloured text and icons stay readable.
  static Color tone(BuildContext context, Color c) => of(context).dark ? Color.lerp(c, Colors.white, .32)! : c;

  /// Gradients for the 3D icon tiles. Pick one by index so each tile has its own colour.
  static const tiles = <List<Color>>[
    [Color(0xFFFFB347), Color(0xFFFF6A00)], // orange
    [Color(0xFF6EC6FF), Color(0xFF2979FF)], // blue
    [Color(0xFF7CF29C), Color(0xFF00B868)], // green
    [Color(0xFFFF8FB1), Color(0xFFFF2D6F)], // pink
    [Color(0xFFC59BFF), Color(0xFF7C4DFF)], // purple
    [Color(0xFF5EF1E6), Color(0xFF00A5B5)], // teal
    [Color(0xFFFFE07A), Color(0xFFFFA000)], // yellow
    [Color(0xFFB0B8CC), Color(0xFF5C6680)], // grey
  ];
  static List<Color> tile(int i) => tiles[i % tiles.length];
}

class ZkTheme {
  ZkTheme._();
  static const brand = ZkColors.orange;
  static const font = 'Inter';
  static const fallback = ['NotoNaskh', 'DejaVu'];

  /// Text style for button and chip themes. These do not inherit the app font, so it is named here.
  static TextStyle _t({double? size, FontWeight w = FontWeight.w700, Color? color}) =>
      TextStyle(fontFamily: font, fontFamilyFallback: fallback, fontSize: size, fontWeight: w, color: color, letterSpacing: 0);

  static ThemeData build({required bool dark, required bool urdu}) {
    final z = dark ? ZkColors.darkSet : ZkColors.light;
    final scheme = ColorScheme.fromSeed(seedColor: brand, brightness: dark ? Brightness.dark : Brightness.light).copyWith(
      primary: brand,
      onPrimary: Colors.white,
      secondary: ZkColors.pink,
      onSecondary: Colors.white,
      surface: z.card,
      onSurface: z.ink,
      onSurfaceVariant: z.sub,
      surfaceContainerLowest: z.card,
      surfaceContainerLow: z.card,
      surfaceContainer: z.bg,
      surfaceContainerHigh: z.field,
      surfaceContainerHighest: z.field,
      outline: z.fieldLine,
      outlineVariant: z.line,
      primaryContainer: dark ? const Color(0xFF4A2A10) : const Color(0xFFFFE9D6),
      onPrimaryContainer: dark ? const Color(0xFFFFD2AE) : const Color(0xFF7A3500),
      secondaryContainer: dark ? const Color(0xFF3D2A1C) : const Color(0xFFFFEEDF),
      onSecondaryContainer: dark ? const Color(0xFFFFD2AE) : const Color(0xFF7A3500),
      error: ZkColors.red,
    );
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: z.bg,
      // Inter for Latin letters and numbers in both languages; Urdu letters come from Noto Naskh.
      fontFamily: font,
      fontFamilyFallback: fallback,
      visualDensity: VisualDensity.standard,
    );
    // Larger text for non-technical users; Urdu Naskh needs extra height.
    final sized = Typography.material2021().englishLike.merge(base.textTheme);
    final text = sized
        .apply(fontSizeFactor: urdu ? 1.12 : 1.05, heightFactor: urdu ? 1.15 : 1.0, letterSpacingFactor: 0, bodyColor: z.ink, displayColor: z.ink);
    final bold = text.copyWith(
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
    );
    final r18 = BorderRadius.circular(18);
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: r18, borderSide: BorderSide(color: c, width: w));
    final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
    return base.copyWith(
      textTheme: bold,
      appBarTheme: AppBarTheme(
        backgroundColor: z.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: z.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: bold.titleLarge,
        iconTheme: IconThemeData(color: z.ink),
      ),
      // Rounded grey "sunken" fields with a coloured icon.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: z.field,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: border(z.fieldLine),
        enabledBorder: border(z.fieldLine),
        focusedBorder: border(brand, 2),
        errorBorder: border(ZkColors.red),
        focusedErrorBorder: border(ZkColors.red, 2),
        disabledBorder: border(z.line),
        labelStyle: _t(w: FontWeight.w600, color: z.sub),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith((s) => _t(
            color: s.contains(WidgetState.error) ? ZkColors.red : s.contains(WidgetState.focused) ? brand : z.sub)),
        hintStyle: _t(w: FontWeight.w400, color: z.sub.withValues(alpha: .85)),
        prefixIconColor: brand,
        suffixIconColor: z.sub,
      ),
      cardTheme: CardThemeData(
        color: z.card,
        surfaceTintColor: Colors.transparent,
        elevation: dark ? 0 : 3,
        shadowColor: const Color(0x331C2033),
        margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              minimumSize: const Size(64, 52), shape: pill, textStyle: _t(size: 16))),
      elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(minimumSize: const Size(64, 52), shape: pill, textStyle: _t(size: 16))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(64, 48), shape: pill, side: BorderSide(color: brand.withValues(alpha: .5), width: 1.4),
              foregroundColor: brand, textStyle: _t(size: 15))),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: brand, textStyle: _t(size: 15))),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: brand, foregroundColor: Colors.white, extendedTextStyle: _t(size: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: BorderSide(color: z.fieldLine),
        backgroundColor: z.card,
        selectedColor: scheme.primaryContainer,
        labelStyle: _t(size: 14, w: FontWeight.w600, color: z.ink),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
          style: SegmentedButton.styleFrom(
              selectedBackgroundColor: scheme.primaryContainer, selectedForegroundColor: scheme.onPrimaryContainer,
              side: BorderSide(color: z.fieldLine), textStyle: _t(size: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
      listTileTheme: ListTileThemeData(
          minVerticalPadding: 10, iconColor: brand, titleTextStyle: bold.bodyLarge?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w600), shape: RoundedRectangleBorder(borderRadius: r18)),
      dialogTheme: DialogThemeData(
          backgroundColor: z.card, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26))),
      bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: z.card, surfaceTintColor: Colors.transparent, showDragHandle: true,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
      snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      dividerTheme: DividerThemeData(color: z.line, space: 1),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: z.card, indicatorColor: scheme.primaryContainer),
      tabBarTheme: TabBarThemeData(
          labelColor: brand, unselectedLabelColor: z.sub, indicatorColor: brand, dividerColor: Colors.transparent,
          labelStyle: _t(size: 14.5, w: FontWeight.w800), unselectedLabelStyle: _t(size: 14.5, w: FontWeight.w600)),
      switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
          trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? ZkColors.green : null)),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: brand),
      checkboxTheme: CheckboxThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
    );
  }
}
