import 'dart:async';

import 'package:quisby_rhinestone/features/analysis/analysis_api_client.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_models.dart';

/// How analysis status reaches the app. Controllers and screens only see
/// this interface and a `Stream` of snapshots, so the REST polling
/// implementation can later be replaced by a WebSocket transport without
/// touching them.
abstract interface class AnalysisTransport {
  Future<AnalysisSubmission> submit(String url);

  /// Emits every status change until a terminal status, then closes.
  /// Errors are delivered as [AnalysisApiException] stream errors.
  Stream<AnalysisSnapshot> watchStatus(String analysisId);

  Future<AnalysisScreenshot?> fetchScreenshot(String analysisId);
}

/// Polling schedule: quick at first, slower after [slowAfter], giving up at [giveUpAfter].
class PollingSchedule {
  const new({
    this.initial = const Duration(seconds: 1),
    this.fast = const Duration(milliseconds: 1500),
    this.slow = const Duration(seconds: 3),
    this.slowAfter = const Duration(seconds: 10),
    this.giveUpAfter = const Duration(seconds: 60),
  });

  final Duration initial;
  final Duration fast;
  final Duration slow;
  final Duration slowAfter;
  final Duration giveUpAfter;

  /// Delay before the next poll, given the time elapsed since watching began.
  Duration delayAfter(Duration elapsed, int attempt) => attempt == 0 ? initial : (elapsed < slowAfter ? fast : slow);
}

/// `AnalysisTransport` over REST polling with backoff; the only transport today.
class RestPollingTransport implements AnalysisTransport {
  new(
    this._client, {
    this.schedule = const PollingSchedule(),
    Future<void> Function(Duration)? sleep,
    Stopwatch Function()? stopwatch,
  }) : _sleep = sleep ?? Future<void>.delayed,
       _stopwatch = stopwatch ?? (() => Stopwatch()..start());

  final AnalysisApiClient _client;
  final PollingSchedule schedule;
  final Future<void> Function(Duration) _sleep;
  final Stopwatch Function() _stopwatch;

  @override
  Future<AnalysisSubmission> submit(String url) => _client.submit(url);

  @override
  Future<AnalysisScreenshot?> fetchScreenshot(String analysisId) => _client.screenshot(analysisId);

  @override
  Stream<AnalysisSnapshot> watchStatus(String analysisId) async* {
    final stopwatch = _stopwatch();
    AnalysisStatus? last;
    for (var attempt = 0; ; attempt++) {
      if (stopwatch.elapsed >= schedule.giveUpAfter) {
        throw const AnalysisApiException(AnalysisErrorKind.pollingTimeout);
      }
      await _sleep(schedule.delayAfter(stopwatch.elapsed, attempt));
      final AnalysisSnapshot snapshot;
      try {
        snapshot = await _client.status(analysisId);
      } on AnalysisApiException catch (error) {
        // Respect the server's rate-limit hint once, then keep polling
        if (error.kind == AnalysisErrorKind.rateLimited && stopwatch.elapsed < schedule.giveUpAfter) {
          await _sleep(error.retryAfter ?? schedule.slow);
          continue;
        }
        rethrow;
      }
      if (snapshot.status != last || snapshot.status.isTerminal) {
        last = snapshot.status;
        yield snapshot;
      }
      if (snapshot.status.isTerminal) {
        return;
      }
    }
  }
}
