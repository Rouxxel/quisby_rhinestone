import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';

/// Gilded double-rule frame with corner flourishes for cards and dialogs.
class OrnateFrame extends StatelessWidget {
  const new({required this.child, super.key, this.padding = const EdgeInsets.all(20), this.background});

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Paper color behind the content; defaults to the theme's ornament paper.
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final ornaments = Theme.of(context).ornaments;
    return CustomPaint(
      painter: _FramePainter(ornaments, background ?? ornaments.paper),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _FramePainter extends CustomPainter {
  new(this.palette, this.background);

  final OrnamentPalette palette;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = Offset.zero & size;
    canvas.drawRRect(RRect.fromRectAndRadius(outer, const Radius.circular(4)), Paint()..color = background);

    final gilt = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..shader = LinearGradient(
        colors: [palette.giltShadow, palette.giltHighlight, palette.gilt, palette.giltHighlight, palette.giltShadow],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(outer);
    final fine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = palette.gilt;

    canvas
      ..drawRect(outer.deflate(3), gilt)
      ..drawRect(outer.deflate(7), fine);

    const corner = 16.0;
    for (final (dx, dy) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)]) {
      final origin = Offset(dx * size.width, dy * size.height);
      final sx = dx == 0 ? 1.0 : -1.0;
      final sy = dy == 0 ? 1.0 : -1.0;
      final center = origin + Offset(sx * 7, sy * 7);
      // Quarter-circle scroll and a small lozenge at each corner
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: corner * 0.55),
        _startAngle(sx, sy),
        math.pi / 2,
        false,
        gilt,
      );
      final lozenge = Path()
        ..moveTo(center.dx, center.dy - 3.5)
        ..lineTo(center.dx + 3.5, center.dy)
        ..lineTo(center.dx, center.dy + 3.5)
        ..lineTo(center.dx - 3.5, center.dy)
        ..close();
      canvas.drawPath(lozenge, Paint()..color = palette.giltHighlight);
    }
  }

  double _startAngle(double sx, double sy) => switch ((sx, sy)) {
    (1, 1) => 0,
    (-1, 1) => math.pi / 2,
    (-1, -1) => math.pi,
    _ => 3 * math.pi / 2,
  };

  @override
  bool shouldRepaint(_FramePainter oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.background != background;
}
