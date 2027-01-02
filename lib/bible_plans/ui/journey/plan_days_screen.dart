import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/plan_reference.dart';
import 'package:mybrev_flutter/novena/ui/novena_colors.dart';
import 'package:mybrev_flutter/ordo/dates.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'journey_hooks.dart';
import 'journey_widgets.dart';
import 'plan_day_screen.dart';

/// One day in a list: its number, title or readings, and its state in words.
/// A separate small surface, so that 365 days stay distinct and quick to pass.
class BiblePlanDayRow extends ConsumerWidget {
  const BiblePlanDayRow({
    super.key,
    required this.number,
    required this.day,
    this.state,
    this.current = false,
    this.missed = false,
    this.onTap,
  });

  final int number;
  final BiblePlanDay day;
  final BiblePlanDayState? state;

  /// The day where the plan is continued.
  final bool current;
  final bool missed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(biblePlanVersionProvider);
    ref.watch(biblePlanNamesProvider(version));
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final state = this.state;
    final total = day.readings.length;
    final read = state?.read.length ?? 0;
    final closed = state?.closed ?? false;
    final colors = NovenaColors(cs);
    final started =
        read > 0 ||
        (state?.parts.values.any(
              (parts) => parts.values.any((p) => p.isNotEmpty),
            ) ??
            false);
    final overdue = !day.isRest && missed && !closed && state != null;
    final accent = closed
        ? colors.completed
        : started
        ? colors.badge
        : overdue
        ? colors.missed
        : cs.tertiary;
    // Reading every text is not yet closing the day.
    final status = closed
        ? 'Завершаны'
        : read == total && read > 0
        ? 'Усё прачытана, дзень не завершаны'
        : started
        ? 'Прачытана: $read з $total'
        : current && !overdue
        ? 'Працягнуць адсюль'
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: current ? cs.surfaceContainerHigh : cs.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: current ? cs.tertiary : cs.outlineVariant,
            width: current ? 1.6 : 0.8,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('bible-plan-day-${day.id}'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            child: Row(
              children: [
                if (state != null) ...[
                  ExcludeSemantics(
                    child: _DayMark(
                      closed: closed,
                      missed: overdue,
                      accent: accent,
                      progress: started ? read / total : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        day.title == null
                            ? 'Дзень $number'
                            : 'Дзень $number. ${day.title}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        biblePlanDaySummary(day, version),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (overdue)
                        Text(
                          'Прапушчаны',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.missed,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (status != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          status,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A check for a closed day, a ring for a started one, an empty circle else.
class _DayMark extends StatelessWidget {
  const _DayMark({
    required this.closed,
    required this.progress,
    required this.missed,
    required this.accent,
  });

  final bool missed;
  final Color accent;

  final bool closed;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (closed) {
      return PhosphorIcon(
        PhosphorIconsFill.checkCircle,
        size: 24,
        color: accent,
      );
    }
    if (progress case final progress?) {
      return SizedBox.square(
        dimension: 24,
        child: Padding(
          padding: const EdgeInsets.all(2.5),
          child: CircularProgressIndicator(
            value: progress,
            strokeWidth: 3,
            color: accent,
            backgroundColor: cs.outlineVariant,
          ),
        ),
      );
    }
    return PhosphorIcon(
      missed
          ? PhosphorIconsRegular.clockCounterClockwise
          : PhosphorIconsRegular.circle,
      size: 24,
      color: missed ? accent : cs.outline,
    );
  }
}

/// All days of a run. Opening one of them changes no marks.
class BiblePlanDaysScreen extends ConsumerStatefulWidget {
  const BiblePlanDaysScreen({super.key, required this.session});

  final BiblePlanSession session;

  @override
  ConsumerState<BiblePlanDaysScreen> createState() =>
      _BiblePlanDaysScreenState();
}

class _BiblePlanDaysScreenState extends ConsumerState<BiblePlanDaysScreen> {
  final _tap = BiblePlanTap();

  @override
  Widget build(BuildContext context) {
    ref.watch(biblePlanChangesProvider);
    final store = ref.watch(biblePlanStoreProvider).valueOrNull;
    final runId = widget.session.run.id;
    final item = store
        ?.runs()
        .where((item) => item.run.id == runId)
        .firstOrNull;
    final plan = widget.session.plan.plan;
    final reminder = ref.watch(biblePlanJourneyHooksProvider).reminder;
    if (store == null || item == null) {
      return const PersonalPage(title: 'Дні плана', children: []);
    }
    // A run replaced by a newer one has no archive date of its own.
    final archived = item.run.archivedAt != null;
    final visibleDays = plan.cyclic
        ? store.currentCycle(runId) + 1
        : plan.days.length;
    final today = item.status == BiblePlanRunStatus.active
        ? item.run.calendarDay(ref.watch(biblePlanTodayProvider))
        : 0;
    final next = item.status == BiblePlanRunStatus.active
        ? _next(store, plan)
        : null;
    return PersonalPage(
      title: 'Дні плана',
      actions: [
        PopupMenuButton<bool>(
          key: const Key('bible-plan-run-menu'),
          tooltip: 'Дзеянні з планам',
          onSelected: (archive) async {
            if (archive &&
                !await confirmBiblePlan(
                  context,
                  title: 'Перанесці ў архіў?',
                  message:
                      'План знікне з актыўных. Адзнакі і нататкі застануцца, '
                      'яго можна вярнуць.',
                  action: 'У архіў',
                )) {
              return;
            }
            if (!context.mounted) return;
            await _tap.run(
              context,
              (runId, archive),
              (action) => store.setArchived(
                runId,
                archived: archive,
                actionId: action,
                expectedRev: item.run.rev,
              ),
            );
          },
          itemBuilder: (_) => [
            if (archived)
              const PopupMenuItem(value: false, child: Text('Вярнуць з архіва'))
            else if (item.status != BiblePlanRunStatus.archived)
              const PopupMenuItem(
                value: true,
                child: Text('Перанесці ў архіў'),
              ),
          ],
        ),
      ],
      header: const SizedBox.shrink(),
      children: [
        Text(
          plan.title,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (item.status != BiblePlanRunStatus.active)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              item.status == BiblePlanRunStatus.completed
                  ? 'План завершаны'
                  : 'План у архіве',
              key: const Key('bible-plan-run-status'),
            ),
          ),
        if (plan.cyclic &&
            item.status == BiblePlanRunStatus.active &&
            isSundayIso(ref.watch(biblePlanTodayProvider)))
          const Text(
            'Нядзеля — дзень адпачынку. Можна вярнуцца да прапушчаных чытанняў.',
          ),
        if (plan.cyclic)
          Text(
            'Завершана дзён: ${item.closedDays} · Прачытана раздзелаў: ${store.chaptersRead(runId)}',
          )
        else
          BiblePlanProgress(done: item.closedDays, total: item.run.dayCount),
        if (reminder != null && item.status == BiblePlanRunStatus.active) ...[
          const SizedBox(height: 12),
          reminder(context, item.run),
        ],
        const SizedBox(height: 12),
        // In a plan of a year the current day can be far below.
        if (next != null) ...[
          FilledButton(
            key: const Key('bible-plan-days-continue'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => _open(next),
            child: Text(
              'Працягнуць: дзень ${plan.indexFor(next.id) + 1}',
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 16),
        ],
        for (var i = 0; i < visibleDays; i++)
          _day(
            store,
            runId,
            i,
            plan.dayAt(i),
            current: next != null && plan.indexFor(next.id) == i,
            missed: plan.cyclic
                ? item.run
                              .dueOn(i)
                              .compareTo(ref.watch(biblePlanTodayProvider)) <
                          0 &&
                      today > 0
                : i + 1 < today,
          ),
      ],
    );
  }

  /// The first day that is not closed, as «Працягнуць план» finds it.
  BiblePlanDay? _next(BiblePlanStore store, BiblePlan plan) {
    try {
      final next = store.resume(
        widget.session,
        ref.watch(biblePlanVersionProvider),
      );
      return next == null ? null : plan.dayFor(next.dayId);
    } on BiblePlanStoreException {
      // The damaged day itself explains it.
      return null;
    }
  }

  void _open(BiblePlanDay day) => openBiblePlanPage<void>(
    context,
    BiblePlanDayScreen(session: widget.session, dayId: day.id),
  );

  Widget _day(
    BiblePlanStore store,
    String runId,
    int index,
    BiblePlanDay day, {
    required bool current,
    required bool missed,
  }) {
    BiblePlanDayState? state;
    try {
      state = store.day(runId, day.id);
    } on BiblePlanStoreException {
      // The day itself explains the damaged record.
    }
    return BiblePlanDayRow(
      number: index + 1,
      day: widget.session.displayDay(day.id),
      state: state,
      current: current,
      missed: missed,
      onTap: () => _open(day),
    );
  }
}
