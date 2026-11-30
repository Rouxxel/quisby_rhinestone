import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/core/platform/backup_exclusion.dart';
import 'package:quisby_rhinestone/core/storage/app_directories.dart';

class RecordingBackupExclusion extends BackupExclusion {
  new() : super(platform: TargetPlatform.iOS);

  final excluded = <String>[];

  @override
  Future<bool> exclude(String path) async {
    excluded.add(path);
    return true;
  }
}

void main() {
  late Directory sandbox;

  setUp(
    () async => sandbox = await Directory.systemTemp.createTemp('qr-dirs-'),
  );
  tearDown(() => sandbox.delete(recursive: true));

  Future<AppDirectories> resolve(RecordingBackupExclusion exclusion) =>
      AppDirectories.resolve(
        supportDirectory: () async =>
            Directory(p.join(sandbox.path, 'support')),
        temporaryDirectory: () async => Directory(p.join(sandbox.path, 'tmp')),
        backupExclusion: exclusion,
      );

  test('creates the private directory layout', () async {
    final directories = await resolve(RecordingBackupExclusion());
    for (final directory in [
      directories.root,
      directories.database,
      directories.artifacts,
      directories.exports,
      directories.temporary,
    ]) {
      expect(directory.existsSync(), isTrue, reason: directory.path);
    }
    expect(p.basename(directories.root.path), AppDirectories.rootName);
    expect(
      p.isWithin(directories.root.path, directories.database.path),
      isTrue,
    );
  });

  test('excludes every persistent directory from backups', () async {
    final exclusion = RecordingBackupExclusion();
    final directories = await resolve(exclusion);
    expect(
      exclusion.excluded,
      directories.backupExcluded.map((d) => d.path).toList(),
    );
    expect(exclusion.excluded, isNot(contains(directories.temporary.path)));
  });

  test('owns only paths inside application directories', () async {
    final directories = await resolve(RecordingBackupExclusion());
    expect(
      directories.owns(p.join(directories.artifacts.path, 'shot.jpg')),
      isTrue,
    );
    expect(
      directories.owns(p.join(directories.temporary.path, 'x', 'y.tmp')),
      isTrue,
    );
    expect(directories.owns(directories.root.path), isFalse);
    expect(
      directories.owns(p.join(directories.root.path, '..', 'outside.txt')),
      isFalse,
    );
    expect(
      directories.owns(p.join(sandbox.path, 'support', 'other_app', 'file')),
      isFalse,
    );
    expect(directories.owns('/etc/passwd'), isFalse);
  });

  test('resolving twice is idempotent', () async {
    await resolve(RecordingBackupExclusion());
    final again = await resolve(RecordingBackupExclusion());
    expect(again.database.existsSync(), isTrue);
  });
}
