import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:quisby_rhinestone/features/scanner/qr_snapshot.dart';

Future<Uint8List> _frame(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF336699),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

Future<ui.Image> _decode(Uint8List png) async => (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;

void main() {
  const corners = [ui.Offset(100, 100), ui.Offset(200, 100), ui.Offset(200, 200), ui.Offset(100, 200)];

  test('crop rectangle adds a margin and stays inside the image', () {
    final rect = QrSnapshot.cropRect(corners, const ui.Size(1000, 800));
    expect(rect, const ui.Rect.fromLTRB(88, 88, 212, 212));
    final edge = QrSnapshot.cropRect(const [
      ui.Offset.zero,
      ui.Offset(50, 0),
      ui.Offset(50, 50),
    ], const ui.Size(60, 60));
    expect(edge.left, 0);
    expect(edge.right, 56);
  });

  test('crops only the code region, not the full frame', () async {
    final png = await QrSnapshot.crop(await _frame(1000, 800), corners);
    final image = await _decode(png!);
    expect((image.width, image.height), (124, 124));
  });

  test('large codes are downscaled', () async {
    final png = await QrSnapshot.crop(await _frame(1600, 1600), const [
      ui.Offset(100, 100),
      ui.Offset(1500, 100),
      ui.Offset(1500, 1500),
    ]);
    final image = await _decode(png!);
    expect(image.width, QrSnapshot.maxSide);
  });

  test('unusable input returns null', () async {
    expect(await QrSnapshot.crop(await _frame(10, 10), const [ui.Offset(1, 1)]), isNull);
    expect(await QrSnapshot.crop(Uint8List.fromList([1, 2, 3]), corners), isNull);
  });
}
