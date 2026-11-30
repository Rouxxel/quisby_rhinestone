import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';

void main() {
  group('contrastRatio', () {
    test('matches known WCAG values', () {
      expect(contrastRatio(const Color(0xFF000000), const Color(0xFFFFFFFF)), closeTo(21, 0.01));
      expect(contrastRatio(const Color(0xFF777777), const Color(0xFFFFFFFF)), closeTo(4.48, 0.02));
      expect(contrastRatio(VictorianPalette.ivory, VictorianPalette.ivory), closeTo(1, 0.001));
    });
  });

  group('WCAG 2.2 AA contrast', () {
    void expectPair(String name, Color foreground, Color background, double minimum) {
      final ratio = contrastRatio(foreground, background);
      expect(ratio, greaterThanOrEqualTo(minimum), reason: '$name: ${ratio.toStringAsFixed(2)} < $minimum');
    }

    for (final (label, scheme) in [('light', VictorianTheme.lightScheme), ('dark', VictorianTheme.darkScheme)]) {
      test('$label scheme text pairs meet 4.5:1', () {
        const body = ContrastRequirement.bodyText;
        expectPair('onSurface/surface', scheme.onSurface, scheme.surface, body);
        expectPair('onSurfaceVariant/surface', scheme.onSurfaceVariant, scheme.surface, body);
        for (final container in [
          scheme.surfaceContainerLowest,
          scheme.surfaceContainerLow,
          scheme.surfaceContainer,
          scheme.surfaceContainerHigh,
          scheme.surfaceContainerHighest,
        ]) {
          expectPair('onSurface/container', scheme.onSurface, container, body);
          expectPair('onSurfaceVariant/container', scheme.onSurfaceVariant, container, body);
        }
        expectPair('onPrimary/primary', scheme.onPrimary, scheme.primary, body);
        expectPair('onPrimaryContainer/primaryContainer', scheme.onPrimaryContainer, scheme.primaryContainer, body);
        expectPair('onSecondary/secondary', scheme.onSecondary, scheme.secondary, body);
        expectPair(
          'onSecondaryContainer/secondaryContainer',
          scheme.onSecondaryContainer,
          scheme.secondaryContainer,
          body,
        );
        expectPair('onTertiary/tertiary', scheme.onTertiary, scheme.tertiary, body);
        expectPair('onError/error', scheme.onError, scheme.error, body);
        expectPair('onInverseSurface/inverseSurface', scheme.onInverseSurface, scheme.inverseSurface, body);
        expectPair('primary/surface (links, text buttons)', scheme.primary, scheme.surface, body);
      });

      test('$label scheme UI boundaries meet 3:1', () {
        expectPair('outline/surface', scheme.outline, scheme.surface, ContrastRequirement.largeTextOrUi);
      });
    }

    for (final (label, risk, surface) in [
      ('light', RiskPalette.light, VictorianTheme.lightScheme.surface),
      ('dark', RiskPalette.dark, VictorianTheme.darkScheme.surface),
    ]) {
      test('$label risk colors are readable as text and as seal backgrounds', () {
        for (final level in RiskLevel.values) {
          final color = risk.forLevel(level);
          expectPair('$level on surface', color, surface, ContrastRequirement.bodyText);
          expectPair('onRisk on $level', risk.onRisk, color, ContrastRequirement.bodyText);
        }
      });
    }

    for (final (label, ornaments) in [('light', OrnamentPalette.light), ('dark', OrnamentPalette.dark)]) {
      test('$label ornament text pairs', () {
        expectPair('onWood/woodDark', ornaments.onWood, ornaments.woodDark, ContrastRequirement.bodyText);
        expectPair('onWood/woodLight', ornaments.onWood, ornaments.woodLight, ContrastRequirement.bodyText);
        expectPair('gilt/paper (frame lines)', ornaments.gilt, ornaments.paper, ContrastRequirement.largeTextOrUi);
      });
    }

    test('gilt button text is readable in both themes', () {
      expectPair(
        'woodDark on burnished gold',
        OrnamentPalette.light.woodDark,
        OrnamentPalette.light.giltHighlight,
        ContrastRequirement.bodyText,
      );
      expectPair(
        'onPrimary on dark gilt',
        VictorianTheme.darkScheme.onPrimary,
        OrnamentPalette.dark.giltHighlight,
        ContrastRequirement.bodyText,
      );
    });

    test('muted brass works as a UI boundary on parchment', () {
      expectPair(
        'brass/parchment',
        VictorianPalette.mutedBrass,
        VictorianPalette.parchment,
        ContrastRequirement.largeTextOrUi,
      );
    });
  });

  group('risk palette', () {
    test('every level has a distinct color', () {
      for (final risk in [RiskPalette.light, RiskPalette.dark]) {
        final colors = RiskLevel.values.map(risk.forLevel).toSet();
        expect(colors.length, RiskLevel.values.length);
      }
    });

    test('copyWith and lerp', () {
      final copy = RiskPalette.light.copyWith(high: const Color(0xFF000000));
      expect(copy.high, const Color(0xFF000000));
      expect(copy.suspicious, RiskPalette.light.suspicious);
      expect(RiskPalette.light.lerp(RiskPalette.dark, 0).high, RiskPalette.light.high);
      expect(RiskPalette.light.lerp(RiskPalette.dark, 1).high, RiskPalette.dark.high);
      expect(RiskPalette.light.lerp(null, 0.5), RiskPalette.light);
    });
  });

  group('ornament palette', () {
    test('copyWith and lerp', () {
      final copy = OrnamentPalette.light.copyWith(gilt: const Color(0xFF000000));
      expect(copy.gilt, const Color(0xFF000000));
      expect(copy.paper, OrnamentPalette.light.paper);
      expect(OrnamentPalette.light.lerp(OrnamentPalette.dark, 1).paper, OrnamentPalette.dark.paper);
      expect(OrnamentPalette.light.lerp(null, 0.5), OrnamentPalette.light);
    });
  });

  group('RiskLevel', () {
    test('maps API values and never contains safe', () {
      expect(RiskLevel.fromApi('high'), RiskLevel.high);
      expect(RiskLevel.fromApi('no_major_indicators'), RiskLevel.noMajorIndicators);
      expect(RiskLevel.fromApi('safe'), RiskLevel.unknown);
      expect(RiskLevel.fromApi(null), RiskLevel.unknown);
      expect(RiskLevel.values.map((level) => level.apiValue), isNot(contains('safe')));
    });
  });
}
