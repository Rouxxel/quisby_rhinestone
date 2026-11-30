import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';

/// Victorian royal palette: imperial purple, dark gold, ivory/parchment,
/// carved mahogany and walnut, and ink. See `mobile/docs/DESIGN_SYSTEM.md`.
abstract final class VictorianPalette {
  // Royal purple family (primary)
  static const imperialPurple = Color(0xFF2E0F40);
  static const royalPurple = Color(0xFF5B2A7A);
  static const lavender = Color(0xFFE9DDF2);

  // Dark gold family (accent)
  static const darkGold = Color(0xFF7A5C14);
  static const burnishedGold = Color(0xFFC9A14A);
  static const mutedBrass = Color(0xFF8A6E32);

  // White family (surfaces and text)
  static const ivory = Color(0xFFFBF7EE);
  static const parchment = Color(0xFFF3E9D2);
  static const pureWhite = Color(0xFFFFFFFF);

  // Supporting neutrals
  static const mahogany = Color(0xFF4A1F14);
  static const walnut = Color(0xFF5C4033);
  static const ink = Color(0xFF1C1424);

  // Dark theme surfaces
  static const night = Color(0xFF1B0A26);
  static const nightSurface = Color(0xFF2A1238);
}

/// Semantic colors for risk levels, harmonized with the palette but distinct
/// in hue so they are never confused (crimson, ochre, verdigris, slate).
@immutable
class RiskPalette extends ThemeExtension<RiskPalette> {
  const new({
    required this.high,
    required this.suspicious,
    required this.noMajorIndicators,
    required this.unknown,
    required this.onRisk,
  });

  static const light = RiskPalette(
    high: Color(0xFF9B1B30),
    suspicious: Color(0xFF7A4E00),
    noMajorIndicators: Color(0xFF2E6B4F),
    unknown: Color(0xFF55505E),
    onRisk: VictorianPalette.ivory,
  );

  static const dark = RiskPalette(
    high: Color(0xFFF49AA8),
    suspicious: Color(0xFFF2C46B),
    noMajorIndicators: Color(0xFF8FD4B0),
    unknown: Color(0xFFC9C2D3),
    onRisk: VictorianPalette.ink,
  );

  final Color high;
  final Color suspicious;
  final Color noMajorIndicators;
  final Color unknown;

  /// Text/icon color placed on any risk color.
  final Color onRisk;

  Color forLevel(RiskLevel level) => switch (level) {
    RiskLevel.high => high,
    RiskLevel.suspicious => suspicious,
    RiskLevel.noMajorIndicators => noMajorIndicators,
    RiskLevel.unknown => unknown,
  };

  @override
  RiskPalette copyWith({Color? high, Color? suspicious, Color? noMajorIndicators, Color? unknown, Color? onRisk}) =>
      RiskPalette(
        high: high ?? this.high,
        suspicious: suspicious ?? this.suspicious,
        noMajorIndicators: noMajorIndicators ?? this.noMajorIndicators,
        unknown: unknown ?? this.unknown,
        onRisk: onRisk ?? this.onRisk,
      );

  @override
  RiskPalette lerp(RiskPalette? other, double t) => other == null
      ? this
      : RiskPalette(
          high: Color.lerp(high, other.high, t)!,
          suspicious: Color.lerp(suspicious, other.suspicious, t)!,
          noMajorIndicators: Color.lerp(noMajorIndicators, other.noMajorIndicators, t)!,
          unknown: Color.lerp(unknown, other.unknown, t)!,
          onRisk: Color.lerp(onRisk, other.onRisk, t)!,
        );
}

/// Colors used by ornaments (frames, wood, damask, seals).
@immutable
class OrnamentPalette extends ThemeExtension<OrnamentPalette> {
  const new({
    required this.gilt,
    required this.giltHighlight,
    required this.giltShadow,
    required this.woodDark,
    required this.woodLight,
    required this.damask,
    required this.paper,
    required this.onWood,
  });

  static const light = OrnamentPalette(
    gilt: VictorianPalette.darkGold,
    giltHighlight: VictorianPalette.burnishedGold,
    giltShadow: Color(0xFF4F3A0A),
    woodDark: VictorianPalette.mahogany,
    woodLight: VictorianPalette.walnut,
    damask: Color(0x145B2A7A),
    paper: VictorianPalette.parchment,
    onWood: VictorianPalette.ivory,
  );

  static const dark = OrnamentPalette(
    gilt: VictorianPalette.burnishedGold,
    giltHighlight: Color(0xFFE6C77A),
    giltShadow: VictorianPalette.darkGold,
    woodDark: Color(0xFF2B110B),
    woodLight: VictorianPalette.mahogany,
    damask: Color(0x18C9A14A),
    paper: VictorianPalette.nightSurface,
    onWood: VictorianPalette.ivory,
  );

  final Color gilt;
  final Color giltHighlight;
  final Color giltShadow;
  final Color woodDark;
  final Color woodLight;
  final Color damask;
  final Color paper;
  final Color onWood;

  @override
  OrnamentPalette copyWith({
    Color? gilt,
    Color? giltHighlight,
    Color? giltShadow,
    Color? woodDark,
    Color? woodLight,
    Color? damask,
    Color? paper,
    Color? onWood,
  }) => OrnamentPalette(
    gilt: gilt ?? this.gilt,
    giltHighlight: giltHighlight ?? this.giltHighlight,
    giltShadow: giltShadow ?? this.giltShadow,
    woodDark: woodDark ?? this.woodDark,
    woodLight: woodLight ?? this.woodLight,
    damask: damask ?? this.damask,
    paper: paper ?? this.paper,
    onWood: onWood ?? this.onWood,
  );

  @override
  OrnamentPalette lerp(OrnamentPalette? other, double t) => other == null
      ? this
      : OrnamentPalette(
          gilt: Color.lerp(gilt, other.gilt, t)!,
          giltHighlight: Color.lerp(giltHighlight, other.giltHighlight, t)!,
          giltShadow: Color.lerp(giltShadow, other.giltShadow, t)!,
          woodDark: Color.lerp(woodDark, other.woodDark, t)!,
          woodLight: Color.lerp(woodLight, other.woodLight, t)!,
          damask: Color.lerp(damask, other.damask, t)!,
          paper: Color.lerp(paper, other.paper, t)!,
          onWood: Color.lerp(onWood, other.onWood, t)!,
        );
}

/// WCAG 2.x contrast ratio between two opaque colors (1.0 to 21.0).
double contrastRatio(Color a, Color b) {
  double channel(double c) => c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  double luminance(Color c) => 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final la = luminance(a);
  final lb = luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Minimum ratios from WCAG 2.2 AA.
abstract final class ContrastRequirement {
  static const bodyText = 4.5;
  static const largeTextOrUi = 3.0;
}
