import 'package:material_ui/material_ui.dart';
import 'package:quisby_rhinestone/core/risk_level.dart';
import 'package:quisby_rhinestone/design/ornaments/drop_cap.dart';
import 'package:quisby_rhinestone/design/ornaments/ornate_frame.dart';
import 'package:quisby_rhinestone/design/ornaments/wax_seal_badge.dart';

/// A verdict card: the wax seal set as the drop cap of its explanation,
/// inside an [OrnateFrame], with optional content such as a screenshot below.
class VerdictFrame extends StatelessWidget {
  const new({required this.level, required this.paragraphs, super.key, this.footer = const []});

  final RiskLevel level;
  final List<DropCapParagraph> paragraphs;
  final List<Widget> footer;

  static const double sealSize = 96;

  @override
  Widget build(BuildContext context) => OrnateFrame(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropCapText(
          cap: WaxSealBadge(level: level, size: sealSize),
          capSize: const Size.square(sealSize),
          paragraphs: paragraphs,
        ),
        for (final widget in footer) ...[const SizedBox(height: 8), widget],
      ],
    ),
  );
}
