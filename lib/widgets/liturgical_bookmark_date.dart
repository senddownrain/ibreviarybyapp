import 'package:flutter/material.dart';
import 'package:mybrev_flutter/constants/liturgical.dart';
import 'package:mybrev_flutter/providers/liturgical_day_presentation_provider.dart';
import 'package:mybrev_flutter/theme/platform_design.dart';
import 'package:mybrev_flutter/theme/reader.dart';
import 'package:mybrev_flutter/widgets/liturgical_bookmark.dart';

/// Date navigation for the frameless Hours and calendar Readings headers.
class LiturgicalBookmarkDate extends StatelessWidget {
  const LiturgicalBookmarkDate({
    super.key,
    required this.presentation,
    required this.keyPrefix,
    required this.onDateTap,
    required this.onPrevious,
    required this.onNext,
    this.onToday,
  });

  final LiturgicalDayPresentation presentation;
  final String keyPrefix;
  final VoidCallback onDateTap;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback? onToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final date = presentation.date;
    final dateLabel = presentation.dateLabel;
    final showToday =
        onToday != null && !DateUtils.isSameDay(date, DateTime.now());
    final dateStyle = theme.textTheme.titleMedium!.copyWith(
      fontSize: LiturgicalHeaderTypography.control,
      fontWeight: FontWeight.w600,
      color: colors.onSurface,
    );
    final secondaryStyle = theme.textTheme.bodyMedium!.copyWith(
      fontSize: LiturgicalHeaderTypography.metadata,
      fontWeight: FontWeight.w400,
      color: colors.onSurfaceVariant,
    );
    const ribbonGap = 11.0;
    const inlineIcon = 18.0;
    const inlineGap = 4.0;
    const controlGap = 8.0;
    const arrowTarget = 48.0;

    final calendar = Row(
      children: [
        LiturgicalBookmark(
          key: Key('$keyPrefix-celebration-accent'),
          color: presentation.accent,
        ),
        const SizedBox(width: ribbonGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(presentation.weekday, style: secondaryStyle),
                  if (showToday)
                    TextButton(
                      key: Key('$keyPrefix-today'),
                      onPressed: onToday,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                          fontSize: LiturgicalHeaderTypography.today,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.history, size: 16),
                          SizedBox(width: inlineGap),
                          Flexible(child: Text('Сёння')),
                        ],
                      ),
                    ),
                ],
              ),
              TextButton(
                key: Key('$keyPrefix-date-action'),
                onPressed: onDateTap,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: EdgeInsets.zero,
                  alignment: AlignmentDirectional.centerStart,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Semantics(
                  label: 'Выбраць дату: $dateLabel',
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(dateLabel, style: dateStyle)),
                      const SizedBox(width: inlineGap),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: inlineIcon,
                        color: presentation.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    const target = BoxConstraints.tightFor(
      width: arrowTarget,
      height: arrowTarget,
    );
    final arrows = AdaptiveChromeSurface(
      role: ChromeSurfaceRole.group,
      child: Material(
        color: Colors.transparent,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('$keyPrefix-previous-day'),
              tooltip: 'Папярэдні дзень',
              constraints: target,
              padding: EdgeInsets.zero,
              color: colors.onSurfaceVariant,
              onPressed: date.isAfter(kCalendarFirstDate) ? onPrevious : null,
              icon: const Icon(Icons.chevron_left, size: 23),
            ),
            IconButton(
              key: Key('$keyPrefix-next-day'),
              tooltip: 'Наступны дзень',
              constraints: target,
              padding: EdgeInsets.zero,
              color: colors.onSurfaceVariant,
              onPressed: date.isBefore(kCalendarLastDate) ? onNext : null,
              icon: const Icon(Icons.chevron_right, size: 23),
            ),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      key: Key('$keyPrefix-date-control'),
      builder: (context, constraints) {
        final dateMeasure = TextPainter(
          text: TextSpan(text: dateLabel, style: dateStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        // Include the ribbon, disclosure and the two 48 dp arrow targets.
        final inlineWidth =
            dateMeasure.width +
            8 +
            ribbonGap +
            inlineGap +
            inlineIcon +
            controlGap +
            (2 * arrowTarget) +
            2;
        dateMeasure.dispose();
        if (constraints.maxWidth < inlineWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              calendar,
              Align(alignment: AlignmentDirectional.centerEnd, child: arrows),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: calendar),
            const SizedBox(width: controlGap),
            arrows,
          ],
        );
      },
    );
  }
}
