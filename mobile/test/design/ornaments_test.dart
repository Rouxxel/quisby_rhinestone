import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/design/ornaments/ornaments.dart';

import '../helpers/design_harness.dart';

final Finder _sealScale = find.descendant(of: find.byType(WaxSealBadge), matching: find.byType(ScaleTransition));

void main() {
  setUpAll(loadAppFonts);

  group('WaxSealBadge', () {
    for (final level in RiskLevel.values) {
      testWidgets('announces the verdict for $level', (tester) async {
        await tester.pumpWidget(themed(WaxSealBadge(level: level)));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Verdict: ${WaxSealBadge.labelFor(level)}'), findsOneWidget);
        expect(find.byIcon(WaxSealBadge.iconFor(level)), findsOneWidget);
      });
    }

    testWidgets('stamp animation runs normally', (tester) async {
      await tester.pumpWidget(themed(const WaxSealBadge(level: RiskLevel.high)));
      final scale = tester.widget<ScaleTransition>(_sealScale);
      expect(scale.scale.value, lessThan(1));
      await tester.pumpAndSettle();
      expect(scale.scale.value, closeTo(1, 0.001));
    });

    testWidgets('stamp animation is skipped with reduced motion', (tester) async {
      await tester.pumpWidget(themed(const WaxSealBadge(level: RiskLevel.high), disableAnimations: true));
      final scale = tester.widget<ScaleTransition>(_sealScale);
      expect(scale.scale.value, closeTo(1, 0.001));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('ScannerViewfinder', () {
    testWidgets('shimmer runs normally and stops with reduced motion', (tester) async {
      await tester.pumpWidget(themed(const SizedBox(width: 300, height: 400, child: ScannerViewfinder())));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpWidget(
        themed(const SizedBox(width: 300, height: 400, child: ScannerViewfinder()), disableAnimations: true),
      );
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
    });

    test('scan window is a centered square', () {
      final window = ScannerViewfinder.windowFor(const Size(400, 800));
      expect(window.width, window.height);
      expect(window.width, closeTo(288, 0.01));
      expect(window.center, const Offset(200, 400));
    });
  });

  group('buttons', () {
    testWidgets('GiltButton and EngravedButton are accessible buttons with 48dp targets', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        themed(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GiltButton(label: 'Analyze link', onPressed: () => taps++, icon: Icons.search),
              EngravedButton(label: 'Copy', onPressed: () => taps++),
              const GiltButton(label: 'Disabled', onPressed: null),
            ],
          ),
        ),
      );
      await tester.tap(find.text('Analyze link'));
      await tester.tap(find.text('Copy'));
      await tester.tap(find.text('Disabled'));
      expect(taps, 2);
      for (final label in ['Analyze link', 'Copy', 'Disabled']) {
        final size = tester.getSize(
          find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
          ),
        );
        expect(size.height, greaterThanOrEqualTo(48));
      }
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  });

  group('CartoucheHeader', () {
    testWidgets('is a semantic header and shows its subtitle', (tester) async {
      await tester.pumpWidget(themed(const CartoucheHeader(title: 'History', subtitle: 'Stored on this device')));
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Stored on this device'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('History')),
        matchesSemantics(isHeader: true, label: 'History\nStored on this device'),
      );
    });
  });

  group('decorations are invisible to screen readers', () {
    testWidgets('FiligreeDivider excludes semantics', (tester) async {
      await tester.pumpWidget(themed(const FiligreeDivider()));
      expect(find.byType(ExcludeSemantics), findsWidgets);
    });
  });

  group('large text', () {
    for (final dark in [false, true]) {
      testWidgets('components lay out at 2x text scale without overflow (dark: $dark)', (tester) async {
        tester.view.physicalSize = const Size(360, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          themed(
            const SingleChildScrollView(
              child: Column(
                children: [
                  CartoucheHeader(title: 'Data & Storage', subtitle: 'Everything here stays on this device'),
                  FiligreeDivider(),
                  OrnateFrame(child: Text('A long explanation that has to wrap across several lines at large sizes.')),
                  WoodPanel(child: Text('Wood panel content')),
                  WaxSealBadge(level: RiskLevel.noMajorIndicators),
                  GiltButton(label: 'Delete all scan data', onPressed: null),
                  EngravedButton(label: 'Cancel', onPressed: null),
                ],
              ),
            ),
            dark: dark,
            textScale: 2,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('DialogActions', () {
    for (final textScale in [1.0, 2.0]) {
      testWidgets('keeps dialog buttons side by side on a narrow phone (text scale: $textScale)', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          themed(
            AlertDialog(
              title: const Text('Analyze in a remote sandbox?'),
              actions: [
                DialogActions(
                  children: [
                    EngravedButton(label: 'Not now', onPressed: () {}),
                    GiltButton(label: 'I understand, analyze', onPressed: () {}),
                  ],
                ),
              ],
            ),
            textScale: textScale,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final cancel = tester.getRect(find.byType(OutlinedButton));
        final confirm = tester.getRect(find.byType(FilledButton));
        expect(cancel.top, confirm.top);
        expect(cancel.height, confirm.height);
        expect(cancel.right, lessThan(confirm.left));
      });
    }
  });
}
