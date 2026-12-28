/// Static fetcher: follows the redirect chain with a plain HTTP client and
/// captures the evidence a non-executing inspection can see. No JavaScript
/// ever runs, no HTML is ever rendered, no subresources are ever fetched.
///
/// The destination policy is re-validated before every connection, including
/// each redirect hop: the quick check must never become a LAN probe.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quisby_rhinestone/features/quick_check/url_policy.dart';

/// One hop of the redirect chain, mirroring the backend report shape.
class RedirectHop {
  const new({required this.sequence, required this.url, this.statusCode});

  final int sequence;
  final String url;
  final int? statusCode;

  Map<String, Object?> toJson() => {'sequence': sequence, 'url': url, 'statusCode': statusCode};
}

/// TLS evidence for the final destination (only meaningful for https).
class TlsEvidence {
  const new({required this.valid, this.subject, this.issuer, this.notBefore, this.notAfter});

  final bool valid;
  final String? subject;
  final String? issuer;
  final DateTime? notBefore;
  final DateTime? notAfter;

  Map<String, Object?> toJson() => {
    'valid': valid,
    if (subject != null) 'subject': subject,
    if (issuer != null) 'issuer': issuer,
    if (notAfter != null) 'expiresAt': notAfter!.toUtc().toIso8601String(),
  };
}

/// What the static inspection observed.
class FetchEvidence {
  const new({
    required this.hops,
    this.finalUrl,
    this.finalStatus,
    this.contentType,
    this.html,
    this.headers = const {},
    this.cookies = const [],
    this.tls,
    this.byteLimitReached = false,
    this.redirectLimitReached = false,
    this.redirectBlocked = false,
    this.error,
  });

  /// Every URL visited, starting with the submitted one.
  final List<RedirectHop> hops;
  final String? finalUrl;
  final int? finalStatus;
  final String? contentType;

  /// The final page's HTML body, capped at [StaticFetcher.maxBytes]; never rendered.
  final String? html;

  /// Selected response headers of the final response, lowercased names.
  final Map<String, String> headers;

  /// Raw `set-cookie` header values of the final response.
  final List<String> cookies;
  final TlsEvidence? tls;
  final bool byteLimitReached;
  final bool redirectLimitReached;

  /// A redirect hop pointed at a prohibited destination and was not followed.
  final bool redirectBlocked;

  /// Transport-level failure description, when the page could not be fetched at all.
  final String? error;

  bool get pageLoaded => html != null || (finalStatus != null && finalStatus! < 400 && error == null);
}

/// Certificate probe result, separated so tests can inject it.
class TlsProbeResult {
  const new(this.evidence);

  final TlsEvidence? evidence;
}

/// Fetches a URL statically: headers and the HTML body only, with strict limits.
class StaticFetcher {
  new({
    this.policy = const DestinationPolicy(),
    HttpClient Function()? clientFactory,
    this._resolver,
    Future<TlsEvidence?> Function(String host, int port)? tlsProber,
    this.maxHops = 10,
    this.maxBytes = 768 * 1024,
    this.perHopTimeout = const Duration(seconds: 10),
    this.totalTimeout = const Duration(seconds: 45),
  }) : _clientFactory = clientFactory ?? HttpClient.new,
       _tlsProber = tlsProber ?? probeTlsCertificate;

  final DestinationPolicy policy;
  final HttpClient Function() _clientFactory;
  final Future<List<InternetAddress>> Function(String host)? _resolver;
  final Future<TlsEvidence?> Function(String host, int port) _tlsProber;
  final int maxHops;
  final int maxBytes;
  final Duration perHopTimeout;

  /// Absolute budget across DNS, redirects, headers and response bodies.
  final Duration totalTimeout;

  static const userAgent = 'quisby-rhinestone-quickcheck/1.0';
  static const tlsProbeTimeout = Duration(seconds: 8);

  /// Follows [rawUrl] and returns what was observed. Policy rejections of the
  /// initial URL throw [UrlPolicyException]; failures mid-chain are captured
  /// in the evidence instead, because partial evidence is still evidence.
  Future<FetchEvidence> fetch(String rawUrl) async {
    final elapsed = Stopwatch()..start();
    var current = normalizeUrl(rawUrl, policy);
    final hops = <RedirectHop>[];
    var redirectLimitReached = false;
    var redirectBlocked = false;

    for (var hopIndex = 0; ; hopIndex++) {
      hops.add(RedirectHop(sequence: hopIndex, url: current.url));
      HttpClient? client;
      StreamIterator<List<int>>? body;
      try {
        // Every hop is validated against the destination policy before connecting.
        final lookupBudget = _remaining(elapsed);
        await checkDestination(current, policy: policy, resolver: _resolver).timeout(lookupBudget);

        final connectionBudget = _remaining(elapsed, cap: perHopTimeout);
        client = _clientFactory()
          ..userAgent = userAgent
          // Bad certificates are accepted for evidence gathering: nothing is ever
          // rendered or executed, and an invalid certificate is itself evidence.
          // Validity is established independently by the TLS probe.
          ..badCertificateCallback = (cert, host, port) => true;
        final request = await client.openUrl('GET', Uri.parse(current.url)).timeout(connectionBudget);
        request
          ..followRedirects = false
          ..maxRedirects = 0;
        final headerBudget = _remaining(elapsed, cap: perHopTimeout);
        final response = await request.close().timeout(headerBudget);

        final status = response.statusCode;
        final headers = <String, String>{};
        final cookies = <String>[];
        response.headers.forEach((name, values) {
          final lower = name.toLowerCase();
          headers[lower] = values.join(', ');
          if (lower == 'set-cookie') {
            cookies.addAll(values);
          }
        });

        if (_isRedirect(status) && response.headers.value('location') != null) {
          if (hopIndex + 1 >= maxHops) {
            redirectLimitReached = true;
            return _finish(
              hops,
              null,
              null,
              headers,
              cookies,
              null,
              false,
              redirectLimitReached,
              redirectBlocked,
              null,
            );
          }
          final location = response.headers.value('location')!;
          final resolved = Uri.parse(current.url).resolve(location).toString();
          final NormalizedUrl next;
          try {
            next = normalizeUrl(resolved, policy);
            final redirectBudget = _remaining(elapsed);
            await checkDestination(next, policy: policy, resolver: _resolver).timeout(redirectBudget);
          } on UrlPolicyException {
            redirectBlocked = true;
            return _finish(
              hops,
              null,
              null,
              headers,
              cookies,
              null,
              false,
              redirectLimitReached,
              redirectBlocked,
              null,
            );
          }
          current = next;
          continue;
        }

        // Final response: read the body up to the cap
        final isHtml = response.headers.contentType?.mimeType.toLowerCase() == 'text/html';
        String? html;
        var byteLimitReached = false;
        final buffer = BytesBuilder();
        body = StreamIterator(response);
        while (true) {
          final chunkBudget = _remaining(elapsed, cap: perHopTimeout);
          if (!await body.moveNext().timeout(chunkBudget)) {
            break;
          }
          buffer.add(body.current);
          if (buffer.length > maxBytes) {
            byteLimitReached = true;
            break;
          }
        }
        if (buffer.isNotEmpty && isHtml) {
          final bytes = buffer.takeBytes();
          final capped = bytes.length > maxBytes ? bytes.sublist(0, maxBytes) : bytes;
          html = utf8.decode(capped, allowMalformed: true);
        }
        return _finish(
          hops,
          current,
          status,
          headers,
          cookies,
          html,
          byteLimitReached,
          redirectLimitReached,
          redirectBlocked,
          null,
        );
      } on TimeoutException {
        return FetchEvidence(hops: hops, error: 'timeout');
      } on UrlPolicyException {
        rethrow;
      } on Object catch (error) {
        return FetchEvidence(hops: hops, error: error.runtimeType.toString());
      } finally {
        client?.close(force: true);
        if (body != null) {
          await body.cancel();
        }
      }
    }
  }

  Duration _remaining(Stopwatch elapsed, {Duration? cap}) {
    final remaining = totalTimeout - elapsed.elapsed;
    if (remaining <= Duration.zero) {
      throw TimeoutException('Quick Check fetch deadline expired');
    }
    return cap != null && cap < remaining ? cap : remaining;
  }

  FetchEvidence _finish(
    List<RedirectHop> hops,
    NormalizedUrl? finalUrl,
    int? status,
    Map<String, String> headers,
    List<String> cookies,
    String? html,
    bool byteLimitReached,
    bool redirectLimitReached,
    bool redirectBlocked,
    String? error,
  ) {
    return FetchEvidence(
      hops: hops,
      finalUrl: finalUrl?.url,
      finalStatus: status,
      contentType: headers['content-type'],
      html: html,
      headers: headers,
      cookies: cookies,
      byteLimitReached: byteLimitReached,
      redirectLimitReached: redirectLimitReached,
      redirectBlocked: redirectBlocked,
      error: error,
    );
  }

  static bool _isRedirect(int status) => switch (status) {
    301 || 302 || 303 || 307 || 308 => true,
    _ => false,
  };

  /// Attaches TLS evidence for https destinations.
  Future<FetchEvidence> withTls(FetchEvidence evidence) async {
    final finalUrl = evidence.finalUrl;
    if (finalUrl == null || !finalUrl.startsWith('https://')) {
      return evidence;
    }
    final normalized = normalizeUrl(finalUrl, policy);
    final tls = await _tlsProber(normalized.host, normalized.port).timeout(tlsProbeTimeout, onTimeout: () => null);
    return FetchEvidence(
      hops: evidence.hops,
      finalUrl: evidence.finalUrl,
      finalStatus: evidence.finalStatus,
      contentType: evidence.contentType,
      html: evidence.html,
      headers: evidence.headers,
      cookies: evidence.cookies,
      tls: tls,
      byteLimitReached: evidence.byteLimitReached,
      redirectLimitReached: evidence.redirectLimitReached,
      redirectBlocked: evidence.redirectBlocked,
      error: evidence.error,
    );
  }
}

/// Probes the TLS certificate of a host: validity is what the platform verifier
/// decides (the bad-certificate callback only fires when verification fails),
/// while the certificate details are still captured for the report.
Future<TlsEvidence?> probeTlsCertificate(
  String host,
  int port, {
  Duration timeout = StaticFetcher.tlsProbeTimeout,
}) async {
  var verificationFailed = false;
  X509Certificate? certificate;
  SecureSocket? socket;
  try {
    socket = await SecureSocket.connect(
      host,
      port,
      timeout: timeout,
      onBadCertificate: (cert) {
        verificationFailed = true;
        certificate = cert;
        // Accept for evidence gathering only; nothing is ever sent or rendered.
        return true;
      },
    );
    certificate ??= socket.peerCertificate;
  } on Object {
    return null;
  } finally {
    socket?.destroy();
  }
  final cert = certificate;
  if (cert == null) {
    return null;
  }
  final expired = cert.endValidity.isBefore(DateTime.now());
  final notYetValid = cert.startValidity.isAfter(DateTime.now());
  return TlsEvidence(
    valid: !verificationFailed && !expired && !notYetValid,
    subject: cert.subject,
    issuer: cert.issuer,
    notBefore: cert.startValidity,
    notAfter: cert.endValidity,
  );
}
