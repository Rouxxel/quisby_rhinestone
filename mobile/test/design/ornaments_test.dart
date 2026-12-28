import 'package:flutter/rendering.dart';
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

    for (final textScale in [1.0, 1.2, 2.0]) {
      for (final level in RiskLevel.values) {
        testWidgets('fits whole words for ${level.name} on a 320dp phone at ${textScale}x', (tester) async {
          tester.view.physicalSize = const Size(320, 760);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            themed(
              VerdictFrame(level: level, paragraphs: const [DropCapParagraph('Report details')]),
              textScale: textScale,
              disableAnimations: true,
            ),
          );
          await tester.pumpAndSettle();

          final label = WaxSealBadge.sealTextFor(level).toUpperCase();
          final engraving = find.byWidgetPredicate(
            (widget) => widget is RichText && widget.text.toPlainText() == label,
          );
          final paragraph = tester.renderObject<RenderParagraph>(engraving);
          final seal = tester.getRect(find.byType(WaxSealBadge));
          final content = seal.deflate(seal.shortestSide * 0.14 - 0.01);
          final icon = tester.getRect(find.byIcon(WaxSealBadge.iconFor(level)));
          final bounds = tester.getRect(engraving);
          expect(content.contains(bounds.topLeft) && content.contains(bounds.bottomRight), isTrue);
          expect(bounds.top, greaterThanOrEqualTo(icon.bottom));

          var start = 0;
          for (final word in label.split(' ')) {
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + word.length),
            );
            expect(boxes, hasLength(1), reason: '$word must stay on one line');

            for (var i = start; i < start + word.length; i++) {
              final glyph = paragraph.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1));
              expect(glyph, hasLength(1), reason: '${label[i]} at index $i must be visible');
            }
            start += word.length + 1;
          }
          expect(find.bySemanticsLabel('Verdict: ${WaxSealBadge.labelFor(level)}'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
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
    testWidgets('every dialog label fits on one line on a 360dp phone', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const pairs = [
        ('Not now', 'Analyze'),
        ('Not now', 'Check'),
        ('Cancel', 'Open'),
        ('Cancel', 'Delete all'),
        ('Cancel', 'Reset'),
        ('Use redacted', 'Export all'),
      ];
      for (final (cancel, confirm) in pairs) {
        await tester.pumpWidget(
          themed(
            AlertDialog(
              title: const Text('Confirm?'),
              actions: [
                DialogActions(
                  children: [
                    EngravedButton(label: cancel, onPressed: () {}),
                    GiltButton(label: confirm, onPressed: () {}),
                  ],
                ),
              ],
            ),
          ),
        );
        final style = Theme.of(tester.element(find.text(confirm))).textTheme.labelLarge!;
        final oneLine = style.fontSize! * style.height!;
        for (final label in [cancel, confirm]) {
          expect(tester.getSize(find.text(label)).height, closeTo(oneLine, 0.5), reason: label);
        }
      }
    });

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
                    GiltButton(label: 'Analyze', onPressed: () {}),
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

  group('DropCapText', () {
    const cap = Key('cap');
    const long =
        'No major warning signs were found by static inspection. This is weaker evidence than a full sandbox '
        'analysis: attackers can hide their behavior from non-browser clients, and no JavaScript was run. '
        'Stay careful with personal information.';

    Future<void> pumpDropCap(WidgetTester tester, List<DropCapParagraph> paragraphs, {double width = 320}) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        themed(
          Align(
            alignment: Alignment.topLeft,
            child: DropCapText(
              cap: const ColoredBox(key: cap, color: Colors.black),
              capSize: const Size.square(96),
              paragraphs: paragraphs,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    List<Text> texts(WidgetTester tester) =>
        tester.widgetList<Text>(find.descendant(of: find.byType(DropCapText), matching: find.byType(Text))).toList();

    testWidgets('short text sits entirely beside the cap', (tester) async {
      await pumpDropCap(tester, const [DropCapParagraph('Risk score 50/100', key: Key('first'))]);
      final capRect = tester.getRect(find.byKey(cap));
      final text = tester.getRect(find.byKey(const Key('first')));
      expect(texts(tester), hasLength(1));
      expect(text.left, greaterThan(capRect.right));
      expect(text.top, capRect.top);
    });

    testWidgets('long text starts beside the cap and continues at full width below it', (tester) async {
      await pumpDropCap(tester, const [DropCapParagraph(long, key: Key('first'))]);
      final capRect = tester.getRect(find.byKey(cap));
      final parts = texts(tester);
      expect(parts, hasLength(2));
      expect(parts.first.key, const Key('first'));
      expect('${parts.first.data} ${parts.last.data}', long);
      final head = tester.getRect(find.byWidget(parts.first));
      final tail = tester.getRect(find.byWidget(parts.last));
      expect(head.left, greaterThan(capRect.right));
      expect(tail.left, capRect.left);
      expect(tail.top, greaterThanOrEqualTo(capRect.bottom));
    });

    testWidgets('paragraphs after the cap is filled go below it whole', (tester) async {
      await pumpDropCap(tester, const [
        DropCapParagraph(long),
        DropCapParagraph('A later paragraph.', key: Key('later')),
      ]);
      final capRect = tester.getRect(find.byKey(cap));
      final later = tester.getRect(find.byKey(const Key('later')));
      expect(later.left, capRect.left);
      expect(later.top, greaterThan(capRect.bottom));
    });

    testWidgets('too narrow to read beside the cap, all text starts below it', (tester) async {
      await pumpDropCap(tester, const [DropCapParagraph(long, key: Key('first'))], width: 200);
      final capRect = tester.getRect(find.byKey(cap));
      final text = tester.getRect(find.byKey(const Key('first')));
      expect(texts(tester), hasLength(1));
      expect(text.left, capRect.left);
      expect(text.top, greaterThanOrEqualTo(capRect.bottom));
    });

    for (final dark in [false, true]) {
      testWidgets('VerdictFrame lays out at 2x text scale without overflow (dark: $dark)', (tester) async {
        tester.view.physicalSize = const Size(360, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          themed(
            const SingleChildScrollView(
              child: VerdictFrame(
                level: RiskLevel.noMajorIndicators,
                paragraphs: [DropCapParagraph('Risk score 10/100 · Confidence: medium'), DropCapParagraph(long)],
              ),
            ),
            dark: dark,
            textScale: 2,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel('Verdict: No major warning signs'), findsOneWidget);
      });
    }
  });

  group('GildedPictureFrame', () {
    for (final dark in [false, true]) {
      testWidgets('frames its picture inside the moulding and keeps its semantics (dark: $dark)', (tester) async {
        await tester.pumpWidget(
          themed(
            Center(
              child: SizedBox(
                width: 300,
                child: GildedPictureFrame(
                  child: Semantics(
                    label: 'Saved QR code',
                    image: true,
                    child: const SizedBox(key: Key('picture'), height: 200),
                  ),
                ),
              ),
            ),
            dark: dark,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel('Saved QR code'), findsOneWidget);
        final frame = tester.getRect(find.byType(GildedPictureFrame));
        final picture = tester.getRect(find.byKey(const Key('picture')));
        const inset = 26 * 1.22;
        expect(picture.left - frame.left, closeTo(inset, 0.01));
        expect(frame.bottom - picture.bottom, closeTo(inset, 0.01));
      });
    }

    testWidgets('a footer sits in the same frame, below the picture', (tester) async {
      await tester.pumpWidget(
        themed(
          Center(
            child: SizedBox(
              width: 300,
              child: GildedPictureFrame(
                footer: EngravedButton(label: 'Copy', onPressed: () {}),
                child: const SizedBox(key: Key('picture'), height: 200),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final frame = tester.getRect(find.byType(GildedPictureFrame));
      final picture = tester.getRect(find.byKey(const Key('picture')));
      final footer = tester.getRect(find.byType(OutlinedButton));
      expect(footer.top, greaterThan(picture.bottom));
      expect(footer.bottom, lessThan(frame.bottom - 26));
      expect(footer.left, greaterThan(frame.left + 26));
      expect(footer.right, lessThan(frame.right - 26));
    });
  });
}
