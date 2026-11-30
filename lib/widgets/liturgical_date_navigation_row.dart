import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mybrev_flutter/constants/liturgical.dart';
import 'package:mybrev_flutter/theme/reader.dart';
import 'package:mybrev_flutter/theme/platform_design.dart';
import 'package:mybrev_flutter/widgets/liturgical_heading_text.dart';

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
    this.bookmarkAccent,
    this.weekday,
  });

  final DateTime date;
  final String keyPrefix;
  final VoidCallback onDateTap;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onToday;
  final BoxDecoration? surfaceDecoration;
  final Color? bookmarkAccent;
  final String? weekday;

  @override
  Widget build(BuildContext context) {
    if (bookmarkAccent != null) return _buildBookmark(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isToday = DateUtils.isSameDay(date, DateTime.now());
    final dark = theme.brightness == Brightness.dark;
    final todayAccent = dark
        ? const Color(0xFF77C7F3)
        : const Color(0xFF176B9A);
    final fullDate = DateFormat('d MMMM y', 'be').format(date);
    final style = (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: cs.onSurface,
    );

    const target = BoxConstraints.tightFor(width: 48, height: 48);
    // Date navigation is contextual, not a raised floating toolbar: keep a
    // quiet, unified surface that stays below the celebration in hierarchy.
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
        child: Row(
          children: [
            IconButton(
              key: Key('$keyPrefix-previous-day'),
              tooltip: 'Папярэдні дзень',
              constraints: target,
              padding: EdgeInsets.zero,
              color: cs.onSurfaceVariant,
              onPressed: date.isAfter(kCalendarFirstDate) ? onPrevious : null,
              icon: const Icon(Icons.chevron_left, size: 23),
            ),
            Expanded(
              child: TextButton(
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
                  child: LiturgicalHeadingText(
                    fullDate,
                    style: style,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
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
          ],
        ),
      ),
    );
  }
  /// B2 is opt-in: the Ordo date control keeps its established layout.
  Widget _buildBookmark(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = bookmarkAccent!;
    final isToday = DateUtils.isSameDay(date, DateTime.now());
    final fullDate = DateFormat('d MMMM y', 'be').format(date);
    final weekdayLabel = weekday ?? DateFormat('EEEE', 'be').format(date);
    final dateStyle = (theme.textTheme.titleMedium ?? const TextStyle())
        .copyWith(
          fontSize: LiturgicalHeaderTypography.date,
          fontWeight: FontWeight.w600,
          color: cs.onSurface,
        );
    final weekdayStyle = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(
          fontSize: LiturgicalHeaderTypography.metadata,
          color: cs.onSurfaceVariant,
        );
    final todayColor = theme.brightness == Brightness.dark
        ? const Color(0xFF77C7F3)
        : const Color(0xFF176B9A);
    final hasToday = !isToday && onToday != null;
    final info = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LiturgicalBookmark(
          key: Key('$keyPrefix-celebration-accent'),
          color: accent,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: 1,
                      child: Text(weekdayLabel, style: weekdayStyle),
                    ),
                  ),
                  if (hasToday)
                    Tooltip(
                      message: 'Вярнуцца на сёння',
                      child: TextButton(
                        key: Key('$keyPrefix-today'),
                        onPressed: onToday,
                        style: TextButton.styleFrom(
                          foregroundColor: todayColor,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(
                            fontSize: LiturgicalHeaderTypography.action,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Сёння'),
                      ),
                    ),
                ],
              ),
              TextButton(
                key: Key('$keyPrefix-date-action'),
                style: TextButton.styleFrom(
                  foregroundColor: cs.onSurface,
                  minimumSize: const Size(0, 48),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  alignment: AlignmentDirectional.centerStart,
                ),
                onPressed: onDateTap,
                child: Semantics(
                  label: 'Выбраць дату: $fullDate',
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(fullDate, style: dateStyle)),
                      const SizedBox(width: 4),
                      Icon(Icons.keyboard_arrow_down_rounded,
                          color: cs.onSurfaceVariant, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final arrows = AdaptiveChromeSurface(
      role: ChromeSurfaceRole.group,
      borderRadius: BorderRadius.circular(24),
      child: Material(
        color: Colors.transparent,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('$keyPrefix-previous-day'),
              tooltip: 'Папярэдні дзень',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: EdgeInsets.zero,
              onPressed: date.isAfter(kCalendarFirstDate) ? onPrevious : null,
              icon: const Icon(Icons.chevron_left, size: 23),
            ),
            IconButton(
              key: Key('$keyPrefix-next-day'),
              tooltip: 'Наступны дзень',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: EdgeInsets.zero,
              onPressed: date.isBefore(kCalendarLastDate) ? onNext : null,
              icon: const Icon(Icons.chevron_right, size: 23),
            ),
          ],
        ),
      ),
    );
    return DecoratedBox(
      key: Key('$keyPrefix-date-control'),
      decoration: const BoxDecoration(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scaler = MediaQuery.textScalerOf(context);
          final painter = TextPainter(
            text: TextSpan(text: fullDate, style: dateStyle),
            textDirection: Directionality.of(context),
            textScaler: scaler,
          )..layout();
          final dateWidth = painter.width;
          painter.dispose();
          final compact = constraints.maxWidth < dateWidth + 162 ||
              scaler.scale(15) > 20;
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                info,
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 19),
                  child: arrows,
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: info),
              const SizedBox(width: 8),
              arrows,
            ],
          );
        },
      ),
    );
  }

}


/// A decorative liturgical ribbon, never a separate action.
class LiturgicalBookmark extends StatelessWidget {
  const LiturgicalBookmark({super.key, required this.color, this.height = 56});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipPath(
      clipper: const _BookmarkClipper(),
      child: SizedBox(
        width: 7,
        height: height,
        child: ColoredBox(color: color),
      ),
    ),
  );
}

class _BookmarkClipper extends CustomClipper<Path> {
  const _BookmarkClipper();

  @override
  Path getClip(Size size) => Path()
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(size.width / 2, size.height - 4)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_BookmarkClipper oldClipper) => false;
}
