import 'package:flutter/widgets.dart';

/// Number of lines [text] wraps to at [maxWidth] in [style] (at least 1 for
/// non-empty text). Used to give a synopsis all the lines it needs when they
/// fit, instead of a fixed cap.
int measureTextLines(String text, TextStyle? style, double maxWidth, {TextScaler textScaler = TextScaler.noScaling}) {
  if (text.isEmpty || !maxWidth.isFinite || maxWidth <= 0) return text.isEmpty ? 0 : 1;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout(maxWidth: maxWidth);
  final lines = painter.computeLineMetrics().length;
  painter.dispose();
  return lines < 1 ? 1 : lines;
}
