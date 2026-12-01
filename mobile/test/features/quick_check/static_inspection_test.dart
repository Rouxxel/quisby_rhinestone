import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';
import 'package:quisby_rhinestone/features/quick_check/static_fetcher.dart';
import 'package:quisby_rhinestone/features/quick_check/static_indicators.dart';
import 'package:quisby_rhinestone/features/quick_check/url_policy.dart';

/// Serves scripted responses on localhost for fetcher and service tests.
class TestServer {
  late HttpServer server;
  final Map<String, void Function(HttpRequest)> routes = {};

  Future<int> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      final handler = routes[request.uri.path];
      if (handler != null) {
        handler(request);
      } else {
        request.response.statusCode = 404;
        unawaited(request.response.close());
      }
    });
    return server.port;
  }

  Future<void> stop() => server.close(force: true);
}

void htmlResponse(HttpRequest request, String html, {int status = 200}) {
  request.response
    ..statusCode = status
    ..headers.contentType = ContentType.html
    ..write(html);
  unawaited(request.response.close());
}

void redirect(HttpRequest request, String location) {
  request.response
    ..statusCode = 302
    ..headers.set('location', location);
  unawaited(request.response.close());
}

DestinationPolicy testPolicy(int port) => DestinationPolicy(
  blockedNetworks: const [],
  allowedPorts: {80, 443, port},
  requireDottedHostname: false,
  blockedHostnames: const {},
  blockedHostnameSuffixes: const {},
);

void main() {
  late TestServer testServer;
  late int port;
  late IndicatorCatalog catalog;

  setUpAll(() async {
    // No TestWidgetsFlutterBinding here: it would replace HttpClient with a
    // mock that fails every request, and these tests need real loopback HTTP.
    // The catalog is loaded from the file directly rather than rootBundle.
    catalog = IndicatorCatalog.fromJson(await File('assets/catalog/indicator_catalog.json').readAsString());
    testServer = TestServer();
    port = await testServer.start();
  });

  tearDownAll(() async {
    await testServer.stop();
  });

  String url(String path) => 'http://127.0.0.1:$port$path';

  StaticFetcher fetcher() => StaticFetcher(policy: testPolicy(port));

  group('StaticFetcher', () {
    test('follows a redirect chain and records every hop', () async {
      testServer.routes['/start'] = (request) => redirect(request, '/middle');
      testServer.routes['/middle'] = (request) => redirect(request, '/end');
      testServer.routes['/end'] = (request) => htmlResponse(request, '<html><title>ok</title></html>');

      final evidence = await fetcher().fetch(url('/start'));
      expect(evidence.hops, hasLength(3));
      expect(evidence.finalUrl, url('/end'));
      expect(evidence.finalStatus, 200);
      expect(evidence.html, contains('<title>ok</title>'));
      expect(evidence.redirectBlocked, isFalse);
    });

    test('resolves relative redirects', () async {
      testServer.routes['/rel'] = (request) => redirect(request, '../up');
      testServer.routes['/up'] = (request) => htmlResponse(request, 'done');
      final evidence = await fetcher().fetch(url('/rel'));
      expect(evidence.finalUrl, url('/up'));
    });

    test('stops at the redirect limit', () async {
      for (var i = 0; i < 12; i++) {
        final current = i;
        testServer.routes['/loop$current'] = (request) => redirect(request, '/loop${current + 1}');
      }
      final limited = StaticFetcher(policy: testPolicy(port), maxHops: 4);
      final evidence = await limited.fetch(url('/loop0'));
      expect(evidence.redirectLimitReached, isTrue);
      expect(evidence.hops.length, lessThanOrEqualTo(4));
    });

    test('refuses to follow a redirect into a blocked destination', () async {
      testServer.routes['/evil'] = (request) => redirect(request, 'http://169.254.169.254/latest/meta-data');
      // The full default blocked list minus loopback, so the test server itself
      // is reachable but the link-local metadata address is still prohibited
      final withoutLoopback = DestinationPolicy.defaultBlockedNetworks
          .where((network) => !(network.isV4 && network.v4Network == 0x7F000000))
          .toList();
      final strictPolicy = DestinationPolicy(
        allowedPorts: {80, 443, port},
        requireDottedHostname: false,
        blockedNetworks: withoutLoopback,
      );
      final evidence = await StaticFetcher(policy: strictPolicy).fetch(url('/evil'));
      expect(evidence.redirectBlocked, isTrue);
      expect(evidence.finalUrl, isNull);
    });

    test('the initial URL is validated before any connection', () async {
      final strict = StaticFetcher();
      expect(() => strict.fetch('http://192.168.1.1/admin'), throwsA(isA<UrlPolicyException>()));
    });

    test('caps the body size and flags truncation', () async {
      testServer.routes['/big'] = (request) => htmlResponse(request, 'x' * 100000);
      final smallCap = StaticFetcher(policy: testPolicy(port), maxBytes: 4096);
      final evidence = await smallCap.fetch(url('/big'));
      expect(evidence.byteLimitReached, isTrue);
      expect(evidence.html!.length, lessThanOrEqualTo(4096));
    });

    test('does not read non-html bodies', () async {
      testServer.routes['/binary'] = (request) {
        request.response
          ..headers.contentType = ContentType.binary
          ..add(List.filled(100, 7));
        unawaited(request.response.close());
      };
      final evidence = await fetcher().fetch(url('/binary'));
      expect(evidence.html, isNull);
    });

    test('captures transport failure honestly', () async {
      final closedServerPort = port + 1; // nothing listens here in the test environment
      final evidence = await StaticFetcher(policy: testPolicy(closedServerPort))
          .fetch('http://127.0.0.1:$closedServerPort/');
      expect(evidence.error, isNotNull);
      expect(evidence.finalUrl, isNull);
    });
  });

  group('static indicators', () {
    FetchEvidence evidenceFor(String html, {String? finalUrl, int status = 200, List<RedirectHop>? hops}) =>
        FetchEvidence(
          hops: hops ?? [RedirectHop(sequence: 0, url: finalUrl ?? url('/page'))],
          finalUrl: finalUrl ?? url('/page'),
          finalStatus: status,
          html: html,
        );

    List<String> codesFor(FetchEvidence evidence) => deriveStaticIndicators(
      inputUrl: url('/page'),
      evidence: evidence,
      catalog: catalog,
    ).map((indicator) => indicator.code).toList();

    test('detects credential forms', () {
      final codes = codesFor(evidenceFor('<form><input type="password" name="pw"></form>'));
      expect(codes, contains('credential_form'));
    });

    test('detects payment fields by autocomplete and by name', () {
      expect(codesFor(evidenceFor('<input autocomplete="cc-number">')), contains('payment_form'));
      expect(codesFor(evidenceFor('<input name="cardNumber">')), contains('payment_form'));
      expect(codesFor(evidenceFor('<input id="cvc">')), contains('payment_form'));
    });

    test('detects one-time-code fields', () {
      expect(codesFor(evidenceFor('<input autocomplete="one-time-code">')), contains('one_time_code_form'));
      expect(codesFor(evidenceFor('<input name="otp">')), contains('one_time_code_form'));
    });

    test('detects cross-origin form actions', () {
      final codes = codesFor(evidenceFor('<form action="https://evil-collector.example.com/harvest">'));
      expect(codes, contains('cross_origin_form'));
    });

    test('ignores same-site form actions', () {
      final codes = codesFor(evidenceFor('<form action="/login">'));
      expect(codes, isNot(contains('cross_origin_form')));
    });

    test('detects hidden frames', () {
      expect(codesFor(evidenceFor('<iframe width="0" height="0" src="x">')), contains('hidden_frames'));
      expect(codesFor(evidenceFor('<iframe style="display:none" src="x">')), contains('hidden_frames'));
      expect(codesFor(evidenceFor('<iframe width="600" height="400" src="x">')), isNot(contains('hidden_frames')));
    });

    test('detects meta refresh as client-side redirect', () {
      final codes = codesFor(evidenceFor('<meta http-equiv="refresh" content="0;url=https://x.example.com">'));
      expect(codes, contains('client_side_redirect'));
    });

    test('redirect chain severity escalates with length', () {
      final oneHop = [RedirectHop(sequence: 0, url: url('/a')), RedirectHop(sequence: 1, url: url('/b'))];
      final threeHops = [
        RedirectHop(sequence: 0, url: url('/a')),
        RedirectHop(sequence: 1, url: url('/b')),
        RedirectHop(sequence: 2, url: url('/c')),
        RedirectHop(sequence: 3, url: url('/d')),
      ];
      final single = deriveStaticIndicators(
        inputUrl: url('/a'),
        evidence: evidenceFor('', hops: oneHop, finalUrl: url('/b')),
        catalog: catalog,
      ).firstWhere((indicator) => indicator.code == 'redirect_chain');
      final triple = deriveStaticIndicators(
        inputUrl: url('/a'),
        evidence: evidenceFor('', hops: threeHops, finalUrl: url('/d')),
        catalog: catalog,
      ).firstWhere((indicator) => indicator.code == 'redirect_chain');
      expect(single.severity, 'low');
      expect(triple.severity, 'medium');
    });

    test('cross-site redirect fires when the final site differs', () {
      const evidence = FetchEvidence(
        hops: [
          RedirectHop(sequence: 0, url: 'http://shady.example.com/a'),
          RedirectHop(sequence: 1, url: 'http://totally-other.example.net/b'),
        ],
        finalUrl: 'http://totally-other.example.net/b',
        finalStatus: 200,
        html: '',
      );
      final codes = deriveStaticIndicators(
        inputUrl: 'http://shady.example.com/a',
        evidence: evidence,
        catalog: catalog,
      ).map((indicator) => indicator.code);
      expect(codes, contains('cross_site_redirect'));
    });

    test('insecure transport fires for plain http finals', () {
      expect(codesFor(evidenceFor('')), contains('insecure_transport'));
    });

    test('error status fires for 4xx and 5xx', () {
      expect(codesFor(evidenceFor('', status: 404)), contains('error_status'));
    });

    test('messages render through the catalog templates', () {
      final indicators = deriveStaticIndicators(
        inputUrl: url('/page'),
        evidence: evidenceFor('<input type="password">'),
        catalog: catalog,
      );
      final credential = indicators.firstWhere((indicator) => indicator.code == 'credential_form');
      expect(credential.message, contains('password'));
      expect(credential.message, isNot(contains('{')));
    });
  });

  group('risk scoring parity', () {
    StaticIndicator indicator(String code, [String severity = 'low']) =>
        StaticIndicator(code: code, severity: severity, message: '');

    test('decisive threat-intel codes are always high', () {
      final assessment = assessStaticRisk(
        indicators: [indicator('known_malicious_url', 'high')],
        threatIntelChecked: true,
        pageLoaded: true,
      );
      expect(assessment.level, 'high');
      expect(assessment.score, 90);
    });

    test('combination bonus applies to sensitive forms in untrusted contexts', () {
      final assessment = assessStaticRisk(
        indicators: [indicator('credential_form', 'high'), indicator('insecure_transport')],
        threatIntelChecked: true,
        pageLoaded: true,
      );
      // 25 + 10 + 15 bonus
      expect(assessment.score, 50);
      expect(assessment.level, 'suspicious');
    });

    test('distinct indicator codes score only once', () {
      final assessment = assessStaticRisk(
        indicators: [indicator('credential_form'), indicator('credential_form')],
        threatIntelChecked: true,
        pageLoaded: true,
      );
      expect(assessment.score, 25);
    });

    test('clean quick-check is capped at medium confidence', () {
      final assessment = assessStaticRisk(indicators: [], threatIntelChecked: true, pageLoaded: true);
      expect(assessment.confidence, 'medium');
      expect(assessment.level, 'no_major_indicators');
    });

    test('no evidence and low confidence is unknown, never no-major-indicators', () {
      final assessment = assessStaticRisk(indicators: [], threatIntelChecked: false, pageLoaded: false);
      expect(assessment.level, 'unknown');
      expect(assessment.score, isNull);
    });

    test('static no-indicators summary discloses the tier weakness', () {
      final assessment = assessStaticRisk(indicators: [], threatIntelChecked: true, pageLoaded: true);
      expect(assessment.summary, contains('non-browser'));
    });
  });

  group('service integration over a live local server', () {
    test('produces a backend-shaped report', () async {
      testServer.routes['/phish'] = (request) => htmlResponse(
        request,
        '<html><head><title>Sign in</title></head><body><form action="https://harvest.example.net/collect"><input type="password" name="password"></form></body></html>',
      );
      final service = QuickCheckService(
        fetcher: StaticFetcher(policy: testPolicy(port)),
        catalog: catalog,
      );
      final outcome = await service.inspect(url('/phish'));
      expect(outcome, isA<QuickCheckReport>());
      final report = (outcome as QuickCheckReport).report;
      expect(report['tier'], 'static_quick_check');
      expect(report['staticInspection'], isTrue);
      expect(report['status'], 'completed');
      expect(report['riskLevel'], isIn(['high', 'suspicious']));
      final codes = [for (final i in report['indicators']! as List) (i as Map)['code']];
      expect(codes, containsAll(['credential_form', 'cross_origin_form', 'insecure_transport']));
      // Verdict integration relies on this exact key
      expect(report['riskLevel'], isA<String>());
    });

    test('policy-prohibited destinations are refused, never fetched', () async {
      final service = QuickCheckService(catalog: catalog);
      final outcome = await service.inspect('http://192.168.0.1/router');
      expect(outcome, isA<QuickCheckFailure>());
      expect((outcome as QuickCheckFailure).kind, QuickCheckFailureKind.rejected);
    });

    test('unreachable destinations fail honestly as offline', () async {
      final service = QuickCheckService(
        fetcher: StaticFetcher(policy: testPolicy(port + 1)),
        catalog: catalog,
      );
      final outcome = await service.inspect('http://127.0.0.1:${port + 1}/nothing');
      expect(outcome, isA<QuickCheckFailure>());
      expect((outcome as QuickCheckFailure).kind, QuickCheckFailureKind.offline);
    });
  });
}
