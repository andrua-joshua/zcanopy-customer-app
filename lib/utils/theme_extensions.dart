import 'package:flutter/material.dart';

extension AppThemeContext on BuildContext {
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;

  Color get appPrimary => Theme.of(this).colorScheme.primary;

  Color get appSurface => Theme.of(this).colorScheme.surface;

  Color get appOnSurface => Theme.of(this).colorScheme.onSurface;

  Color get appCardColor =>
      Theme.of(this).cardTheme.color ?? Theme.of(this).colorScheme.surface;

  Color get appScaffoldColor => Theme.of(this).scaffoldBackgroundColor;

  Color get appPrimaryBrown => const Color(0xFFC9A24A);

  Color get appGold => isDarkMode ? const Color(0xFFC9A24A) : const Color(0xFFC9A24A);
  Color get appGoldDeep => isDarkMode ? const Color(0xFFDCBB6E) : const Color(0xFF85621D);
  Color get appInk => isDarkMode ? const Color(0xFFF3ECE0) : const Color(0xFF1E1B16);
  Color get appMuted => isDarkMode ? const Color(0xFFA59C8C) : const Color(0xFF6B6457);
  Color get appPaper => isDarkMode ? const Color(0xFF1C1915) : const Color(0xFFFFFDF8);
  Color get appIvory => isDarkMode ? const Color(0xFF12100D) : const Color(0xFFF7F2E9);
  Color get appLine => isDarkMode ? const Color(0xFF2E2922) : const Color(0xFFE5DCCB);
  Color get appNight => isDarkMode ? const Color(0xFF2A241C) : const Color(0xFF1E1B16);
  Color get appSage => isDarkMode ? const Color(0xFF8FC29D) : const Color(0xFF3F6B4F);
  Color get appSageSoft => isDarkMode ? const Color(0xFF1D2A21) : const Color(0xFFE3ECE4);
  Color get appChampagne => isDarkMode ? const Color(0xFF33291D) : const Color(0xFFEFE4CC);

  Color get appDividerColor => appLine;
  Color get appMutedTextColor => appMuted;
  Color get appInputFillColor => appPaper;
}
