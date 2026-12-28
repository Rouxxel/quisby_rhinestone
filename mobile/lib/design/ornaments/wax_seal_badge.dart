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
                    child: _engraving(
                      context,
                      (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
                        color: onColor,
                        fontSize: widget.size * 0.11,
                        height: 1.1,
                        letterSpacing: 0.3,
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

  Widget _engraving(BuildContext context, TextStyle style) {
    final text = WaxSealBadge.sealTextFor(widget.level).toUpperCase();
    final measurementStyle = DefaultTextStyle.of(context).style
        .merge(style)
        .copyWith(
          fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
          letterSpacing: MediaQuery.maybeLetterSpacingOverrideOf(context),
          wordSpacing: MediaQuery.maybeWordSpacingOverrideOf(context),
        );
    final painter = TextPainter(
      text: TextSpan(text: text, style: measurementStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final wholeWordWidth = painter.minIntrinsicWidth.ceilToDouble();
    painter.dispose();

    // Give each word room before wrapping, then fit the engraving within the seal.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: math.max(widget.size * 0.72, wholeWordWidth),
        child: Text(text, textAlign: TextAlign.center, maxLines: 3, style: style),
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
    final bounds = Rect.fromCircle(center: center, radius: radius);
    canvas
      ..drawShadow(edge, shadow, 4, false)
      // Domed body, lit from the upper left
      ..drawPath(
        edge,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.3, -0.35),
            radius: 0.95,
            colors: [Color.lerp(wax, Colors.white, 0.22)!, wax, Color.lerp(wax, Colors.black, 0.35)!],
            stops: const [0, 0.55, 1],
          ).createShader(bounds),
      );

    // Gloss stays on the raised rim, outside the engraving, so the lettering keeps its contrast
    final rim = Path.combine(
      PathOperation.difference,
      edge,
      Path()..addOval(Rect.fromCircle(center: center, radius: radius * 0.72)),
    );
    final crescent = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: center, radius: radius * 0.64)),
      Path()..addOval(Rect.fromCircle(center: center + Offset(radius * 0.05, radius * 0.1), radius: radius * 0.64)),
    );
    final glint = center + Offset(-radius * 0.56, -radius * 0.56);
    canvas
      ..drawPath(
        rim,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.5),
              Colors.white.withValues(alpha: 0),
              Colors.black.withValues(alpha: 0.22),
            ],
            stops: const [0, 0.5, 1],
          ).createShader(bounds),
      )
      ..drawPath(
        edge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.025
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white.withValues(alpha: 0.7), Colors.white.withValues(alpha: 0)],
            stops: const [0, 0.6],
          ).createShader(bounds),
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
      )
      // Thin sheen along the top of the pressed face
      ..drawPath(
        crescent,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.center,
            colors: [Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)],
          ).createShader(bounds),
      )
      // Specular glint on the rim
      ..drawCircle(
        glint,
        radius * 0.14,
        Paint()
          ..shader = RadialGradient(colors: [Colors.white.withValues(alpha: 0.9), Colors.white.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: glint, radius: radius * 0.14)),
      );
  }

  @override
  bool shouldRepaint(_SealPainter oldDelegate) => oldDelegate.wax != wax || oldDelegate.shadow != shadow;
}
