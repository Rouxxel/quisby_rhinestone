import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_api_client.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_models.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_transport.dart';

final Uri base = Uri.parse('https://api.quisby.test');
const id = '3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b';

http.Response jsonResponse(Object body, int status, {Map<String, String> headers = const {}}) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

AnalysisApiClient client(MockClientHandler handler) => AnalysisApiClient(baseUrl: base, client: MockClient(handler));

Map<String, Object?> statusBody(String status, [Map<String, Object?> extra = const {}]) => {
  'analysisId': id,
  'status': status,
  'inputUrl': 'https://short.test/x',
  'createdAt': '2026-11-30T12:00:00Z',
  'expiresAt': '2026-11-30T12:30:00Z',
  ...extra,
};

TypeMatcher<AnalysisApiException> apiError(AnalysisErrorKind kind, {String? code}) =>
    isA<AnalysisApiException>().having((e) => e.kind, 'kind', kind).having((e) => e.code, 'code', code ?? anything);

void main() {
  group('submit', () {
    test('sends only the URL as JSON and parses 202', () async {
      late http.Request sent;
      final submission = await client((request) async {
        sent = request;
        return jsonResponse({
          'analysisId': id,
          'status': 'queued',
          'expiresAt': '2026-11-30T12:30:00Z',
          'extra': 1,
        }, 202);
      }).submit('https://short.test/x');
      expect(sent.method, 'POST');
      expect(sent.url.toString(), 'https://api.quisby.test/api/v1/analyses');
      expect(jsonDecode(sent.body), {'url': 'https://short.test/x'});
      expect(sent.headers['content-type'], startsWith('application/json'));
      expect((submission.analysisId, submission.status), (id, AnalysisStatus.queued));
      expect(submission.expiresAt, DateTime.utc(2026, 11, 30, 12, 30));
    });

    final errors = <int, (String, AnalysisErrorKind)>{
      400: ('invalid_url', AnalysisErrorKind.rejected),
      403: ('destination_policy_blocked', AnalysisErrorKind.rejected),
      413: ('request_too_large', AnalysisErrorKind.rejected),
      422: ('invalid_request', AnalysisErrorKind.rejected),
      429: ('rate_limit_exceeded', AnalysisErrorKind.rateLimited),
      500: ('internal_error', AnalysisErrorKind.unavailable),
      503: ('queue_unavailable', AnalysisErrorKind.unavailable),
    };
    for (final MapEntry(key: status, value: (code, kind)) in errors.entries) {
      test('$status $code -> ${kind.name}', () {
        expect(
          client((_) async => jsonResponse({'detail': 'x', 'code': code}, status)).submit('https://a.test'),
          throwsA(apiError(kind, code: code).having((e) => e.statusCode, 'status', status)),
        );
      });
    }

    for (final code in [
      'unsupported_url_scheme',
      'url_too_long',
      'url_credentials_not_allowed',
      'destination_unresolvable',
    ]) {
      test('400 $code keeps its code', () {
        expect(
          client((_) async => jsonResponse({'detail': 'x', 'code': code}, 400)).submit('https://a.test'),
          throwsA(apiError(AnalysisErrorKind.rejected, code: code)),
        );
      });
    }

    test('429 exposes Retry-After', () {
      expect(
        client((_) async => jsonResponse({'code': 'rate_limit_exceeded'}, 429, headers: {'retry-after': '7'}))
            .submit('x'),
        throwsA(isA<AnalysisApiException>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 7))),
      );
    });

    test('non-JSON error bodies still produce typed errors', () {
      expect(
        client((_) async => http.Response('<html>bad gateway</html>', 502)).submit('x'),
        throwsA(apiError(AnalysisErrorKind.unavailable)),
      );
    });

    test('invalid success bodies are rejected', () async {
      for (final body in ['not json', '[1,2]', '{"status":"queued"}', '{"analysisId":""}']) {
        await expectLater(
          client((_) async => http.Response(body, 202)).submit('x'),
          throwsA(apiError(AnalysisErrorKind.invalidResponse)),
          reason: body,
        );
      }
    });

    test('network problems map to offline and timeout', () async {
      await expectLater(
        client((_) async => throw const SocketException('down')).submit('x'),
        throwsA(apiError(AnalysisErrorKind.offline)),
      );
      await expectLater(
        client((_) async => throw http.ClientException('reset')).submit('x'),
        throwsA(apiError(AnalysisErrorKind.offline)),
      );
      final slow = AnalysisApiClient(
        baseUrl: base,
        timeout: const Duration(milliseconds: 20),
        client: MockClient((_) => Completer<http.Response>().future),
      );
      await expectLater(slow.submit('x'), throwsA(apiError(AnalysisErrorKind.timeout)));
    });
  });

  group('status', () {
    for (final status in ['queued', 'running', 'completed', 'failed', 'expired', 'rejected']) {
      test('parses $status', () async {
        final snapshot = await client((request) async {
          expect(request.url.path, '/api/v1/analyses/$id');
          return jsonResponse(statusBody(status), 200);
        }).status(id);
        expect(snapshot.status.name, status);
      });
    }

    test('completed report fields are parsed tolerantly', () async {
      final snapshot = await client(
        (_) async => jsonResponse(
          statusBody('completed', {
            'finalUrl': 'https://final.test/',
            'riskScore': 72,
            'riskLevel': 'high',
            'confidence': 'medium',
            'summary': 'Warning signs.',
            'redirects': [
              {'sequence': 0, 'url': 'https://short.test/x', 'statusCode': 302},
              'garbage',
            ],
            'indicators': [
              {'code': 'credential_form', 'severity': 'high', 'message': 'Asks for a password.'},
            ],
            'tls': {'valid': true, 'issuer': 'CA'},
            'screenshotUrl': '/api/v1/analyses/$id/screenshot',
            'futureField': {'nested': true},
          }),
          200,
        ),
      ).status(id);
      expect(snapshot.riskLevel, RiskLevel.high);
      expect(snapshot.riskScore, 72);
      expect(snapshot.redirects, hasLength(1));
      expect(snapshot.indicators.single['code'], 'credential_form');
      expect(snapshot.tls?['valid'], isTrue);
      expect(snapshot.screenshotUrl, isNotNull);
    });

    test('mistyped fields become null instead of crashing', () async {
      final snapshot = await client(
        (_) async => jsonResponse(
          statusBody('completed', {'riskScore': 'high', 'riskLevel': 7, 'redirects': 'x', 'tls': []}),
          200,
        ),
      ).status(id);
      expect(snapshot.riskScore, isNull);
      expect(snapshot.riskLevel, RiskLevel.unknown);
      expect(snapshot.redirects, isEmpty);
      expect(snapshot.tls, isNull);
    });

    test('failed analysis exposes its error code', () async {
      final snapshot = await client(
        (_) async => jsonResponse(
          statusBody('failed', {
            'error': {'code': 'navigation_timeout', 'message': 'Slow.'},
          }),
          200,
        ),
      ).status(id);
      expect((snapshot.errorCode, snapshot.errorMessage), ('navigation_timeout', 'Slow.'));
    });

    test('404 means expired or unknown', () {
      expect(
        client((_) async => jsonResponse({'code': 'analysis_not_found'}, 404)).status(id),
        throwsA(apiError(AnalysisErrorKind.expired, code: 'analysis_not_found')),
      );
    });

    test('unknown status values are rejected', () {
      expect(
        client((_) async => jsonResponse(statusBody('dancing'), 200)).status(id),
        throwsA(apiError(AnalysisErrorKind.invalidResponse)),
      );
    });
  });

  group('screenshot', () {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);

    test('returns allowed image types', () async {
      final shot = await client((_) async => http.Response.bytes(png, 200, headers: {'content-type': 'image/png'}))
          .screenshot(id);
      expect(shot!.mimeType, 'image/png');
      expect(shot.bytes, png);
    });

    test('refuses non-image content and oversized bodies', () async {
      expect(
        await client((_) async => http.Response('<script>', 200, headers: {'content-type': 'text/html'}))
            .screenshot(id),
        isNull,
      );
      expect(
        await client(
          (_) async => http.Response.bytes(Uint8List(4 * 1024 * 1024), 200, headers: {'content-type': 'image/jpeg'}),
        ).screenshot(id),
        isNull,
      );
    });

    test('expired screenshot is null, other errors propagate', () async {
      expect(await client((_) async => jsonResponse({'code': 'analysis_not_found'}, 404)).screenshot(id), isNull);
      await expectLater(
        client((_) async => jsonResponse({'code': 'rate_limit_exceeded'}, 429)).screenshot(id),
        throwsA(apiError(AnalysisErrorKind.rateLimited)),
      );
    });
  });

  group('RestPollingTransport', () {
    test('schedule: quick first poll, faster early, slower later', () {
      const schedule = PollingSchedule();
      expect(schedule.delayAfter(Duration.zero, 0), const Duration(seconds: 1));
      expect(schedule.delayAfter(const Duration(seconds: 5), 3), const Duration(milliseconds: 1500));
      expect(schedule.delayAfter(const Duration(seconds: 12), 8), const Duration(seconds: 3));
    });

    RestPollingTransport transport(List<http.Response> responses, {List<Duration>? sleeps, Stopwatch? stopwatch}) {
      var index = 0;
      return RestPollingTransport(
        client((_) async => responses[index < responses.length - 1 ? index++ : index]),
        sleep: (duration) async => sleeps?.add(duration),
        stopwatch: () => stopwatch ?? (Stopwatch()..start()),
      );
    }

    test('emits each status change once and stops at a terminal status', () async {
      final sleeps = <Duration>[];
      final statuses = await transport([
        jsonResponse(statusBody('queued'), 200),
        jsonResponse(statusBody('queued'), 200),
        jsonResponse(statusBody('running'), 200),
        jsonResponse(statusBody('completed'), 200),
      ], sleeps: sleeps).watchStatus(id).map((s) => s.status).toList();
      expect(statuses, [AnalysisStatus.queued, AnalysisStatus.running, AnalysisStatus.completed]);
      expect(sleeps.first, const Duration(seconds: 1));
      expect(sleeps, hasLength(4));
    });

    test('failed and rejected are terminal too', () async {
      for (final status in ['failed', 'rejected', 'expired']) {
        final statuses = await transport([jsonResponse(statusBody(status), 200)]).watchStatus(id).toList();
        expect(statuses.single.status.name, status);
      }
    });

    test('rate limiting waits for Retry-After and continues', () async {
      final sleeps = <Duration>[];
      final statuses = await transport([
        jsonResponse({'code': 'rate_limit_exceeded'}, 429, headers: {'retry-after': '5'}),
        jsonResponse(statusBody('completed'), 200),
      ], sleeps: sleeps).watchStatus(id).map((s) => s.status).toList();
      expect(statuses, [AnalysisStatus.completed]);
      expect(sleeps, contains(const Duration(seconds: 5)));
    });

    test('gives up after the polling window', () {
      final stopwatch = _FakeStopwatch(const Duration(seconds: 61));
      expect(
        transport([jsonResponse(statusBody('queued'), 200)], stopwatch: stopwatch).watchStatus(id).toList(),
        throwsA(apiError(AnalysisErrorKind.pollingTimeout)),
      );
    });

    test('expired analyses surface as errors', () {
      expect(
        transport([
          jsonResponse({'code': 'analysis_not_found'}, 404),
        ]).watchStatus(id).toList(),
        throwsA(apiError(AnalysisErrorKind.expired)),
      );
    });
  });
}

class _FakeStopwatch extends Stopwatch {
  new(this._elapsed);

  final Duration _elapsed;

  @override
  Duration get elapsed => _elapsed;
}
