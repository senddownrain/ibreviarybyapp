import 'package:flutter/material.dart';
import 'package:mybrev_flutter/widgets/liturgical_date_navigation_row.dart';
import 'package:mybrev_flutter/widgets/liturgical_heading_text.dart';
import 'package:mybrev_flutter/providers/liturgical_day_presentation_provider.dart';
import 'package:mybrev_flutter/providers/diocese_provider.dart';
import 'package:mybrev_flutter/theme/reader.dart';

/// Shared hierarchy and typography for both daily sections.
class LiturgicalDayHeader extends StatelessWidget {
  const LiturgicalDayHeader({
    super.key,
    required this.sectionTitle,
    required this.presentation,
    required this.onDateTap,
    required this.onPrevious,
    required this.onNext,
    required this.onVariants,
    required this.keyPrefix,
    this.onToday,
    this.metadata,
    this.showVariants = true,
    this.dateHint,
    this.variantsHint,
  });

  static const double _controlInset = 8;

  final String sectionTitle;
  final String keyPrefix;
  final LiturgicalDayPresentation presentation;
  final VoidCallback onDateTap;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onVariants;
  final VoidCallback? onToday;
  final String? metadata;
  final bool showVariants;

  /// Contextual-discovery slots below date navigation and below the
  /// tappable celebration area; empty when no hint is shown.
  final Widget? dateHint;
  final Widget? variantsHint;

  @override
  Widget build(BuildContext context) {
    final p = presentation;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    const surfaceDecoration = BoxDecoration(
      borderRadius: BorderRadius.all(Radius.circular(12)),
    );
    // Reading-year metadata is supplied explicitly by ReadingsScreen. Do not
    // repeat the psalter week here: it belongs inside the individual Hour.
    final metadataSuffix = (metadata ?? '')
        .replaceFirst(p.weekday, '')
        .replaceFirst(RegExp(r'^\s*·\s*'), '')
        .trim();
    final rank = p.rank.trim();
    // A Sunday or an ordinary weekday already has its rank in the day label.
    final showRank =
        rank.isNotEmpty &&
        rank != p.weekday &&
        rank != 'Будні дзень' &&
        rank != 'Будзень';

    // A rank (feast/memorial/solemnity) is the important metadata for a
    // celebration. For an ordinary day, emphasize the weekday instead.
    final emphasizedMetadata = showRank ? rank : p.weekday;
    final quietMetadata = [
      if (showRank) p.weekday,
      if (metadataSuffix.isNotEmpty) metadataSuffix,
    ];
    final metadataTail = quietMetadata.isEmpty
        ? ''
        : ' · ${quietMetadata.join(' · ')}';

    // Display local diocesan context in one quiet line ABOVE the celebration
    // title. Explicit union badges take precedence over _place (which may
    // describe a broader source); neither is shown for a common weekday.
    final diocesanLabels =
        (p.badges.isNotEmpty
                ? p.badges.map(_fullDioceseLabel)
                : p.place
                      .split(',')
                      .map((label) => _fullDioceseLabel(label.trim())))
            .where((label) => label.isNotEmpty)
            .toSet()
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _controlInset),
          child: LiturgicalDateNavigationRow(
            date: p.date,
            weekday: p.weekday,
            bookmarkAccent: p.accent,
            keyPrefix: keyPrefix,
            onDateTap: onDateTap,
            onPrevious: onPrevious,
            onNext: onNext,
            onToday: onToday,
          ),
        ),
        if (dateHint != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _controlInset),
            child: dateHint!,
          ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _controlInset),
          child: Text(
            sectionTitle,
            style: ReaderTheme.of(context).documentTitle(),
          ),
        ),
        const SizedBox(height: 8),
        _CelebrationSelectionSurface(
          keyPrefix: keyPrefix,
          enabled: showVariants,
          decoration: surfaceDecoration,
          onTap: onVariants,
          semanticsLabel: 'Іншыя варыянты літургічнага дня: ${p.title}',
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: _controlInset,
              vertical: 8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (diocesanLabels.isNotEmpty) ...[
                  Text(
                    diocesanLabels.join(' · '),
                    key: Key('$keyPrefix-celebration-dioceses'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: LiturgicalHeaderTypography.locality,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      child: LiturgicalHeadingText(
                        p.title,
                        key: Key('$keyPrefix-celebration-title'),
                        style: ReaderTheme.of(context)
                            .liturgicalCelebrationTitle()
                            .copyWith(color: cs.onSurface),
                        preserveSystemScale: true,
                      ),
                    ),
                    if (showVariants) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        key: Key('$keyPrefix-celebration-edit-icon'),
                        size: 20,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text.rich(
                  key: Key('$keyPrefix-day-metadata'),
                  TextSpan(
                    children: [
                      TextSpan(
                        text: emphasizedMetadata,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: LiturgicalHeaderTypography.rank,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                      TextSpan(text: metadataTail),
                    ],
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: LiturgicalHeaderTypography.metadata,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (showVariants && variantsHint != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _controlInset),
            child: variantsHint!,
          ),
      ],
    );
  }
}

/// The whole celebration is a selector; the chevron signals disclosure.
/// Keep the stable key on the entire interactive surface for the product tour.
class _CelebrationSelectionSurface extends StatelessWidget {
  const _CelebrationSelectionSurface({
    required this.keyPrefix,
    required this.enabled,
    required this.decoration,
    required this.onTap,
    required this.semanticsLabel,
    required this.child,
  });

  final String keyPrefix;
  final bool enabled;
  final BoxDecoration decoration;
  final VoidCallback onTap;
  final String semanticsLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final ink = Theme.of(context).colorScheme.onSurface;
    final radius = decoration.borderRadius!.resolve(Directionality.of(context));
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('$keyPrefix-alternatives-control'),
          onTap: onTap,
          borderRadius: radius,
          // Make the entire day respond to a press, without turning the
          // reading-style heading into a prominent outlined button.
          overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.pressed)) {
              return ink.withValues(alpha: 0.08);
            }
            if (states.contains(WidgetState.focused) ||
                states.contains(WidgetState.hovered)) {
              return ink.withValues(alpha: 0.04);
            }
            return null;
          }),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              // Paint the outline without adding its width to the layout.
              Positioned.fill(child: Ink(decoration: decoration)),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Accepts either a union badge or a document locality and returns a single
/// readable Belarusian diocesan name without a chip or a duplicate caption.
String _fullDioceseLabel(String label) {
  if (label.isEmpty) return '';
  final normalized = label.toLowerCase();
  for (final entry in kDioceseNames.entries) {
    final id = entry.key;
    if (normalized == entry.value.toLowerCase() ||
        normalized == kDioceseShortNames[id]?.toLowerCase() ||
        normalized == kDioceseBadges[id]?.toLowerCase()) {
      return entry.value;
    }
  }
  return label;
}
