import 'dart:convert';

import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

/// Hides secrets in displayed payloads until the user deliberately reveals them.
abstract final class Redaction {
  static const mask = '••••••';

  static const otpPreview = 'Authenticator setup code hidden.';
  static const _wifiPreview = 'Wi-Fi credentials hidden.';
  static const hiddenLink = 'Hidden because this web address may contain credentials.';

  static final _otpPrefix = RegExp(r'^[\s\x00-\x1F\x7F]*otpauth(?:-migration)?:', caseSensitive: false);
  static final _wifiPrefix = RegExp(r'^[\s\x00-\x1F\x7F]*wifi:', caseSensitive: false);
  static final _link = RegExp(
    r'''(?:[a-z][a-z0-9+.-]*://|(?:https?|market|itms-apps|otpauth(?:-migration)?):)[^\s<>"]+''',
    caseSensitive: false,
  );
  static final _credentialPath = RegExp(
    '(^|/)(reset|reset-password|password-reset|magic-link|verify-email)/.+',
    caseSensitive: false,
  );
  static final _credentialParameter = RegExp(
    r'(?:[-_]token|[-_]signature)$|^(?:token_hash|oobcode|authcode|authorization_code|client_secret)$',
    caseSensitive: false,
  );
  static final _parameter = RegExp('(^|;)([^;=]+)=');

  /// Redacts credential QR values and links without changing ordinary text.
  static String payloadText(String input) {
    if (_otpPrefix.hasMatch(input)) {
      return otpPreview;
    }
    if (_wifiPrefix.hasMatch(input)) {
      return _wifiPreview;
    }
    if (UrlHeuristics.mayContainWebUserinfo(input) && UrlHeuristics.parseWebUrl(input) == null) {
      return hiddenLink;
    }
    return input.replaceAllMapped(_link, (match) {
      final link = match[0]!;
      if (_otpPrefix.hasMatch(link)) {
        return otpPreview;
      }
      final uri = Uri.tryParse(link);
      if (uri == null) {
        return hiddenLink;
      }
      final safe = url(uri);
      return safe == uri.toString() ? link : safe;
    });
  }

  /// Removes userinfo and masks recognizable credentials in paths, queries and fragments.
  static String url(Uri uri) {
    if (_otpPrefix.hasMatch(uri.toString())) {
      return otpPreview;
    }
    final safe = uri.userInfo.isEmpty ? uri : uri.replace(userInfo: '');
    final text = safe.toString();
    final pathEnd =
        text.length - (safe.hasQuery ? safe.query.length + 1 : 0) - (safe.hasFragment ? safe.fragment.length + 1 : 0);
    final fragment = safe.fragment;
    final fragmentQuery = fragment.indexOf('?');
    final fragmentEquals = fragment.indexOf('=');
    final safeFragment = fragmentQuery >= 0 && (fragmentEquals < 0 || fragmentQuery < fragmentEquals)
        ? '${_maskPath(fragment.substring(0, fragmentQuery))}?${_maskParameters(fragment.substring(fragmentQuery + 1))}'
        : _maskParameters(_maskPath(fragment));
    return '${text.substring(0, pathEnd - safe.path.length)}${_maskPath(safe.path)}'
        '${safe.hasQuery ? '?${_maskParameters(safe.query)}' : ''}'
        '${safe.hasFragment ? '#$safeFragment' : ''}';
  }

  static String _maskPath(String input) =>
      input.replaceAllMapped(_credentialPath, (match) => '${match[1]}${match[2]}/$mask');

  static String _maskParameters(String input) => input
      .split('&')
      .map((field) {
        final matches = _parameter.allMatches(field);
        final sensitive = matches.any((match) => _isCredentialParameter(match[2]!));
        if (!sensitive) {
          return field;
        }
        // Apps can interpret semicolons either as delimiters or as part of a value.
        return field.contains(';') ? mask : '${matches.first[2]}=$mask';
      })
      .join('&');

  static bool _isCredentialParameter(String encodedName) {
    final String name;
    try {
      name = Uri.decodeQueryComponent(encodedName);
    } on FormatException {
      return true;
    }
    return UrlHeuristics.sensitiveParameter.hasMatch(name) || _credentialParameter.hasMatch(name);
  }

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
