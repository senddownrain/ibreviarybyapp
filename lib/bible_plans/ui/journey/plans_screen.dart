import 'package:flutter/material.dart';
import 'package:mybrev_flutter/bible_plans/delivery/remote_packages.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'journey_hooks.dart';
import 'journey_widgets.dart';
import 'plan_day_screen.dart';
import 'plan_days_screen.dart';

/// «Біблійныя планы»: active runs, the catalog with the season first, history.
class BiblePlansScreen extends ConsumerWidget {
  const BiblePlansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(biblePlanChangesProvider);
    ref.watch(biblePlanCatalogCheckProvider);
    final store = ref.watch(biblePlanStoreProvider);
    final catalog = ref.watch(biblePlanCatalogProvider);
    final now = ref.watch(biblePlanClockProvider)();
    final runs = store.valueOrNull?.runs() ?? const [];
    final active = [
      for (final item in runs)
        if (item.status == BiblePlanRunStatus.active) item,
    ];
    final past = [
      for (final item in runs)
        if (item.status != BiblePlanRunStatus.active) item,
    ];
    return PersonalPage(
      title: 'Біблійныя планы',
      scrollKey: const PageStorageKey('bible-plans'),
      // Clips the list below the title.
      header: const SizedBox.shrink(),
      children: [
        if (store.hasError)
          _Notice(
            key: const Key('bible-plans-storage-error'),
            text:
                '${biblePlanErrorText(store.error!)} Планы можна праглядаць, '
                'але пачаць нельга.',
            onRetry: () => ref.invalidate(biblePlanStoreProvider),
          ),
        if ((store.valueOrNull?.damagedRecords ?? 0) > 0)
          const _Notice(
            text:
                'Частку захаваных запісаў не ўдалося прачытаць. Яны не '
                'выдаленыя.',
          ),
        for (final item in active) ...[
          _ActiveCard(item: item),
          const SizedBox(height: 12),
        ],
        if (active.isNotEmpty) const PersonalSectionLabel('Усе планы'),
        ...catalog.when(
          loading: () => const [
            Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          error: (_, _) => [
            _Notice(
              text: 'Не ўдалося адкрыць спіс планаў.',
              onRetry: () => ref.invalidate(biblePlanCatalogProvider),
            ),
          ],
          data: (catalog) {
            final season = {
              for (final item in catalog.recommendations)
                if (item.includes(now)) item.planId,
            };
            return [
              for (final plan in catalog.recommendedFirst(now)) ...[
                _PlanCard(
                  plan: plan,
                  recommended: season.contains(plan.plan.id),
                ),
                const SizedBox(height: 12),
              ],
            ];
          },
        ),
        if (ref.watch(remoteBiblePackagesProvider) case final remote?)
          _RemotePlans(remote),
        if (past.isNotEmpty) ...[
          const PersonalSectionLabel('Гісторыя'),
          for (final item in past) ...[
            _HistoryCard(item: item),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: Theme.of(context).textTheme.bodyMedium),
        if (onRetry != null)
          TextButton(
            onPressed: onRetry,
            child: const Text('Паспрабаваць яшчэ'),
          ),
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.onTap, required this.children});

  final VoidCallback? onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PersonalGroup(
    children: [
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ],
  );
}

/// Opens the first day that is not closed, at the place that was left.
Future<void> continueBiblePlan(
  BuildContext context,
  WidgetRef ref,
  String runId,
) async {
  final session = await runBiblePlanChange(context, () async {
    final store = await ref.read(biblePlanStoreProvider.future);
    return store.readingSession(
      runId,
      () => ref.read(biblePlanCatalogProvider.future),
    );
  });
  if (session == null || !context.mounted) return;
  final store = ref.read(biblePlanStoreProvider).requireValue;
  final next = store.resume(session, ref.read(biblePlanVersionProvider));
  await openBiblePlanPage<void>(
    context,
    next == null
        ? BiblePlanDaysScreen(session: session)
        : BiblePlanDayScreen(session: session, dayId: next.dayId),
  );
}

class _ActiveCard extends ConsumerStatefulWidget {
  const _ActiveCard({required this.item});

  final BiblePlanRunSummary item;

  @override
  ConsumerState<_ActiveCard> createState() => _ActiveCardState();
}

class _ActiveCardState extends ConsumerState<_ActiveCard> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    await continueBiblePlan(context, ref, widget.item.run.id);
    if (mounted) setState(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.item.run;
    final text = Theme.of(context).textTheme;
    return _Card(
      key: Key('bible-plan-active-${run.planId}'),
      onTap: null,
      children: [
        Text(
          run.title,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        if (run.cyclic)
          Text('Завершана дзён: ${widget.item.closedDays}')
        else
          BiblePlanProgress(done: widget.item.closedDays, total: run.dayCount),
        const SizedBox(height: 14),
        FilledButton(
          key: Key('bible-plan-continue-${run.planId}'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: _opening ? null : _open,
          child: const Text('Працягнуць план', textAlign: TextAlign.center),
        ),
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.recommended});

  final ValidatedBiblePlan plan;
  final bool recommended;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return _Card(
      key: Key('bible-plan-${plan.plan.id}'),
      onTap: () =>
          openBiblePlanPage<void>(context, BiblePlanAboutScreen(plan: plan)),
      children: [
        if (recommended)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'На гэты час',
              style: text.labelMedium?.copyWith(
                color: cs.tertiary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        Text(
          plan.plan.title,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          plan.plan.description,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        Text(
          plan.plan.cyclic
              ? 'Бестэрміновы план'
              : 'Дзён у плане: ${plan.plan.days.length}',
          style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _HistoryCard extends ConsumerWidget {
  const _HistoryCard({required this.item});

  final BiblePlanRunSummary item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final completed = item.status == BiblePlanRunStatus.completed;
    final cs = Theme.of(context).colorScheme;
    return PersonalGroup(
      children: [
        ListTile(
          key: Key('bible-plan-history-${item.run.id}'),
          leading: PersonalRowIcon(
            completed
                ? PhosphorIconsFill.checkCircle
                : PhosphorIconsRegular.archive,
            color: cs.tertiary,
          ),
          title: Text(item.run.title),
          subtitle: Text(
            '${completed ? 'Завершаны' : 'У архіве'} · '
            'дзён: ${item.closedDays}${item.run.cyclic ? '' : ' з ${item.run.dayCount}'}',
          ),
          onTap: () async {
            final session = await runBiblePlanChange(
              context,
              () async => (await ref.read(
                biblePlanStoreProvider.future,
              )).session(item.run.id),
            );
            if (session == null || !context.mounted) return;
            await openBiblePlanPage<void>(
              context,
              BiblePlanDaysScreen(session: session),
            );
          },
        ),
      ],
    );
  }
}

/// A plan before its start: what it is, its days and one main action.
class BiblePlanAboutScreen extends ConsumerStatefulWidget {
  const BiblePlanAboutScreen({super.key, required this.plan});

  final ValidatedBiblePlan plan;

  @override
  ConsumerState<BiblePlanAboutScreen> createState() =>
      _BiblePlanAboutScreenState();
}

class _BiblePlanAboutScreenState extends ConsumerState<BiblePlanAboutScreen> {
  final _tap = BiblePlanTap();

  Future<void> _start({required bool again, required bool active}) async {
    if (_tap.busy) return;
    if (again) {
      final confirmed = await confirmBiblePlan(
        context,
        title: 'Пачаць нанова?',
        message: active
            ? 'Цяперашняе праходжанне застанецца ў гісторыі разам з адзнакамі '
                  'і нататкамі. Новае пачнецца з першага дня.'
            : 'Новае праходжанне пачнецца з першага дня. Ранейшыя адзнакі і '
                  'нататкі застануцца ў гісторыі.',
        action: 'Пачаць нанова',
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {});
    final started = _tap.run(context, again, (action) async {
      final store = await ref.read(biblePlanStoreProvider.future);
      return store.start(widget.plan, actionId: action, confirmRestart: again);
    });
    setState(() {});
    final session = await started;
    if (!mounted) return;
    setState(() {});
    if (session == null) return;
    await replaceBiblePlanPage(
      context,
      BiblePlanDayScreen(
        session: session,
        dayId: session.plan.plan.dayAt(0).id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(biblePlanChangesProvider);
    final plan = widget.plan.plan;
    final store = ref.watch(biblePlanStoreProvider);
    final active = store.valueOrNull?.activeRun(plan.id);
    final before = store.valueOrNull?.runs().any(
      (item) => item.run.planId == plan.id,
    );
    return PersonalPage(
      title: 'План чытання',
      header: const SizedBox.shrink(),
      children: [
        Semantics(
          header: true,
          child: Text(
            plan.title,
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 8),
        _Description(plan.description),
        const SizedBox(height: 16),
        if (store.hasError)
          Text(biblePlanErrorText(store.error!))
        else if (active != null) ...[
          FilledButton(
            key: const Key('bible-plan-continue-active'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
            onPressed: () => continueBiblePlan(context, ref, active.id),
            child: const Text('Працягнуць план', textAlign: TextAlign.center),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('bible-plan-restart'),
            onPressed: _tap.busy
                ? null
                : () => _start(again: true, active: true),
            child: const Text('Пачаць нанова'),
          ),
        ] else
          FilledButton(
            key: const Key('bible-plan-start'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
            onPressed: _tap.busy || !store.hasValue
                ? null
                : () => _start(again: before ?? false, active: false),
            child: Text(
              before ?? false ? 'Пачаць нанова' : 'Пачаць',
              textAlign: TextAlign.center,
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Text(
            'Адзнакі і нататкі захоўваюцца толькі на гэтай прыладзе і '
            'знікнуць, калі выдаліць праграму.',
          ),
        ),
        if (plan.cyclic)
          BiblePlanDayRow(number: 1, day: plan.dayAt(0))
        else
          const PersonalSectionLabel('Дні'),
        for (var i = 0; !plan.cyclic && i < plan.days.length; i++)
          BiblePlanDayRow(number: i + 1, day: plan.days[i]),
      ],
    );
  }
}

/// The approved attribution of the annual plan ends with this address. No other
/// text of a catalog ever becomes a link.
const _ascensionUrl =
    'https://ascensionpress.com/pages/media-season/the-bible-in-a-year';

class _Description extends StatelessWidget {
  const _Description(this.text);

  final String text;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(_ascensionUrl),
        mode: LaunchMode.externalApplication,
      );
    } on Exception {
      // Told below: the text itself stays readable offline.
    }
    if (!opened) {
      showPersonalMessageOn(messenger, 'Не ўдалося адкрыць спасылку.');
    }
  }

  @override
  Widget build(BuildContext context) {
    const line = '\n$_ascensionUrl';
    final linked = text.endsWith(line);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          linked ? text.substring(0, text.length - line.length) : text,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5),
        ),
        if (linked)
          Semantics(
            link: true,
            child: TextButton(
              key: const Key('bible-plan-attribution-link'),
              onPressed: () => _open(context),
              child: const Text('The Bible in a Year · Ascension'),
            ),
          ),
      ],
    );
  }
}

class _RemotePlans extends ConsumerStatefulWidget {
  const _RemotePlans(this.remote);
  final RemoteBiblePackages remote;
  @override
  ConsumerState<_RemotePlans> createState() => _RemotePlansState();
}

class _RemotePlansState extends ConsumerState<_RemotePlans> {
  BiblePackageIndex? index;
  bool busy = false;
  String? message;
  Future<void> perform(Future<void> Function() action, String done) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await action();
      if (mounted) {
        ref.invalidate(biblePlanCatalogProvider);
        message = done;
      }
    } catch (_) {
      message =
          'Не ўдалося абнавіць планы. Захаваныя чытанні даступныя без інтэрнэту.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = index;
    return Column(
      children: [
        OutlinedButton(
          onPressed: busy
              ? null
              : () => perform(() async {
                  index = await widget.remote.list();
                }, 'Выберыце план для спампоўвання.'),
          child: const Text('Праверыць даступныя планы'),
        ),
        if (busy) const LinearProgressIndicator(),
        if (message != null) Text(message!),
        if (available != null)
          const Text(
            'Каб вярнуць папярэднюю рэдакцыю, націсніце і ўтрымлівайце назву плана.',
          ),
        if (available != null)
          for (final row in available.entries.entries)
            ListTile(
              title: Text(row.value['title'] as String),
              subtitle: Text('Рэдакцыя ${row.value['revision']}'),
              trailing: IconButton(
                tooltip: 'Спампаваць або аднавіць',
                icon: const Icon(Icons.download),
                onPressed: busy
                    ? null
                    : () => perform(
                        () => widget.remote.install(available, row.key),
                        'План захаваны.',
                      ),
              ),
              onLongPress: busy
                  ? null
                  : () async {
                      final roots = await widget.remote.store.pointer(row.key);
                      if (!context.mounted || roots.length != 2) return;
                      final yes = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Вярнуцца да папярэдняй рэдакцыі?'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Скасаваць'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Вярнуцца'),
                            ),
                          ],
                        ),
                      );
                      if (yes == true && mounted) {
                        await perform(
                          () => widget.remote.store.rollback(row.key),
                          'Папярэдняя рэдакцыя адноўлена.',
                        );
                      }
                    },
            ),
      ],
    );
  }
}
