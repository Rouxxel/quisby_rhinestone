import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quisby_rhinestone/core/platform/backup_exclusion.dart';

/// Application-private directories for local-only data.
///
/// All persistent scan data lives under the application support directory
/// (never the user-visible Documents folder) and is excluded from backups.
class AppDirectories {
  const new({
    required this.root,
    required this.database,
    required this.artifacts,
    required this.exports,
    required this.temporary,
  });

  /// `<support>/quisby_rhinestone`
  final Directory root;

  /// SQLite database files.
  final Directory database;

  /// QR snapshots, page screenshots, and thumbnails.
  final Directory artifacts;

  /// Generated export archives (deleted after sharing).
  final Directory exports;

  /// Transient files that are safe to clear at any time.
  final Directory temporary;

  /// Directories whose contents must never enter operating-system backups.
  List<Directory> get backupExcluded => [root, database, artifacts, exports];

  static const rootName = 'quisby_rhinestone';

  /// Creates the directory layout and applies backup exclusion.
  static Future<AppDirectories> resolve({
    Future<Directory> Function()? supportDirectory,
    Future<Directory> Function()? temporaryDirectory,
    BackupExclusion? backupExclusion,
  }) async {
    final support =
        await (supportDirectory ?? getApplicationSupportDirectory)();
    final temp = await (temporaryDirectory ?? getTemporaryDirectory)();
    final root = Directory(p.join(support.path, rootName));
    final directories = AppDirectories(
      root: root,
      database: Directory(p.join(root.path, 'database')),
      artifacts: Directory(p.join(root.path, 'artifacts')),
      exports: Directory(p.join(root.path, 'exports')),
      temporary: Directory(p.join(temp.path, rootName)),
    );
    for (final directory in [
      ...directories.backupExcluded,
      directories.temporary,
    ]) {
      await directory.create(recursive: true);
    }
    final exclusion = backupExclusion ?? BackupExclusion();
    for (final directory in directories.backupExcluded) {
      await exclusion.exclude(directory.path);
    }
    return directories;
  }

  /// Whether [path] lies inside an application-owned directory.
  ///
  /// Cleanup code must check this before deleting anything.
  bool owns(String path) {
    final normalized = p.normalize(p.absolute(path));
    return [root, temporary].any((directory) {
      final base = p.normalize(p.absolute(directory.path));
      return normalized != base && p.isWithin(base, normalized);
    });
  }
}
