import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/data/local_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;

import '../helpers/test_storage.dart';
import 'scan_repository_test.dart' show report;

void main() {
  late TestStorage t;

  setUp(() async => t = await TestStorage.create());
  tearDown(() => t.dispose());

  Future<int> rows(String table) async => Sqflite.firstIntValue(await t.db.rawQuery('SELECT COUNT(*) FROM $table'))!;

  group('usage', () {
    test('reports database, artifacts verified on disk, temporary files, and total', () async {
      await t.repository.saveScan(t.scan('a', snapshot: await pngBytes(padTo: 4000)));
      await File(p.join(t.directories.temporary.path, 'partial.tmp')).writeAsBytes(List.filled(1500, 1));
      final usage = await t.storage.usage();
      expect(usage.artifacts, 4000);
      expect(usage.temporary, 1500);
      expect(usage.database, greaterThan(0));
      expect(usage.entries, 1);
      expect(usage.total, usage.database + 4000 + 1500);
    });

    test('artifacts missing on disk are not counted', () async {
      await t.repository.saveScan(t.scan('a', snapshot: await pngBytes(padTo: 4000)));
      for (final file in t.artifacts.filesOnDisk()) {
        await t.artifacts.delete(file);
      }
      expect((await t.storage.usage()).artifacts, 0);
    });
  });

  group('retention', () {
    test('deletes entries older than the retention period, keeps newer and pinned ones', () async {
      final old = await t.repository.saveScan(
        t.scan('old', at: t.clock.now.subtract(const Duration(days: 31)), snapshot: await pngBytes()),
      );
      final pinned = await t.repository.saveScan(t.scan('pinned', at: t.clock.now.subtract(const Duration(days: 60))));
      await t.db.update('scan_entries', {'is_pinned': 1}, where: 'id = ?', whereArgs: [pinned]);
      await t.repository.saveScan(t.scan('recent', at: t.clock.now.subtract(const Duration(days: 29))));
      final cleanup = await t.storage.runMaintenance(const LocalSettings());
      expect(cleanup.expiredEntries, 1);
      expect(await t.repository.detail(old), isNull);
      expect(await rows('scan_entries'), 2);
      expect(t.artifacts.filesOnDisk(), isEmpty);
    });

    test('manual retention never deletes by age', () async {
      await t.repository.saveScan(t.scan('ancient', at: t.clock.now.subtract(const Duration(days: 999))));
      final cleanup = await t.storage.runMaintenance(const LocalSettings(retention: RetentionPeriod.manual));
      expect(cleanup.expiredEntries, 0);
      expect(await rows('scan_entries'), 1);
    });
  });

  group('artifact cap', () {
    test('evicts cache-class screenshots first, then oldest snapshots, never history rows', () async {
      final a = await t.repository.saveScan(t.scan('a', snapshot: await pngBytes(padTo: 3000)));
      t.clock.now = t.clock.now.add(const Duration(minutes: 1));
      final b = await t.repository.saveScan(t.scan('b', snapshot: await pngBytes(padTo: 3000)));
      t.clock.now = t.clock.now.add(const Duration(minutes: 1));
      await t.repository.saveReportCopy(b, report, screenshot: await pngBytes(padTo: 3000));
      expect(await t.storage.enforceArtifactCap(6000), 1);
      final remaining = await t.db.query('local_artifacts', columns: ['artifact_type']);
      expect(remaining.map((r) => r['artifact_type']), everyElement('qrSnapshot'));
      expect(await t.storage.enforceArtifactCap(3000), 1);
      final last = await t.db.query('local_artifacts', columns: ['scan_entry_id']);
      expect(last.single['scan_entry_id'], b, reason: 'oldest snapshot (entry a) goes first');
      expect(await rows('scan_entries'), 2);
      expect((await t.repository.detail(a))!.entry.snapshotPath, isNull);
      expect(t.artifacts.filesOnDisk(), hasLength(1));
    });

    test('under the cap nothing is evicted', () async {
      await t.repository.saveScan(t.scan('a', snapshot: await pngBytes(padTo: 1000)));
      expect(await t.storage.enforceArtifactCap(50 * 1024 * 1024), 0);
    });
  });

  group('orphans', () {
    test('removes files without rows and rows without files', () async {
      await t.repository.saveScan(t.scan('a', snapshot: await pngBytes()));
      final stray = File(p.join(t.directories.artifacts.path, 'stray.png'))..writeAsBytesSync([1, 2, 3]);
      final kept = t.artifacts.filesOnDisk().firstWhere((f) => f != 'stray.png');
      await t.repository.saveScan(t.scan('b', snapshot: await pngBytes()));
      final vanished = t.artifacts.filesOnDisk().firstWhere((f) => f != 'stray.png' && f != kept);
      File(p.join(t.directories.artifacts.path, vanished)).deleteSync();
      final (orphans, missing) = await t.storage.cleanOrphans();
      expect((orphans, missing), (1, 1));
      expect(stray.existsSync(), isFalse);
      expect(await rows('local_artifacts'), 1);
    });
  });

  group('deletion paths', () {
    Future<void> seed() async {
      final id = await t.repository.saveScan(t.scan('https://short.test/x', snapshot: await pngBytes()));
      await t.repository.saveReportCopy(id, report, screenshot: await pngBytes());
      await t.repository.saveScan(t.scan('second', snapshot: await pngBytes()));
      await t.db.insert('export_jobs', {'id': 'e1', 'created_at': 1, 'status': 'completed', 'profile': 'redacted'});
      await File(p.join(t.directories.temporary.path, 'x.tmp')).writeAsString('tmp');
      await File(p.join(t.directories.exports.path, 'export.zip')).writeAsString('zip');
    }

    test('clear images keeps history and reports', () async {
      await seed();
      await t.storage.clearArtifacts();
      expect(await rows('local_artifacts'), 0);
      expect(t.artifacts.filesOnDisk(), isEmpty);
      expect(await rows('scan_entries'), 2);
      expect(await rows('analysis_report_copies'), 1);
    });

    test('clear history removes entries, reports, children, and their files', () async {
      await seed();
      await t.storage.clearHistory();
      for (final table in [
        'scan_entries',
        'analysis_report_copies',
        'analysis_indicators',
        'redirect_hops',
        'local_artifacts',
        'scan_process_events',
      ]) {
        expect(await rows(table), 0, reason: table);
      }
      expect(t.artifacts.filesOnDisk(), isEmpty);
      expect(await rows('export_jobs'), 1);
    });

    test('clear temporary only touches temporary files', () async {
      await seed();
      await t.storage.clearTemporary();
      expect(t.directories.temporary.listSync(), isEmpty);
      expect(await rows('scan_entries'), 2);
    });

    test('delete all content removes everything but keeps directories', () async {
      await seed();
      await t.storage.deleteAllContent();
      expect(await rows('scan_entries'), 0);
      expect(await rows('export_jobs'), 0);
      expect(t.artifacts.filesOnDisk(), isEmpty);
      expect(t.directories.temporary.listSync(), isEmpty);
      expect(t.directories.exports.listSync(), isEmpty);
      expect(t.directories.database.existsSync(), isTrue);
    });

    test('vacuum returns space to the file system after bulk deletion', () async {
      for (var i = 0; i < 300; i++) {
        await t.repository.saveScan(t.scan('https://example$i.test/${'x' * 400}'));
      }
      final before = (await t.storage.usage()).database;
      await t.storage.clearHistory();
      final after = (await t.storage.usage()).database;
      expect(after, lessThan(before ~/ 2), reason: 'before $before, after $after');
    });
  });

  group('path validation', () {
    test('artifact deletion refuses paths outside the artifacts directory', () async {
      final outside = File(p.join(t.sandbox.path, 'precious.txt'))..writeAsStringSync('keep');
      for (final path in [
        '../precious.txt',
        '../../precious.txt',
        '../database/${'quisby_rhinestone.db'}',
        outside.path,
      ]) {
        await expectLater(t.artifacts.delete(path), throwsArgumentError, reason: path);
      }
      expect(outside.existsSync(), isTrue);
      expect(File(p.join(t.directories.database.path, 'quisby_rhinestone.db')).existsSync(), isTrue);
    });

    test('a database row pointing outside the directory cannot delete files', () async {
      final outside = File(p.join(t.sandbox.path, 'precious.txt'))..writeAsStringSync('keep');
      await t.db.insert('local_artifacts', {
        'id': 'evil',
        'artifact_type': 'qrSnapshot',
        'storage_class': 'cache',
        'relative_path': '../../precious.txt',
        'mime_type': 'image/png',
        'byte_size': 4,
        'sha256': 'x',
        'created_at': 1,
      });
      await expectLater(t.storage.clearArtifacts(), throwsArgumentError);
      expect(outside.existsSync(), isTrue);
    });
  });

  group('settings', () {
    setUp(() => SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty());

    test('defaults: persistence on, 30 days, 50 MB, cropped snapshots', () async {
      final settings = await LocalSettingsStore(SharedPreferencesAsync()).load();
      expect(
        (settings.persistenceEnabled, settings.retention, settings.artifactCapMb, settings.fullFrameSnapshots),
        (true, RetentionPeriod.days30, 50, false),
      );
      expect(settings.zoomControlOnRight, isTrue);
      expect(settings.artifactCapBytes, 50 * 1024 * 1024);
    });

    test('save, reload, and reset', () async {
      final store = LocalSettingsStore(SharedPreferencesAsync());
      await store.save(
        const LocalSettings(
          persistenceEnabled: false,
          retention: RetentionPeriod.days7,
          artifactCapMb: 10,
          fullFrameSnapshots: true,
        ),
      );
      final loaded = await store.load();
      expect(
        (loaded.persistenceEnabled, loaded.retention, loaded.artifactCapMb, loaded.fullFrameSnapshots),
        (false, RetentionPeriod.days7, 10, true),
      );
      await store.save(loaded.copyWith(zoomControlOnRight: false));
      expect((await store.load()).zoomControlOnRight, isFalse);
      await store.reset();
      expect((await store.load()).retention, RetentionPeriod.days30);
      expect((await store.load()).zoomControlOnRight, isTrue);
    });

    test('invalid stored values fall back to defaults', () async {
      final prefs = SharedPreferencesAsync();
      await prefs.setString('retention_period', 'forever');
      await prefs.setInt('artifact_cap_mb', 99999);
      final settings = await LocalSettingsStore(prefs).load();
      expect((settings.retention, settings.artifactCapMb), (RetentionPeriod.days30, 50));
    });
  });
}
