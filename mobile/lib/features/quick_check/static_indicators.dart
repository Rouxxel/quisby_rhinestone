/// Static HTML inspection: the subset of the indicator catalog that does not
/// require executing JavaScript. Detection is regex-based evidence gathering —
/// the HTML is never parsed into a DOM, never rendered, never executed.
///
/// Shared indicators use the backend's catalog. Hostname lookalike evidence
/// is specific to Quick Check.
library;

import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/hostname_spoof.dart';
import 'package:quisby_rhinestone/features/quick_check/static_fetcher.dart';
import 'package:quisby_rhinestone/features/quick_check/url_policy.dart';

/// One indicator of the report: catalog code, severity, parameters, rendered message.
class StaticIndicator {
  const new({required this.code, required this.severity, required this.message});

  final String code;
  final String severity;
  final String message;

  Map<String, Object?> toJson() => {'code': code, 'severity': severity, 'message': message};
}

/// Only mixed-script lookalikes contribute to Quick Check's risk score.
const hostnameLookalikeCode = 'hostname_lookalike';

/// Display evidence for the input hostname or one observed redirect hop.
class QuickCheckHostnameFinding {
  const new({required this.assessment, this.redirectSequence});

  final HostnameSpoofAssessment assessment;

  /// Null identifies the scanned input. Other values match [RedirectHop.sequence].
  final int? redirectSequence;

  Map<String, Object?> toJson() => {
    'asciiDisplay': assessment.asciiDisplay,
    'unicodeDisplay': assessment.unicodeDisplay,
    'evidence': assessment.evidence.name,
    if (redirectSequence != null) 'redirectSequence': redirectSequence,
  };
}

/// Examines a normalized DNS hostname without changing its network destination.
QuickCheckHostnameFinding? inspectQuickCheckHostname(String host, {int? redirectSequence}) {
  if (host.isEmpty || _isIpLiteral(host)) {
    return null;
  }
  final assessment = assessHostname(host);
  if (assessment == null || assessment.evidence == HostnameSpoofEvidence.ascii) {
    return null;
  }
  return QuickCheckHostnameFinding(assessment: assessment, redirectSequence: redirectSequence);
}

const _severityOrder = {'high': 0, 'medium': 1, 'low': 2, 'info': 3};

String _hostOf(String? url) {
  if (url == null) {
    return '';
  }
  try {
    return Uri.parse(url).host.toLowerCase();
  } on Object {
    return '';
  }
}

/// Approximate the registrable site (last two labels), mirroring the backend heuristic.
String siteOf(String host) {
  final labels = host.split('.').where((label) => label.isNotEmpty).toList();
  return labels.length >= 2 ? labels.sublist(labels.length - 2).join('.') : host;
}

bool _isIpLiteral(String host) {
  if (host.isEmpty) {
    return false;
  }
  if (RegExp(r'^[0-9.]+$').hasMatch(host)) {
    return true;
  }
  return parseIpv6Bytes(host) != null;
}

/// Derives the statically-detectable indicators from fetch evidence.
/// Message parameters are rendered through the shared catalog templates.
List<StaticIndicator> deriveStaticIndicators({
  required String inputUrl,
  required FetchEvidence evidence,
  required IndicatorCatalog catalog,
  List<QuickCheckHostnameFinding> hostnameFindings = const [],
}) {
  final found = <StaticIndicator>[];

  void add(String code, [Map<String, String> parameters = const {}]) {
    final entry = catalog[code];
    if (entry == null) {
      return;
    }
    found.add(StaticIndicator(code: code, severity: entry.severity, message: entry.message(parameters)));
  }

  final startSite = siteOf(_hostOf(inputUrl));
  final finalHost = _hostOf(evidence.finalUrl);

  // Redirect behavior
  final hops = evidence.hops.length - 1;
  if (hops >= 1) {
    add('redirect_chain', {'hops': hops == 1 ? 'once' : '$hops times'});
    if (hops >= 2) {
      // Backend escalates severity for chains of 2+
      final index = found.indexWhere((indicator) => indicator.code == 'redirect_chain');
      if (index >= 0) {
        found[index] = StaticIndicator(code: 'redirect_chain', severity: 'medium', message: found[index].message);
      }
    }
  }
  if (finalHost.isNotEmpty && startSite.isNotEmpty && siteOf(finalHost) != startSite) {
    add('cross_site_redirect', {'final_host': finalHost});
  }
  if (_hasMetaRefresh(evidence.html)) {
    add('client_side_redirect');
  }
  if (evidence.redirectLimitReached) {
    add('excessive_redirects');
  }

  // Transport
  if (evidence.finalUrl != null && evidence.finalUrl!.startsWith('http://')) {
    add('insecure_transport');
  }
  if (evidence.tls != null && !evidence.tls!.valid) {
    add('invalid_certificate');
  }

  // Page content (static HTML only)
  final html = evidence.html;
  if (html != null) {
    if (_requestsCredentials(html)) {
      add('credential_form');
    }
    if (_requestsPayment(html)) {
      add('payment_form');
    }
    if (_requestsOneTimeCode(html)) {
      add('one_time_code_form');
    }
    if (_hasCrossOriginForm(html, finalHost)) {
      add('cross_origin_form');
    }
    if (_hasHiddenFrames(html)) {
      add('hidden_frames');
    }
  }

  if (evidence.finalStatus != null && evidence.finalStatus! >= 400) {
    add('error_status', {'status': '${evidence.finalStatus}'});
  }
  if (evidence.byteLimitReached) {
    add('analysis_truncated');
  }

  // Domain structure over the whole chain
  final chainHosts = [
    inputUrl,
    ...evidence.hops.map((hop) => hop.url),
    if (evidence.finalUrl != null) evidence.finalUrl!,
  ].map(_hostOf).where((host) => host.isNotEmpty).toSet().toList();
  if (chainHosts.any(_isIpLiteral)) {
    add('ip_address_host');
  }
  final lookalike = hostnameFindings
      .where((finding) => finding.assessment.evidence == HostnameSpoofEvidence.mixedScriptLookalike)
      .firstOrNull;
  if (lookalike != null) {
    found.add(
      StaticIndicator(
        code: hostnameLookalikeCode,
        severity: 'low',
        message: 'The hostname ${lookalike.assessment.asciiDisplay} mixes Latin and Cyrillic lookalike characters.',
      ),
    );
  }
  final deep = chainHosts.where((host) => !_isIpLiteral(host) && host.split('.').length >= 5).firstOrNull;
  if (deep != null) {
    add('deep_subdomain', {'host': deep});
  }

  found.sort((a, b) => (_severityOrder[a.severity] ?? 3).compareTo(_severityOrder[b.severity] ?? 3));
  return found;
}

/// Meta refresh is a client-side redirect that exists in the markup itself.
bool _hasMetaRefresh(String? html) {
  if (html == null) {
    return false;
  }
  return RegExp('<meta[^>]*http-equiv\\s*=\\s*["\']?refresh["\']?', caseSensitive: false).hasMatch(html);
}

final _passwordInput = RegExp('<input[^>]*type\\s*=\\s*["\']?password["\']?', caseSensitive: false);

bool _requestsCredentials(String html) => _passwordInput.hasMatch(html);

final _paymentAutocomplete = RegExp('autocomplete\\s*=\\s*["\']cc-', caseSensitive: false);
final _paymentFieldNames = RegExp(
  r'''<input[^>]*(?:name|id)\s*=\s*["'][^"']*(?:card[-_ ]?number|cardnumber|cc[-_]?num|cvc|cvv|card[-_ ]?expiry|expir)[^"']*["']''',
  caseSensitive: false,
);

bool _requestsPayment(String html) => _paymentAutocomplete.hasMatch(html) || _paymentFieldNames.hasMatch(html);

final _otpAutocomplete = RegExp('autocomplete\\s*=\\s*["\']one-time-code', caseSensitive: false);
final _otpFieldNames = RegExp(
  r'''<input[^>]*(?:name|id)\s*=\s*["'][^"']*(?:otp|one[-_ ]?time[-_ ]?code|2fa|totp|verification[-_ ]?code|auth[-_ ]?code)[^"']*["']''',
  caseSensitive: false,
);

bool _requestsOneTimeCode(String html) => _otpAutocomplete.hasMatch(html) || _otpFieldNames.hasMatch(html);

final _formActions = RegExp('<form[^>]*action\\s*=\\s*["\']([^"\']+)["\']', caseSensitive: false);

bool _hasCrossOriginForm(String html, String finalHost) {
  if (finalHost.isEmpty) {
    return false;
  }
  final finalSite = siteOf(finalHost);
  for (final match in _formActions.allMatches(html)) {
    final action = match.group(1)!;
    if (!action.startsWith('http')) {
      continue;
    }
    final actionHost = _hostOf(action);
    if (actionHost.isNotEmpty && siteOf(actionHost) != finalSite) {
      return true;
    }
  }
  return false;
}

final _iframes = RegExp('<iframe[^>]*>', caseSensitive: false);
final _zeroSize = RegExp(
  r'''(?:width\s*=\s*["']?[01]["']?[^>]*height\s*=\s*["']?[01]["']?)|(?:height\s*=\s*["']?[01]["']?[^>]*width\s*=\s*["']?[01]["']?)''',
  caseSensitive: false,
);
final _hiddenStyle = RegExp(r'(?:display\s*:\s*none|visibility\s*:\s*hidden)', caseSensitive: false);

bool _hasHiddenFrames(String html) {
  for (final match in _iframes.allMatches(html)) {
    final tag = match.group(0)!;
    if (_zeroSize.hasMatch(tag) || _hiddenStyle.hasMatch(tag)) {
      return true;
    }
  }
  return false;
}
