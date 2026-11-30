import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';
import 'package:quisby_rhinestone/design/typography.dart';

void main() {
  test('light and dark themes carry the Victorian extensions', () {
    final light = VictorianTheme.light();
    final dark = VictorianTheme.dark();
    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(light.riskPalette, RiskPalette.light);
    expect(dark.riskPalette, RiskPalette.dark);
    expect(light.ornaments, OrnamentPalette.light);
    expect(dark.ornaments, OrnamentPalette.dark);
    expect(light.colorScheme.primary, VictorianPalette.royalPurple);
    expect(dark.colorScheme.primary, VictorianPalette.burnishedGold);
    expect(light.appBarTheme.backgroundColor, OrnamentPalette.light.woodDark);
  });

  test('headings use Playfair Display and body text uses EB Garamond', () {
    final text = VictorianTheme.light().textTheme;
    for (final style in [text.displayLarge, text.headlineMedium, text.titleLarge]) {
      expect(style?.fontFamily, FontFamilies.heading);
    }
    for (final style in [text.bodyLarge, text.bodyMedium, text.bodySmall, text.labelLarge, text.titleMedium]) {
      expect(style?.fontFamily, FontFamilies.body);
    }
  });

  test('decorative face never appears in the text theme', () {
    final text = VictorianTheme.light().textTheme;
    final styles = [
      text.displayLarge,
      text.displayMedium,
      text.displaySmall,
      text.headlineLarge,
      text.headlineMedium,
      text.headlineSmall,
      text.titleLarge,
      text.titleMedium,
      text.titleSmall,
      text.bodyLarge,
      text.bodyMedium,
      text.bodySmall,
      text.labelLarge,
      text.labelMedium,
      text.labelSmall,
    ];
    expect(styles.map((style) => style?.fontFamily), isNot(contains(FontFamilies.decorative)));
  });

  test('body sizes stay comfortable for a small x-height serif', () {
    final text = VictorianTheme.light().textTheme;
    expect(text.bodyMedium!.fontSize, greaterThanOrEqualTo(16));
    expect(text.bodySmall!.fontSize, greaterThanOrEqualTo(14));
    expect(text.labelSmall!.fontSize, greaterThanOrEqualTo(13));
  });

  test('variable font weights are applied', () {
    final style = VictorianTheme.light().textTheme.titleLarge!;
    expect(style.fontVariations, [const FontVariation.weight(600)]);
    expect(style.fontWeight, FontWeight.w600);
  });

  test('decorative style enforces its minimum size', () {
    expect(VictorianTypography.decorative(VictorianPalette.ink).fontFamily, FontFamilies.decorative);
    expect(() => VictorianTypography.decorative(VictorianPalette.ink, size: 12), throwsAssertionError);
  });
}
