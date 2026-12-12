import 'package:flutter/material.dart';

import 'package:mybrev_flutter/hyphenation/hyphenation_service.dart';
import 'package:mybrev_flutter/hyphenation/justified_hyphen_text.dart';

/// Keeps words together when they fit on a line and uses the bundled
/// Belarusian breaks for words wider than the full line.
class WrappingTitle extends StatelessWidget {
  const WrappingTitle(
    this.text, {
    super.key,
    required this.style,
    this.textAlign,
    this.compactFontSize,
  });

  final String text;
  final TextAlign? textAlign;
  final TextStyle style;
  final double? compactFontSize;

  static final _words = RegExp(r'\S+');

  static bool wordsFit(
    BuildContext context,
    String text,
    TextStyle style,
    double width,
  ) {
    if (!width.isFinite) return true;
    final painter = _painter(context);
    try {
      final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
      return _words
          .allMatches(text)
          .every(
            (word) => _widthOf(painter, word[0]!, effectiveStyle) <= width,
          );
    } finally {
      painter.dispose();
    }
  }

  static TextPainter _painter(BuildContext context) => TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
  );

  static double _widthOf(TextPainter painter, String text, TextStyle style) {
    painter.text = TextSpan(text: text, style: style);
    painter.layout();
    return painter.width;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: PaintingBinding.instance.systemFonts,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (wordsFit(context, text, style, width)) {
          return Text(text, textAlign: textAlign, style: style);
        }

        final compactStyle = compactFontSize == null
            ? style
            : style.copyWith(fontSize: compactFontSize);
        if (compactFontSize != null &&
            wordsFit(context, text, compactStyle, width)) {
          return Text(text, textAlign: textAlign, style: compactStyle);
        }

        return ValueListenableBuilder(
          valueListenable: BelarusianHyphenation.notifier,
          builder: (context, hyphenator, _) {
            if (hyphenator == null) {
              return Text(text, textAlign: textAlign, style: compactStyle);
            }
            return HyphenatedJustifiedText(
              text: TextSpan(
                text: text,
                style: DefaultTextStyle.of(context).style.merge(compactStyle),
              ),
              hyphenator: hyphenator,
              justify: false,
              textScaler: MediaQuery.textScalerOf(context),
            );
          },
        );
      },
    ),
  );
}
