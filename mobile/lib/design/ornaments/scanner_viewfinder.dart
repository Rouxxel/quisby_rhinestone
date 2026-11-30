import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';

/// Ornate gilded viewfinder drawn over the camera preview: the area outside
/// the scan window is dimmed and the window carries corner flourishes.
///
/// A gentle gilt shimmer runs along the frame unless the platform requests
/// reduced motion.
class ScannerViewfinder extends StatefulWidget {
  const new({super.key, this.windowFraction = 0.72});

  /// Width of the square scan window relative to the shortest side.
  final double windowFraction;

  /// Scan window rectangle for a viewport of [size]; pass it to the camera
  /// scanner so only codes inside the frame are read.
  static Rect windowFor(Size size, {double windowFraction = 0.72}) {
    final side = size.shortestSide * windowFraction;
    return Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side);
  }

  @override
  State<ScannerViewfinder> createState() => _ScannerViewfinderState();
}

class _ScannerViewfinderState extends State<ScannerViewfinder> with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _shimmer
        ..stop()
        ..value = 0;
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _shimmer,
        builder: (context, _) => CustomPaint(
          size: Size.infinite,
          painter: _ViewfinderPainter(Theme.of(context).ornaments, widget.windowFraction, _shimmer.value),
        ),
      ),
    ),
  );
}

class _ViewfinderPainter extends CustomPainter {
  new(this.palette, this.windowFraction, this.phase);

  final OrnamentPalette palette;
  final double windowFraction;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final window = ScannerViewfinder.windowFor(size, windowFraction: windowFraction);
    final rounded = RRect.fromRectAndRadius(window, const Radius.circular(12));

    // Dim everything outside the scan window
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(rounded)),
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    final gilt = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: [palette.giltShadow, palette.giltHighlight, palette.gilt, palette.giltShadow],
        transform: GradientRotation(phase * math.pi * 2),
      ).createShader(window);
    final fine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = palette.giltHighlight.withValues(alpha: 0.6);
    canvas.drawRRect(rounded.deflate(5), fine);

    final arm = window.shortestSide * 0.18;
    for (final corner in [window.topLeft, window.topRight, window.bottomLeft, window.bottomRight]) {
      final sx = corner.dx == window.left ? 1.0 : -1.0;
      final sy = corner.dy == window.top ? 1.0 : -1.0;
      final bracket = Path()
        ..moveTo(corner.dx, corner.dy + sy * arm)
        ..lineTo(corner.dx, corner.dy + sy * 10)
        ..quadraticBezierTo(corner.dx, corner.dy, corner.dx + sx * 10, corner.dy)
        ..lineTo(corner.dx + sx * arm, corner.dy);
      // Curl flourish at the end of each arm
      final curl = Path()
        ..moveTo(corner.dx + sx * arm, corner.dy)
        ..quadraticBezierTo(corner.dx + sx * (arm + 8), corner.dy, corner.dx + sx * (arm + 6), corner.dy + sy * 6)
        ..moveTo(corner.dx, corner.dy + sy * arm)
        ..quadraticBezierTo(corner.dx, corner.dy + sy * (arm + 8), corner.dx + sx * 6, corner.dy + sy * (arm + 6));
      canvas
        ..drawPath(bracket, gilt)
        ..drawPath(curl, gilt)
        ..drawCircle(corner + Offset(sx * 14, sy * 14), 2.4, Paint()..color = palette.giltHighlight);
    }
  }

  @override
  bool shouldRepaint(_ViewfinderPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.palette != palette || oldDelegate.windowFraction != windowFraction;
}
