import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show NotifierProviderFamily;
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';
import 'package:quisby_rhinestone/features/quick_check/static_indicators.dart';
import 'package:quisby_rhinestone/features/quick_check/url_policy.dart';

/// Builds the service for one inspection; overridable in tests.
final quickCheckServiceFactoryProvider =
    Provider<QuickCheckService Function({required IndicatorCatalog catalog, required String urlhausAuthKey})>(
      (ref) =>
          ({required catalog, required urlhausAuthKey}) =>
              QuickCheckService(urlhausAuthKey: urlhausAuthKey, catalog: catalog),
    );

/// Input for one quick check: the URL and the local scan entry it belongs to.
@immutable
class QuickCheckRequest {
  const new({required this.url, this.scanEntryId});

  final String url;
  final String? scanEntryId;

  @override
  bool operator ==(Object other) => other is QuickCheckRequest && other.url == url && other.scanEntryId == scanEntryId;

  @override
  int get hashCode => Object.hash(url, scanEntryId);
}

enum QuickCheckPhase { idle, running, completed, failed }

@immutable
class QuickCheckViewState {
  const new({this.phase = QuickCheckPhase.idle, this.report, this.failure});

  final QuickCheckPhase phase;
  final Map<String, Object?>? report;
  final QuickCheckFailure? failure;

  bool get isActive => phase == QuickCheckPhase.running;
}

/// Runs one on-device static quick-check. Idempotent like the remote controller:
/// re-entering the screen never repeats the inspection.
class QuickCheckController extends Notifier<QuickCheckViewState> {
  new(this.request);

  final QuickCheckRequest request;

  static const _setupTimeout = Duration(seconds: 5);

  // A last-resort UI deadline beyond the service's own network-stage budgets.
  static const _inspectionTimeout = Duration(seconds: 65);

  @override
  QuickCheckViewState build() => const QuickCheckViewState();

  Future<void> start() async {
    if (state.isActive || state.phase == QuickCheckPhase.completed) {
      return;
    }
    state = const QuickCheckViewState(phase: QuickCheckPhase.running);
    final outcome = await _inspect();
    if (!ref.mounted) {
      return;
    }
    switch (outcome) {
      case QuickCheckFailure(:final kind):
        state = QuickCheckViewState(phase: QuickCheckPhase.failed, failure: outcome);
        await _record(ProcessStage.quickCheckCompleted, {'outcome': kind.name}, refreshHistory: true);
      case QuickCheckReport(:final report):
        state = QuickCheckViewState(phase: QuickCheckPhase.completed, report: report);
        await _record(ProcessStage.quickCheckCompleted, {'outcome': 'completed', 'riskLevel': report['riskLevel']});
        await _saveCopy(report);
    }
  }

  Future<QuickCheckOutcome> _inspect() async {
    try {
      final service = await _prepare().timeout(_setupTimeout);
      return await service.inspect(request.url).timeout(_inspectionTimeout);
    } on TimeoutException {
      return _failure(QuickCheckFailureKind.timeout);
    } on Object catch (error) {
      debugPrint('Quick Check could not complete: ${error.runtimeType}');
      return _failure(QuickCheckFailureKind.inconclusive);
    }
  }

  Future<QuickCheckService> _prepare() async {
    await _record(ProcessStage.quickCheckRequested, const {});
    final catalog = await ref.read(indicatorCatalogProvider.future);
    final settings = await ref.read(localSettingsProvider.future);
    return ref.read(quickCheckServiceFactoryProvider)(catalog: catalog, urlhausAuthKey: settings.urlhausAuthKey);
  }

  QuickCheckFailure _failure(QuickCheckFailureKind kind) {
    QuickCheckHostnameFinding? finding;
    try {
      finding = inspectQuickCheckHostname(normalizeUrl(request.url).host);
    } on UrlPolicyException {
      // No valid hostname is available for a local finding.
    }
    return QuickCheckFailure(kind, hostnameFindings: [?finding]);
  }

  Future<void> retry() async {
    if (state.isActive) {
      return;
    }
    state = const QuickCheckViewState();
    await start();
  }

  Future<void> _saveCopy(Map<String, Object?> report) async {
    final entryId = request.scanEntryId;
    if (entryId == null) {
      return;
    }
    try {
      await ref.read(scanRepositoryProvider).saveReportCopy(entryId, report);
      ref.read(historyRevisionProvider.notifier).bump();
    } on Object catch (error) {
      debugPrint('Quick-check report copy could not be saved: ${error.runtimeType}');
    }
  }

  Future<void> _record(ProcessStage stage, Map<String, Object?> detail, {bool refreshHistory = false}) async {
    final entryId = request.scanEntryId;
    if (entryId == null) {
      return;
    }
    try {
      await ref.read(scanRepositoryProvider).recordEvent(entryId, stage, detail: detail);
      if (refreshHistory && ref.mounted) {
        ref.read(historyRevisionProvider.notifier).bump();
      }
    } on Object catch (error) {
      debugPrint('Process event could not be recorded: ${error.runtimeType}');
    }
  }
}

final NotifierProviderFamily<QuickCheckController, QuickCheckViewState, QuickCheckRequest>
quickCheckControllerProvider = NotifierProvider.family<QuickCheckController, QuickCheckViewState, QuickCheckRequest>(
  QuickCheckController.new,
);
