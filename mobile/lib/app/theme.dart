/// Material 3 themes matching the web app's red/graphite palette.
library;

import 'package:flutter/material.dart';

const seedAccent = Color(0xFFB91C1C);

ThemeData buildLightTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: seedAccent,
    brightness: Brightness.light,
    surface: const Color(0xFFFCFCFD),
  );
  return _buildTheme(scheme, const Color(0xFFF4F5F7));
}

ThemeData buildDarkTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: seedAccent,
    brightness: Brightness.dark,
    surface: const Color(0xFF151A22),
  );
  return _buildTheme(scheme, const Color(0xFF0D1015));
}

/// Page colours of the reader; null keeps the app theme.
ThemeData? buildReaderTheme(String palette) {
  switch (palette) {
    case 'sepia':
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF8B5E34),
        brightness: Brightness.light,
        surface: const Color(0xFFFAF2DF),
        onSurface: const Color(0xFF3F3223),
      );
      return _localized(_buildTheme(scheme, const Color(0xFFF4ECD8)));
    case 'black':
      final scheme = ColorScheme.fromSeed(
        seedColor: seedAccent,
        brightness: Brightness.dark,
        surface: Colors.black,
        onSurface: const Color(0xFFD0D0D0),
      );
      return _localized(_buildTheme(scheme, Colors.black));
  }
  return null;
}

/// Adds the font sizes that `Theme.of` normally merges in.
ThemeData _localized(ThemeData theme) =>
    ThemeData.localize(theme, theme.typography.englishLike);

ThemeData _buildTheme(ColorScheme scheme, Color scaffoldBackground) {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scaffoldBackground,
    visualDensity: VisualDensity.standard,
  );
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: scaffoldBackground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
  );
}
