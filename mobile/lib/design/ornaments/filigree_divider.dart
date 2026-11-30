import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';

/// Section separator: tapering gilt rules with a central fleuron and scrolls.
class FiligreeDivider extends StatelessWidget {
  const new({super.key, this.height = 24, this.indent = 16});

  final double height;
  final double indent;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: indent),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _FiligreePainter(Theme.of(context).ornaments)),
      ),
    ),
  );
}

class _FiligreePainter extends CustomPainter {
  new(this.palette);

  final OrnamentPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final cx = size.width / 2;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = palette.gilt;
    final fill = Paint()..color = palette.giltHighlight;

    final rule = Paint()
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        colors: [palette.gilt.withValues(alpha: 0), palette.gilt, palette.gilt.withValues(alpha: 0)],
      ).createShader(Rect.fromLTWH(0, cy - 1, size.width, 2));
    canvas
      ..drawLine(Offset(0, cy), Offset(cx - 22, cy), rule)
      ..drawLine(Offset(cx + 22, cy), Offset(size.width, cy), rule);

    // Scrolls either side of the fleuron
    for (final side in [-1.0, 1.0]) {
      final scroll = Path()
        ..moveTo(cx + side * 22, cy)
        ..cubicTo(cx + side * 16, cy - 8, cx + side * 8, cy - 8, cx + side * 9, cy)
        ..cubicTo(cx + side * 10, cy + 5, cx + side * 15, cy + 4, cx + side * 14, cy);
      canvas.drawPath(scroll, stroke);
    }

    // Fleuron: lozenge with petals
    final petal = Path()
      ..moveTo(cx, cy - 7)
      ..quadraticBezierTo(cx + 5, cy, cx, cy + 7)
      ..quadraticBezierTo(cx - 5, cy, cx, cy - 7)
      ..close();
    canvas
      ..drawPath(petal, fill)
      ..drawCircle(Offset(cx, cy), 1.6, Paint()..color = palette.giltShadow);
  }

  @override
  bool shouldRepaint(_FiligreePainter oldDelegate) => oldDelegate.palette != palette;
}
