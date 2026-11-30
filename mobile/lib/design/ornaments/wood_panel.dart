import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';

/// Carved dark-wood panel (mahogany/walnut grain with an inset gilt bead) for
/// app bars, bottom bars, and scanner chrome. Grain is generated
/// deterministically, so it renders identically on every frame and device.
class WoodPanel extends StatelessWidget {
  const new({required this.child, super.key, this.padding = const EdgeInsets.all(12), this.seed = 7});

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Changes the grain pattern; keep it fixed for a given surface.
  final int seed;

  @override
  Widget build(BuildContext context) {
    final ornaments = Theme.of(context).ornaments;
    return CustomPaint(
      painter: _WoodPainter(ornaments, seed),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: ornaments.onWood),
        child: IconTheme.merge(
          data: IconThemeData(color: ornaments.onWood),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class _WoodPainter extends CustomPainter {
  new(this.palette, this.seed);

  final OrnamentPalette palette;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.woodLight, palette.woodDark, palette.woodLight],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );

    final random = math.Random(seed);
    final grain = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (var y = 3.0; y < size.height; y += 3 + random.nextDouble() * 4) {
      grain.color = Colors.black.withValues(alpha: 0.10 + random.nextDouble() * 0.12);
      final amplitude = 0.8 + random.nextDouble() * 1.8;
      final phase = random.nextDouble() * math.pi * 2;
      final path = Path()..moveTo(0, y);
      for (var x = 0.0; x <= size.width; x += 12) {
        path.lineTo(x, y + math.sin(x / 38 + phase) * amplitude);
      }
      canvas.drawPath(path, grain);
    }

    // Carved inset with a thin gilt bead
    canvas
      ..drawRect(
        rect.deflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.black.withValues(alpha: 0.35),
      )
      ..drawRect(
        rect.deflate(4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = palette.gilt.withValues(alpha: 0.8),
      );
  }

  @override
  bool shouldRepaint(_WoodPainter oldDelegate) => oldDelegate.palette != palette || oldDelegate.seed != seed;
}
