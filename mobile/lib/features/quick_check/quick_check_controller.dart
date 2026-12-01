import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show NotifierProviderFamily;
import 'package:quisby_rhinestone/data/providers.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/quick_check/quick_check_service.dart';
import 'package:quisby_rhinestone/features/quick_check/threat_intel.dart';

/// Builds the service for one inspection; overridable in tests.
final quickCheckServiceFactoryProvider =
    Provider<QuickCheckService Function({required IndicatorCatalog catalog, UrlhausClient? urlhaus})>(
      (ref) =>
          ({required catalog, urlhaus}) => QuickCheckService(urlhaus: urlhaus, catalog: catalog),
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

  @override
  QuickCheckViewState build() => const QuickCheckViewState();

  Future<void> start() async {
    if (state.isActive || state.phase == QuickCheckPhase.completed) {
      return;
    }
    state = const QuickCheckViewState(phase: QuickCheckPhase.running);
    await _record(ProcessStage.quickCheckRequested, const {});

    final catalog = await ref.read(indicatorCatalogProvider.future);
    final settings = await ref.read(localSettingsProvider.future);
    final urlhaus = settings.urlhausAuthKey.isEmpty ? null : UrlhausClient(authKey: settings.urlhausAuthKey);
    final service = ref.read(quickCheckServiceFactoryProvider)(catalog: catalog, urlhaus: urlhaus);

    final outcome = await service.inspect(request.url);
    switch (outcome) {
      case QuickCheckFailure(:final kind, :final detail):
        state = QuickCheckViewState(phase: QuickCheckPhase.failed, failure: outcome);
        await _record(ProcessStage.quickCheckCompleted, {'outcome': kind.name, 'detail': ?detail});
      case QuickCheckReport(:final report):
        state = QuickCheckViewState(phase: QuickCheckPhase.completed, report: report);
        await _record(ProcessStage.quickCheckCompleted, {'outcome': 'completed', 'riskLevel': report['riskLevel']});
        await _saveCopy(report);
    }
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

final NotifierProviderFamily<QuickCheckController, QuickCheckViewState, QuickCheckRequest>
quickCheckControllerProvider = NotifierProvider.family<QuickCheckController, QuickCheckViewState, QuickCheckRequest>(
  QuickCheckController.new,
);
