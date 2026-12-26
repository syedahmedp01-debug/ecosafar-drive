import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// EcoSafar design tokens (brand: green #6ABF00, sky blue #00B5E2).
///
/// Two looks share the same brand colours: a light "frosted glass" look and a dark one.
/// Surface and text colours follow [C.dark]; the brand and status colours are the same in both.
/// After switching, the whole widget tree is rebuilt (see [ThemeCtl]).
class C {
  /// True for the dark look. Set through [ThemeCtl].
  static bool dark = false;

  // ---- surfaces and text (depend on the look) ----
  static Color get bg => dark ? const Color(0xFF0B1620) : const Color(0xFFEEF3F6);
  static Color get bg2 => dark ? const Color(0xFF0F1D28) : const Color(0xFFF7FAFB);
  static Color get card => dark ? const Color(0xFF14232E) : const Color(0xFFFFFFFF);
  static Color get card2 => dark ? const Color(0xFF1A2C38) : const Color(0xFFF1F5F8);
  static Color get line => dark ? const Color(0xFF243947) : const Color(0xFFDCE5EB);
  static Color get text => dark ? const Color(0xFFEAF2F6) : const Color(0xFF10212C);
  static Color get muted => dark ? const Color(0xFF93A8B3) : const Color(0xFF5A6E7A);
  static Color get faint => dark ? const Color(0xFF627885) : const Color(0xFF93A3AD);

  /// Frosted-glass card: see-through fill, a light rim and a soft shadow.
  static Color get glass => dark ? const Color(0xB3172734) : const Color(0xC7FFFFFF);
  static Color get glassRim => dark ? const Color(0x24FFFFFF) : const Color(0xE6FFFFFF);
  static Color get glassEdge => dark ? const Color(0x1A9FD8EE) : const Color(0x14002A3A);
  static List<BoxShadow> get glassShadow => dark
      ? const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 10), spreadRadius: -8)]
      : const [BoxShadow(color: Color(0x1A1D4E66), blurRadius: 26, offset: Offset(0, 12), spreadRadius: -10)];

  /// Page background: a soft wash of the brand colours.
  static Gradient get pageGradient => dark
      ? const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0C1A25), Color(0xFF0A1720), Color(0xFF0D1E1A)],
          stops: [0, 0.55, 1])
      : const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE6F4FA), Color(0xFFF2F6F8), Color(0xFFEEF7E4)],
          stops: [0, 0.5, 1]);

  // ---- brand and status (same in both looks) ----
  static const green = Color(0xFF6ABF00);
  static const blue = Color(0xFF00B5E2);
  static const teal = Color(0xFF2CCB9A);
  static const warn = Color(0xFFFFB020);
  static const danger = Color(0xFFFF5A5F);

  static const brand = LinearGradient(colors: [blue, green]);
}

/// Which look the app uses: 0 = follow the phone, 1 = light, 2 = dark.
class ThemeCtl {
  static final mode = ValueNotifier<int>(0);

  static bool _switching = false;

  /// Changes the look (from the settings). The screens are rebuilt without the splash.
  static void set(int m) {
    if (m == mode.value) return;
    _switching = true;
    mode.value = m;
  }

  /// True once after [set]: the start screen skips its splash.
  static bool takeSwitch() {
    final s = _switching;
    _switching = false;
    return s;
  }

  /// Decides [C.dark] from the setting and the phone's own light/dark mode.
  static bool resolve(Brightness platform) {
    final m = mode.value;
    C.dark = m == 2 || (m == 0 && platform == Brightness.dark);
    return C.dark;
  }
}

const kFont = 'Barlow';
const kBrandFont = 'DMSerif';

/// Numbers that change live use tabular figures so they don't jump around.
TextStyle numStyle(double size, {Color? color, FontWeight weight = FontWeight.w600}) => TextStyle(
      fontFamily: kFont,
      fontSize: size,
      fontWeight: weight,
      color: color ?? C.text,
      height: 1.05,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

TextStyle get tLabel => TextStyle(fontFamily: kFont, fontSize: 12.5, color: C.muted, fontWeight: FontWeight.w500);
TextStyle get tSmall => TextStyle(fontFamily: kFont, fontSize: 12, color: C.muted);
TextStyle get tBody => TextStyle(fontFamily: kFont, fontSize: 14.5, color: C.text);
TextStyle get tTitle => TextStyle(fontFamily: kFont, fontSize: 17, color: C.text, fontWeight: FontWeight.w600);
TextStyle get tHeader => TextStyle(fontFamily: kFont, fontSize: 24, color: C.text, fontWeight: FontWeight.w700);

ThemeData buildTheme() {
  final b = C.dark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme.fromSeed(seedColor: C.green, brightness: b).copyWith(
    primary: C.green,
    onPrimary: Colors.black,
    secondary: C.blue,
    surface: C.card,
    onSurface: C.text,
    error: C.danger,
  );
  final base = ThemeData(brightness: b, useMaterial3: true, fontFamily: kFont, colorScheme: scheme);
  return base.copyWith(
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: C.bg,
    dividerColor: C.line,
    appBarTheme: AppBarTheme(
      systemOverlayStyle: barStyle(C.dark),
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: C.text,
      titleTextStyle: TextStyle(fontFamily: kFont, fontSize: 20, fontWeight: FontWeight.w600, color: C.text),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: C.dark ? const Color(0xE6101E29) : const Color(0xF0FFFFFF),
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.black26,
      elevation: 8,
      height: 66,
      indicatorColor: C.green.withValues(alpha: C.dark ? 0.18 : 0.20),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: kFont,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? C.text : C.muted,
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? (C.dark ? C.green : const Color(0xFF3F8A00)) : C.muted, size: 24)),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: C.card, surfaceTintColor: Colors.transparent),
    popupMenuTheme: PopupMenuThemeData(color: C.card, surfaceTintColor: Colors.transparent),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.card2,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: TextStyle(color: C.muted),
      helperStyle: TextStyle(color: C.faint, fontSize: 11.5),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.green, width: 1.4)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.green,
        foregroundColor: Colors.black,
        disabledBackgroundColor: C.card2,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.text,
        minimumSize: const Size(0, 48),
        side: BorderSide(color: C.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: C.dark ? C.blue : const Color(0xFF0086A8),
        textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w600, fontSize: 14.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.dark ? C.card2 : const Color(0xFF17303D),
      contentTextStyle: const TextStyle(fontFamily: kFont, color: Color(0xFFEAF2F6), fontSize: 14),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : C.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.green : C.card2),
    ),
  );
}

/// The page background (brand wash) behind every screen.
class PageBackground extends StatelessWidget {
  final Widget child;
  const PageBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: C.bg, gradient: C.pageGradient),
        child: child,
      );
}

/// Android's status and navigation bar on this theme. [lightIcons] = what is behind the status bar is dark.
SystemUiOverlayStyle barStyle(bool lightIcons) => SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarBrightness: lightIcons ? Brightness.dark : Brightness.light,
      statusBarIconBrightness: lightIcons ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: C.dark ? const Color(0xFF101E29) : const Color(0xFFFFFFFF),
      systemNavigationBarIconBrightness: C.dark ? Brightness.light : Brightness.dark,
    );
