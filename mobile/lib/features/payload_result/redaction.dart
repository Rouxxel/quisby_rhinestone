import 'dart:convert';

import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

/// Hides secrets in displayed payloads until the user deliberately reveals them.
abstract final class Redaction {
  static const mask = '••••••';

  /// Masks userinfo credentials and values of token-like parameters in the
  /// query and the fragment (keeps parameter names visible).
  static String url(Uri uri) {
    var text = uri.toString();
    if (uri.userInfo.isNotEmpty) {
      // Userinfo appears exactly once, at the start of the authority.
      final user = uri.userInfo.split(':').first;
      final masked = uri.userInfo.contains(':') ? '$user:$mask' : mask;
      text = text.replaceFirst('${uri.userInfo}@', '$masked@');
    }
    if (uri.hasQuery) {
      final base = text.split('?').first;
      final fragment = uri.hasFragment ? '#${_maskParameters(uri.fragment)}' : '';
      text = '$base?${_maskParameters(uri.query)}$fragment';
    } else if (uri.hasFragment) {
      text = '${text.split('#').first}#${_maskParameters(uri.fragment)}';
    }
    return text;
  }

  static String _maskParameters(String input) => input
      .split('&')
      .map((pair) {
        final equals = pair.indexOf('=');
        final name = Uri.decodeQueryComponent(equals < 0 ? pair : pair.substring(0, equals));
        return UrlHeuristics.sensitiveParameter.hasMatch(name) && equals >= 0
            ? '${pair.substring(0, equals)}=$mask'
            : pair;
      })
      .join('&');

  // Directional marks, embeddings and isolates, plus common invisible
  // formatting characters, line separators and controls in URL previews.
  static final _hidden = RegExp(
    r'[\x00-\x1F\x7F-\x9F\u00AD\u034F\u061C\u180E\u200B-\u200F\u2028-\u202E\u2060-\u206F\uFEFF]',
  );
  static final _encodedCharacter = RegExp(
    '%(?:F[0-4](?:%[89AB][0-9A-F]){3}|E[0-9A-F](?:%[89AB][0-9A-F]){2}|[CD][0-9A-F]%[89AB][0-9A-F]|[0-7][0-9A-F])',
    caseSensitive: false,
  );

  /// Makes hidden characters visible in a URL preview, including percent-encoded
  /// forms. Reserved escapes, visible text and the action target are untouched.
  static String webPreview(String text) {
    final escaped = text.replaceAllMapped(_encodedCharacter, (match) {
      final encoded = match[0]!;
      final decoded = utf8.decode([
        for (final byte in encoded.split('%').skip(1)) int.parse(byte, radix: 16),
      ], allowMalformed: true);
      return _hidden.hasMatch(decoded) ? _codePoint(decoded) : encoded;
    });
    return escaped.replaceAllMapped(_hidden, (match) => _codePoint(match[0]!));
  }

  static String _codePoint(String character) =>
      '[U+${character.runes.single.toRadixString(16).padLeft(4, '0').toUpperCase()}]';

  /// Replaces a secret (for example a Wi-Fi password) with a fixed-length mask.
  static String secret(String? value) => value == null || value.isEmpty ? '' : mask;
}
