import 'package:flutter/material.dart';
import 'package:mybrev_flutter/theme/ui_typography.dart';

class SettingsReaderRow extends StatelessWidget {
  const SettingsReaderRow({
    super.key,
    required this.label,
    required this.controlWidth,
    required this.control,
  });

  final String label;
  final double controlWidth;
  final Widget control;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = UiTypography.title(context);
      final title = Text(label, style: style);
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final requiredWidth = painter.width + 8 + controlWidth;
      painter.dispose();
      if (constraints.maxWidth < requiredWidth) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [title, const SizedBox(height: 6), control],
        );
      }
      return Row(
        children: [
          Expanded(child: title),
          const SizedBox(width: 8),
          SizedBox(width: controlWidth, child: control),
        ],
      );
    },
  );
}

class SettingsReaderPreview extends StatelessWidget {
  const SettingsReaderPreview({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );
}
