import 'package:flutter/material.dart';

/// Centralized Muted Amethyst brand accent palette tuned for dark and light surfaces.
abstract final class BrandColors {
  /// Primary accent color for dark mode surfaces.
  static const Color darkPrimary = Color(0xFF8B5CF6);
  static const Color darkPrimaryForeground = Colors.white;

  /// Primary accent color for light mode surfaces.
  static const Color lightPrimary = Color(0xFF7C3AED);
  static const Color lightPrimaryForeground = Colors.white;

  /// Returns the theme-appropriate primary accent color.
  static Color primary({required bool isDark}) =>
      isDark ? darkPrimary : lightPrimary;

  /// Returns the legible foreground color for content rendered over [primary].
  static Color primaryForeground({required bool isDark}) =>
      isDark ? darkPrimaryForeground : lightPrimaryForeground;
}
