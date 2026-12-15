import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/tokens.dart';
import 'package:quisby_rhinestone/design/typography.dart';

/// Light (parchment and ivory) and dark (imperial night and wood) themes.
abstract final class VictorianTheme {
  static const lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: VictorianPalette.royalPurple,
    onPrimary: VictorianPalette.ivory,
    primaryContainer: VictorianPalette.lavender,
    onPrimaryContainer: VictorianPalette.imperialPurple,
    secondary: VictorianPalette.darkGold,
    onSecondary: VictorianPalette.ivory,
    secondaryContainer: Color(0xFFF1E2B8),
    onSecondaryContainer: VictorianPalette.mahogany,
    tertiary: VictorianPalette.mahogany,
    onTertiary: VictorianPalette.ivory,
    error: Color(0xFF9B1B30),
    onError: VictorianPalette.ivory,
    surface: VictorianPalette.ivory,
    onSurface: VictorianPalette.ink,
    surfaceContainerLowest: VictorianPalette.pureWhite,
    surfaceContainerLow: Color(0xFFF8F1E2),
    surfaceContainer: VictorianPalette.parchment,
    surfaceContainerHigh: Color(0xFFEDE0C3),
    surfaceContainerHighest: Color(0xFFE6D6B4),
    onSurfaceVariant: Color(0xFF4A3F52),
    outline: VictorianPalette.mutedBrass,
    outlineVariant: Color(0xFFD9C79C),
    shadow: Color(0xFF000000),
    inverseSurface: VictorianPalette.imperialPurple,
    onInverseSurface: VictorianPalette.ivory,
    inversePrimary: VictorianPalette.burnishedGold,
  );

  static const darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: VictorianPalette.burnishedGold,
    onPrimary: VictorianPalette.ink,
    primaryContainer: VictorianPalette.royalPurple,
    onPrimaryContainer: VictorianPalette.ivory,
    secondary: VictorianPalette.lavender,
    onSecondary: VictorianPalette.imperialPurple,
    secondaryContainer: Color(0xFF4A2463),
    onSecondaryContainer: VictorianPalette.lavender,
    tertiary: Color(0xFFE0B49B),
    onTertiary: VictorianPalette.mahogany,
    error: Color(0xFFF49AA8),
    onError: VictorianPalette.ink,
    surface: VictorianPalette.night,
    onSurface: VictorianPalette.ivory,
    surfaceContainerLowest: Color(0xFF12061A),
    surfaceContainerLow: Color(0xFF220E30),
    surfaceContainer: VictorianPalette.nightSurface,
    surfaceContainerHigh: Color(0xFF341745),
    surfaceContainerHighest: Color(0xFF3E1D52),
    onSurfaceVariant: Color(0xFFD8CCE3),
    outline: VictorianPalette.burnishedGold,
    outlineVariant: Color(0xFF6B4E2A),
    shadow: Color(0xFF000000),
    inverseSurface: VictorianPalette.ivory,
    onInverseSurface: VictorianPalette.ink,
    inversePrimary: VictorianPalette.royalPurple,
  );

  static ThemeData light() => _build(lightScheme, RiskPalette.light, OrnamentPalette.light);

  static ThemeData dark() => _build(darkScheme, RiskPalette.dark, OrnamentPalette.dark);

  static ThemeData _build(ColorScheme scheme, RiskPalette risk, OrnamentPalette ornaments) {
    final text = VictorianTypography.textTheme(scheme.onSurface);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: text,
      fontFamily: FontFamilies.body,
      scaffoldBackgroundColor: scheme.surface,
      extensions: [risk, ornaments],
      appBarTheme: AppBarTheme(
        backgroundColor: ornaments.woodDark,
        foregroundColor: ornaments.onWood,
        centerTitle: true,
        elevation: 0,
        titleTextStyle: text.titleLarge?.copyWith(color: ornaments.onWood),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: ornaments.gilt, width: 1.2),
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1),
      dialogTheme: const DialogThemeData(insetPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 24)),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: scheme.onInverseSurface),
      ),
      focusColor: ornaments.giltHighlight.withValues(alpha: 0.35),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }
}

extension VictorianThemeAccess on ThemeData {
  RiskPalette get riskPalette => extension<RiskPalette>()!;

  OrnamentPalette get ornaments => extension<OrnamentPalette>()!;
}
