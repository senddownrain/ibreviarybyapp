import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/plan_reference.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'journey_hooks.dart';
import 'journey_widgets.dart';
import 'plan_day_screen.dart';

/// The translation the reader used last inside this run, else the one of the
/// ordinary Bible. The plan never changes that setting.
BiblePlanVersion currentBiblePlanVersion(WidgetRef ref, [String? runId]) {
  final store = ref.read(biblePlanStoreProvider).valueOrNull;
  final saved = runId == null ? null : store?.position(runId)?.version;
  return saved ??
      BiblePlanVersion.values.asNameMap()[ref
          .read(settingsProvider)
          .bibleVersionId] ??
      BiblePlanVersion.bel;
}

/// One day in a list: its number, title or readings, and its state in words.
class BiblePlanDayRow extends ConsumerWidget {
  const BiblePlanDayRow({
    super.key,
    required this.number,
    required this.day,
    this.state,
    this.onTap,
  });

  final int number;
  final BiblePlanDay day;
  final BiblePlanDayState? state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = currentBiblePlanVersion(ref);
    ref.watch(biblePlanNamesProvider(version));
    final cs = Theme.of(context).colorScheme;
    final readings = [
      for (final reading in day.readings)
        biblePlanReadingLabel(reading, version),
    ].join(' · ');
    final marked = state?.read.length ?? 0;
    final status = state == null
        ? null
        : state!.closed
        ? 'Завершаны'
        : marked > 0
        ? 'Прачытана: $marked з ${day.readings.length}'
        : null;
    return ListTile(
      key: Key('bible-plan-day-${day.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text(
        day.title == null ? 'Дзень $number' : 'Дзень $number. ${day.title}',
      ),
      subtitle: Text([readings, ?status].join('\n')),
      trailing: state?.closed ?? false
          ? ExcludeSemantics(
              child: PhosphorIcon(
                PhosphorIconsFill.checkCircle,
                color: cs.tertiary,
              ),
            )
          : null,
      onTap: onTap,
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
        BiblePlanProgress(done: item.closedDays, total: item.run.dayCount),
        if (reminder != null && item.status == BiblePlanRunStatus.active) ...[
          const SizedBox(height: 12),
          reminder(context, item.run),
        ],
        const SizedBox(height: 8),
        for (var i = 0; i < plan.days.length; i++)
          _day(store, runId, i, plan.days[i]),
      ],
    );
  }

  Widget _day(BiblePlanStore store, String runId, int index, BiblePlanDay day) {
    BiblePlanDayState? state;
    try {
      state = store.day(runId, day.id);
    } on BiblePlanStoreException {
      // The day itself explains the damaged record.
    }
    return BiblePlanDayRow(
      number: index + 1,
      day: day,
      state: state,
      onTap: () => openBiblePlanPage<void>(
        context,
        BiblePlanDayScreen(session: widget.session, dayId: day.id),
      ),
    );
  }
}
