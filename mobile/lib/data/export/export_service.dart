import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/core/storage/app_directories.dart';
import 'package:quisby_rhinestone/data/artifact_store.dart';
import 'package:quisby_rhinestone/data/export/csv_codec.dart';
import 'package:quisby_rhinestone/features/analysis/indicator_catalog.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/payload_result/url_heuristics.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// Redacted exports contain metadata and web origins. Complete exports can
/// include retained content and require an explicit warning in the UI.
enum ExportProfile { redacted, complete }

class ExportOptions {
  const new({
    this.profile = ExportProfile.redacted,
    this.since,
    this.includeSnapshots = false,
    this.includeArtifacts = false,
  });

  final ExportProfile profile;

  /// Only scans at or after this instant are exported; `null` means all time.
  final DateTime? since;

  /// Include cropped QR snapshot / full-frame image files.
  final bool includeSnapshots;

  /// Include other artifact files (sandbox page screenshots).
  final bool includeArtifacts;
}

/// Outcome of a completed export: the temporary ZIP file, entry count, byte size, and job id.
class ExportResult {
  const new({required this.file, required this.entryCount, required this.byteSize, required this.jobId});

  final File file;
  final int entryCount;
  final int byteSize;
  final String jobId;
}

/// Builds the user-initiated export ZIP and records each export in
/// `export_jobs`. The temporary file is meant to be deleted after sharing.
class ExportService {
  new(this.db, this.artifacts, this.directories, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Database db;
  final ArtifactStore artifacts;
  final AppDirectories directories;
  final DateTime Function() _clock;

  static const manifestVersion = 1;

  Future<ExportResult> export(ExportOptions options) async {
    final jobId = const Uuid().v4();
    final createdAt = _clock().toUtc().millisecondsSinceEpoch;
    await db.insert('export_jobs', {
      'id': jobId,
      'created_at': createdAt,
      'status': 'running',
      'profile': options.profile.name,
    });
    try {
      final result = await _build(jobId, options);
      await db.update(
        'export_jobs',
        {
          'completed_at': _clock().toUtc().millisecondsSinceEpoch,
          'status': 'completed',
          'file_name': p.basename(result.file.path),
          'byte_size': result.byteSize,
          'entry_count': result.entryCount,
        },
        where: 'id = ?',
        whereArgs: [jobId],
      );
      return result;
    } on Object catch (error) {
      await db.update(
        'export_jobs',
        {'completed_at': _clock().toUtc().millisecondsSinceEpoch, 'status': 'failed', 'error': error.toString()},
        where: 'id = ?',
        whereArgs: [jobId],
      );
      rethrow;
    }
  }

  Future<ExportResult> _build(String jobId, ExportOptions options) async {
    final sinceMs = options.since?.toUtc().millisecondsSinceEpoch;
    final entries = await db.query(
      'scan_entries',
      where: sinceMs == null ? null : 'scanned_at >= ?',
      whereArgs: sinceMs == null ? null : [sinceMs],
      orderBy: 'scanned_at',
    );
    final ids = entries.map((row) => row['id']! as String).toList();

    final reports = <Map<String, Object?>>[];
    final indicators = <Map<String, Object?>>[];
    final hops = <Map<String, Object?>>[];
    final events = <Map<String, Object?>>[];
    final artifactRows = <Map<String, Object?>>[];
    for (final id in ids) {
      final entryReports = await db.query('analysis_report_copies', where: 'scan_entry_id = ?', whereArgs: [id]);
      reports.addAll(entryReports);
      for (final report in entryReports) {
        final reportId = report['id']! as String;
        indicators.addAll(
          await db.query(
            'analysis_indicators',
            where: 'report_copy_id = ?',
            whereArgs: [reportId],
            orderBy: 'position',
          ),
        );
        hops.addAll(
          await db.query('redirect_hops', where: 'report_copy_id = ?', whereArgs: [reportId], orderBy: 'sequence'),
        );
      }
      events.addAll(
        await db.query('scan_process_events', where: 'scan_entry_id = ?', whereArgs: [id], orderBy: 'occurred_at'),
      );
      artifactRows.addAll(await db.query('local_artifacts', where: 'scan_entry_id = ?', whereArgs: [id]));
      for (final reportRow in entryReports) {
        artifactRows.addAll(
          await db.query('local_artifacts', where: 'report_copy_id = ?', whereArgs: [reportRow['id']! as String]),
        );
      }
    }

    final complete = options.profile == ExportProfile.complete;
    final catalog = !complete && indicators.isNotEmpty
        ? IndicatorCatalog.fromJson(await rootBundle.loadString(IndicatorCatalog.assetPath))
        : null;
    final archive = Archive()
      ..addFile(_textFile('scan_entries.csv', _scanEntriesCsv(entries, complete: complete)))
      ..addFile(_textFile('analysis_reports.csv', _reportsCsv(reports, complete: complete)))
      ..addFile(_textFile('analysis_indicators.csv', _indicatorsCsv(indicators, complete: complete, catalog: catalog)))
      ..addFile(_textFile('redirect_hops.csv', _hopsCsv(hops, complete: complete)))
      ..addFile(_textFile('scan_process_events.csv', _eventsCsv(events, complete: complete)));

    final includedPaths = <String, String>{};
    for (final (index, row) in artifactRows.indexed) {
      final include = switch (row['artifact_type']) {
        'qrSnapshot' || 'fullFrame' => options.includeSnapshots,
        'pageScreenshot' || 'thumbnail' => options.includeArtifacts,
        _ => false,
      };
      if (!include) {
        continue;
      }
      final relativePath = row['relative_path']! as String;
      final extension = switch (row['mime_type']) {
        'image/png' => '.png',
        'image/jpeg' => '.jpg',
        'image/webp' => '.webp',
        _ => null,
      };
      final file = artifacts.fileFor(relativePath);
      if (extension == null ||
          !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(relativePath) ||
          !p.isWithin(directories.artifacts.path, file.path) ||
          !file.existsSync()) {
        continue;
      }
      final bytes = await file.readAsBytes();
      // Older rows can contain content-derived names. Use archive-local names
      // for redacted images and mirror them in the artifact table.
      final name = complete ? relativePath : 'image-$index$extension';
      archive.addFile(ArchiveFile('artifacts/$name', bytes.length, bytes));
      includedPaths[row['id']! as String] = name;
    }
    archive.addFile(_textFile('artifacts.csv', _artifactsCsv(artifactRows, includedPaths, complete: complete)));

    final manifest = jsonEncode({
      'manifestVersion': manifestVersion,
      'application': 'Quisby-Rhinestone',
      'createdAtUtc': CsvCodec.iso8601(_clock().toUtc().millisecondsSinceEpoch),
      'profile': options.profile.name,
      'filters': {'sinceUtc': options.since?.toUtc().toIso8601String()},
      'counts': {
        'scanEntries': entries.length,
        'analysisReports': reports.length,
        'analysisIndicators': indicators.length,
        'redirectHops': hops.length,
        'scanProcessEvents': events.length,
        'artifactRecords': artifactRows.length,
        'artifactFiles': includedPaths.length,
      },
      'notes': [
        if (!complete)
          'Redacted profile: addresses contain origins only. Raw content, free text, and stored hashes are omitted.',
        if (includedPaths.isNotEmpty) 'Included images may show readable codes or private information.',
        'Timestamps are ISO 8601 UTC. Values starting with =, +, -, @, tab or carriage return are apostrophe-escaped.',
        'Report copies are historical snapshots captured at analysis time, not live results.',
      ],
    });
    archive.addFile(_textFile('manifest.json', manifest));

    final zipBytes = ZipEncoder().encode(archive);
    final fileName = 'quisby-export-${DateTime.now().toUtc().toIso8601String().replaceAll(':', '-')}.zip';
    final file = File(p.join(directories.temporary.path, fileName));
    await file.writeAsBytes(zipBytes, flush: true);
    return ExportResult(file: file, entryCount: entries.length, byteSize: zipBytes.length, jobId: jobId);
  }

  ArchiveFile _textFile(String name, String content) {
    final bytes = utf8.encode(content);
    return ArchiveFile(name, bytes.length, bytes);
  }

  String? _origin(Object? value) => value is String ? UrlHeuristics.parseWebUrl(value)?.uri.origin : null;

  String _scanEntriesCsv(List<Map<String, Object?>> rows, {required bool complete}) => CsvCodec.encode([
    [
      'id',
      'scanned_at',
      'source',
      'payload_type',
      'payload_preview',
      if (complete) 'payload_full',
      'payload_sensitive',
      'payload_size',
      'payload_hash',
      if (complete) 'classification_json',
      if (complete) 'local_heuristics_json',
      'local_severity',
      'verdict',
      'remote_analysis_id',
      'analysis_status',
      'is_pinned',
    ],
    for (final row in rows)
      [
        row['id'],
        CsvCodec.iso8601(row['scanned_at']! as int),
        row['source'],
        row['payload_type'],
        if (complete)
          row['payload_preview']
        else if (row['payload_type'] == PayloadType.url.name)
          _origin(row['payload_preview'])
        else
          null,
        if (complete) row['payload_full'],
        row['payload_sensitive'],
        if (complete) row['payload_size'] else null,
        if (complete) row['payload_hash'] else null,
        if (complete) row['classification_json'],
        if (complete) row['local_heuristics_json'],
        row['local_severity'],
        row['verdict'],
        if (complete) row['remote_analysis_id'] else null,
        row['analysis_status'],
        row['is_pinned'],
      ],
  ]);

  String _reportsCsv(List<Map<String, Object?>> rows, {required bool complete}) => CsvCodec.encode([
    [
      'id',
      'scan_entry_id',
      'remote_analysis_id',
      'input_url',
      'final_url',
      'risk_score',
      'risk_level',
      'confidence',
      'summary',
      'report_json',
      'report_version',
      'captured_at',
      'backend_expires_at',
    ],
    for (final row in rows)
      [
        row['id'],
        row['scan_entry_id'],
        if (complete) row['remote_analysis_id'] else null,
        if (complete) row['input_url'] else _origin(row['input_url']),
        if (complete) row['final_url'] else _origin(row['final_url']),
        row['risk_score'],
        row['risk_level'],
        row['confidence'],
        if (complete) row['summary'] else null,
        if (complete) row['report_json'] else null,
        row['report_version'],
        CsvCodec.iso8601(row['captured_at']! as int),
        if (row['backend_expires_at'] != null) CsvCodec.iso8601(row['backend_expires_at']! as int) else null,
      ],
  ]);

  String _indicatorsCsv(
    List<Map<String, Object?>> rows, {
    required bool complete,
    required IndicatorCatalog? catalog,
  }) => CsvCodec.encode([
    ['report_copy_id', 'position', 'code', 'category', 'severity', 'confidence', 'message'],
    for (final row in rows)
      [
        row['report_copy_id'],
        row['position'],
        if (complete || catalog?.entries.containsKey(row['code']) == true) row['code'] else null,
        row['category'],
        row['severity'],
        row['confidence'],
        if (complete) row['message'] else null,
      ],
  ]);

  String _hopsCsv(List<Map<String, Object?>> rows, {required bool complete}) => CsvCodec.encode([
    ['report_copy_id', 'sequence', 'url', 'status_code'],
    for (final row in rows)
      [row['report_copy_id'], row['sequence'], if (complete) row['url'] else _origin(row['url']), row['status_code']],
  ]);

  String _eventsCsv(List<Map<String, Object?>> rows, {required bool complete}) => CsvCodec.encode([
    ['scan_entry_id', 'stage', 'occurred_at', 'detail_json'],
    for (final row in rows)
      [
        row['scan_entry_id'],
        row['stage'],
        CsvCodec.iso8601(row['occurred_at']! as int),
        if (complete) row['detail_json'] else null,
      ],
  ]);

  String _artifactsCsv(List<Map<String, Object?>> rows, Map<String, String> includedPaths, {required bool complete}) =>
      CsvCodec.encode([
        [
          'id',
          'scan_entry_id',
          'report_copy_id',
          'artifact_type',
          'storage_class',
          'relative_path',
          'mime_type',
          'byte_size',
          'width',
          'height',
          'sha256',
          'created_at',
        ],
        for (final row in rows)
          [
            row['id'],
            row['scan_entry_id'],
            row['report_copy_id'],
            row['artifact_type'],
            row['storage_class'],
            if (complete) row['relative_path'] else includedPaths[row['id']],
            if (complete || includedPaths.containsKey(row['id'])) row['mime_type'] else null,
            if (complete || includedPaths.containsKey(row['id'])) row['byte_size'] else null,
            if (complete || includedPaths.containsKey(row['id'])) row['width'] else null,
            if (complete || includedPaths.containsKey(row['id'])) row['height'] else null,
            if (complete) row['sha256'] else null,
            CsvCodec.iso8601(row['created_at']! as int),
          ],
      ]);
}
