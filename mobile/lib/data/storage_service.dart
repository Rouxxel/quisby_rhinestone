import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/core/storage/app_directories.dart';
import 'package:quisby_rhinestone/data/artifact_store.dart';
import 'package:quisby_rhinestone/data/database/app_database.dart';
import 'package:quisby_rhinestone/data/local_settings.dart';
import 'package:sqflite/sqflite.dart';

/// Measured on-device usage in bytes: database, artifacts, temporary files, and entry count.
class StorageUsage {
  const new({required this.database, required this.artifacts, required this.temporary, required this.entries});

  /// SQLite file plus journal/WAL files.
  final int database;

  /// Artifact files actually present on disk.
  final int artifacts;

  /// Transient files that can always be cleared.
  final int temporary;
  final int entries;

  int get total => database + artifacts + temporary;
}

/// Counters describing what one maintenance run removed.
class CleanupReport {
  const new({this.expiredEntries = 0, this.evictedArtifacts = 0, this.orphanedFiles = 0, this.missingFiles = 0});

  final int expiredEntries;
  final int evictedArtifacts;
  final int orphanedFiles;
  final int missingFiles;
}

/// Measures, cleans, and deletes local data. Every file operation is limited
/// to application-owned directories.
class StorageService {
  new(this.db, this.artifacts, this.directories, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Database db;
  final ArtifactStore artifacts;
  final AppDirectories directories;
  final DateTime Function() _clock;

  Future<StorageUsage> usage() async {
    final rows = await db.query('local_artifacts', columns: ['relative_path']);
    final artifactBytes = rows.fold(0, (sum, row) => sum + artifacts.sizeOnDisk(row['relative_path']! as String));
    final entries = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM scan_entries')) ?? 0;
    return StorageUsage(
      database: _databaseBytes(),
      artifacts: artifactBytes,
      temporary: _directoryBytes(directories.temporary),
      entries: entries,
    );
  }

  int _databaseBytes() {
    final base = p.join(directories.database.path, AppDatabase.fileName);
    return ['', '-journal', '-wal', '-shm'].fold(0, (sum, suffix) {
      final file = File('$base$suffix');
      return sum + (file.existsSync() ? file.lengthSync() : 0);
    });
  }

  static int _directoryBytes(Directory directory) => directory.existsSync()
      ? directory.listSync(recursive: true).whereType<File>().fold(0, (sum, file) => sum + file.lengthSync())
      : 0;

  /// Retention, artifact cap, and orphan cleanup. Safe to run at any time.
  Future<CleanupReport> runMaintenance(LocalSettings settings) async {
    var expired = 0;
    final retention = settings.retention.duration;
    if (retention != null) {
      final cutoff = _clock().toUtc().subtract(retention).millisecondsSinceEpoch;
      final ids = await db.query(
        'scan_entries',
        columns: ['id'],
        where: 'scanned_at < ? AND is_pinned = 0',
        whereArgs: [cutoff],
      );
      expired = ids.length;
      await _deleteEntries(ids.map((row) => row['id']! as String).toList());
    }
    final evicted = await enforceArtifactCap(settings.artifactCapBytes);
    final (orphans, missing) = await cleanOrphans();
    if (expired > 0 || evicted > 0) {
      await reclaimSpace();
    }
    return CleanupReport(
      expiredEntries: expired,
      evictedArtifacts: evicted,
      orphanedFiles: orphans,
      missingFiles: missing,
    );
  }

  /// Evicts artifacts oldest-first (cache-class before retained) until under [capBytes].
  /// History entries themselves are never removed by the cap.
  Future<int> enforceArtifactCap(int capBytes) async {
    final rows = await db.rawQuery(
      'SELECT id, relative_path, byte_size FROM local_artifacts '
      "ORDER BY CASE storage_class WHEN 'cache' THEN 0 ELSE 1 END, created_at, id",
    );
    var total = rows.fold(0, (sum, row) => sum + (row['byte_size']! as int));
    var evicted = 0;
    for (final row in rows) {
      if (total <= capBytes) {
        break;
      }
      await db.delete('local_artifacts', where: 'id = ?', whereArgs: [row['id']]);
      await artifacts.delete(row['relative_path']! as String);
      total -= row['byte_size']! as int;
      evicted++;
    }
    return evicted;
  }

  /// Deletes files without a database row and rows whose file disappeared.
  Future<(int, int)> cleanOrphans() async {
    final rows = await db.query('local_artifacts', columns: ['id', 'relative_path']);
    final known = {for (final row in rows) row['relative_path']! as String: row['id']! as String};
    var orphans = 0;
    for (final file in artifacts.filesOnDisk()) {
      if (!known.containsKey(file)) {
        await artifacts.delete(file);
        orphans++;
      }
    }
    var missing = 0;
    for (final entry in known.entries) {
      if (!artifacts.fileFor(entry.key).existsSync()) {
        await db.delete('local_artifacts', where: 'id = ?', whereArgs: [entry.value]);
        missing++;
      }
    }
    return (orphans, missing);
  }

  Future<void> _deleteEntries(List<String> ids) async {
    for (var start = 0; start < ids.length; start += 500) {
      final batch = ids.sublist(start, (start + 500).clamp(0, ids.length));
      final placeholders = List.filled(batch.length, '?').join(', ');
      final paths = await db.rawQuery(
        'SELECT relative_path FROM local_artifacts WHERE scan_entry_id IN ($placeholders) '
        'OR report_copy_id IN (SELECT id FROM analysis_report_copies WHERE scan_entry_id IN ($placeholders))',
        [...batch, ...batch],
      );
      await db.transaction((txn) async {
        await txn.rawDelete(
          'DELETE FROM local_artifacts WHERE report_copy_id IN '
          '(SELECT id FROM analysis_report_copies WHERE scan_entry_id IN ($placeholders))',
          batch,
        );
        await txn.rawDelete('DELETE FROM scan_entries WHERE id IN ($placeholders)', batch);
      });
      for (final row in paths) {
        await artifacts.delete(row['relative_path']! as String);
      }
    }
  }

  /// Deletes screenshots and snapshots only; history entries and reports stay.
  Future<void> clearArtifacts() async {
    final rows = await db.query('local_artifacts', columns: ['relative_path']);
    await db.delete('local_artifacts');
    for (final row in rows) {
      await artifacts.delete(row['relative_path']! as String);
    }
    await cleanOrphans();
    await reclaimSpace();
  }

  /// Deletes all history entries and report copies (and therefore their artifacts).
  Future<void> clearHistory() async {
    final ids = await db.query('scan_entries', columns: ['id']);
    await _deleteEntries(ids.map((row) => row['id']! as String).toList());
    await cleanOrphans();
    await reclaimSpace(full: true);
  }

  /// Deletes transient files only.
  Future<void> clearTemporary() async {
    if (!directories.temporary.existsSync()) {
      return;
    }
    for (final entity in directories.temporary.listSync()) {
      if (directories.owns(entity.path)) {
        await entity.delete(recursive: true);
      }
    }
  }

  /// Deletes every scan, report, artifact, export record, and temporary file.
  Future<void> deleteAllContent() async {
    await clearHistory();
    await db.delete('export_jobs');
    await clearArtifacts();
    await clearTemporary();
    for (final file in directories.exports.existsSync() ? directories.exports.listSync() : <FileSystemEntity>[]) {
      if (directories.owns(file.path)) {
        await file.delete(recursive: true);
      }
    }
    await reclaimSpace(full: true);
  }

  /// Returns freed pages to the file system so usage reflects deletions.
  Future<void> reclaimSpace({bool full = false}) async {
    if (full) {
      await db.execute('VACUUM');
    } else {
      await db.execute('PRAGMA incremental_vacuum');
    }
  }
}
