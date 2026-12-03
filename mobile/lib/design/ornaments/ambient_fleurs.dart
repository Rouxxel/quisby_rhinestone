import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Test escape hatch: the ambient animation is endless, which would time out
/// every `pumpAndSettle` in widget tests, so `flutter_test_config.dart`
/// suppresses the effect globally. The widget's own test re-enables it.
bool ambientFleursSuppressed = false;

/// Ambient fleur-de-lis ornaments that fade in and out very slowly behind the
/// content, layered over the damask pattern. Positions are stratified over a
/// grid so ornaments never stack on top of each other.
///
/// The effect is deliberately faint (peak opacity below ~0.14) so it never
/// competes with text. When the platform requests reduced motion, nothing is
/// rendered at all.
class AmbientFleurs extends StatefulWidget {
  const new({super.key, this.count = 4, this.seed});

  /// Number of fleurs drifting around; positions are stable per [seed].
  final int count;

  /// Seed for the layout; null picks a random one per instance.
  final int? seed;

  @override
  State<AmbientFleurs> createState() => _AmbientFleursState();
}

class _AmbientFleursState extends State<AmbientFleurs> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_Fleur> _fleurs;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 30));
    final random = math.Random(widget.seed ?? math.Random().nextInt(1 << 30));
    // Stratified placement: one fleur per randomly-assigned grid cell, jittered
    // inside the middle of its cell. Independent uniform positions cluster by
    // chance — several ornaments stacked on top of each other — the grid
    // guarantees separation proportional to the screen instead.
    final cols = math.sqrt(widget.count).ceil();
    final rows = (widget.count / cols).ceil();
    final cells = [for (var i = 0; i < cols * rows; i++) i]..shuffle(random);
    _fleurs = List.generate(widget.count, (index) {
      final cell = cells[index];
      final col = cell % cols;
      final row = cell ~/ cols;
      return _Fleur(
        x: (col + 0.25 + random.nextDouble() * 0.5) / cols,
        y: (row + 0.25 + random.nextDouble() * 0.5) / rows,
        size: 52 + random.nextDouble() * 58,
        phase: random.nextDouble(),
        speed: (0.6 + random.nextDouble() * 0.8) * 1.2,
        peakOpacity: (0.05 + random.nextDouble() * 0.05) * 1.35,
        driftAngle: random.nextDouble() * 2 * math.pi,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The ticker must only run when the effect is actually visible: an endless
    // animation otherwise keeps scheduling frames (and drains battery) for no benefit.
    final active = !ambientFleursSuppressed && !MediaQuery.disableAnimationsOf(context);
    if (active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ambientFleursSuppressed || MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return LayoutBuilder(
              builder: (context, constraints) {
                final t = _controller.value;
                return Stack(children: [for (final fleur in _fleurs) _positioned(fleur, t, constraints)]);
              },
            );
          },
        ),
      ),
    );
  }

  Widget _positioned(_Fleur fleur, double t, BoxConstraints constraints) {
    // A slow bell-shaped pulse: long rests invisible, then a gentle swell.
    final cycle = (t * fleur.speed + fleur.phase) % 1.0;
    final pulse = math.pow(math.sin(math.pi * cycle), 2).toDouble();
    final opacity = fleur.peakOpacity * pulse;
    if (opacity < 0.004) {
      return const SizedBox.shrink();
    }
    // Gentle positional drift, a few pixels, so the ornament feels alive.
    final drift = math.sin(2 * math.pi * (cycle + fleur.phase)) * 7;
    final dx = constraints.maxWidth * fleur.x + math.cos(fleur.driftAngle) * drift;
    final dy = constraints.maxHeight * fleur.y + math.sin(fleur.driftAngle) * drift;
    final scale = 1 + 0.05 * math.sin(math.pi * cycle);
    final size = fleur.size * scale;
    return Positioned(
      left: dx - size / 2,
      top: dy - size / 2,
      child: Opacity(
        opacity: opacity,
        child: Image.asset(
          'assets/images/ornaments/fleur_de_lis.png',
          width: size,
          // The ornament is purely decorative; a missing asset must never break the screen.
          errorBuilder: (context, error, stackTrace) => SizedBox(width: size, height: size),
        ),
      ),
    );
  }
}

class _Fleur {
  const new({
    required this.x,
    required this.y,
    required this.size,
    required this.phase,
    required this.speed,
    required this.peakOpacity,
    required this.driftAngle,
  });

  final double x;
  final double y;
  final double size;
  final double phase;
  final double speed;
  final double peakOpacity;
  final double driftAngle;
}
