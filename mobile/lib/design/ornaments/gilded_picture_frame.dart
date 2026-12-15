import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';

/// Carved, gilded picture frame for images, in the manner of a Victorian
/// salon frame: a mitred moulding with a bead row, acanthus leaves around a
/// rosette at each corner, a shell cartouche at the middle of each side, and a
/// dark wood liner around the picture. Purely decorative: it adds no semantics.
class GildedPictureFrame extends StatelessWidget {
  const new({required this.child, super.key, this.moulding = 26});

  final Widget child;

  /// Width of the gilded moulding; the wood liner adds a fifth of it inside.
  final double moulding;

  @override
  Widget build(BuildContext context) {
    final liner = moulding * 0.22;
    return CustomPaint(
      painter: _PictureFramePainter(Theme.of(context).ornaments, moulding, liner),
      child: Padding(
        padding: EdgeInsets.all(moulding + liner),
        child: ClipRect(child: child),
      ),
    );
  }
}

class _PictureFramePainter extends CustomPainter {
  new(this.palette, this.moulding, this.liner);

  final OrnamentPalette palette;
  final double moulding;
  final double liner;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = Offset.zero & size;
    final inner = outer.deflate(moulding);
    canvas
      ..drawShadow(Path()..addRect(outer), Colors.black, 6, false)
      // Wood liner; the picture covers its middle
      ..drawRect(inner, Paint()..color = palette.woodDark)
      ..drawRect(
        inner.deflate(liner - 1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = palette.gilt,
      );

    _paintMoulding(canvas, outer, inner);
    _paintBeads(canvas, outer);

    final corners = [
      (outer.topLeft, 0.0),
      (outer.topRight, math.pi / 2),
      (outer.bottomRight, math.pi),
      (outer.bottomLeft, -math.pi / 2),
    ];
    for (final (corner, angle) in corners) {
      canvas
        ..save()
        ..translate(corner.dx, corner.dy)
        ..rotate(angle);
      _paintCorner(canvas);
      canvas.restore();
    }

    final sides = [
      (outer.topCenter, 0.0),
      (outer.centerRight, math.pi / 2),
      (outer.bottomCenter, math.pi),
      (outer.centerLeft, -math.pi / 2),
    ];
    for (final (middle, angle) in sides) {
      canvas
        ..save()
        ..translate(middle.dx, middle.dy)
        ..rotate(angle);
      _paintCartouche(canvas);
      canvas.restore();
    }
  }

  /// Four mitred lengths, each shaded across its profile (outer lip, cove,
  /// bead groove, inner lip) and lit from the upper left.
  void _paintMoulding(Canvas canvas, Rect outer, Rect inner) {
    final profile = [
      palette.giltShadow,
      palette.giltHighlight,
      palette.gilt,
      palette.giltShadow,
      palette.gilt,
      palette.giltHighlight,
      palette.giltShadow,
    ];
    const stops = [0.0, 0.12, 0.3, 0.45, 0.6, 0.8, 1.0];
    Path quad(Offset a, Offset b, Offset c, Offset d) => Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy)
      ..lineTo(d.dx, d.dy)
      ..close();
    final lengths = [
      (
        quad(outer.topLeft, outer.topRight, inner.topRight, inner.topLeft),
        Alignment.topCenter,
        Alignment.bottomCenter,
        Rect.fromLTRB(outer.left, outer.top, outer.right, inner.top),
        0.12,
      ),
      (
        quad(outer.topRight, outer.bottomRight, inner.bottomRight, inner.topRight),
        Alignment.centerRight,
        Alignment.centerLeft,
        Rect.fromLTRB(inner.right, outer.top, outer.right, outer.bottom),
        -0.12,
      ),
      (
        quad(outer.bottomRight, outer.bottomLeft, inner.bottomLeft, inner.bottomRight),
        Alignment.bottomCenter,
        Alignment.topCenter,
        Rect.fromLTRB(outer.left, inner.bottom, outer.right, outer.bottom),
        -0.2,
      ),
      (
        quad(outer.bottomLeft, outer.topLeft, inner.topLeft, inner.bottomLeft),
        Alignment.centerLeft,
        Alignment.centerRight,
        Rect.fromLTRB(outer.left, outer.top, inner.left, outer.bottom),
        0.05,
      ),
    ];
    for (final (path, begin, end, bounds, light) in lengths) {
      canvas
        ..drawPath(
          path,
          Paint()..shader = LinearGradient(begin: begin, end: end, colors: profile, stops: stops).createShader(bounds),
        )
        ..drawPath(path, Paint()..color = (light > 0 ? Colors.white : Colors.black).withValues(alpha: light.abs()));
    }
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..color = palette.giltShadow;
    canvas
      ..drawRect(outer.deflate(0.5), edge..strokeWidth = 1)
      ..drawRect(inner, edge..strokeWidth = 1.4);
    final mitre = Paint()
      ..strokeWidth = 1
      ..color = palette.giltShadow.withValues(alpha: 0.6);
    for (final (a, b) in [
      (outer.topLeft, inner.topLeft),
      (outer.topRight, inner.topRight),
      (outer.bottomRight, inner.bottomRight),
      (outer.bottomLeft, inner.bottomLeft),
    ]) {
      canvas.drawLine(a, b, mitre);
    }
  }

  /// Pearl beads set in the groove, clear of the corner and side ornaments.
  void _paintBeads(Canvas canvas, Rect outer) {
    final radius = moulding * 0.09;
    final spacing = moulding * 0.3;
    final groove = moulding * 0.45;
    final skipCorner = moulding * 2.5;
    final skipMiddle = moulding * 1.15;

    void row(Offset start, Offset end) {
      final length = (end - start).distance;
      final direction = (end - start) / length;
      final count = ((length - 2 * skipCorner) / spacing).floor();
      if (count <= 0) {
        return;
      }
      final first = skipCorner + (length - 2 * skipCorner - count * spacing) / 2;
      for (var i = 0; i <= count; i++) {
        final along = first + i * spacing;
        if ((along - length / 2).abs() < skipMiddle) {
          continue;
        }
        final center = start + direction * along;
        canvas.drawCircle(
          center,
          radius,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.4, -0.4),
              colors: [Color.lerp(palette.giltHighlight, Colors.white, 0.45)!, palette.gilt, palette.giltShadow],
              stops: const [0, 0.55, 1],
            ).createShader(Rect.fromCircle(center: center, radius: radius)),
        );
      }
    }

    row(outer.topLeft + Offset(0, groove), outer.topRight + Offset(0, groove));
    row(outer.bottomLeft - Offset(0, groove), outer.bottomRight - Offset(0, groove));
    row(outer.topLeft + Offset(groove, 0), outer.bottomLeft + Offset(groove, 0));
    row(outer.topRight - Offset(groove, 0), outer.bottomRight - Offset(groove, 0));
  }

  /// Corner in local coordinates: origin at the outer corner, x along the
  /// edge, y inward. Acanthus leaves run along both edges from a rosette.
  void _paintCorner(Canvas canvas) {
    final b = moulding;
    for (final transpose in [false, true]) {
      Offset p(double x, double y) => transpose ? Offset(y * b, x * b) : Offset(x * b, y * b);
      final leaf = Path()
        ..moveTo(p(0.55, 0.22).dx, p(0.55, 0.22).dy)
        ..quadraticBezierTo(p(1.5, 0).dx, p(1.5, 0).dy, p(2.35, 0.5).dx, p(2.35, 0.5).dy)
        ..quadraticBezierTo(p(1.5, 1).dx, p(1.5, 1).dy, p(0.55, 0.78).dx, p(0.55, 0.78).dy)
        ..close();
      _emboss(canvas, leaf);
      final vein = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = b * 0.035
        ..strokeCap = StrokeCap.round
        ..color = palette.giltShadow;
      canvas.drawLine(p(0.75, 0.5), p(2.1, 0.5), vein);
      for (final x in [1.1, 1.5, 1.85]) {
        canvas
          ..drawLine(p(x, 0.5), p(x + 0.22, 0.3), vein)
          ..drawLine(p(x, 0.5), p(x + 0.22, 0.7), vein);
      }
      // Curled tip
      final curl = p(2.3, 0.5);
      canvas.drawArc(
        Rect.fromCircle(center: curl, radius: b * 0.13),
        transpose ? 0 : -math.pi / 2,
        math.pi * 1.5,
        false,
        vein..strokeWidth = b * 0.05,
      );
    }
    final center = Offset(b * 0.5, b * 0.5);
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4;
      final petalCenter = center + Offset(math.cos(angle), math.sin(angle)) * b * 0.22;
      canvas
        ..save()
        ..translate(petalCenter.dx, petalCenter.dy)
        ..rotate(angle);
      _emboss(canvas, Path()..addOval(Rect.fromCenter(center: Offset.zero, width: b * 0.4, height: b * 0.2)));
      canvas.restore();
    }
    _boss(canvas, center, b * 0.16);
  }

  /// Side ornament in local coordinates: origin at the middle of the outer
  /// edge, x along the edge, y inward. A shell fan with scrolls either side.
  void _paintCartouche(Canvas canvas) {
    final b = moulding;
    final base = Offset(0, b * 0.66);
    for (final side in [-1.0, 1.0]) {
      final scroll = Path()
        ..moveTo(side * b * 0.15, b * 0.45)
        ..quadraticBezierTo(side * b * 0.7, b * 0.15, side * b * 1.1, b * 0.5)
        ..quadraticBezierTo(side * b * 0.7, b * 0.85, side * b * 0.15, b * 0.75)
        ..close();
      _emboss(canvas, scroll);
      canvas.drawCircle(
        Offset(side * b * 1.02, b * 0.5),
        b * 0.09,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = b * 0.045
          ..color = palette.giltShadow,
      );
    }
    for (var i = -2; i <= 2; i++) {
      final angle = -math.pi / 2 + i * 0.5;
      final petalCenter = base + Offset(math.cos(angle), math.sin(angle)) * b * 0.3;
      canvas
        ..save()
        ..translate(petalCenter.dx, petalCenter.dy)
        ..rotate(angle);
      _emboss(canvas, Path()..addOval(Rect.fromCenter(center: Offset.zero, width: b * 0.46, height: b * 0.17)));
      canvas.restore();
    }
    _boss(canvas, base, b * 0.13);
  }

  /// Raised gilt casting: a drop shadow, a lit fill, and a fine dark outline.
  void _emboss(Canvas canvas, Path path) {
    final bounds = path.getBounds();
    canvas
      ..drawPath(path.shift(const Offset(0.7, 0.9)), Paint()..color = palette.giltShadow.withValues(alpha: 0.85))
      ..drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(palette.giltHighlight, Colors.white, 0.3)!, palette.gilt, palette.giltShadow],
          ).createShader(bounds),
      )
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6
          ..color = palette.giltShadow,
      );
  }

  void _boss(Canvas canvas, Offset center, double radius) {
    canvas
      ..drawCircle(center + const Offset(0.7, 0.9), radius, Paint()..color = palette.giltShadow)
      ..drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.35),
            colors: [Color.lerp(palette.giltHighlight, Colors.white, 0.55)!, palette.gilt, palette.giltShadow],
            stops: const [0, 0.5, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
  }

  @override
  bool shouldRepaint(_PictureFramePainter oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.moulding != moulding || oldDelegate.liner != liner;
}
