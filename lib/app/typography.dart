import 'package:flutter/material.dart';

/// A bundled, consistent UI family with separate title, content and metadata roles.
TextTheme televisionTypography({
  required bool tv,
  required Color text,
  required Color muted,
}) {
  const family = 'Lato';
  TextStyle style(
    double size,
    FontWeight weight,
    double height,
    double tracking, {
    bool secondary = false,
  }) => TextStyle(
    fontFamily: family,
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: tracking,
    color: secondary ? muted : text,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  return TextTheme(
    displaySmall: style(tv ? 42 : 36, FontWeight.w700, 1.08, -.8),
    headlineMedium: style(tv ? 34 : 30, FontWeight.w700, 1.12, -.6),
    headlineSmall: style(tv ? 30 : 26, FontWeight.w700, 1.16, -.45),
    titleLarge: style(tv ? 25 : 21, FontWeight.w600, 1.2, -.25),
    titleMedium: style(tv ? 21 : 15, FontWeight.w600, 1.25, -.12),
    titleSmall: style(tv ? 18 : 14, FontWeight.w600, 1.3, 0),
    bodyLarge: style(tv ? 20 : 15, FontWeight.w400, 1.45, .05),
    bodyMedium: style(tv ? 18 : 14, FontWeight.w400, 1.4, .05),
    bodySmall: style(tv ? 16 : 12.5, FontWeight.w400, 1.4, .1, secondary: true),
    labelLarge: style(tv ? 18 : 13, FontWeight.w600, 1.25, .1),
    labelMedium: style(tv ? 16 : 12, FontWeight.w600, 1.25, .15),
    labelSmall: style(
      tv ? 13 : 10.5,
      FontWeight.w700,
      1.3,
      .7,
      secondary: true,
    ),
  );
}
