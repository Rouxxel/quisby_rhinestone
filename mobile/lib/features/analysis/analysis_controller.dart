import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show NotifierProviderFamily;
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_api_client.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_models.dart';
import 'package:quisby_rhinestone/features/analysis/analysis_transport.dart';

/// Build-time availability. Reachability is only checked by a requested analysis.
final sandboxConfiguredProvider = Provider<bool>((ref) => ref.watch(appConfigProvider).apiBaseUrl != null);

/// The single place that chooses how analysis status is delivered.
/// Swap `RestPollingTransport` for a WebSocket transport here only.
final analysisTransportProvider = Provider<AnalysisTransport>((ref) {
  final endpoint = ref.watch(appConfigProvider).apiBaseUrl;
  if (endpoint == null) {
    throw StateError('Sandbox analysis is unconfigured');
  }
  final client = AnalysisApiClient(baseUrl: endpoint);
  ref.onDispose(client.close);
  return RestPollingTransport(client);
});

@immutable
/// Input for one remote analysis: the URL and the local scan entry it belongs to.
class AnalysisRequest {
  const new({required this.url, this.scanEntryId});

  final String url;

  /// Local history entry that receives the report copy (null in session-only mode).
  final String? scanEntryId;

  @override
  bool operator ==(Object other) => other is AnalysisRequest && other.url == url && other.scanEntryId == scanEntryId;

  @override
  int get hashCode => Object.hash(url, scanEntryId);
}

/// Coarse UI phase of the analysis flow.
enum AnalysisPhase { unavailable, idle, submitting, waiting, completed, failed }

@immutable
/// Everything the analysis screen renders: phase, status, report, screenshot, and error.
class AnalysisViewState {
  const new({this.phase = AnalysisPhase.idle, this.snapshot, this.screenshot, this.error});

  final AnalysisPhase phase;
  final AnalysisSnapshot? snapshot;
  final AnalysisScreenshot? screenshot;

  /// Transport-level problem (offline, rate limited, expired, ...).
  final AnalysisApiException? error;

  bool get isActive => phase == AnalysisPhase.submitting || phase == AnalysisPhase.waiting;

  AnalysisViewState copyWith({
    AnalysisPhase? phase,
    AnalysisSnapshot? snapshot,
    AnalysisScreenshot? screenshot,
    AnalysisApiException? error,
  }) => AnalysisViewState(
    phase: phase ?? this.phase,
    snapshot: snapshot ?? this.snapshot,
    screenshot: screenshot ?? this.screenshot,
    error: error ?? this.error,
  );
}

/// Runs one remote analysis. Kept alive per request so leaving the screen or
/// backgrounding the app never causes a duplicate submission.
class AnalysisController extends Notifier<AnalysisViewState> {
  new(this.request);

  final AnalysisRequest request;
  StreamSubscription<AnalysisSnapshot>? _subscription;

  @override
  AnalysisViewState build() {
    ref.onDispose(() => _subscription?.cancel());
    return ref.watch(sandboxConfiguredProvider)
        ? const AnalysisViewState()
        : const AnalysisViewState(phase: AnalysisPhase.unavailable);
  }

  AnalysisTransport get _transport => ref.read(analysisTransportProvider);

  /// Starts the analysis unless one is already running or finished.
  Future<void> start() async {
    if (state.isActive || state.phase == AnalysisPhase.completed || state.phase == AnalysisPhase.unavailable) {
      return;
    }
    state = const AnalysisViewState(phase: AnalysisPhase.submitting);
    final AnalysisSubmission submission;
    try {
      submission = await _transport.submit(request.url);
    } on AnalysisApiException catch (error) {
      state = AnalysisViewState(phase: AnalysisPhase.failed, error: error);
      return;
    }
    await _record(ProcessStage.remoteRequested, {'analysisId': submission.analysisId});
    state = state.copyWith(phase: AnalysisPhase.waiting);
    final completer = Completer<void>();
    await _subscription?.cancel();
    _subscription = _transport
        .watchStatus(submission.analysisId)
        .listen(
          (snapshot) async {
            state = state.copyWith(snapshot: snapshot);
            if (snapshot.status.isTerminal) {
              await _finish(snapshot);
              if (!completer.isCompleted) {
                completer.complete();
              }
            }
          },
          onError: (Object error) {
            state = state.copyWith(
              phase: AnalysisPhase.failed,
              error: error is AnalysisApiException
                  ? error
                  : const AnalysisApiException(AnalysisErrorKind.invalidResponse),
            );
            if (!completer.isCompleted) {
              completer.complete();
            }
          },
          onDone: () {
            if (!completer.isCompleted) {
              completer.complete();
            }
          },
          cancelOnError: true,
        );
    return await completer.future;
  }

  /// Manual retry after a failure: submits again.
  Future<void> retry() async {
    if (state.phase != AnalysisPhase.failed) {
      return;
    }
    await start();
  }

  Future<void> _finish(AnalysisSnapshot snapshot) async {
    if (snapshot.status != AnalysisStatus.completed) {
      state = state.copyWith(phase: AnalysisPhase.failed);
      await _record(ProcessStage.remoteCompleted, {'status': snapshot.status.name, 'error': snapshot.errorCode});
      return;
    }
    AnalysisScreenshot? screenshot;
    if (snapshot.screenshotUrl != null) {
      try {
        screenshot = await _transport.fetchScreenshot(snapshot.analysisId);
      } on AnalysisApiException {
        screenshot = null;
      }
    }
    state = state.copyWith(phase: AnalysisPhase.completed, screenshot: screenshot);
    await _record(ProcessStage.remoteCompleted, {'status': 'completed', 'riskLevel': snapshot.riskLevel.apiValue});
    final entryId = request.scanEntryId;
    if (entryId == null) {
      return;
    }
    try {
      await ref
          .read(scanRepositoryProvider)
          .saveReportCopy(
            entryId,
            snapshot.json,
            screenshot: screenshot?.bytes,
            screenshotMimeType: screenshot?.mimeType ?? 'image/jpeg',
          );
      ref.read(historyRevisionProvider.notifier).bump();
    } on Object catch (error) {
      debugPrint('Report copy could not be saved: ${error.runtimeType}');
    }
  }

  Future<void> _record(ProcessStage stage, Map<String, Object?> detail) async {
    final entryId = request.scanEntryId;
    if (entryId == null) {
      return;
    }
    try {
      await ref.read(scanRepositoryProvider).recordEvent(entryId, stage, detail: detail);
    } on Object catch (error) {
      debugPrint('Process event could not be recorded: ${error.runtimeType}');
    }
  }
}

final NotifierProviderFamily<AnalysisController, AnalysisViewState, AnalysisRequest> analysisControllerProvider =
    NotifierProvider.family<AnalysisController, AnalysisViewState, AnalysisRequest>(AnalysisController.new);
