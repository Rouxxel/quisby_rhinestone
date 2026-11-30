import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/design/theme.dart';

/// Verdict badge styled as a pressed wax seal in the risk level's color.
///
/// The seal is "stamped" with a short scale animation that is skipped when
/// the platform requests reduced motion.
class WaxSealBadge extends StatefulWidget {
  const new({required this.level, super.key, this.size = 112});

  final RiskLevel level;
  final double size;

  static String labelFor(RiskLevel level) => switch (level) {
    RiskLevel.high => 'High risk',
    RiskLevel.suspicious => 'Suspicious',
    RiskLevel.noMajorIndicators => 'No major warning signs',
    RiskLevel.unknown => 'Unknown',
  };

  /// Short engraving shown inside the seal; screen readers hear [labelFor].
  static String sealTextFor(RiskLevel level) => switch (level) {
    RiskLevel.high => 'High risk',
    RiskLevel.suspicious => 'Suspicious',
    RiskLevel.noMajorIndicators => 'No major signs',
    RiskLevel.unknown => 'Unknown',
  };

  static IconData iconFor(RiskLevel level) => switch (level) {
    RiskLevel.high => Icons.gpp_bad_outlined,
    RiskLevel.suspicious => Icons.warning_amber_rounded,
    RiskLevel.noMajorIndicators => Icons.verified_outlined,
    RiskLevel.unknown => Icons.help_outline,
  };

  @override
  State<WaxSealBadge> createState() => _WaxSealBadgeState();
}

class _WaxSealBadgeState extends State<WaxSealBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _stamp = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final Animation<double> _scale = CurvedAnimation(parent: _stamp, curve: Curves.easeOutBack);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _stamp.value = 1;
    } else if (!_stamp.isAnimating && _stamp.value == 0) {
      _stamp.forward();
    }
  }

  @override
  void dispose() {
    _stamp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.riskPalette.forLevel(widget.level);
    final onColor = theme.riskPalette.onRisk;
    final label = WaxSealBadge.labelFor(widget.level);
    return Semantics(
      label: 'Verdict: $label',
      excludeSemantics: true,
      child: ScaleTransition(
        scale: _scale,
        child: SizedBox.square(
          dimension: widget.size,
          child: CustomPaint(
            painter: _SealPainter(color, theme.ornaments.giltShadow),
            child: Padding(
              padding: EdgeInsets.all(widget.size * 0.14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(WaxSealBadge.iconFor(widget.level), color: onColor, size: widget.size * 0.26),
                  const SizedBox(height: 2),
                  Flexible(
                    // Wraps within the seal first; only scales down when text is very large
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: widget.size * 0.72,
                        child: Text(
                          WaxSealBadge.sealTextFor(widget.level).toUpperCase(),
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: onColor,
                            fontSize: widget.size * 0.11,
                            height: 1.1,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SealPainter extends CustomPainter {
  new(this.wax, this.shadow);

  final Color wax;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    // Scalloped wax edge
    final edge = Path();
    const lobes = 18;
    for (var i = 0; i <= lobes * 2; i++) {
      final angle = i * math.pi / lobes;
      final r = radius * (i.isEven ? 0.98 : 0.9);
      final point = center + Offset(math.cos(angle), math.sin(angle)) * r;
      i == 0 ? edge.moveTo(point.dx, point.dy) : edge.lineTo(point.dx, point.dy);
    }
    edge.close();
    canvas
      ..drawShadow(edge, shadow, 3, false)
      ..drawPath(
        edge,
        Paint()
          ..shader = RadialGradient(
            colors: [Color.lerp(wax, Colors.white, 0.18)!, wax, Color.lerp(wax, Colors.black, 0.25)!],
            stops: const [0, 0.7, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      )
      // Pressed inner ring
      ..drawCircle(
        center,
        radius * 0.72,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.05
          ..color = Color.lerp(wax, Colors.black, 0.3)!,
      )
      ..drawCircle(
        center,
        radius * 0.66,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.015
          ..color = Color.lerp(wax, Colors.white, 0.3)!,
      );
  }

  @override
  bool shouldRepaint(_SealPainter oldDelegate) => oldDelegate.wax != wax || oldDelegate.shadow != shadow;
}
