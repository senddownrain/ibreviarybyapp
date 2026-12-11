import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mybrev_flutter/constants/liturgical.dart';

/// A single date control shared by the Hours and Readings headers.
///
/// The Today action occupies a permanent slot, so the date never shifts when
/// the user navigates away from today. The icon is only visible and focusable
/// on another date.
class LiturgicalDateNavigationRow extends StatelessWidget {
  const LiturgicalDateNavigationRow({
    super.key,
    required this.date,
    required this.keyPrefix,
    required this.onDateTap,
    required this.onPrevious,
    required this.onNext,
    this.onToday,
    this.surfaceDecoration,
  });

  final DateTime date;
  final String keyPrefix;
  final VoidCallback onDateTap;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onToday;
  final BoxDecoration? surfaceDecoration;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isToday = DateUtils.isSameDay(date, DateTime.now());
    final dark = theme.brightness == Brightness.dark;
    final todayAccent = dark
        ? const Color(0xFF77C7F3)
        : const Color(0xFF176B9A);
    final dateFormat = DateFormat('d MMMM y', 'be');
    final fullDate = dateFormat.format(date);
    final style = (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: cs.onSurface,
    );

    const target = BoxConstraints.tightFor(width: 48, height: 48);
    final dateButton = TextButton(
      key: Key('$keyPrefix-date-action'),
      style: TextButton.styleFrom(
        foregroundColor: cs.onSurface,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(vertical: 5),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onDateTap,
      child: Semantics(
        label: 'Выбраць дату: $fullDate',
        excludeSemantics: true,
        child: Text(fullDate, style: style, textAlign: TextAlign.center),
      ),
    );
    final previous = IconButton(
      key: Key('$keyPrefix-previous-day'),
      tooltip: 'Папярэдні дзень',
      constraints: target,
      padding: EdgeInsets.zero,
      color: cs.onSurfaceVariant,
      onPressed: date.isAfter(kCalendarFirstDate) ? onPrevious : null,
      icon: const Icon(Icons.chevron_left, size: 23),
    );
    final trailing = <Widget>[
      if (onToday != null)
        SizedBox(
          width: 48,
          height: 48,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: isToday
                ? const SizedBox(key: ValueKey('today-slot-empty'))
                : IconButton(
                    key: Key('$keyPrefix-today'),
                    tooltip: 'Вярнуцца на сёння',
                    constraints: target,
                    padding: EdgeInsets.zero,
                    color: todayAccent,
                    // No second card inside the date capsule.
                    // Only the glyph is accented; the state layer
                    // appears on press/focus and stays inside the 48 dp
                    // touch target.
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      overlayColor: todayAccent.withValues(alpha: 0.14),
                      shape: const CircleBorder(),
                    ),
                    onPressed: onToday,
                    icon: const Icon(Icons.history, size: 21),
                  ),
          ),
        ),
      IconButton(
        key: Key('$keyPrefix-next-day'),
        tooltip: 'Наступны дзень',
        constraints: target,
        padding: EdgeInsets.zero,
        color: cs.onSurfaceVariant,
        onPressed: date.isBefore(kCalendarLastDate) ? onNext : null,
        icon: const Icon(Icons.chevron_right, size: 23),
      ),
    ];

    return DecoratedBox(
      key: Key('$keyPrefix-date-control'),
      decoration:
          surfaceDecoration ??
          BoxDecoration(
            color: cs.onSurface.withValues(alpha: dark ? 0.025 : 0.015),
            border: Border.all(
              color: cs.onSurface.withValues(alpha: dark ? 0.09 : 0.08),
              width: 0.8,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final dateWidth =
                constraints.maxWidth - target.maxWidth * (1 + trailing.length);
            final painter = TextPainter(
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            );
            final monthFormat = DateFormat('d MMMM', 'be');
            // Use each month to keep the controls in place as the date changes.
            final fitsInline = Iterable<int>.generate(12).every((monthIndex) {
              painter.text = TextSpan(
                text: monthFormat.format(DateTime(2000, monthIndex + 1, 28)),
                style: style,
              );
              painter.layout();
              return painter.width <= dateWidth;
            });
            painter.dispose();
            if (fitsInline) {
              return Row(
                children: [
                  previous,
                  Expanded(child: dateButton),
                  ...trailing,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                dateButton,
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [previous, ...trailing],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
