/// Orchestrates the on-device static quick-check (tier 1): fetch, static
/// indicators, threat intelligence, and explainable risk scoring.
/// Hostname lookalikes contribute only to the on-device tier.
///
/// The output report deliberately uses the backend's JSON shape (plus a
/// `tier` marker) so verdict caching, history, timelines, and export treat
/// both tiers uniformly.
library;

import 'dart:async';
import 'dart:io';

import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/static_fetcher.dart';
import 'package:quisby_rhinestone/features/quick_check/static_indicators.dart';
import 'package:quisby_rhinestone/features/quick_check/threat_intel.dart';
import 'package:quisby_rhinestone/features/quick_check/url_policy.dart';

/// Indicators that alone justify a high rating (mirrors backend risk_scoring).
const decisiveCodes = {'known_malicious_url', 'reputation_list_match'};
const sensitiveFormCodes = {'credential_form', 'payment_form', 'one_time_code_form'};
const untrustedContextCodes = {'insecure_transport', 'invalid_certificate', 'cross_site_redirect', 'ip_address_host'};
const combinationBonus = 15;
const highThreshold = 60;
const suspiciousThreshold = 25;

/// How the quick check ended.
sealed class QuickCheckOutcome;

/// A completed inspection with a report in the backend's JSON shape.
class QuickCheckReport extends QuickCheckOutcome {
  new(this.report);

  final Map<String, Object?> report;
}

/// The inspection could not run or could not reach the destination.
class QuickCheckFailure extends QuickCheckOutcome {
  new(this.kind, {this.detail, this.hostnameFindings = const []});

  final QuickCheckFailureKind kind;
  final String? detail;
  final List<QuickCheckHostnameFinding> hostnameFindings;
}

enum QuickCheckFailureKind {
  /// The URL itself is malformed or prohibited — shown as a refusal, not an error.
  rejected,

  /// No network path or DNS at all.
  offline,

  /// The destination did not answer in time.
  timeout,

  /// Nothing usable could be observed.
  inconclusive,
}

/// Runs one static quick-check.
class QuickCheckService {
  new({
    StaticFetcher? fetcher,
    this._urlhausAuthKey = '',
    HttpClient Function()? urlhausClientFactory,
    this._urlhausTimeout = const Duration(seconds: 8),
    this._catalog,
  }) : _fetcher = fetcher ?? StaticFetcher(),
       _urlhausClientFactory = urlhausClientFactory ?? HttpClient.new;

  final StaticFetcher _fetcher;
  final String _urlhausAuthKey;
  final HttpClient Function() _urlhausClientFactory;
  final Duration _urlhausTimeout;
  final IndicatorCatalog? _catalog;

  /// Inspects [url] statically. The initial URL policy decision is part of the
  /// outcome: a prohibited destination is reported as a refusal, never fetched.
  Future<QuickCheckOutcome> inspect(String url, {IndicatorCatalog? catalog}) async {
    final effectiveCatalog = catalog ?? _catalog;
    final NormalizedUrl input;
    try {
      input = normalizeUrl(url, _fetcher.policy);
    } on UrlPolicyException catch (error) {
      return QuickCheckFailure(QuickCheckFailureKind.rejected, detail: error.code.name);
    }

    final inputFinding = inspectQuickCheckHostname(input.host);
    final FetchEvidence evidence;
    try {
      evidence = await _fetcher.fetch(input.url);
    } on UrlPolicyException catch (error) {
      final kind = error.code == UrlRejectionCode.destinationUnresolvable
          ? QuickCheckFailureKind.offline
          : QuickCheckFailureKind.rejected;
      return QuickCheckFailure(kind, detail: error.code.name, hostnameFindings: [?inputFinding]);
    }

    final hostnameFindings = [
      ?inputFinding,
      for (final hop in evidence.hops)
        if (hop.sequence > 0)
          ?inspectQuickCheckHostname(Uri.tryParse(hop.url)?.host ?? '', redirectSequence: hop.sequence),
    ];
    final withTls = await _fetcher.withTls(evidence);

    if (withTls.error != null && withTls.finalUrl == null) {
      final kind = switch (withTls.error) {
        'SocketException' => QuickCheckFailureKind.offline,
        'TimeoutException' || 'timeout' => QuickCheckFailureKind.timeout,
        _ => QuickCheckFailureKind.inconclusive,
      };
      return QuickCheckFailure(kind, detail: withTls.error, hostnameFindings: hostnameFindings);
    }

    if (effectiveCatalog == null) {
      throw StateError('QuickCheckService requires an IndicatorCatalog');
    }
    final indicators = deriveStaticIndicators(
      inputUrl: input.url,
      evidence: withTls,
      catalog: effectiveCatalog,
      hostnameFindings: hostnameFindings,
    );

    // Threat intelligence: hostnames only, degrading honestly when unconfigured
    final chainUrls = [
      input.url,
      ...withTls.hops.map((hop) => hop.url),
      if (withTls.finalUrl != null) withTls.finalUrl!,
    ];
    final outcome = await _lookupThreatIntel(chainUrls);
    indicators
      ..addAll(_threatIntelIndicators(outcome, effectiveCatalog))
      ..sort((a, b) => _severityRank(a.severity).compareTo(_severityRank(b.severity)));

    final assessment = assessStaticRisk(
      indicators: indicators,
      threatIntelChecked: outcome.sourcesChecked.isNotEmpty,
      inspectionGap: _inspectionGap(withTls),
      catalog: effectiveCatalog,
    );

    return QuickCheckReport({
      'status': 'completed',
      'tier': 'static_quick_check',
      'staticInspection': true,
      'inputUrl': input.url,
      'finalUrl': withTls.finalUrl,
      'riskScore': assessment.score,
      'riskLevel': assessment.level,
      'confidence': assessment.confidence,
      'summary': assessment.summary,
      'redirects': [for (final hop in withTls.hops) hop.toJson()],
      if (hostnameFindings.isNotEmpty) 'hostnameFindings': [for (final finding in hostnameFindings) finding.toJson()],
      if (withTls.tls != null) 'tls': withTls.tls!.toJson(),
      'indicators': [for (final indicator in indicators) indicator.toJson()],
      'threatIntel': {'sourcesChecked': outcome.sourcesChecked, 'sourcesFailed': outcome.sourcesFailed},
      'error': null,
    });
  }

  Future<ThreatIntelOutcome> _lookupThreatIntel(List<String> urls) async {
    if (_urlhausAuthKey.isEmpty) {
      return ThreatIntelOutcome.empty;
    }
    final hosts = <String>[];
    for (final url in urls) {
      try {
        final host = Uri.parse(url).host.toLowerCase();
        if (host.isNotEmpty && !hosts.contains(host)) {
          hosts.add(host);
        }
      } on Object {
        continue;
      }
    }
    if (hosts.isEmpty) {
      return ThreatIntelOutcome.empty;
    }
    // Keep answers from hosts that responded before the aggregate deadline.
    final elapsed = Stopwatch()..start();
    final matches = <ThreatIntelMatch>[];
    var answered = false;
    for (final host in hosts) {
      final remaining = _urlhausTimeout - elapsed.elapsed;
      if (remaining <= Duration.zero) {
        break;
      }

      HttpClient? transport;
      final client = UrlhausClient(authKey: _urlhausAuthKey, clientFactory: () => transport = _urlhausClientFactory());
      try {
        matches.addAll(await client.lookup(hosts: [host], urls: urls).timeout(remaining));
        answered = true;
      } on TimeoutException {
        break;
      } on Object {
        // One unavailable host does not invalidate earlier answers.
        continue;
      } finally {
        transport?.close(force: true);
      }
    }
    return ThreatIntelOutcome(
      matches: matches,
      sourcesChecked: answered ? const ['urlhaus'] : const [],
      sourcesFailed: answered ? const [] : const ['urlhaus'],
    );
  }

  static int _severityRank(String severity) => switch (severity) {
    'high' => 0,
    'medium' => 1,
    'low' => 2,
    _ => 3,
  };
}

List<StaticIndicator> _threatIntelIndicators(ThreatIntelOutcome outcome, IndicatorCatalog catalog) {
  final found = <StaticIndicator>[];

  void add(String code, Map<String, String> parameters) {
    final entry = catalog[code];
    if (entry == null) {
      return;
    }
    found.add(StaticIndicator(code: code, severity: entry.severity, message: entry.message(parameters)));
  }

  const sourceName = 'URLhaus';
  final urlMatches = outcome.matches.where((match) => match.scope == 'url').toList();
  final hostMatches = outcome.matches.where((match) => match.scope == 'host').toList();
  if (urlMatches.isNotEmpty) {
    final active = urlMatches.any((match) => match.active);
    add(active ? 'known_malicious_url' : 'previously_reported_url', {'source': sourceName});
  } else if (hostMatches.isNotEmpty) {
    final active = hostMatches.any((match) => match.active);
    add(active ? 'host_serving_malware' : 'host_malware_history', {'source': sourceName});
  }
  return found;
}

/// The explainable rating, mirroring the backend's risk scoring.
class StaticRiskAssessment {
  const new({required this.score, required this.level, required this.confidence, required this.summary});

  final int? score;
  final String level;
  final String confidence;
  final String summary;
}

/// Why the fetch did not provide enough page content for a clean verdict.
String? _inspectionGap(FetchEvidence evidence) {
  if (evidence.redirectBlocked) {
    return 'The network policy blocked a redirect, so the final page could not be inspected.';
  }
  if (evidence.redirectLimitReached) {
    return 'The check reached its redirect limit before reaching the final page.';
  }

  final status = evidence.finalStatus;
  if (evidence.error != null || status == null || evidence.finalUrl == null) {
    return 'The destination did not return a usable response.';
  }
  if (status < 200 || status >= 300) {
    return 'The destination returned HTTP $status, so the requested page could not be inspected.';
  }
  if (status == 204 || status == 205) {
    return 'The destination returned no page content.';
  }
  if (status == 206 || status == 226 || evidence.headers.containsKey('content-range')) {
    return 'The destination returned a partial response.';
  }
  if (evidence.byteLimitReached) {
    return 'The response exceeded the size limit for static inspection.';
  }
  if (evidence.html?.trim().isNotEmpty != true) {
    return 'The destination did not return a usable HTML page.';
  }
  return null;
}

/// Deterministic scoring based on the backend's `assess_risk`, with a separate
/// hostname lookalike weight for Quick Check.
///
/// Confidence is structurally capped: the static tier never captures a
/// screenshot or behavioral evidence, and sophisticated phishing detects
/// non-browser clients. That is why a clean quick-check never reaches the
/// confidence a sandbox report can.
StaticRiskAssessment assessStaticRisk({
  required List<StaticIndicator> indicators,
  required bool threatIntelChecked,
  required String? inspectionGap,
  IndicatorCatalog? catalog,
}) {
  int weightOf(String code) => switch (code) {
    hostnameLookalikeCode => 10,
    'punycode_domain' => 0,
    _ => catalog?.weightOf(code) ?? _defaultWeights[code] ?? 0,
  };
  final codes = indicators.map((indicator) => indicator.code).toSet();
  var score = 0;
  for (final code in codes) {
    score += weightOf(code);
  }
  if (codes.any(sensitiveFormCodes.contains) && codes.any(untrustedContextCodes.contains)) {
    score += combinationBonus;
  }
  score = score > 100 ? 100 : score;

  final String level;
  if (codes.any(decisiveCodes.contains) || score >= highThreshold) {
    level = 'high';
  } else if (score >= suspiciousThreshold) {
    level = 'suspicious';
  } else {
    level = 'no_major_indicators';
  }

  // Static checks never observe behavior. Missing reputation lowers confidence,
  // while missing page evidence makes a clean verdict inconclusive.
  final confidence = threatIntelChecked && inspectionGap == null ? 'medium' : 'low';

  if (level == 'no_major_indicators' && inspectionGap != null) {
    return StaticRiskAssessment(
      score: null,
      level: 'unknown',
      confidence: confidence,
      summary: '$inspectionGap The static inspection could not collect enough evidence to assess this link.',
    );
  }

  final reasons = _reasonTexts(indicators, catalog, weightOf);
  final reputationNote = threatIntelChecked ? '' : ' The link’s reputation could not be checked.';
  final summary = switch (level) {
    'high' => 'This link shows strong warning signs: $reasons. Avoid opening it or entering any information.',
    'suspicious' =>
      'This link shows some warning signs: $reasons. Be cautious and confirm it through a '
          'channel you trust before entering any information.',
    _ =>
      'No major warning signs were found by static inspection. This is weaker evidence than a full '
          'sandbox analysis: attackers can hide their behavior from non-browser clients, and no JavaScript '
          'was run.$reputationNote Stay careful with personal information.',
  };
  return StaticRiskAssessment(score: score, level: level, confidence: confidence, summary: summary);
}

/// Fallback weights mirroring the catalog (used only when catalog weights are not injected).
const _defaultWeights = {
  'known_malicious_url': 90,
  'previously_reported_url': 15,
  'host_serving_malware': 20,
  'host_malware_history': 10,
  'reputation_list_match': 85,
  'credential_form': 25,
  'payment_form': 25,
  'one_time_code_form': 15,
  'cross_origin_form': 15,
  'executable_download_attempt': 45,
  'download_attempt': 20,
  'permission_request': 10,
  'popup_attempt': 5,
  'blocked_network_requests': 30,
  'redirect_chain': 5,
  'cross_site_redirect': 10,
  'client_side_redirect': 5,
  'excessive_redirects': 15,
  'ip_address_host': 15,
  'deep_subdomain': 5,
  'insecure_transport': 10,
  'invalid_certificate': 30,
  'hidden_frames': 5,
  'error_status': 0,
  'analysis_truncated': 0,
};

const Map<String, String> _indicatorTitles = {
  'known_malicious_url': 'listed as malicious',
  'previously_reported_url': 'previously reported link',
  'host_serving_malware': 'host currently serving malware',
  'host_malware_history': 'past malware reports for this host',
  'reputation_list_match': 'flagged by a reputation service',
  'credential_form': 'asks for a password',
  'payment_form': 'asks for payment details',
  'one_time_code_form': 'asks for a verification code',
  'cross_origin_form': 'form sends data elsewhere',
  'redirect_chain': 'redirects',
  'cross_site_redirect': 'redirects to a different site',
  'client_side_redirect': 'redirects inside the page',
  'excessive_redirects': 'too many redirects',
  'ip_address_host': 'uses a numeric address instead of a name',
  hostnameLookalikeCode: 'lookalike characters in the hostname',
  'deep_subdomain': 'unusually long address',
  'insecure_transport': 'not encrypted',
  'invalid_certificate': 'invalid certificate',
  'hidden_frames': 'hidden frames',
};

String _reasonTexts(List<StaticIndicator> indicators, IndicatorCatalog? catalog, int Function(String) weightOf) {
  final weighted =
      indicators.where((indicator) => weightOf(indicator.code) > 0).map((indicator) => indicator.code).toSet().toList()
        ..sort((a, b) {
          final weightCompare = weightOf(b).compareTo(weightOf(a));
          return weightCompare != 0 ? weightCompare : a.compareTo(b);
        });
  final titles = [
    for (final code in weighted.take(3))
      catalog?[code]?.title.toLowerCase() ?? _indicatorTitles[code] ?? code.replaceAll('_', ' '),
  ];
  if (titles.length <= 1) {
    return titles.join();
  }
  return '${titles.sublist(0, titles.length - 1).join(', ')} and ${titles.last}';
}
