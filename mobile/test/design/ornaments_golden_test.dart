@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';

import '../helpers/design_harness.dart';

/// Golden images of every ornament in light and dark themes.
///
/// Font rasterization differs between operating systems, so goldens are
/// tagged `golden` and compared on the platform that generated them:
///   flutter test --tags golden --update-goldens   (regenerate)
///   flutter test --exclude-tags golden            (everything else)
void main() {
  setUpAll(loadAppFonts);

  final gallery = Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const CartoucheHeader(title: 'Quisby', subtitle: 'Scan without trusting'),
      const SizedBox(height: 12),
      const FiligreeDivider(),
      const SizedBox(height: 12),
      const OrnateFrame(child: Text('Only the hostname is checked against reputation lists.')),
      const SizedBox(height: 12),
      const SizedBox(
        height: 56,
        width: double.infinity,
        child: WoodPanel(child: Center(child: Text('Wood panel'))),
      ),
      const SizedBox(height: 12),
      const Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          WaxSealBadge(level: RiskLevel.high, size: 96),
          WaxSealBadge(level: RiskLevel.suspicious, size: 96),
          WaxSealBadge(level: RiskLevel.noMajorIndicators, size: 96),
          WaxSealBadge(level: RiskLevel.unknown, size: 96),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GiltButton(label: 'Analyze', onPressed: () {}, icon: Icons.search),
          const SizedBox(width: 12),
          EngravedButton(label: 'Copy', onPressed: () {}),
        ],
      ),
    ],
  );

  for (final dark in [false, true]) {
    final name = dark ? 'dark' : 'light';

    testWidgets('ornament gallery ($name)', (tester) async {
      tester.view.physicalSize = const Size(420, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(themed(DamaskBackground(child: gallery), dark: dark, disableAnimations: true));
      await tester.pumpAndSettle();
      await expectLater(find.byType(DamaskBackground), matchesGoldenFile('goldens/ornaments_$name.png'));
    });

    testWidgets('scanner viewfinder ($name)', (tester) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        themed(
          const ColoredBox(
            color: Color(0xFF6E6A63),
            child: SizedBox(width: 368, height: 600, child: ScannerViewfinder()),
          ),
          dark: dark,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(find.byType(ScannerViewfinder), matchesGoldenFile('goldens/viewfinder_$name.png'));
    });
  }
}
