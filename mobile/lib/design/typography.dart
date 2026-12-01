import 'package:material_ui/material_ui.dart';

/// Bundled Open Font License typefaces (never fetched at runtime).
abstract final class FontFamilies {
  /// High-contrast Victorian-era serif for headings.
  static const heading = 'PlayfairDisplay';

  /// Readable old-style serif for body text and labels.
  static const body = 'EBGaramond';

  /// Decorative engraved capitals: wordmark and cartouche titles only, never
  /// below [VictorianTypography.decorativeMinimumSize] or for running text.
  static const decorative = 'CinzelDecorative';
}

/// Text themes built from the bundled Playfair Display, EB Garamond, and Cinzel Decorative fonts.
abstract final class VictorianTypography {
  /// Smallest size at which the decorative face may be used.
  static const decorativeMinimumSize = 20.0;

  static TextStyle _style(String family, double size, double weight, double height, {double spacing = 0}) => TextStyle(
    fontFamily: family,
    fontSize: size,
    height: height,
    letterSpacing: spacing,
    fontWeight: _fontWeight(weight),
    fontVariations: [FontVariation.weight(weight)],
  );

  static FontWeight _fontWeight(double weight) =>
      FontWeight.values[((weight / 100).round() - 1).clamp(0, FontWeight.values.length - 1)];

  /// Material 3 type scale. EB Garamond has a small x-height, so body and
  /// label sizes are one step larger than the Material defaults.
  static TextTheme textTheme(Color ink) {
    final theme = TextTheme(
      displayLarge: _style(FontFamilies.heading, 52, 600, 1.12),
      displayMedium: _style(FontFamilies.heading, 42, 600, 1.15),
      displaySmall: _style(FontFamilies.heading, 34, 600, 1.2),
      headlineLarge: _style(FontFamilies.heading, 30, 600, 1.25),
      headlineMedium: _style(FontFamilies.heading, 26, 600, 1.28),
      headlineSmall: _style(FontFamilies.heading, 23, 600, 1.3),
      titleLarge: _style(FontFamilies.heading, 21, 600, 1.3),
      titleMedium: _style(FontFamilies.body, 18, 600, 1.35, spacing: 0.1),
      titleSmall: _style(FontFamilies.body, 16, 600, 1.35, spacing: 0.1),
      bodyLarge: _style(FontFamilies.body, 18, 400, 1.45),
      bodyMedium: _style(FontFamilies.body, 16, 400, 1.45),
      bodySmall: _style(FontFamilies.body, 14, 400, 1.4),
      labelLarge: _style(FontFamilies.body, 16, 600, 1.3, spacing: 0.4),
      labelMedium: _style(FontFamilies.body, 14, 600, 1.3, spacing: 0.4),
      labelSmall: _style(FontFamilies.body, 13, 600, 1.3, spacing: 0.4),
    );
    return theme.apply(bodyColor: ink, displayColor: ink);
  }

  /// Engraved capitals for the wordmark and cartouche titles.
  static TextStyle decorative(Color color, {double size = 24}) {
    assert(size >= decorativeMinimumSize, 'Decorative type must not be used below $decorativeMinimumSize');
    return _style(FontFamilies.decorative, size, 700, 1.2, spacing: 1.2).copyWith(color: color);
  }
}
