import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/novena/novena_providers.dart';
import 'package:mybrev_flutter/novena/novena_session.dart';
import 'package:mybrev_flutter/novena/novena_strings.dart';
import 'package:mybrev_flutter/novena/pompeii.dart';
import 'package:mybrev_flutter/novena/ui/novena_actions.dart';
import 'package:mybrev_flutter/novena/ui/novena_colors.dart';
import 'package:mybrev_flutter/novena/ui/novena_routes.dart';
import 'package:mybrev_flutter/novena/ui/novena_session_card.dart';

/// A local, initially collapsed summary before the Prayerbook favorites.
/// No catalog loads or network operations: only existing session state.
class NovenaSummarySlot extends ConsumerStatefulWidget {
  const NovenaSummarySlot({super.key});

  @override
  ConsumerState<NovenaSummarySlot> createState() => _NovenaSummarySlotState();
}

NovenaDayState _status(NovenaSession session, String today) {
  if (session.isOverdue(today)) return NovenaDayState.missed;
  final day = session.calendarDay(today);
  if (day < 1) return NovenaDayState.upcoming;
  return session.dayState(day, today);
}

class _NovenaSummarySlotState extends ConsumerState<NovenaSummarySlot> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (ref.watch(novenaBoxProvider) == null) return const SizedBox.shrink();
    final sessions = ref.watch(novenaProvider).active;
    if (sessions.isEmpty) return const SizedBox.shrink();
    final today = ref.watch(novenaTodayProvider);
    final theme = Theme.of(context);
    final colors = NovenaColors(theme.colorScheme);
    final pending = sessions.where((s) => s.needsActionOn(today)).toList();
    final done = sessions
        .where((s) => _status(s, today) == NovenaDayState.completed)
        .length;
    // Keep the store's stable newest-first order within each group.
    final sorted = [
      ...pending,
      ...sessions.where((s) => !s.needsActionOn(today)),
    ];
    final single = sessions.length == 1;
    void openList() => context.push(novenasLocation);
    return Padding(
      key: const Key('novena-summary'),
      padding: const EdgeInsets.only(top: 14),
      child: NovenaCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              key: const Key('novena-summary-expand'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _expanded = !_expanded),
              child: Semantics(
                expanded: _expanded,
                child: Row(
                  children: [
                    Icon(
                      Icons.event_available_outlined,
                      color: theme.colorScheme.primary,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Мае навэнны',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${sessions.length} · Да малітвы: ${pending.length}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (single && !_expanded)
              _SummaryRow(session: sessions.single, today: today)
            else
              Semantics(
                label: 'Сёння завершана $done з ${sessions.length}',
                child: Row(
                  key: const Key('novena-summary-progress'),
                  children: [
                    for (final status in NovenaDayState.values)
                      if (sessions.any((s) => _status(s, today) == status))
                        Expanded(
                          flex: sessions
                              .where((s) => _status(s, today) == status)
                              .length,
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            height: 5,
                            decoration: BoxDecoration(
                              color: colors.fill(status),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            if (_expanded)
              for (final session in sorted.take(3)) ...[
                const Divider(height: 12),
                _SummaryRow(session: session, today: today),
              ],
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Сёння завершана $done з ${sessions.length}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                TextButton(
                  key: const Key('novena-summary-action'),
                  onPressed: pending.isEmpty
                      ? openList
                      : () => openNovenaDay(
                          context,
                          pending.first,
                          pending.first.dayToPray(today),
                        ),
                  child: Text(pending.isEmpty ? 'Усе' : 'Памаліцца'),
                ),
                if (_expanded && sessions.length > 3 && pending.isNotEmpty)
                  TextButton(
                    key: const Key('novena-summary-all'),
                    onPressed: openList,
                    child: const Text('Усе'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.session, required this.today});

  final NovenaSession session;
  final String today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = NovenaColors(theme.colorScheme);
    final status = _status(session, today);
    final day = session.calendarDay(today).clamp(1, session.durationDays);
    final pompeii = session.novenaId == kPompeiiNovenaId;
    final title = session.title.replaceFirst(RegExp(r'^Навэнна\s+', caseSensitive: false), '');
    final detail = session.isOverdue(today)
        ? 'Дні навэнны мінулі'
        : session.calendarDay(today) < 1
        ? 'Пачатак ${novenaDate(session.startDate)}'
        : novenaDayOf(day, session.durationDays);
    final stateLabel = switch (status) {
      NovenaDayState.completed => 'Сёння завершана',
      NovenaDayState.today => 'На сёння',
      NovenaDayState.missed => 'Ёсць прапушчаныя дні',
      NovenaDayState.upcoming => 'Яшчэ не настаў час',
    };
    return InkWell(
      key: ValueKey('novena-summary-row-${session.sessionId}'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => openNovenaDay(context, session, session.dayToPray(today)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(
              switch (status) {
                NovenaDayState.completed => Icons.check_circle,
                NovenaDayState.missed => Icons.error_outline,
                NovenaDayState.today => Icons.circle,
                NovenaDayState.upcoming => Icons.circle_outlined,
              },
              color: status == NovenaDayState.upcoming
                  ? theme.colorScheme.onSurfaceVariant
                  : status == NovenaDayState.today
                  ? colors.badge
                  : colors.fill(status),
              size: 18,
              semanticLabel: stateLabel,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '$detail${pompeii ? ' · ${pompeiiPhaseTitle(day)}' : ''}',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (pompeii || session.completedCount > 0) ...[
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(3),
                      color: colors.completed,
                      value: session.completedCount / session.durationDays,
                      semanticsLabel: novenaDoneOf(
                        session.completedCount,
                        session.durationDays,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
