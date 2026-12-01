/// Offline URL checks shown before any remote analysis. They describe what
/// is visible in the link itself; they never claim a link is trustworthy.
library;

import 'dart:io';

/// Stable codes for offline link warnings.
enum UrlWarningCode {
  insecureHttp,
  ipLiteralHost,
  punycodeHost,
  nonAsciiHost,
  unusualPort,
  embeddedCredentials,
  urlShortener,
  excessiveLength,
  suspiciousTld,
  deepSubdomain,
  sensitiveParameters,
}

/// Severity of an offline link warning: info, caution, or danger.
enum WarningSeverity { info, caution, danger }

class UrlWarning {
  const new(this.code, this.severity, this.message);

  final UrlWarningCode code;
  final WarningSeverity severity;
  final String message;
}

/// Offline link checks that run locally before any remote analysis exists.
abstract final class UrlHeuristics {
  static const maxReasonableLength = 200;

  /// Common link shorteners: they hide the real destination.
  static const shorteners = {
    'bit.ly',
    'tinyurl.com',
    't.co',
    'goo.gl',
    'ow.ly',
    'is.gd',
    'buff.ly',
    'rebrand.ly',
    'cutt.ly',
    'shorturl.at',
    'rb.gy',
    'tiny.cc',
    'bl.ink',
    'lnkd.in',
    's.id',
    'qrco.de',
    'qr.link',
    'shorte.st',
    'v.gd',
    't.ly',
  }; // fmt: skip

  /// Top-level domains disproportionately used for abuse or easily confused with file names.
  static const suspiciousTlds = {
    'zip',
    'mov',
    'xyz',
    'top',
    'tk',
    'ml',
    'ga',
    'cf',
    'gq',
    'click',
    'country',
    'kim',
    'work',
    'support',
    'rest',
    'fit',
    'loan',
    'men',
    'icu',
    'cam',
    'quest',
    'buzz',
    'cyou',
    'sbs',
  }; // fmt: skip

  /// Query parameter names that usually carry personal tokens or secrets.
  static final sensitiveParameter = RegExp(
    '^(token|access_token|id_token|refresh_token|auth|authorization|key|api_key|apikey|secret|password|pass|pwd|'
    r'session|sessionid|sid|sig|signature|otp|code|jwt|ticket)$',
    caseSensitive: false,
  );

  static bool isIpLiteral(String host) => InternetAddress.tryParse(host.replaceAll(RegExp(r'[\[\]]'), '')) != null;

  static List<UrlWarning> evaluate(Uri uri, {required int rawLength}) {
    final warnings = <UrlWarning>[];
    final host = uri.host.toLowerCase();
    void add(UrlWarningCode code, WarningSeverity severity, String message) =>
        warnings.add(UrlWarning(code, severity, message));

    if (uri.scheme == 'http') {
      add(UrlWarningCode.insecureHttp, WarningSeverity.caution, 'The link is not encrypted (http instead of https).');
    }
    if (uri.userInfo.isNotEmpty) {
      add(
        UrlWarningCode.embeddedCredentials,
        WarningSeverity.danger,
        'The link hides text before an @ sign, a common trick to disguise the real website.',
      );
    }
    if (isIpLiteral(host)) {
      add(
        UrlWarningCode.ipLiteralHost,
        WarningSeverity.danger,
        'The link uses a raw IP address instead of a website name.',
      );
    }
    if (host.split('.').any((label) => label.startsWith('xn--'))) {
      add(
        UrlWarningCode.punycodeHost,
        WarningSeverity.caution,
        'The website name uses international characters that can imitate familiar names.',
      );
    } else if (host.contains('%') || host.runes.any((rune) => rune > 0x7f)) {
      // Dart's Uri percent-encodes non-ASCII host characters
      add(
        UrlWarningCode.nonAsciiHost,
        WarningSeverity.caution,
        'The website name contains non-Latin characters that can imitate familiar names.',
      );
    }
    if (uri.hasPort && uri.port != 80 && uri.port != 443) {
      add(UrlWarningCode.unusualPort, WarningSeverity.caution, 'The link uses an unusual network port (${uri.port}).');
    }
    if (shorteners.contains(host) || shorteners.contains(host.replaceFirst('www.', ''))) {
      add(
        UrlWarningCode.urlShortener,
        WarningSeverity.caution,
        'This is a short link that hides its real destination.',
      );
    }
    final tld = host.split('.').last;
    if (!isIpLiteral(host) && suspiciousTlds.contains(tld)) {
      add(
        UrlWarningCode.suspiciousTld,
        WarningSeverity.caution,
        'The website ends in ".$tld", a domain ending often used by scams.',
      );
    }
    if (!isIpLiteral(host) && host.split('.').length >= 5) {
      add(
        UrlWarningCode.deepSubdomain,
        WarningSeverity.caution,
        'The website name has many parts, a pattern used to imitate trusted names.',
      );
    }
    if (rawLength > maxReasonableLength) {
      add(UrlWarningCode.excessiveLength, WarningSeverity.info, 'The link is unusually long.');
    }
    if (uri.queryParameters.keys.any(sensitiveParameter.hasMatch)) {
      add(
        UrlWarningCode.sensitiveParameters,
        WarningSeverity.info,
        'The link contains what looks like a personal token; it is hidden until you reveal it.',
      );
    }
    return warnings;
  }

  /// Highest severity among [warnings], or `null` when there are none.
  static WarningSeverity? highest(Iterable<UrlWarning> warnings) => warnings.isEmpty
      ? null
      : warnings.map((warning) => warning.severity).reduce((a, b) => a.index >= b.index ? a : b);
}
