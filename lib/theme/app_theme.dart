import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:zcanopy/utils/colors.dart';

class AppTheme {
  static ThemeData light() {
    const primary = AppColors.gold;
    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: primary,
      onPrimary: AppColors.ink,
      secondary: AppColors.champagne,
      onSecondary: AppColors.ink,
      error: AppColors.danger,
      onError: Colors.white,
      surface: AppColors.paper,
      onSurface: AppColors.ink,
    );
    final text = GoogleFonts.manropeTextTheme().apply(bodyColor: AppColors.ink, displayColor: AppColors.ink);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.ivory,
      textTheme: text,
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: false,
        backgroundColor: AppColors.ivory,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: AppColors.ink),
        titleTextStyle: GoogleFonts.playfairDisplay(color: AppColors.ink, fontSize: 26, fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: AppColors.paper,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: const BorderSide(color: AppColors.line)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.paper,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
        hintStyle: const TextStyle(color: AppColors.muted),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.line),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.paper,
        selectedColor: AppColors.ink,
        labelStyle: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w500),
        secondaryLabelStyle: const TextStyle(color: AppColors.paper, fontWeight: FontWeight.w500),
        side: const BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.ink,
          foregroundColor: AppColors.paper,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.gold,
          foregroundColor: AppColors.ink,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  static ThemeData dark() {
    const primary = AppColors.gold;
    const ivory = Color(0xFF12100D);
    const paper = Color(0xFF1C1915);
    const ink = Color(0xFFF3ECE0);
    const line = Color(0xFF2E2922);
    final colorScheme = const ColorScheme(
      brightness: Brightness.dark,
      primary: primary,
      onPrimary: Color(0xFF1E1B16),
      secondary: Color(0xFF33291D),
      onSecondary: ink,
      error: Color(0xFFE5826D),
      onError: Colors.white,
      surface: paper,
      onSurface: ink,
    );
    final text = GoogleFonts.manropeTextTheme(ThemeData.dark().textTheme).apply(bodyColor: ink, displayColor: ink);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: ivory,
      textTheme: text,
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: false,
        backgroundColor: ivory,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: ink),
        titleTextStyle: GoogleFonts.playfairDisplay(color: ink, fontSize: 26, fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(color: paper, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: const BorderSide(color: line))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: paper,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: primary, width: 1.5)),
        hintStyle: const TextStyle(color: Color(0xFFA59C8C)),
      ),
      dividerTheme: const DividerThemeData(color: line),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: const Color(0xFF1E1B16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
      elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: const Color(0xFF1E1B16), elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
    );
  }
}
