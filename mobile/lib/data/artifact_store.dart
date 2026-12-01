import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:quisby_rhinestone/core/storage/app_directories.dart';
import 'package:uuid/uuid.dart';

/// What an artifact file depicts: cropped code snapshot, opt-in full frame, sandbox page screenshot, or thumbnail.
enum ArtifactType { qrSnapshot, fullFrame, pageScreenshot, thumbnail }

/// `retained` artifacts belong to history entries; `cache` artifacts may be
/// evicted first when the storage cap is exceeded.
enum StorageClass { retained, cache }

class StoredArtifact {
  const new({
    required this.relativePath,
    required this.mimeType,
    required this.byteSize,
    required this.sha256,
    this.width,
    this.height,
  });

  final String relativePath;
  final String mimeType;
  final int byteSize;
  final String sha256;
  final int? width;
  final int? height;
}

/// Writes and deletes binary artifacts in the private artifacts directory.
/// SQLite only stores their relative paths and metadata.
class ArtifactStore {
  const new(this.directories);

  final AppDirectories directories;

  Future<StoredArtifact> write(Uint8List bytes, {required String mimeType, String extension = 'png'}) async {
    final relative = '${const Uuid().v4()}.$extension';
    final file = File(p.join(directories.artifacts.path, relative));
    await file.writeAsBytes(bytes, flush: true);
    final (width, height) = await _dimensions(bytes);
    return StoredArtifact(
      relativePath: relative,
      mimeType: mimeType,
      byteSize: bytes.length,
      sha256: sha256.convert(bytes).toString(),
      width: width,
      height: height,
    );
  }

  File fileFor(String relativePath) => File(p.join(directories.artifacts.path, relativePath));

  /// Deletes an artifact file; refuses anything outside the artifacts directory.
  Future<void> delete(String relativePath) async {
    final file = fileFor(relativePath);
    if (!directories.owns(file.path) || !p.isWithin(directories.artifacts.path, file.path)) {
      throw ArgumentError.value(relativePath, 'relativePath', 'outside the artifacts directory');
    }
    if (!file.existsSync()) {
      return;
    }
    try {
      await file.delete();
    } on FileSystemException {
      // Still open elsewhere (for example, being displayed); orphan cleanup removes it later
    }
  }

  /// Size of the file on disk (0 when missing).
  int sizeOnDisk(String relativePath) {
    final file = fileFor(relativePath);
    return file.existsSync() ? file.lengthSync() : 0;
  }

  /// Relative paths of every file currently in the artifacts directory.
  List<String> filesOnDisk() => directories.artifacts.existsSync()
      ? directories.artifacts
            .listSync()
            .whereType<File>()
            .map((file) => p.relative(file.path, from: directories.artifacts.path))
            .toList()
      : const [];

  static Future<(int?, int?)> _dimensions(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final size = (descriptor.width, descriptor.height);
      descriptor.dispose();
      buffer.dispose();
      return size;
    } on Exception {
      return (null, null);
    }
  }
}
