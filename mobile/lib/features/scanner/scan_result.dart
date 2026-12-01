import 'dart:typed_data';

import 'package:quisby_rhinestone/features/payload_result/payload.dart';

/// How a scan was captured: live camera or a gallery image.
enum ScanSource { camera, gallery }

/// One scan, handed from the scanner to the result screen.
class ScanResult {
  const new({required this.payload, required this.scannedAt, required this.source, this.snapshot, this.entryId});

  final QrPayload payload;
  final DateTime scannedAt;
  final ScanSource source;

  /// Cropped PNG of the QR code (never the full camera frame unless enabled).
  final Uint8List? snapshot;

  /// Local history entry id, or `null` in session-only mode.
  final String? entryId;

  ScanResult withEntryId(String? id) =>
      ScanResult(payload: payload, scannedAt: scannedAt, source: source, snapshot: snapshot, entryId: id);
}
