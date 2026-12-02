import 'package:flutter/material.dart';
import 'package:mybrev_flutter/widgets/liturgical_bookmark_date.dart';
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
    // Reading-year metadata belongs to Readings, and the psalter week to Ora.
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
    final metadataTail = metadata == null ? '' : ' · $metadata';

    // Explicit union badges take precedence over a broader source locality.
    final diocesanLabels =
        (p.badges.isNotEmpty
                ? p.badges.map(_fullDioceseLabel)
                : p.place
                      .split(',')
                      .map((label) => _fullDioceseLabel(label.trim())))
            .where((label) => label.isNotEmpty)
            .toSet()
            .toList();

    final celebration = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _controlInset,
        vertical: 6,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  p.title,
                  key: Key('$keyPrefix-celebration-title'),
                  style: ReaderTheme.of(context).liturgicalCelebrationTitle(),
                ),
              ),
              if (showVariants) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  key: Key('$keyPrefix-celebration-disclosure'),
                  size: 20,
                  color: p.accent,
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text.rich(
            key: Key('$keyPrefix-day-metadata'),
            TextSpan(
              children: [
                TextSpan(
                  text: emphasizedMetadata,
                  style: TextStyle(
                    fontSize: LiturgicalHeaderTypography.control,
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
          if (diocesanLabels.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              diocesanLabels.join(' · '),
              key: Key('$keyPrefix-celebration-dioceses'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: LiturgicalHeaderTypography.locality,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _controlInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LiturgicalBookmarkDate(
                presentation: p,
                keyPrefix: keyPrefix,
                onDateTap: onDateTap,
                onPrevious: onPrevious,
                onNext: onNext,
                onToday: onToday,
              ),
              ?dateHint,
              const SizedBox(height: 12),
              Text(
                sectionTitle,
                style: ReaderTheme.of(context).documentTitle(),
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
        if (showVariants)
          Semantics(
            button: true,
            label: 'Іншыя варыянты літургічнага дня',
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: Key('$keyPrefix-alternatives-control'),
                onTap: onVariants,
                borderRadius: BorderRadius.circular(12),
                overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
                  if (states.contains(WidgetState.pressed)) {
                    return cs.onSurface.withValues(alpha: 0.08);
                  }
                  if (states.contains(WidgetState.focused) ||
                      states.contains(WidgetState.hovered)) {
                    return cs.onSurface.withValues(alpha: 0.04);
                  }
                  return null;
                }),
                child: celebration,
              ),
            ),
          )
        else
          celebration,
        if (showVariants && variantsHint != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _controlInset),
            child: variantsHint!,
          ),
      ],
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
