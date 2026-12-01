import 'dart:async';

import 'package:quisby_rhinestone/design/ornaments/ambient_fleurs.dart';

/// Runs once before the whole test suite. The ambient fleur animation is
/// endless and would time out every `pumpAndSettle`, so it is suppressed
/// globally here; the widget's own test re-enables it locally.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  ambientFleursSuppressed = true;
  await testMain();
}
