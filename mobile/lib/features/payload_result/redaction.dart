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

  /// Replaces a secret (for example a Wi-Fi password) with a fixed-length mask.
  static String secret(String? value) => value == null || value.isEmpty ? '' : mask;
}
