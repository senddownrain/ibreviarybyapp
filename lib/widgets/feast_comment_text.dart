import 'package:flutter/material.dart';

import 'package:mybrev_flutter/widgets/hyphenated_prose.dart';

/// The text of «Уступ да літургіі дня».
///
/// The three-line preview needs an ellipsis, which the hyphenating renderer
/// does not offer, so it is left-aligned: justifying it without hyphens opened
/// very wide word gaps. The opened text follows the reader's alignment with
/// Belarusian hyphenation, like the other prose.
class FeastCommentText extends StatelessWidget {
  const FeastCommentText({
    super.key,
    required this.text,
    required this.expanded,
    required this.selected,
    required this.style,
  });

  final String text;
  final bool expanded;
  final TextAlign selected;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (!expanded) {
      return Text(
        text,
        textAlign: TextAlign.left,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final base = DefaultTextStyle.of(context).style.merge(style);
    final blankLine =
        MediaQuery.textScalerOf(context).scale(base.fontSize ?? 16) *
        (base.height ?? 1.2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final line in text.split('\n'))
          if (line.trim().isEmpty)
            SizedBox(height: blankLine)
          else
            HyphenatedProse(
              span: TextSpan(text: line.trim(), style: base),
              selected: selected,
              style: base,
            ),
      ],
    );
  }
}
