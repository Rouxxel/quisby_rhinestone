import 'dart:convert';
import 'dart:typed_data';

import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/data/artifact_store.dart';
import 'package:quisby_rhinestone/data/payload_codec.dart';
import 'package:quisby_rhinestone/features/payload_result/payload.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// Pipeline stages recorded in `scan_process_events`.
enum ProcessStage {
  detected,
  decoded,
  classified,
  heuristics,
  remoteRequested,
  remoteCompleted,
  quickCheckRequested,
  quickCheckCompleted,
  reportSaved,
  exportCreated,
}

/// One row of the history list: scan metadata, redacted preview, verdict, and snapshot path.
class HistoryEntry {
  const new({
    required this.id,
    required this.scannedAt,
    required this.payloadType,
    required this.preview,
    required this.sensitive,
    this.verdict,
    this.localSeverity,
    this.snapshotPath,
  });

  factory fromRow(Map<String, Object?> row) => HistoryEntry(
    id: row['id']! as String,
    scannedAt: DateTime.fromMillisecondsSinceEpoch(row['scanned_at']! as int, isUtc: true),
    payloadType: PayloadType.values.byName(row['payload_type']! as String),
    preview: row['payload_preview']! as String,
    sensitive: row['payload_sensitive'] == 1,
    verdict: row['verdict'] == null ? null : RiskLevel.fromApi(row['verdict']! as String),
    localSeverity: row['local_severity'] as String?,
    snapshotPath: row['snapshot_path'] as String?,
  );

  final String id;
  final DateTime scannedAt;
  final PayloadType payloadType;
  final String preview;
  final bool sensitive;
  final RiskLevel? verdict;
  final String? localSeverity;
  final String? snapshotPath;
}

/// One pipeline event of a scan, with its stage, timestamp, and optional detail.
class ProcessEvent {
  const new(this.stage, this.occurredAt, this.detail);

  final ProcessStage stage;
  final DateTime occurredAt;
  final Map<String, Object?>? detail;
}

/// Historical copy of a sandbox report captured at analysis time; never a live result.
class ReportCopy {
  const new({required this.capturedAt, required this.report, this.screenshotPath});

  /// When the report was captured; it is a historical copy, never live.
  final DateTime capturedAt;
  final Map<String, Object?> report;
  final String? screenshotPath;
}

/// Everything shown for one saved scan: entry, payload, classification, events, and optional report copy.
class HistoryDetail {
  const new({
    required this.entry,
    required this.payloadFull,
    required this.classification,
    required this.heuristics,
    required this.events,
    this.reportCopy,
  });

  final HistoryEntry entry;
  final String? payloadFull;
  final Map<String, Object?> classification;
  final List<Map<String, Object?>> heuristics;
  final List<ProcessEvent> events;
  final ReportCopy? reportCopy;
}

/// Filters for the history list: payload types, verdicts, earliest date, and search text.
class HistoryFilter {
  const new({
    this.types = const {},
    this.verdicts = const {},
    this.includeNullVerdict = false,
    this.since,
    this.search,
  });

  final Set<PayloadType> types;
  final Set<RiskLevel> verdicts;

  /// Include entries that have no verdict yet (never analyzed). SQL NULL never
  /// matches an IN clause, so without this those rows are invisible to verdict filters.
  final bool includeNullVerdict;
  final DateTime? since;
  final String? search;
}

/// Reads and writes scan entries, report copies, artifacts, and process events in SQLite.
class ScanRepository {
  new(this.db, this.artifacts, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Database db;
  final ArtifactStore artifacts;
  final DateTime Function() _clock;

  int get _now => _clock().toUtc().millisecondsSinceEpoch;

  /// Stores a scan, its pipeline events, and its snapshot in one transaction.
  Future<String> saveScan(ScanResult result, {bool snapshotIsFullFrame = false}) async {
    final payload = result.payload;
    final id = const Uuid().v4();
    final scannedAt = result.scannedAt.toUtc().millisecondsSinceEpoch;
    final snapshot = result.snapshot == null ? null : await artifacts.write(result.snapshot!, mimeType: 'image/png');
    try {
      await db.transaction((txn) async {
        await txn.insert('scan_entries', {
          'id': id,
          'scanned_at': scannedAt,
          'source': result.source.name,
          'payload_type': payload.type.name,
          'payload_preview': PayloadCodec.preview(payload),
          'payload_full': PayloadCodec.full(payload),
          'payload_sensitive': payload.isSensitive ? 1 : 0,
          'payload_size': payload.raw.length,
          'payload_hash': PayloadCodec.hash(payload),
          'classification_json': jsonEncode(PayloadCodec.classification(payload)),
          'local_heuristics_json': jsonEncode(PayloadCodec.heuristics(payload)),
          'local_severity': PayloadCodec.highestSeverity(payload),
          'created_at': _now,
          'updated_at': _now,
        });
        for (final stage in [ProcessStage.detected, ProcessStage.decoded, ProcessStage.classified]) {
          await _event(
            txn,
            id,
            stage,
            at: scannedAt,
            detail: stage == ProcessStage.classified ? {'type': payload.type.name} : null,
          );
        }
        await _event(
          txn,
          id,
          ProcessStage.heuristics,
          at: scannedAt,
          detail: {'warnings': PayloadCodec.heuristics(payload).length},
        );
        if (snapshot != null) {
          await _insertArtifact(
            txn,
            snapshot,
            type: snapshotIsFullFrame ? ArtifactType.fullFrame : ArtifactType.qrSnapshot,
            scanEntryId: id,
          );
        }
      });
    } on Object {
      if (snapshot != null) {
        await artifacts.delete(snapshot.relativePath);
      }
      rethrow;
    }
    return id;
  }

  Future<void> recordEvent(String scanEntryId, ProcessStage stage, {Map<String, Object?>? detail}) =>
      _event(db, scanEntryId, stage, at: _now, detail: detail);

  Future<void> _event(
    DatabaseExecutor executor,
    String id,
    ProcessStage stage, {
    required int at,
    Map<String, Object?>? detail,
  }) => executor.insert('scan_process_events', {
    'scan_entry_id': id,
    'stage': stage.name,
    'occurred_at': at,
    'detail_json': detail == null ? null : jsonEncode(detail),
  });

  Future<void> _insertArtifact(
    DatabaseExecutor executor,
    StoredArtifact artifact, {
    required ArtifactType type,
    String? scanEntryId,
    String? reportCopyId,
    StorageClass storageClass = StorageClass.retained,
  }) => executor.insert('local_artifacts', {
    'id': const Uuid().v4(),
    'scan_entry_id': scanEntryId,
    'report_copy_id': reportCopyId,
    'artifact_type': type.name,
    'storage_class': storageClass.name,
    'relative_path': artifact.relativePath,
    'mime_type': artifact.mimeType,
    'byte_size': artifact.byteSize,
    'width': artifact.width,
    'height': artifact.height,
    'sha256': artifact.sha256,
    'created_at': _now,
  });

  /// Stores a sanitized copy of a backend report (and its screenshot) for an entry.
  Future<String> saveReportCopy(
    String scanEntryId,
    Map<String, Object?> report, {
    Uint8List? screenshot,
    String screenshotMimeType = 'image/jpeg',
  }) async {
    final id = const Uuid().v4();
    final stored = screenshot == null
        ? null
        : await artifacts.write(
            screenshot,
            mimeType: screenshotMimeType,
            extension: screenshotMimeType.split('/').last,
          );
    final indicators = (report['indicators'] as List<Object?>? ?? const []).cast<Map<String, Object?>>();
    final redirects = (report['redirects'] as List<Object?>? ?? const []).cast<Map<String, Object?>>();
    final expiresAt = DateTime.tryParse(report['expiresAt'] as String? ?? '');
    try {
      await db.transaction((txn) async {
        await txn.insert('analysis_report_copies', {
          'id': id,
          'scan_entry_id': scanEntryId,
          'remote_analysis_id': report['analysisId'],
          'input_url': report['inputUrl'] ?? '',
          'final_url': report['finalUrl'],
          'risk_score': report['riskScore'],
          'risk_level': report['riskLevel'],
          'confidence': report['confidence'],
          'summary': report['summary'],
          'report_json': jsonEncode(report),
          'report_version': 1,
          'captured_at': _now,
          'backend_expires_at': expiresAt?.millisecondsSinceEpoch,
          'created_at': _now,
          'updated_at': _now,
        });
        for (final (index, indicator) in indicators.indexed) {
          await txn.insert('analysis_indicators', {
            'report_copy_id': id,
            'position': index,
            'code': indicator['code'] ?? '',
            'category': indicator['category'] ?? '',
            'severity': indicator['severity'] ?? '',
            'confidence': indicator['confidence'] ?? '',
            'message': indicator['message'] ?? '',
          });
        }
        for (final hop in redirects) {
          await txn.insert('redirect_hops', {
            'report_copy_id': id,
            'sequence': hop['sequence'] ?? 0,
            'url': hop['url'] ?? '',
            'status_code': hop['statusCode'],
          });
        }
        if (stored != null) {
          await _insertArtifact(
            txn,
            stored,
            type: ArtifactType.pageScreenshot,
            reportCopyId: id,
            storageClass: StorageClass.cache,
          );
        }
        await txn.update(
          'scan_entries',
          {
            'verdict': report['riskLevel'],
            'remote_analysis_id': report['analysisId'],
            'analysis_status': report['status'],
            'updated_at': _now,
          },
          where: 'id = ?',
          whereArgs: [scanEntryId],
        );
        await _event(txn, scanEntryId, ProcessStage.reportSaved, at: _now, detail: {'riskLevel': report['riskLevel']});
      });
    } on Object {
      if (stored != null) {
        await artifacts.delete(stored.relativePath);
      }
      rethrow;
    }
    return id;
  }

  static const _listColumns = '''
    e.id, e.scanned_at, e.payload_type, e.payload_preview, e.payload_sensitive, e.verdict, e.local_severity,
    (SELECT a.relative_path FROM local_artifacts a WHERE a.scan_entry_id = e.id
       AND a.artifact_type IN ('qrSnapshot', 'fullFrame') ORDER BY a.created_at LIMIT 1) AS snapshot_path''';

  /// Newest-first history with optional filters and pagination.
  Future<List<HistoryEntry>> list({
    HistoryFilter filter = const HistoryFilter(),
    int limit = 50,
    int offset = 0,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (filter.types.isNotEmpty) {
      where.add('e.payload_type IN (${List.filled(filter.types.length, '?').join(', ')})');
      args.addAll(filter.types.map((type) => type.name));
    }
    if (filter.verdicts.isNotEmpty && filter.includeNullVerdict) {
      where.add('(e.verdict IN (${List.filled(filter.verdicts.length, '?').join(', ')}) OR e.verdict IS NULL)');
      args.addAll(filter.verdicts.map((verdict) => verdict.apiValue));
    } else if (filter.verdicts.isNotEmpty) {
      where.add('e.verdict IN (${List.filled(filter.verdicts.length, '?').join(', ')})');
      args.addAll(filter.verdicts.map((verdict) => verdict.apiValue));
    } else if (filter.includeNullVerdict) {
      where.add('e.verdict IS NULL');
    }
    if (filter.since != null) {
      where.add('e.scanned_at >= ?');
      args.add(filter.since!.toUtc().millisecondsSinceEpoch);
    }
    final search = filter.search?.trim();
    if (search != null && search.isNotEmpty) {
      where.add(r"e.payload_preview LIKE ? ESCAPE '\'");
      args.add('%${search.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%');
    }
    final rows = await db.rawQuery(
      'SELECT $_listColumns FROM scan_entries e ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY e.scanned_at DESC, e.id LIMIT ? OFFSET ?',
      [...args, limit, offset],
    );
    return rows.map(HistoryEntry.fromRow).toList();
  }

  Future<HistoryDetail?> detail(String id) async {
    final rows = await db.rawQuery(
      'SELECT $_listColumns, e.payload_full, e.classification_json, e.local_heuristics_json FROM scan_entries e WHERE e.id = ?',
      [id],
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.first;
    final events = await db.query(
      'scan_process_events',
      where: 'scan_entry_id = ?',
      whereArgs: [id],
      orderBy: 'occurred_at, id',
    );
    final reports = await db.query(
      'analysis_report_copies',
      where: 'scan_entry_id = ?',
      whereArgs: [id],
      orderBy: 'captured_at DESC',
      limit: 1,
    );
    ReportCopy? reportCopy;
    if (reports.isNotEmpty) {
      final screenshot = await db.query(
        'local_artifacts',
        columns: ['relative_path'],
        where: 'report_copy_id = ? AND artifact_type = ?',
        whereArgs: [reports.first['id'], ArtifactType.pageScreenshot.name],
        limit: 1,
      );
      reportCopy = ReportCopy(
        capturedAt: DateTime.fromMillisecondsSinceEpoch(reports.first['captured_at']! as int, isUtc: true),
        report: (jsonDecode(reports.first['report_json']! as String) as Map).cast<String, Object?>(),
        screenshotPath: screenshot.isEmpty ? null : screenshot.first['relative_path'] as String?,
      );
    }
    return HistoryDetail(
      entry: HistoryEntry.fromRow(row),
      payloadFull: row['payload_full'] as String?,
      classification: (jsonDecode(row['classification_json']! as String) as Map).cast<String, Object?>(),
      heuristics: (jsonDecode(row['local_heuristics_json']! as String) as List).cast<Map<String, Object?>>(),
      events: [
        for (final event in events)
          ProcessEvent(
            ProcessStage.values.byName(event['stage']! as String),
            DateTime.fromMillisecondsSinceEpoch(event['occurred_at']! as int, isUtc: true),
            event['detail_json'] == null
                ? null
                : (jsonDecode(event['detail_json']! as String) as Map).cast<String, Object?>(),
          ),
      ],
      reportCopy: reportCopy,
    );
  }

  /// Deletes one entry with its report copies, events, and artifact files.
  Future<void> delete(String id) async {
    final paths = await db.rawQuery(
      'SELECT relative_path FROM local_artifacts WHERE scan_entry_id = ? '
      'OR report_copy_id IN (SELECT id FROM analysis_report_copies WHERE scan_entry_id = ?)',
      [id, id],
    );
    await db.transaction((txn) async {
      await txn.delete(
        'local_artifacts',
        where: 'report_copy_id IN (SELECT id FROM analysis_report_copies WHERE scan_entry_id = ?)',
        whereArgs: [id],
      );
      await txn.delete('scan_entries', where: 'id = ?', whereArgs: [id]);
    });
    for (final row in paths) {
      await artifacts.delete(row['relative_path']! as String);
    }
  }

  Future<int> count() async => Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM scan_entries')) ?? 0;
}
