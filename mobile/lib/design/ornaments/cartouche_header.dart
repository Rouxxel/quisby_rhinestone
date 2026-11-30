import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/design/theme.dart';
import 'package:quisby_rhinestone/design/tokens.dart';
import 'package:quisby_rhinestone/design/typography.dart';

/// Page title set in engraved capitals inside an ornamental cartouche.
/// Long titles wrap instead of shrinking, so large text sizes stay readable.
class CartoucheHeader extends StatelessWidget {
  const new({required this.title, super.key, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ornaments = theme.ornaments;
    return Semantics(
      header: true,
      child: CustomPaint(
        painter: _CartouchePainter(ornaments),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: VictorianTypography.decorative(theme.colorScheme.onSurface),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CartouchePainter extends CustomPainter {
  new(this.palette);

  final OrnamentPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const notch = 18.0;
    // Shield-like cartouche with concave notched ends
    final shape = Path()
      ..moveTo(notch, 0)
      ..lineTo(w - notch, 0)
      ..quadraticBezierTo(w - notch * 0.4, h * 0.25, w, h / 2)
      ..quadraticBezierTo(w - notch * 0.4, h * 0.75, w - notch, h)
      ..lineTo(notch, h)
      ..quadraticBezierTo(notch * 0.4, h * 0.75, 0, h / 2)
      ..quadraticBezierTo(notch * 0.4, h * 0.25, notch, 0)
      ..close();
    canvas
      ..drawPath(shape, Paint()..color = palette.paper)
      ..drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..shader = LinearGradient(colors: [palette.giltShadow, palette.giltHighlight, palette.giltShadow])
              .createShader(Offset.zero & size),
      );
    final inner = shape.transform(
      (Matrix4.identity()
            ..translateByDouble(w * 0.03, h * 0.12, 0, 1)
            ..scaleByDouble(0.94, 0.76, 1, 1))
          .storage,
    );
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = palette.gilt,
    );
  }

  @override
  bool shouldRepaint(_CartouchePainter oldDelegate) => oldDelegate.palette != palette;
}
