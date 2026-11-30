import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/features/scanner/scan_deduplicator.dart';

void main() {
  late DateTime now;
  late ScanDeduplicator deduplicator;

  setUp(() {
    now = DateTime(2026, 11, 30, 12);
    deduplicator = ScanDeduplicator(clock: () => now);
  });

  test('the same code in view is accepted once', () {
    expect(deduplicator.accept('A'), isTrue);
    now = now.add(const Duration(milliseconds: 500));
    expect(deduplicator.accept('A'), isFalse);
    now = now.add(const Duration(seconds: 2));
    expect(deduplicator.accept('A'), isFalse, reason: 'continuous detection keeps extending the window');
  });

  test('a different code is accepted immediately', () {
    expect(deduplicator.accept('A'), isTrue);
    expect(deduplicator.accept('B'), isTrue);
    expect(deduplicator.accept('A'), isTrue);
  });

  test('the same code is accepted again after the cooldown', () {
    expect(deduplicator.accept('A'), isTrue);
    now = now.add(const Duration(seconds: 3));
    expect(deduplicator.accept('A'), isTrue);
  });

  test('reset forgets the last code', () {
    expect(deduplicator.accept('A'), isTrue);
    deduplicator.reset();
    expect(deduplicator.accept('A'), isTrue);
  });
}
