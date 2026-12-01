import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/ornaments/ambient_fleurs.dart';
import 'package:quisby_rhinestone/design/ornaments/damask_background.dart';

import '../helpers/design_harness.dart';

void main() {
  // flutter_test_config.dart suppresses the effect globally; re-enable here.
  setUp(() => ambientFleursSuppressed = false);
  tearDown(() => ambientFleursSuppressed = true);

  testWidgets('renders the ornament layer and animates over time', (tester) async {
    await tester.pumpWidget(themed(const SizedBox(width: 300, height: 500, child: AmbientFleurs(seed: 7))));
    await tester.pump();
    expect(find.byType(AmbientFleurs), findsOneWidget);

    // Time passes without the test hanging: the animation is ticker-driven.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders nothing when reduced motion is requested', (tester) async {
    await tester.pumpWidget(
      themed(const SizedBox(width: 300, height: 500, child: AmbientFleurs(seed: 7)), disableAnimations: true),
    );
    await tester.pump();
    final element = tester.element(find.byType(AmbientFleurs));
    final widget = element.widget as AmbientFleurs;
    expect(widget, isNotNull);
    // With reduced motion the subtree is empty: no images, no opacity layers.
    expect(find.descendant(of: find.byType(AmbientFleurs), matching: find.byType(Image)), findsNothing);
  });

  testWidgets('renders nothing when globally suppressed', (tester) async {
    ambientFleursSuppressed = true;
    await tester.pumpWidget(themed(const SizedBox(width: 300, height: 500, child: AmbientFleurs(seed: 7))));
    await tester.pump();
    expect(find.descendant(of: find.byType(AmbientFleurs), matching: find.byType(Image)), findsNothing);
  });

  testWidgets('DamaskBackground hosts the ambient layer behind its content', (tester) async {
    await tester.pumpWidget(themed(const DamaskBackground(child: Text('content'))));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AmbientFleurs), findsOneWidget);
    expect(find.text('content'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
