import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/ornaments/ambient_fleurs.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';

/// Subtle repeating damask (quatrefoil and lozenge) behind scaffold content.
/// The motif is low-contrast so text on top keeps its contrast ratio.
class DamaskBackground extends StatelessWidget {
  const new({required this.child, super.key, this.tile = 56});

  final Widget child;

  /// Size of one repeat of the pattern.
  final double tile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A Material (not a ColoredBox) so list tiles and switches on top keep their ink splashes
    return Material(
      color: theme.colorScheme.surface,
      child: CustomPaint(
        painter: _DamaskPainter(theme.ornaments, tile),
        child: Stack(
          children: [
            const Positioned.fill(child: AmbientFleurs()),
            child,
          ],
        ),
      ),
    );
  }
}

class _DamaskPainter extends CustomPainter {
  new(this.palette, this.tile);

  final OrnamentPalette palette;
  final double tile;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = palette.damask;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = palette.damask;
    for (var row = 0; row * tile < size.height + tile; row++) {
      for (var column = 0; column * tile < size.width + tile; column++) {
        final offset = row.isOdd ? tile / 2 : 0.0;
        final center = Offset(column * tile + offset, row * tile);
        _quatrefoil(canvas, center, tile * 0.16, paint);
        _lozenge(canvas, center + Offset(tile / 2, tile / 2), tile * 0.1, outline);
      }
    }
  }

  void _quatrefoil(Canvas canvas, Offset center, double radius, Paint paint) {
    for (var i = 0; i < 4; i++) {
      final angle = i * math.pi / 2;
      canvas.drawCircle(center + Offset(math.cos(angle), math.sin(angle)) * radius, radius, paint);
    }
  }

  void _lozenge(Canvas canvas, Offset center, double radius, Paint paint) {
    canvas.drawPath(
      Path()
        ..moveTo(center.dx, center.dy - radius)
        ..lineTo(center.dx + radius, center.dy)
        ..lineTo(center.dx, center.dy + radius)
        ..lineTo(center.dx - radius, center.dy)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_DamaskPainter oldDelegate) => oldDelegate.palette != palette || oldDelegate.tile != tile;
}
