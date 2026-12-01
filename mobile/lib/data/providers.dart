import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quisby_rhinestone/core/providers.dart';
import 'package:quisby_rhinestone/data/artifact_store.dart';
import 'package:quisby_rhinestone/data/export/export_service.dart';
import 'package:quisby_rhinestone/data/local_settings.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/data/storage_service.dart';
import 'package:quisby_rhinestone/features/export/share_adapter.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Opened local database. Overridden in `main.dart` (and in tests).
final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden at startup'),
);

final settingsStoreProvider = Provider<LocalSettingsStore>((ref) => LocalSettingsStore(SharedPreferencesAsync()));

final artifactStoreProvider = Provider<ArtifactStore>((ref) => ArtifactStore(ref.watch(appDirectoriesProvider)));

final scanRepositoryProvider = Provider<ScanRepository>(
  (ref) => ScanRepository(ref.watch(databaseProvider), ref.watch(artifactStoreProvider)),
);

final exportServiceProvider = Provider<ExportService>(
  (ref) =>
      ExportService(ref.watch(databaseProvider), ref.watch(artifactStoreProvider), ref.watch(appDirectoriesProvider)),
);

final storageServiceProvider = Provider<StorageService>(
  (ref) =>
      StorageService(ref.watch(databaseProvider), ref.watch(artifactStoreProvider), ref.watch(appDirectoriesProvider)),
);

/// Riverpod notifier exposing current settings and persisting changes.
class LocalSettingsNotifier extends AsyncNotifier<LocalSettings> {
  @override
  Future<LocalSettings> build() => ref.watch(settingsStoreProvider).load();

  Future<void> save(LocalSettings settings) async {
    await ref.read(settingsStoreProvider).save(settings);
    state = AsyncData(settings);
  }

  Future<void> reset() async {
    await ref.read(settingsStoreProvider).reset();
    state = const AsyncData(LocalSettings());
  }
}

final localSettingsProvider = AsyncNotifierProvider<LocalSettingsNotifier, LocalSettings>(LocalSettingsNotifier.new);

/// Saves scans unless session-only mode is on.
class ScanArchive {
  const new(this._ref);

  final Ref _ref;

  /// Returns the new entry id, or `null` when persistence is disabled.
  Future<String?> record(ScanResult result, {bool fullFrame = false}) async {
    final settings = await _ref.read(localSettingsProvider.future);
    if (!settings.persistenceEnabled) {
      return null;
    }
    return await _ref.read(scanRepositoryProvider).saveScan(result, snapshotIsFullFrame: fullFrame);
  }
}

final shareAdapterProvider = Provider<ShareAdapter>((ref) => const SystemShareAdapter());

final scanArchiveProvider = Provider<ScanArchive>(ScanArchive.new);

/// Bumped after any change to stored scans so lists refresh.
final historyRevisionProvider = NotifierProvider<HistoryRevision, int>(HistoryRevision.new);

class HistoryRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}
