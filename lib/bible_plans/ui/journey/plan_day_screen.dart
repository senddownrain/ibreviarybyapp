import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/plan_reference.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'journey_hooks.dart';
import 'journey_widgets.dart';
import 'plan_days_screen.dart';
import 'plan_reading_screen.dart';

/// One day: opening words, readings, then the conclusion. Only the reader's
/// «Завяршыць дзень» closes it.
class BiblePlanDayScreen extends ConsumerStatefulWidget {
  const BiblePlanDayScreen({
    super.key,
    required this.session,
    required this.dayId,
  });

  final BiblePlanSession session;
  final String dayId;

  @override
  ConsumerState<BiblePlanDayScreen> createState() => _BiblePlanDayScreenState();
}

class _BiblePlanDayScreenState extends ConsumerState<BiblePlanDayScreen> {
  static const _groupNames = {
    BiblePlanGroupKind.oldTestament: 'Стары Запавет',
    BiblePlanGroupKind.wisdom: 'Псальмы і кнігі мудрасці',
    BiblePlanGroupKind.newTestament: 'Новы Запавет',
  };

  final _tap = BiblePlanTap();
  final _conclusion = GlobalKey();

  String get _runId => widget.session.run.id;
  BiblePlanDay get _day => widget.session.plan.plan.dayFor(widget.dayId)!;

  Future<void> _change<T>(
    Object target,
    Future<T> Function(String actionId) change,
  ) async {
    final result = _tap.run(context, target, change);
    setState(() {});
    await result;
    if (mounted) setState(() {});
  }

  Future<void> _read(int reading, {BiblePlanPosition? at}) async {
    final concluded = await openBiblePlanPage<bool>(
      context,
      BiblePlanReadingScreen(
        session: widget.session,
        dayId: widget.dayId,
        reading: reading,
        position: at,
      ),
      reader: true,
    );
    if (!mounted) return;
    // The place and its translation are kept without an event.
    setState(() {});
    if (concluded != true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _conclusion.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: .15,
          duration: const Duration(milliseconds: 250),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(biblePlanChangesProvider);
    final store = ref.watch(biblePlanStoreProvider).valueOrNull;
    final days = widget.session.plan.plan.days;
    final number = widget.session.plan.plan.indexFor(widget.dayId) + 1;
    final title = widget.session.run.cyclic
        ? 'Дзень $number'
        : 'Дзень $number з ${days.length}';
    if (store == null) return PersonalPage(title: title, children: const []);
    final BiblePlanDayState state;
    try {
      state = store.day(_runId, widget.dayId);
    } on BiblePlanStoreException catch (error) {
      return PersonalPage(
        title: title,
        children: [Text(biblePlanErrorText(error))],
      );
    }
    final version = ref.watch(biblePlanVersionProvider);
    ref.watch(biblePlanNamesProvider(version));
    final status = store
        .runs()
        .firstWhere((item) => item.run.id == _runId)
        .status;
    final archived = status == BiblePlanRunStatus.archived;
    final day = widget.session.displayDay(widget.dayId);
    final text = Theme.of(context).textTheme;
    final allRead = state.read.length == day.readings.length;
    final next = _next(store, version, state);
    final journal = ref.watch(biblePlanJourneyHooksProvider).journal;
    return PersonalPage(
      title: title,
      showTextScale: true,
      actions: [
        IconButton(
          key: const Key('bible-plan-all-days'),
          tooltip: 'Усе дні',
          icon: const PhosphorIcon(PhosphorIconsRegular.listChecks),
          onPressed: () => openBiblePlanPage<void>(
            context,
            BiblePlanDaysScreen(session: widget.session),
          ),
        ),
      ],
      // Pinned, so that long texts do not run under the title.
      header: Container(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          widget.session.plan.plan.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.labelLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      children: [
        if (day.title case final title?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        if (archived)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              biblePlanErrorText(
                const BiblePlanStoreException(BiblePlanStoreError.archived),
              ),
            ),
          ),
        BiblePlanText(day.before),
        PersonalSectionLabel(
          day.isRest
              ? 'Дзень адпачынку'
              : 'Чытанні · ${state.read.length} з ${day.readings.length}',
        ),
        if (day.isRest)
          TextButton(
            onPressed: () => openBiblePlanPage<void>(
              context,
              BiblePlanDaysScreen(session: widget.session),
            ),
            child: const Text('Вярнуцца да прапушчаных чытанняў'),
          ),
        ..._readings(day, state, version, store, archived),
        if (!allRead) ...[
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('bible-plan-read'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
            onPressed: () => _read(next.reading, at: next.position),
            child: Text(
              state.read.isNotEmpty || next.position != null
                  ? 'Працягнуць'
                  : 'Чытаць',
              textAlign: TextAlign.center,
            ),
          ),
        ],
        KeyedSubtree(
          key: _conclusion,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BiblePlanText(day.after, heading: 'Пасля чытання'),
              BiblePlanText(day.question, heading: 'Пытанне'),
              BiblePlanText(day.prayer, heading: 'Малітва'),
              if (journal != null)
                journal(context, widget.session, widget.dayId),
              const SizedBox(height: 20),
              if (state.closed)
                ..._closed(days, number, status)
              else if (!archived) ...[
                FilledButton(
                  key: const Key('bible-plan-close-day'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 52),
                  ),
                  onPressed: !allRead || _tap.busy
                      ? null
                      : () => _change(
                          'close',
                          (action) => store.closeDay(
                            widget.session,
                            dayId: widget.dayId,
                            actionId: action,
                            expectedRev: state.rev,
                          ),
                        ),
                  child: const Text(
                    'Завяршыць дзень',
                    textAlign: TextAlign.center,
                  ),
                ),
                if (!allRead)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(
                      'Дзень можна завяршыць, калі адзначаны ўсе чытанні.',
                      textAlign: TextAlign.center,
                      style: text.bodySmall,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The place left in this day, else its first reading without a mark.
  ({int reading, BiblePlanPosition? position}) _next(
    BiblePlanStore store,
    BiblePlanVersion version,
    BiblePlanDayState state,
  ) {
    final saved = store.position(_runId);
    if (saved != null &&
        saved.dayId == widget.dayId &&
        saved.version == version &&
        !state.read.contains(saved.reading)) {
      return (reading: saved.reading, position: saved);
    }
    for (var i = 0; i < _day.readings.length; i++) {
      if (!state.read.contains(i)) return (reading: i, position: null);
    }
    return (reading: 0, position: null);
  }

  List<Widget> _readings(
    BiblePlanDay day,
    BiblePlanDayState state,
    BiblePlanVersion version,
    BiblePlanStore store,
    bool archived,
  ) {
    const tracks = [
      'Евангеллі і Дзеі Апосталаў',
      'Пяцікніжжа',
      'Пасланні Паўла і Пасланне да Габрэяў',
      'Гістарычныя кнігі',
      'Псальмы',
      'Кнігі мудрасці',
      'Прарокі',
      'Саборныя пасланні і Апакаліпсіс',
    ];
    final starts = <int, String>{
      if (widget.session.run.cyclic)
        for (final (index, label) in tracks.indexed) index: label,
    };
    var start = 0;
    for (final group in day.groups) {
      starts[start] = _groupNames[group.kind]!;
      start += group.count;
    }
    final cs = Theme.of(context).colorScheme;
    final result = <Widget>[];
    var rows = <Widget>[];
    void close() {
      if (rows.isNotEmpty) result.add(PersonalGroup(children: rows));
      rows = [];
    }

    for (var i = 0; i < day.readings.length; i++) {
      if (starts[i] case final name?) {
        close();
        result.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
            child: Text(name, style: Theme.of(context).textTheme.labelLarge),
          ),
        );
      }
      final read = state.read.contains(i);
      final parts = day.readings[i].partsFor(version).length;
      final confirmed = state.partsOf(version, i).length;
      rows.add(
        ListTile(
          key: Key('bible-plan-reading-$i'),
          leading: PersonalRowIcon(
            read
                ? PhosphorIconsFill.checkCircle
                : PhosphorIconsRegular.bookOpenText,
            color: read ? cs.tertiary : null,
          ),
          title: Text(biblePlanReadingLabel(day.readings[i], version)),
          subtitle: read
              ? const Text('Прачытана')
              : confirmed > 0
              ? Text('Прачытана частак: $confirmed з $parts')
              : null,
          trailing: (read || confirmed > 0) && !archived
              ? IconButton(
                  key: Key('bible-plan-undo-$i'),
                  tooltip: 'Зняць адзнаку',
                  icon: const PhosphorIcon(
                    PhosphorIconsRegular.arrowCounterClockwise,
                    size: 20,
                  ),
                  onPressed: _tap.busy
                      ? null
                      : () => _change(
                          ('undo', i),
                          (action) => store.undoReading(
                            widget.session,
                            dayId: widget.dayId,
                            reading: i,
                            actionId: action,
                            expectedRev: state.rev,
                          ),
                        ),
                )
              : null,
          onTap: () {
            final next = _next(store, version, state);
            _read(i, at: next.reading == i ? next.position : null);
          },
        ),
      );
    }
    close();
    return result;
  }

  List<Widget> _closed(
    List<BiblePlanDay> days,
    int number,
    BiblePlanRunStatus status,
  ) => [
    Semantics(
      liveRegion: true,
      child: Text(
        status == BiblePlanRunStatus.completed
            ? 'Дзень завершаны. План пройдзены цалкам.'
            : 'Дзень завершаны.',
        key: const Key('bible-plan-day-closed'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    ),
    if (widget.session.run.cyclic || number < days.length) ...[
      const SizedBox(height: 12),
      OutlinedButton(
        key: const Key('bible-plan-next-day'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => replaceBiblePlanPage(
          context,
          BiblePlanDayScreen(
            session: widget.session,
            dayId: widget.session.plan.plan.dayAt(number).id,
          ),
        ),
        child: const Text('Наступны дзень', textAlign: TextAlign.center),
      ),
    ],
  ];
}
