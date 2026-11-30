import 'package:sqflite/sqflite.dart';

/// Local-only SQLite archive. Nothing in it is ever synchronized; it lives in
/// the backup-excluded application directory (see `AppDirectories`).
///
/// Timestamps are Unix milliseconds (UTC) and converted to ISO 8601 at export.
abstract final class AppDatabase {
  static const fileName = 'quisby_rhinestone.db';
  static const version = 1;

  /// Ordered migrations: index 0 creates version 1, index 1 upgrades 1 -> 2, ...
  static final List<List<String>> migrations = [_v1];

  static Future<Database> open(String path, {DatabaseFactory? factory}) => (factory ?? databaseFactory).openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: version,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        // Must be set before the first table exists; lets bulk deletions return space to the OS
        await db.execute('PRAGMA auto_vacuum = INCREMENTAL');
      },
      onCreate: (db, _) => _migrate(db, 0, version),
      onUpgrade: _migrate,
    ),
  );

  static Future<void> _migrate(Database db, int from, int to) async {
    await db.transaction((txn) async {
      for (var step = from; step < to; step++) {
        for (final statement in migrations[step]) {
          await txn.execute(statement);
        }
      }
    });
  }

  static const _v1 = [
    '''
    CREATE TABLE scan_entries (
      id TEXT PRIMARY KEY,
      scanned_at INTEGER NOT NULL,
      source TEXT NOT NULL,
      payload_type TEXT NOT NULL,
      payload_preview TEXT NOT NULL,
      payload_full TEXT,
      payload_sensitive INTEGER NOT NULL DEFAULT 0,
      payload_size INTEGER NOT NULL,
      payload_hash TEXT NOT NULL,
      classification_json TEXT NOT NULL,
      local_heuristics_json TEXT NOT NULL,
      local_severity TEXT,
      verdict TEXT,
      remote_analysis_id TEXT,
      analysis_status TEXT,
      is_pinned INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )''',
    'CREATE INDEX idx_scan_entries_scanned_at ON scan_entries(scanned_at)',
    'CREATE INDEX idx_scan_entries_payload_type ON scan_entries(payload_type)',
    'CREATE INDEX idx_scan_entries_verdict ON scan_entries(verdict)',
    'CREATE INDEX idx_scan_entries_payload_hash ON scan_entries(payload_hash)',
    '''
    CREATE TABLE analysis_report_copies (
      id TEXT PRIMARY KEY,
      scan_entry_id TEXT NOT NULL REFERENCES scan_entries(id) ON DELETE CASCADE,
      remote_analysis_id TEXT,
      input_url TEXT NOT NULL,
      final_url TEXT,
      risk_score INTEGER,
      risk_level TEXT,
      confidence TEXT,
      summary TEXT,
      report_json TEXT NOT NULL,
      report_version INTEGER NOT NULL,
      captured_at INTEGER NOT NULL,
      backend_expires_at INTEGER,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )''',
    'CREATE INDEX idx_report_copies_scan_entry ON analysis_report_copies(scan_entry_id)',
    '''
    CREATE TABLE analysis_indicators (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      report_copy_id TEXT NOT NULL REFERENCES analysis_report_copies(id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      code TEXT NOT NULL,
      category TEXT NOT NULL,
      severity TEXT NOT NULL,
      confidence TEXT NOT NULL,
      message TEXT NOT NULL
    )''',
    'CREATE INDEX idx_indicators_report_copy ON analysis_indicators(report_copy_id)',
    '''
    CREATE TABLE redirect_hops (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      report_copy_id TEXT NOT NULL REFERENCES analysis_report_copies(id) ON DELETE CASCADE,
      sequence INTEGER NOT NULL,
      url TEXT NOT NULL,
      status_code INTEGER
    )''',
    'CREATE INDEX idx_redirect_hops_report_copy ON redirect_hops(report_copy_id)',
    '''
    CREATE TABLE local_artifacts (
      id TEXT PRIMARY KEY,
      scan_entry_id TEXT REFERENCES scan_entries(id) ON DELETE CASCADE,
      report_copy_id TEXT REFERENCES analysis_report_copies(id) ON DELETE CASCADE,
      artifact_type TEXT NOT NULL,
      storage_class TEXT NOT NULL,
      relative_path TEXT NOT NULL UNIQUE,
      mime_type TEXT NOT NULL,
      byte_size INTEGER NOT NULL,
      width INTEGER,
      height INTEGER,
      sha256 TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      last_accessed_at INTEGER
    )''',
    'CREATE INDEX idx_artifacts_scan_entry ON local_artifacts(scan_entry_id)',
    'CREATE INDEX idx_artifacts_report_copy ON local_artifacts(report_copy_id)',
    'CREATE INDEX idx_artifacts_created_at ON local_artifacts(created_at)',
    '''
    CREATE TABLE scan_process_events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      scan_entry_id TEXT NOT NULL REFERENCES scan_entries(id) ON DELETE CASCADE,
      stage TEXT NOT NULL,
      occurred_at INTEGER NOT NULL,
      detail_json TEXT
    )''',
    'CREATE INDEX idx_process_events_scan_entry ON scan_process_events(scan_entry_id)',
    '''
    CREATE TABLE export_jobs (
      id TEXT PRIMARY KEY,
      created_at INTEGER NOT NULL,
      completed_at INTEGER,
      status TEXT NOT NULL,
      profile TEXT NOT NULL,
      file_name TEXT,
      byte_size INTEGER,
      entry_count INTEGER,
      error TEXT
    )''',
  ];
}
