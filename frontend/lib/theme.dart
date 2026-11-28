import 'package:flutter/material.dart';

/// Ratsch-Baum design tokens.
class RatschColors {
  static const forest = Color(0xFF1F4A2C);
  static const forestDark = Color(0xFF163821);
  static const leaf = Color(0xFF4E7A3A);
  static const cream = Color(0xFFF7F3E6);
  static const sand = Color(0xFFEFE6CC);
  static const sandDark = Color(0xFFE2D6B4);
  static const mint = Color(0xFFE6EEDA);
  static const mapGround = Color(0xFFE3ECD5);
  static const mapPatch = Color(0xFFCFE0BB);
  static const river = Color(0xFF9CC7D6);
  static const ink = Color(0xFF1C2A1F);
  static const muted = Color(0xFF6E7869);
  static const line = Color(0xFFDCE3D2);
  static const gold = Color(0xFFF2C14E);
  static const amber = Color(0xFFE0A93B);
  static const warn = Color(0xFFB5651D);

  /// Map dot colours by activity level (quiet → lit up).
  static const activity = [
    Color(0xFFA7B99A),
    Color(0xFF4E7A3A),
    Color(0xFFE0A93B),
    Color(0xFFE2582F),
  ];
}

ThemeData buildRatschTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: RatschColors.forest,
    primary: RatschColors.forest,
    surface: RatschColors.cream,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: RatschColors.cream,
    appBarTheme: const AppBarTheme(
      backgroundColor: RatschColors.cream,
      foregroundColor: RatschColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        color: RatschColors.ink,
      ),
    ),
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        fontWeight: FontWeight.w800,
        color: RatschColors.ink,
        letterSpacing: -0.3,
      ),
      titleMedium: TextStyle(
        fontWeight: FontWeight.w700,
        color: RatschColors.ink,
      ),
      bodyMedium: TextStyle(color: RatschColors.ink, height: 1.35),
      bodySmall: TextStyle(color: RatschColors.muted, height: 1.35),
    ),
  );
}
