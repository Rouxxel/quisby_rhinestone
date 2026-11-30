import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Crops the detected QR code out of a camera frame.
///
/// Only the code itself is kept (with a small margin), so faces, documents,
/// and surroundings in the frame are never stored.
abstract final class QrSnapshot {
  /// Margin around the code, relative to its size.
  static const margin = 0.12;

  /// Largest side of the stored snapshot in pixels.
  static const maxSide = 512;

  /// Bounding rectangle of [corners] with [margin], clamped to the image.
  static ui.Rect cropRect(List<ui.Offset> corners, ui.Size imageSize) {
    final xs = corners.map((c) => c.dx);
    final ys = corners.map((c) => c.dy);
    final bounds = ui.Rect.fromLTRB(xs.reduce(math.min), ys.reduce(math.min), xs.reduce(math.max), ys.reduce(math.max));
    final pad = math.max(bounds.width, bounds.height) * margin;
    return bounds.inflate(pad).intersect(ui.Offset.zero & imageSize);
  }

  /// Returns a PNG of the code, or `null` when the frame or corners are unusable.
  static Future<Uint8List?> crop(Uint8List frame, List<ui.Offset> corners) async {
    if (corners.length < 3) {
      return null;
    }
    final ui.Image image;
    try {
      final codec = await ui.instantiateImageCodec(frame);
      image = (await codec.getNextFrame()).image;
    } on Exception {
      return null;
    }
    final rect = cropRect(corners, ui.Size(image.width.toDouble(), image.height.toDouble()));
    if (rect.isEmpty) {
      image.dispose();
      return null;
    }
    final scale = math.min(1, maxSide / math.max(rect.width, rect.height)).toDouble();
    final width = math.max(1, (rect.width * scale).round());
    final height = math.max(1, (rect.height * scale).round());
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      rect,
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final cropped = await recorder.endRecording().toImage(width, height);
    final bytes = await cropped.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    cropped.dispose();
    return bytes?.buffer.asUint8List();
  }
}
