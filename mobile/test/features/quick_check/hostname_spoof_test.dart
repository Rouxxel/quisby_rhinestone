import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/features/quick_check/hostname_spoof.dart';

void main() {
  test('Unicode and canonical A-labels return identical display and evidence', () {
    final unicode = assessHostname('c\u0430t.example')!;
    final ascii = assessHostname(unicode.asciiDisplay)!;

    expect(unicode.evidence, HostnameSpoofEvidence.mixedScriptLookalike);
    expect(ascii.evidence, unicode.evidence);
    expect(ascii.unicodeDisplay, unicode.unicodeDisplay);
    expect(ascii.asciiDisplay, unicode.asciiDisplay);
    expect(assessHostname(unicode.asciiDisplay.toUpperCase())!.unicodeDisplay, unicode.unicodeDisplay);
  });

  test('whole-script resemblance is classified separately from mixed-script resemblance', () {
    final result = assessHostname('\u0441\u043e\u0440.example')!;

    expect(result.evidence, HostnameSpoofEvidence.wholeScriptLookalike);
    expect(assessHostname(result.asciiDisplay)!.evidence, result.evidence);
    expect(assessHostname('cat.\u0441\u043e\u0440')!.evidence, HostnameSpoofEvidence.wholeScriptLookalike);
  });

  test('ordinary ASCII, accented Latin, Cyrillic, and Japanese names carry no lookalike finding', () {
    expect(assessHostname('example.test')!.evidence, HostnameSpoofEvidence.ascii);
    for (final label in [
      'caf\u00e9.example',
      '\u043f\u0440\u0438\u043c\u0435\u0440.example',
      '\u65e5\u672c\u30c6\u30b9\u30c8.example',
      'a\u0436.example',
    ]) {
      expect(assessHostname(label)!.evidence, HostnameSpoofEvidence.internationalized, reason: label);
    }
  });

  test('IDNA maps separators and case and normalizes canonically equivalent labels', () {
    final result = assessHostname('CAFE\u0301\u3002EXAMPLE')!;

    expect(result.asciiDisplay, 'xn--caf-dma.example');
    expect(result.unicodeDisplay, 'caf\u00e9.example');
  });

  test('malformed, noncanonical, empty, and overlong labels produce no decoded display', () {
    for (final value in [
      '',
      '.',
      '..example',
      'one..example',
      'example..',
      'example.',
      'xn--.example',
      'xn--test-.example',
      'xn---bbk.example',
      'xn--abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz0123456789.example',
      '${'a' * 64}.example',
      List.filled(5, 'a' * 60).join('.'),
      '\u0301a.example',
      'example.test:443',
      'example.test/path',
      'a_b.example',
    ]) {
      expect(assessHostname(value), isNull, reason: value);
    }
  });

  test('IDNA checks bidi and joiner context while preserving a valid RTL host', () {
    expect(assessHostname('\u0645\u062b\u0627\u0644.example')!.evidence, HostnameSpoofEvidence.internationalized);
    expect(assessHostname('\u06451\u0661.example'), isNull);
    expect(assessHostname('\u0645a.example'), isNull);
    expect(assessHostname('ab\u200dcd.example'), isNull);
    expect(assessHostname('ab\u200ccd.example'), isNull);
    expect(assessHostname('\u0915\u094d\u200d\u0937.example')!.evidence, HostnameSpoofEvidence.internationalized);
  });
}
