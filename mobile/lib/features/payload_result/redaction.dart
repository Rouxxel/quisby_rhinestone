import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';

/// Hides secrets in displayed payloads until the user deliberately reveals them.
abstract final class Redaction {
  static const mask = '••••••';

  /// Masks values of token-like query parameters (keeps names visible).
  static String url(Uri uri) {
    if (!uri.hasQuery) {
      return uri.toString();
    }
    final parts = uri.query.split('&').map((pair) {
      final equals = pair.indexOf('=');
      final name = Uri.decodeQueryComponent(equals < 0 ? pair : pair.substring(0, equals));
      return UrlHeuristics.sensitiveParameter.hasMatch(name) && equals >= 0
          ? '${pair.substring(0, equals)}=$mask'
          : pair;
    });
    final base = uri.toString().split('?').first;
    final fragment = uri.hasFragment ? '#${uri.fragment}' : '';
    return '$base?${parts.join('&')}$fragment';
  }

  /// Replaces a secret (for example a Wi-Fi password) with a fixed-length mask.
  static String secret(String? value) => value == null || value.isEmpty ? '' : mask;
}
