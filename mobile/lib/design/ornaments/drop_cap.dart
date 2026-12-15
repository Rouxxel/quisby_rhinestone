import 'package:material_ui/material_ui.dart';

/// One paragraph of a [DropCapText], in a single style.
class DropCapParagraph {
  const new(this.text, {this.style, this.key});

  final String text;
  final TextStyle? style;

  /// Key for the paragraph's first (or only) [Text] widget.
  final Key? key;
}

/// Text that flows around a [cap] in its top-left corner, like the
/// illuminated initial of an old book: the first lines run beside the cap and
/// the rest continue at full width below it.
///
/// Flutter has no text floats, so the paragraph that crosses the cap's lower
/// edge is measured and split at the first line that no longer fits beside it.
class DropCapText extends StatelessWidget {
  const new({
    required this.cap,
    required this.capSize,
    required this.paragraphs,
    super.key,
    this.gap = 12,
    this.paragraphSpacing = 8,
  });

  final Widget cap;
  final Size capSize;
  final List<DropCapParagraph> paragraphs;

  /// Space to the right of and below the cap.
  final double gap;
  final double paragraphSpacing;

  /// Narrower than this, text beside the cap is unreadable and starts below it.
  static const double minBesideWidth = 120;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final besideWidth = constraints.maxWidth - capSize.width - gap;
        final beside = <Widget>[];
        final below = <Widget>[];
        var continuesBelow = false;
        // Height still free beside the cap, ending half a gap under it
        var remaining = besideWidth < minBesideWidth ? 0.0 : capSize.height + gap / 2;
        for (final paragraph in paragraphs) {
          final style = base.merge(paragraph.style);
          if (beside.isNotEmpty) {
            remaining -= paragraphSpacing;
          }
          if (remaining <= 0) {
            below.add(_spaced(below, Text(paragraph.text, key: paragraph.key, style: style)));
            continue;
          }
          final painter = TextPainter(
            text: TextSpan(text: paragraph.text, style: style),
            textDirection: direction,
            textScaler: scaler,
          )..layout(maxWidth: besideWidth);
          final lines = painter.computeLineMetrics();
          final fitting = lines.takeWhile((line) => line.baseline - line.ascent < remaining).length;
          if (fitting == lines.length) {
            beside.add(_spaced(beside, Text(paragraph.text, key: paragraph.key, style: style)));
            remaining -= painter.height;
          } else if (fitting == 0) {
            below.add(_spaced(below, Text(paragraph.text, key: paragraph.key, style: style)));
            remaining = 0;
          } else {
            final next = lines[fitting];
            final split = painter
                .getLineBoundary(painter.getPositionForOffset(Offset(0, next.baseline - next.ascent + 1)))
                .start;
            beside.add(
              _spaced(beside, Text(paragraph.text.substring(0, split).trimRight(), key: paragraph.key, style: style)),
            );
            below.add(Text(paragraph.text.substring(split).trimLeft(), style: style));
            continuesBelow = true;
            remaining = 0;
          }
          painter.dispose();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox.fromSize(size: capSize, child: cap),
                SizedBox(width: gap),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: beside),
                ),
              ],
            ),
            if (below.isNotEmpty) ...[
              if (!continuesBelow) SizedBox(height: beside.isEmpty ? gap / 2 : paragraphSpacing),
              ...below,
            ],
          ],
        );
      },
    );
  }

  Widget _spaced(List<Widget> column, Widget text) => column.isEmpty
      ? text
      : Padding(
          padding: EdgeInsets.only(top: paragraphSpacing),
          child: text,
        );
}
