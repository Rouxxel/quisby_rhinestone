import 'dart:convert';

import 'package:punycoder/punycoder.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;

part 'hostname_spoof_data.dart';

/// Evidence from an offline hostname check, without a verdict about the site.
enum HostnameSpoofEvidence { ascii, internationalized, wholeScriptLookalike, mixedScriptLookalike }

/// Validated display forms of a DNS hostname. Use the existing URL policy for
/// any network request.
class HostnameSpoofAssessment {
  const new({required this.asciiDisplay, required this.unicodeDisplay, required this.evidence});

  final String asciiDisplay;
  final String unicodeDisplay;
  final HostnameSpoofEvidence evidence;
}

final List<_Range> _mappings = _readIdnaMappings();
final List<_Range> _scripts = _readRanges(_scriptData);
final List<_Range> _cyrillicConfusables = _readRanges(_cyrillicConfusableData);
final List<_Range> _bidiClasses = _readRanges(_bidiData);
final List<_Range> _joiningTypes = _readRanges(_joiningData);
final List<_Range> _viramas = _readRanges(_viramaData);
final List<_Range> _marks = _readRanges(_markData);

enum _Mapping { valid, disallowed, ignored, mapped }

/// Classifies a hostname using Unicode 17 UTS #46 nontransitional processing,
/// STD3 ASCII restrictions, contextual joiner and bidi checks, and DNS length
/// limits. Returns null for invalid input, including malformed A-labels.
/// Callers pass a DNS hostname without a scheme, path, port, or credentials.
HostnameSpoofAssessment? assessHostname(String hostname) {
  // Bound input before decoding, including labels containing mapped or ignored
  // characters whose canonical DNS form can be shorter than the input.
  if (hostname.isEmpty || hostname.length > 1024) {
    return null;
  }

  final mapped = StringBuffer();
  for (final rune in hostname.runes) {
    final mapping = _findRange(_mappings, rune)!;
    switch (_Mapping.values[mapping.value]) {
      case _Mapping.valid:
        mapped.writeCharCode(rune);
      case _Mapping.disallowed:
        return null;
      case _Mapping.ignored:
        break;
      case _Mapping.mapped:
        mapped.write(mapping.replacement);
    }
  }

  final labels = unicode.nfc(mapped.toString()).split('.');
  final validated = <({String ascii, String decoded})>[];
  for (final label in labels) {
    final result = _validateLabel(label);
    if (result == null) {
      return null;
    }
    validated.add(result);
  }

  final ascii = validated.map((label) => label.ascii).join('.');
  if (ascii.length > 253 || !_validBidiDomain(validated.map((label) => label.decoded))) {
    return null;
  }

  var evidence = HostnameSpoofEvidence.ascii;
  for (final label in validated) {
    final finding = _labelEvidence(label.decoded);
    if (finding.index > evidence.index) {
      evidence = finding;
    }
  }

  return HostnameSpoofAssessment(
    asciiDisplay: ascii,
    unicodeDisplay: validated.map((label) => label.decoded).join('.'),
    evidence: evidence,
  );
}

({String ascii, String decoded})? _validateLabel(String label) {
  if (label.isEmpty) {
    return null;
  }
  final encoded = label.startsWith('xn--');
  if (encoded && (label.length > 63 || !label.codeUnits.every(_isLdh))) {
    return null;
  }
  final decoded = encoded ? _decodePunycode(label.substring(4)) : label;
  if (decoded == null || decoded.isEmpty || unicode.nfc(decoded) != decoded) {
    return null;
  }

  final runes = decoded.runes.toList();
  final length = runes.length;
  if (length > 63 ||
      runes.first == 0x2D ||
      runes.last == 0x2D ||
      (length >= 4 && runes[2] == 0x2D && runes[3] == 0x2D) ||
      _property(_marks, runes.first) != 0) {
    return null;
  }
  for (var i = 0; i < length; i++) {
    final rune = runes[i];
    if (_property(_mappings, rune) != _Mapping.valid.index ||
        (rune < 0x80 && !_isLdh(rune)) ||
        ((rune == 0x200C || rune == 0x200D) && !_validJoiner(runes, i))) {
      return null;
    }
  }

  final ascii = runes.any((rune) => rune >= 0x80) ? 'xn--${punycode.encode(decoded).toLowerCase()}' : decoded;
  if (ascii.length > 63 || (encoded && ascii != label)) {
    return null;
  }
  return (ascii: ascii, decoded: decoded);
}

String? _decodePunycode(String label) {
  try {
    return punycode.decode(label);
  } on Object catch (error) {
    // The codec throws RangeError when a decoded number falls outside Unicode.
    if (error is FormatException || error is RangeError) {
      return null;
    }
    rethrow;
  }
}

bool _isDigitOrHyphen(int rune) => rune == 0x2D || (rune >= 0x30 && rune <= 0x39);
bool _isLdh(int rune) => _isDigitOrHyphen(rune) || (rune >= 0x61 && rune <= 0x7A);

bool _validJoiner(List<int> label, int index) {
  if (index > 0 && _property(_viramas, label[index - 1]) != 0) {
    return true;
  }
  if (label[index] == 0x200D) {
    return false;
  }
  final before = _adjacentJoiningType(label, index, -1);
  final after = _adjacentJoiningType(label, index, 1);
  return (before == 1 || before == 3) && (after == 2 || after == 3);
}

int _adjacentJoiningType(List<int> label, int index, int step) {
  for (var i = index + step; i >= 0 && i < label.length; i += step) {
    final type = _property(_joiningTypes, label[i]);
    if (type != 4) {
      return type;
    }
  }
  return 0;
}

enum _Bidi { left, right, arabicNumber, europeanNumber, neutral, nonspacingMark, disallowed }

bool _validBidiDomain(Iterable<String> labels) {
  final classes = [
    for (final label in labels) [for (final rune in label.runes) _Bidi.values[_property(_bidiClasses, rune)]],
  ];
  final hasRightToLeft = classes.any(
    (label) => label.any((value) => value == _Bidi.right || value == _Bidi.arabicNumber),
  );
  return !hasRightToLeft || classes.every(_validBidiLabel);
}

bool _validBidiLabel(List<_Bidi> label) {
  final first = label.first;
  if (first != _Bidi.left && first != _Bidi.right) {
    return false;
  }
  final last = label.lastWhere((value) => value != _Bidi.nonspacingMark);
  if (first == _Bidi.left) {
    return (last == _Bidi.left || last == _Bidi.europeanNumber) &&
        !label.any((value) => value == _Bidi.right || value == _Bidi.arabicNumber || value == _Bidi.disallowed);
  }

  return (last == _Bidi.right || last == _Bidi.europeanNumber || last == _Bidi.arabicNumber) &&
      !label.any((value) => value == _Bidi.left || value == _Bidi.disallowed) &&
      !(label.contains(_Bidi.europeanNumber) && label.contains(_Bidi.arabicNumber));
}

HostnameSpoofEvidence _labelEvidence(String label) {
  var latin = false;
  var lookalike = false;
  var wholeScript = true;
  var internationalized = false;
  for (final rune in unicode.nfd(label).runes) {
    final script = _property(_scripts, rune);
    final confusable = script == 2 && _property(_cyrillicConfusables, rune) != 0;
    latin |= script == 1;
    lookalike |= confusable;
    wholeScript &= confusable || _isDigitOrHyphen(rune);
    internationalized |= rune >= 0x80;
  }
  if (latin && lookalike) {
    return HostnameSpoofEvidence.mixedScriptLookalike;
  }
  if (wholeScript && lookalike) {
    return HostnameSpoofEvidence.wholeScriptLookalike;
  }
  return internationalized ? HostnameSpoofEvidence.internationalized : HostnameSpoofEvidence.ascii;
}

int _property(List<_Range> table, int rune) => _findRange(table, rune)?.value ?? 0;

_Range? _findRange(List<_Range> table, int rune) {
  var low = 0;
  var high = table.length;
  while (low < high) {
    final middle = low + ((high - low) >> 1);
    final range = table[middle];
    if (rune < range.start) {
      high = middle;
    } else if (rune > range.end) {
      low = middle + 1;
    } else {
      return range;
    }
  }
  return null;
}

class _Range {
  const new(this.start, this.end, this.value, [this.replacement = '']);
  final int start;
  final int end;
  final int value;
  final String replacement;
}

/// Reads the bundled range tables. Integers are unsigned varints. A property
/// record is gap from the previous end, inclusive range length minus one,
/// then the property value. Mapping records cover the entire code-point range.
List<_Range> _readRanges(String encoded) {
  final input = _TableReader(encoded);
  final ranges = <_Range>[];
  var next = 0;
  while (!input.done) {
    final start = next + input.read();
    final end = start + input.read();
    ranges.add(_Range(start, end, input.read()));
    next = end + 1;
  }
  return ranges;
}

List<_Range> _readIdnaMappings() {
  final input = _TableReader(_idnaMappingData);
  final ranges = <_Range>[];
  var start = 0;
  while (!input.done) {
    final packed = input.read();
    final kind = packed & 3;
    final end = start + (packed >> 2);
    var replacement = '';
    if (kind == 3) {
      final size = input.read();
      replacement = String.fromCharCodes([for (var i = 0; i < size; i++) input.read()]);
    }
    ranges.add(_Range(start, end, kind, replacement));
    start = end + 1;
  }
  return ranges;
}

class _TableReader {
  new(String encoded) : _bytes = base64Decode(encoded);

  final List<int> _bytes;
  var _offset = 0;

  bool get done => _offset == _bytes.length;

  int read() {
    var value = 0;
    for (var shift = 0; ; shift += 7) {
      final byte = _bytes[_offset++];
      value |= (byte & 127) << shift;
      if (byte < 128) {
        return value;
      }
    }
  }
}
