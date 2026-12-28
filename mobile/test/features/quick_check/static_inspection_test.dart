import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/hostname_spoof.dart';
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

/// Supplies observed evidence without sending requests to the fixture hostnames.
class ScriptedStaticFetcher extends StaticFetcher {
  new(this.evidence);

  final FetchEvidence evidence;
  String? requestedUrl;

  @override
  Future<FetchEvidence> fetch(String rawUrl) async {
    requestedUrl = rawUrl;
    return evidence;
  }

  @override
  Future<FetchEvidence> withTls(FetchEvidence evidence) async => evidence;
}

class MockIntelTransport extends Mock implements HttpClient;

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

    test('ends a still-active response at the total fetch deadline and closes its connection', () async {
      final disconnected = Completer<void>();
      Timer? chunks;
      HttpResponse? streamingResponse;
      addTearDown(() async {
        chunks?.cancel();
        await streamingResponse?.close();
      });
      testServer.routes['/slow-body'] = (request) {
        final response = streamingResponse = request.response
          ..bufferOutput = false
          ..headers.contentType = ContentType.html;
        void markDisconnected() {
          chunks?.cancel();
          if (!disconnected.isCompleted) {
            disconnected.complete();
          }
        }

        unawaited(response.done.then<void>((_) => markDisconnected(), onError: (Object _) => markDisconnected()));
        chunks = Timer.periodic(const Duration(milliseconds: 25), (_) => response.write('a'));
      };

      final fetch = StaticFetcher(
        policy: testPolicy(port),
        totalTimeout: const Duration(milliseconds: 400),
        perHopTimeout: const Duration(seconds: 5),
      );
      final evidence = await fetch.fetch(url('/slow-body')).timeout(const Duration(seconds: 2));

      expect(evidence.error, 'timeout');
      expect(evidence.hops, hasLength(1));
      expect(evidence.finalUrl, isNull);
      await disconnected.future.timeout(const Duration(seconds: 2));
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
        inspectionGap: null,
      );
      expect(assessment.level, 'high');
      expect(assessment.score, 90);
    });

    test('combination bonus applies to sensitive forms in untrusted contexts', () {
      final assessment = assessStaticRisk(
        indicators: [indicator('credential_form', 'high'), indicator('insecure_transport')],
        threatIntelChecked: true,
        inspectionGap: null,
      );
      // 25 + 10 + 15 bonus
      expect(assessment.score, 50);
      expect(assessment.level, 'suspicious');
    });

    test('distinct indicator codes score only once', () {
      final assessment = assessStaticRisk(
        indicators: [indicator('credential_form'), indicator('credential_form')],
        threatIntelChecked: true,
        inspectionGap: null,
      );
      expect(assessment.score, 25);
    });

    test('clean quick-check is capped at medium confidence', () {
      final assessment = assessStaticRisk(indicators: [], threatIntelChecked: true, inspectionGap: null);
      expect(assessment.confidence, 'medium');
      expect(assessment.level, 'no_major_indicators');
    });

    test('no evidence and low confidence is unknown, never no-major-indicators', () {
      final assessment = assessStaticRisk(indicators: [], threatIntelChecked: false, inspectionGap: 'No response.');
      expect(assessment.level, 'unknown');
      expect(assessment.score, isNull);
    });

    test('static no-indicators summary discloses the tier weakness', () {
      final assessment = assessStaticRisk(indicators: [], threatIntelChecked: true, inspectionGap: null);
      expect(assessment.summary, contains('non-browser'));
    });
  });

  group('Quick Check hostname evidence', () {
    const mixedHost = 'c\u0430t.example';
    const wholeScriptHost = '\u0441\u043e\u0440.example';
    const ordinaryIdn = 'caf\u00e9.example';
    const inputUrl = 'https://input.example/start';
    const finalUrl = 'https://destination.example/end';

    String ascii(String hostname) => assessHostname(hostname)!.asciiDisplay;

    Future<Map<String, Object?>> inspectRedirects(List<String> hosts) async {
      final fetcher = ScriptedStaticFetcher(
        FetchEvidence(
          hops: [
            const RedirectHop(sequence: 0, url: inputUrl),
            for (final (index, host) in hosts.indexed) RedirectHop(sequence: index + 1, url: 'https://$host/next'),
            RedirectHop(sequence: hosts.length + 1, url: finalUrl),
          ],
          finalUrl: finalUrl,
          finalStatus: 200,
          html: '<input type="password">',
        ),
      );
      final outcome = await QuickCheckService(fetcher: fetcher, catalog: catalog).inspect(inputUrl);
      expect(fetcher.requestedUrl, inputUrl);
      return (outcome as QuickCheckReport).report;
    }

    test('attributes a redirect-only warning to its hop but scores repeated warnings once', () async {
      final host = ascii(mixedHost);
      final baseline = await inspectRedirects(['first.example', 'second.example']);
      final single = await inspectRedirects(['first.example', host]);
      final repeated = await inspectRedirects([host, host]);
      final warning = {'asciiDisplay': host, 'unicodeDisplay': mixedHost, 'evidence': 'mixedScriptLookalike'};

      expect(single['hostnameFindings'], [
        {...warning, 'redirectSequence': 2},
      ]);
      expect(repeated['hostnameFindings'], [
        {...warning, 'redirectSequence': 1},
        {...warning, 'redirectSequence': 2},
      ]);
      expect(single['riskScore'], (baseline['riskScore']! as int) + 10);
      expect(repeated['riskScore'], single['riskScore']);
      final indicators = (repeated['indicators']! as List<Object?>).cast<Map<String, Object?>>();
      expect(indicators.where((indicator) => indicator['code'] == hostnameLookalikeCode), hasLength(1));
    });

    test('ordinary IDNs and whole-script resemblance are display evidence with zero lookalike points', () async {
      final baseline = await inspectRedirects(['first.example', 'second.example']);
      final report = await inspectRedirects([ascii(ordinaryIdn), ascii(wholeScriptHost)]);

      expect(baseline, isNot(contains('hostnameFindings')));
      expect(report['hostnameFindings'], [
        {
          'asciiDisplay': ascii(ordinaryIdn),
          'unicodeDisplay': ordinaryIdn,
          'evidence': 'internationalized',
          'redirectSequence': 1,
        },
        {
          'asciiDisplay': ascii(wholeScriptHost),
          'unicodeDisplay': wholeScriptHost,
          'evidence': 'wholeScriptLookalike',
          'redirectSequence': 2,
        },
      ]);
      expect(report['riskScore'], baseline['riskScore']);
    });

    test('Unicode in the path or query is not hostname evidence', () async {
      const url = 'https://input.example/c\u0430t?search=c\u0430t.example';
      final fetcher = ScriptedStaticFetcher(
        const FetchEvidence(
          hops: [RedirectHop(sequence: 0, url: url)],
          finalUrl: url,
          finalStatus: 200,
        ),
      );
      final outcome = await QuickCheckService(fetcher: fetcher, catalog: catalog).inspect(url);

      expect(fetcher.requestedUrl, url);
      expect((outcome as QuickCheckReport).report, isNot(contains('hostnameFindings')));
    });

    test('keeps input and redirect findings after a transport failure', () async {
      final host = ascii(mixedHost);
      final redirectHost = ascii(wholeScriptHost);
      final fetcher = ScriptedStaticFetcher(
        FetchEvidence(
          hops: [
            RedirectHop(sequence: 0, url: 'https://$host/start'),
            RedirectHop(sequence: 1, url: 'https://$redirectHost/next'),
          ],
          error: 'TimeoutException',
        ),
      );
      final outcome = await QuickCheckService(fetcher: fetcher, catalog: catalog).inspect('https://$mixedHost/start');
      final failure = outcome as QuickCheckFailure;

      expect(fetcher.requestedUrl, 'https://$host/start');
      expect(failure.kind, QuickCheckFailureKind.timeout);
      expect(failure.hostnameFindings.map((finding) => finding.toJson()), [
        {'asciiDisplay': host, 'unicodeDisplay': mixedHost, 'evidence': 'mixedScriptLookalike'},
        {
          'asciiDisplay': redirectHost,
          'unicodeDisplay': wholeScriptHost,
          'evidence': 'wholeScriptLookalike',
          'redirectSequence': 1,
        },
      ]);
    });

    test('keeps the scanned hostname finding if DNS resolution fails before a request', () async {
      String? resolvedHost;
      final fetcher = StaticFetcher(
        resolver: (host) async {
          resolvedHost = host;
          return [];
        },
        clientFactory: () {
          fail('An unresolved destination must not create an HTTP client.');
        },
      );
      final outcome = await QuickCheckService(fetcher: fetcher, catalog: catalog).inspect('https://$mixedHost/start');
      final failure = outcome as QuickCheckFailure;

      expect(resolvedHost, ascii(mixedHost));
      expect(failure.kind, QuickCheckFailureKind.offline);
      expect(failure.detail, UrlRejectionCode.destinationUnresolvable.name);
      expect(failure.hostnameFindings.single.assessment.unicodeDisplay, mixedHost);
      expect(failure.hostnameFindings.single.redirectSequence, isNull);
    });
  });

  group('Quick Check inspection coverage', () {
    const inputUrl = 'https://reference.example/';
    const hops = [RedirectHop(sequence: 0, url: inputUrl)];
    const benignHtml = '<html><title>Reference article</title><p>Example text.</p></html>';
    const clean = FetchEvidence(hops: hops, finalUrl: inputUrl, finalStatus: 200, html: benignHtml);

    test('clean HTML without optional reputation reports no major warning signs at low confidence', () async {
      final service = QuickCheckService(fetcher: ScriptedStaticFetcher(clean), catalog: catalog);

      final result = await service.inspect(inputUrl);
      final report = (result as QuickCheckReport).report;
      expect(report['riskLevel'], 'no_major_indicators');
      expect(report['riskScore'], 0);
      expect(report['confidence'], 'low');
      expect(report['summary'], contains('reputation could not be checked'));
    });

    test('clean HTML with a failed reputation lookup still reports no major warning signs', () async {
      final transport = MockIntelTransport();
      when(() => transport.postUrl(Uri.parse('https://urlhaus-api.abuse.ch/v1/host/')))
          .thenThrow(const SocketException('fixture connection failed'));
      final service = QuickCheckService(
        fetcher: ScriptedStaticFetcher(clean),
        catalog: catalog,
        urlhausAuthKey: 'fixture-only',
        urlhausClientFactory: () => transport,
      );

      final result = await service.inspect(inputUrl);
      final report = (result as QuickCheckReport).report;
      expect(report['riskLevel'], 'no_major_indicators');
      expect(report['confidence'], 'low');
      expect(report['threatIntel'], {
        'sourcesChecked': <String>[],
        'sourcesFailed': ['urlhaus'],
      });
    });

    final cases = <(FetchEvidence, String)>[
      (const FetchEvidence(hops: hops, redirectBlocked: true), 'network policy'),
      (const FetchEvidence(hops: hops, redirectLimitReached: true), 'redirect limit'),
      (const FetchEvidence(hops: hops, finalUrl: inputUrl, finalStatus: 302, html: benignHtml), 'HTTP 302'),
      (const FetchEvidence(hops: hops, finalUrl: inputUrl, finalStatus: 404, html: benignHtml), 'HTTP 404'),
      (const FetchEvidence(hops: hops, finalUrl: inputUrl, finalStatus: 204), 'no page content'),
      (const FetchEvidence(hops: hops, finalUrl: inputUrl, finalStatus: 206, html: benignHtml), 'partial response'),
      (const FetchEvidence(hops: hops, finalUrl: inputUrl, finalStatus: 200, contentType: 'application/pdf'), 'HTML'),
      (const FetchEvidence(hops: hops, finalUrl: inputUrl, finalStatus: 200, html: ' '), 'HTML'),
      (
        const FetchEvidence(hops: hops, finalUrl: inputUrl, finalStatus: 200, html: benignHtml, byteLimitReached: true),
        'size limit',
      ),
    ];
    for (final (index, (evidence, reason)) in cases.indexed) {
      test('incomplete inspection ${index + 1} explains the missing evidence ($reason)', () async {
        final transport = MockIntelTransport();
        final http = HttpClient();
        addTearDown(() => http.close(force: true));
        testServer.routes['/reputation-clean'] = (request) => htmlResponse(request, '{"query_status":"no_results"}');
        when(() => transport.postUrl(Uri.parse('https://urlhaus-api.abuse.ch/v1/host/')))
            .thenAnswer((_) => http.postUrl(Uri.parse(url('/reputation-clean'))));
        final service = QuickCheckService(
          fetcher: ScriptedStaticFetcher(evidence),
          catalog: catalog,
          urlhausAuthKey: 'fixture-only',
          urlhausClientFactory: () => transport,
        );

        final result = await service.inspect(inputUrl);
        final report = (result as QuickCheckReport).report;
        expect(report['threatIntel'], {
          'sourcesChecked': ['urlhaus'],
          'sourcesFailed': <String>[],
        });
        expect(report['riskLevel'], 'unknown');
        expect(report['riskScore'], isNull);
        expect(report['confidence'], 'low');
        expect(report['summary'], contains(reason));
      });
    }
  });

  test('optional threat intelligence times out, cancels its transport and cannot start another host', () async {
    final transport = MockIntelTransport();
    final pending = Completer<HttpClientRequest>();
    final endpoint = Uri.parse('https://urlhaus-api.abuse.ch/v1/host/');
    when(() => transport.postUrl(endpoint)).thenAnswer((_) => pending.future);
    const inputUrl = 'https://first.example/';
    const finalUrl = 'https://second.example/';
    final fetcher = ScriptedStaticFetcher(
      const FetchEvidence(
        hops: [
          RedirectHop(sequence: 0, url: inputUrl),
          RedirectHop(sequence: 1, url: finalUrl),
        ],
        finalUrl: finalUrl,
        finalStatus: 200,
      ),
    );
    var connections = 0;
    final service = QuickCheckService(
      fetcher: fetcher,
      catalog: catalog,
      urlhausAuthKey: 'fixture-only',
      urlhausTimeout: const Duration(milliseconds: 80),
      urlhausClientFactory: () {
        connections++;
        return transport;
      },
    );

    final outcome = await service.inspect(inputUrl).timeout(const Duration(seconds: 2));
    expect(outcome, isA<QuickCheckReport>());
    expect((outcome as QuickCheckReport).report['threatIntel'], {
      'sourcesChecked': <String>[],
      'sourcesFailed': ['urlhaus'],
    });
    verify(() => transport.close(force: true)).called(1);

    pending.completeError(const SocketException('fixture connection closed'));
    await Future<void>.delayed(Duration.zero);
    expect(connections, 1);
  });

  test('a later threat-intelligence timeout preserves the earlier host match', () async {
    const inputUrl = 'https://first.example/';
    const stalledUrl = 'https://second.example/';
    const skippedUrl = 'https://third.example/';
    final serverClient = HttpClient();
    addTearDown(() => serverClient.close(force: true));
    testServer.routes['/intel-response'] = (request) => htmlResponse(
      request,
      '{"query_status":"ok","urls":[{"url":"$inputUrl","threat":"fixture","url_status":"online"}]}',
    );

    final endpoint = Uri.parse('https://urlhaus-api.abuse.ch/v1/host/');
    final firstTransport = MockIntelTransport();
    when(() => firstTransport.postUrl(endpoint))
        .thenAnswer((_) => serverClient.postUrl(Uri.parse(url('/intel-response'))));
    final secondTransport = MockIntelTransport();
    final pending = Completer<HttpClientRequest>();
    when(() => secondTransport.postUrl(endpoint)).thenAnswer((_) => pending.future);
    var connections = 0;
    final transports = [firstTransport, secondTransport];
    final service = QuickCheckService(
      fetcher: ScriptedStaticFetcher(
        const FetchEvidence(
          hops: [
            RedirectHop(sequence: 0, url: inputUrl),
            RedirectHop(sequence: 1, url: stalledUrl),
            RedirectHop(sequence: 2, url: skippedUrl),
          ],
          finalUrl: skippedUrl,
          finalStatus: 200,
        ),
      ),
      catalog: catalog,
      urlhausAuthKey: 'fixture-only',
      urlhausTimeout: const Duration(milliseconds: 500),
      urlhausClientFactory: () => transports[connections++],
    );

    final outcome = await service.inspect(inputUrl).timeout(const Duration(seconds: 2));
    expect(outcome, isA<QuickCheckReport>());
    final report = (outcome as QuickCheckReport).report;
    expect(report['riskLevel'], 'high');
    expect(
      (report['indicators']! as List).whereType<Map<String, Object?>>().any((indicator) {
        return indicator['code'] == 'known_malicious_url';
      }),
      isTrue,
    );
    expect(connections, 2);
    verify(() => secondTransport.close(force: true)).called(1);

    pending.completeError(const SocketException('fixture connection closed'));
    await Future<void>.delayed(Duration.zero);
    expect(connections, 2);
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
