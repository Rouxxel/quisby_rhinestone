import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/core/platform/backup_exclusion.dart';
import 'package:quisby_rhinestone/core/storage/app_directories.dart';
import 'package:quisby_rhinestone/data/artifact_store.dart';
import 'package:quisby_rhinestone/data/database/app_database.dart';
import 'package:quisby_rhinestone/data/scan_repository.dart';
import 'package:quisby_rhinestone/data/storage_service.dart';
import 'package:quisby_rhinestone/features/payload_result/payload_classifier.dart';
import 'package:quisby_rhinestone/features/scanner/scan_result.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _NoBackupExclusion extends BackupExclusion {
  new() : super(platform: TargetPlatform.android);
}

/// Temporary on-disk storage (real files, real SQLite) for tests.
class TestStorage {
  new _(this.sandbox, this.directories, this.db, this.clock);

  final Directory sandbox;
  final AppDirectories directories;
  final Database db;
  final MutableClock clock;

  late final artifacts = ArtifactStore(directories);
  late final repository = ScanRepository(db, artifacts, clock: clock.call);
  late final storage = StorageService(db, artifacts, directories, clock: clock.call);

  static Future<TestStorage> create() async {
    sqfliteFfiInit();
    final sandbox = await Directory.systemTemp.createTemp('qr-storage-');
    final directories = await AppDirectories.resolve(
      supportDirectory: () async => Directory(p.join(sandbox.path, 'support')),
      temporaryDirectory: () async => Directory(p.join(sandbox.path, 'tmp')),
      backupExclusion: _NoBackupExclusion(),
    );
    final db = await AppDatabase.open(
      p.join(directories.database.path, AppDatabase.fileName),
      factory: databaseFactoryFfi,
    );
    return TestStorage._(sandbox, directories, db, MutableClock(DateTime.utc(2026, 11, 30, 12)));
  }

  Future<void> dispose() async {
    await db.close();
    await sandbox.delete(recursive: true);
  }

  ScanResult scan(String raw, {DateTime? at, Uint8List? snapshot}) => ScanResult(
    payload: PayloadClassifier.classify(raw),
    scannedAt: at ?? clock(),
    source: ScanSource.camera,
    snapshot: snapshot,
  );
}

class MutableClock {
  new(this.now);

  DateTime now;

  DateTime call() => now;
}

/// A small valid PNG of the given size.
Future<Uint8List> pngBytes({int width = 32, int height = 32, int padTo = 0}) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF5B2A7A),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  // Pad with zero bytes after the PNG end chunk to simulate larger images cheaply
  return padTo > bytes.length
      ? (BytesBuilder()
              ..add(bytes)
              ..add(Uint8List(padTo - bytes.length)))
            .toBytes()
      : bytes;
}
