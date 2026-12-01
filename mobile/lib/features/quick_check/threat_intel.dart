/// Threat-intelligence lookups from the device, mirroring the backend's
/// privacy shape: only **hostnames** are sent to URLhaus; exact-link matches
/// are determined locally by comparing against the malware URLs URLhaus
/// returns for each host, so paths and query strings (which may contain
/// personal tokens) never leave the device.
library;

import 'dart:convert';
import 'dart:io';

/// One threat-intel match, mirroring the backend model.
class ThreatIntelMatch {
  const new({required this.source, required this.type, required this.scope, required this.active});

  final String source;
  final String type;

  /// `url` for exact-link matches, `host` for host-level reports.
  final String scope;
  final bool active;
}

/// Outcome of the threat-intel stage: matches plus which sources answered.
class ThreatIntelOutcome {
  const new({required this.matches, required this.sourcesChecked, required this.sourcesFailed});

  final List<ThreatIntelMatch> matches;
  final List<String> sourcesChecked;
  final List<String> sourcesFailed;

  static const empty = ThreatIntelOutcome(matches: [], sourcesChecked: [], sourcesFailed: []);
}

/// Normalizes a URL for local equality checks (lowercase scheme/host, no fragment).
String comparableUrl(String url) {
  try {
    final uri = Uri.parse(url.trim());
    final path = uri.path.isEmpty ? '/' : uri.path;
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}${uri.hasPort ? ':${uri.port}' : ''}$path'
        '${uri.hasQuery ? '?${uri.query}' : ''}';
  } on Object {
    return url.trim();
  }
}

/// abuse.ch URLhaus host lookups, using the user's own key stored on the device.
class UrlhausClient {
  new({required this.authKey, this.apiUrl = 'https://urlhaus-api.abuse.ch/v1', HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory ?? HttpClient.new;

  final String authKey;
  final String apiUrl;
  final HttpClient Function() _clientFactory;

  static const userAgent = 'quisby-rhinestone-quickcheck/1.0';
  static const timeout = Duration(seconds: 8);

  /// Looks up each host; returns matches for the exact URLs in [urls].
  /// Throws [StateError] when the provider cannot answer usefully.
  Future<List<ThreatIntelMatch>> lookup({required List<String> hosts, required List<String> urls}) async {
    if (authKey.isEmpty) {
      throw StateError('URLhaus Auth-Key is not configured');
    }
    final wanted = urls.map(comparableUrl).toSet();
    final matches = <ThreatIntelMatch>[];
    var answered = false;
    Object? lastError;
    for (final host in hosts.toSet()) {
      try {
        matches.addAll(await _queryHost(host, wanted));
        answered = true;
      } on Object catch (error) {
        lastError = error;
      }
    }
    if (!answered && lastError != null) {
      throw StateError('URLhaus unreachable: $lastError');
    }
    return matches;
  }

  Future<List<ThreatIntelMatch>> _queryHost(String host, Set<String> wanted) async {
    final client = _clientFactory();
    try {
      final request = await client.postUrl(Uri.parse('$apiUrl/host/')).timeout(timeout);
      request.headers.set('Auth-Key', authKey);
      request.headers.set('User-Agent', userAgent);
      request.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
      request.write('host=${Uri.encodeQueryComponent(host)}');
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join().timeout(timeout);
      if (response.statusCode != 200) {
        throw StateError('URLhaus answered HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw StateError('URLhaus sent a malformed answer');
      }
      final status = decoded['query_status'];
      if (status != 'ok') {
        return const [];
      }
      final entries = decoded['urls'];
      if (entries is! List) {
        return const [];
      }
      final matches = <ThreatIntelMatch>[];
      var hostReports = 0;
      for (final entry in entries) {
        if (entry is! Map) {
          continue;
        }
        hostReports++;
        final url = entry['url']?.toString() ?? '';
        if (wanted.contains(comparableUrl(url))) {
          matches.add(
            ThreatIntelMatch(
              source: 'urlhaus',
              type: entry['threat']?.toString() ?? 'malware_download',
              scope: 'url',
              active: entry['url_status'] == 'online',
            ),
          );
        }
      }
      if (matches.isEmpty && hostReports > 0) {
        // Host-level history: active only when any report is currently online.
        final anyOnline = entries.any((entry) => entry is Map && entry['url_status'] == 'online');
        matches.add(ThreatIntelMatch(source: 'urlhaus', type: 'malware_download', scope: 'host', active: anyOnline));
      }
      return matches;
    } finally {
      client.close();
    }
  }
}
