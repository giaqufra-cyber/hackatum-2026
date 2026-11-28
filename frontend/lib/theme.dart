import 'package:flutter/material.dart';

/// Wurzel design tokens (from the Banani mockups).
class WurzelColors {
  static const forest = Color(0xFF1F4A2C);
  static const forestDark = Color(0xFF163821);
  static const leaf = Color(0xFF4E7A3A);
  static const cream = Color(0xFFF7F3E6);
  static const sand = Color(0xFFEFE6CC);
  static const sandDark = Color(0xFFE2D6B4);
  static const mint = Color(0xFFE6EEDA);
  static const mapGround = Color(0xFFE3ECD5);
  static const mapPatch = Color(0xFFD4E3C2);
  static const river = Color(0xFFBFD8D5);
  static const ink = Color(0xFF1C2A1F);
  static const muted = Color(0xFF6E7869);
  static const line = Color(0xFFDCE3D2);
}

ThemeData buildWurzelTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: WurzelColors.forest,
    primary: WurzelColors.forest,
    surface: WurzelColors.cream,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: WurzelColors.cream,
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        fontWeight: FontWeight.w800,
        color: WurzelColors.ink,
        letterSpacing: -0.3,
      ),
      titleMedium: TextStyle(
        fontWeight: FontWeight.w700,
        color: WurzelColors.ink,
      ),
      bodyMedium: TextStyle(color: WurzelColors.ink, height: 1.35),
      bodySmall: TextStyle(color: WurzelColors.muted, height: 1.35),
    ),
  );
}
