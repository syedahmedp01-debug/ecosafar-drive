import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// EcoSafar design tokens (brand: green #6ABF00, sky blue #00B5E2).
class C {
  static const bg = Color(0xFF070E13);
  static const bg2 = Color(0xFF0B161D);
  static const card = Color(0xFF101D25);
  static const card2 = Color(0xFF152630);
  static const line = Color(0xFF1E323D);
  static const text = Color(0xFFE9F2F5);
  static const muted = Color(0xFF8BA1AB);
  static const faint = Color(0xFF5A6F79);
  static const green = Color(0xFF6ABF00);
  static const blue = Color(0xFF00B5E2);
  static const teal = Color(0xFF2CCB9A);
  static const warn = Color(0xFFFFB020);
  static const danger = Color(0xFFFF5A5F);

  static const brand = LinearGradient(colors: [blue, green]);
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

const tLabel = TextStyle(fontFamily: kFont, fontSize: 12.5, color: C.muted, fontWeight: FontWeight.w500);
const tSmall = TextStyle(fontFamily: kFont, fontSize: 12, color: C.muted);
const tBody = TextStyle(fontFamily: kFont, fontSize: 14.5, color: C.text);
const tTitle = TextStyle(fontFamily: kFont, fontSize: 17, color: C.text, fontWeight: FontWeight.w600);
const tHeader = TextStyle(fontFamily: kFont, fontSize: 24, color: C.text, fontWeight: FontWeight.w700);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: C.green, brightness: Brightness.dark).copyWith(
    primary: C.green,
    onPrimary: Colors.black,
    secondary: C.blue,
    surface: C.card,
    error: C.danger,
  );
  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true, fontFamily: kFont, colorScheme: scheme);
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    canvasColor: C.bg,
    dividerColor: C.line,
    appBarTheme: const AppBarTheme(
      backgroundColor: C.bg,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: C.text,
      titleTextStyle: TextStyle(fontFamily: kFont, fontSize: 20, fontWeight: FontWeight.w600, color: C.text),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: C.bg2,
      height: 66,
      indicatorColor: C.green.withOpacity(0.16),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: kFont,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? C.text : C.muted,
          )),
      iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? C.green : C.muted, size: 24)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.card2,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: const TextStyle(color: C.muted),
      helperStyle: const TextStyle(color: C.faint, fontSize: 11.5),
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
        side: const BorderSide(color: C.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: C.blue,
        textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w600, fontSize: 14.5),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.card2,
      contentTextStyle: TextStyle(fontFamily: kFont, color: C.text, fontSize: 14),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.black : C.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.green : C.card2),
    ),
  );
}
