import 'package:material_ui/material_ui.dart';

// To change the look of the whole app, change these colours.
const ink = Color(0xFF10211A); // text
const accent = Color(0xFF00694A); // the main colour: emerald
const deep = Color(0xFF05382A); // dark panels
const sun = Color(0xFFFFC53D); // small highlights only
const mint = Color(0xFFCDE7D7); // the big deal
const tile = Color(0xFFF2F4F0); // behind product photos
const line = Color(0xFFE1E6DF);
const quiet = Color(0xFF58635C); // second-level text
const good = accent; // verified, delivered
const warn = Color(0xFF9A4A00); // reports, items that came back

const urduStyle = TextStyle(fontFamily: 'Nastaliq', fontSize: 17, height: 1.9, color: ink);

ThemeData appTheme() {
  final base = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent, primary: accent, onPrimary: Colors.white, secondary: ink, surface: Colors.white, onSurface: ink,
      onSurfaceVariant: quiet, outlineVariant: line, error: const Color(0xFFB3261E),
    ),
    fontFamily: 'Manrope', fontFamilyFallback: const ['Nastaliq'], scaffoldBackgroundColor: Colors.white,
  );
  TextStyle style(double size, FontWeight weight, [double height = 1.45, double spacing = 0]) =>
      TextStyle(fontFamily: 'Manrope', fontFamilyFallback: const ['Nastaliq'], fontSize: size, fontWeight: weight, height: height, letterSpacing: spacing, color: ink);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  final label = style(16, FontWeight.w700);
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: w));
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      displaySmall: style(34, FontWeight.w800, 1.1, -1.1), headlineMedium: style(27, FontWeight.w800, 1.15, -.7),
      headlineSmall: style(20, FontWeight.w800, 1.25, -.3), titleMedium: style(16, FontWeight.w700, 1.3),
      bodyLarge: style(16, FontWeight.w500), bodyMedium: style(15, FontWeight.w500), bodySmall: style(13.5, FontWeight.w500, 1.35).copyWith(color: quiet),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 54), shape: shape, textStyle: label, elevation: 0)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      minimumSize: const Size(64, 54), shape: shape, textStyle: label, foregroundColor: ink, side: const BorderSide(color: Color(0xFFC5CDC5)))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: ink, textStyle: label.copyWith(fontSize: 15))),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      labelStyle: style(16, FontWeight.w500).copyWith(color: quiet),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((s) => style(16, FontWeight.w600).copyWith(color: s.contains(WidgetState.focused) ? accent : quiet)),
      hintStyle: style(16, FontWeight.w500).copyWith(color: const Color(0xFF66716A)),
      border: border(const Color(0xFFC5CDC5)), enabledBorder: border(const Color(0xFFC5CDC5)), focusedBorder: border(accent, 2),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, indicatorColor: Colors.transparent, height: 66,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(size: 26, color: s.contains(WidgetState.selected) ? accent : quiet)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => style(13, FontWeight.w700, 1.2).copyWith(color: s.contains(WidgetState.selected) ? accent : quiet)),
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: ink, shape: shape, contentTextStyle: style(15, FontWeight.w600).copyWith(color: Colors.white)),
    dividerTheme: const DividerThemeData(color: line, space: 1, thickness: 1),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? good : const Color(0xFFCBD2CB)),
      thumbColor: const WidgetStatePropertyAll(Colors.white), trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
  );
}
