import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/plans_screen.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// «Біблійныя планы» on «Мая Біблія»: the list, and apart from the ordinary
/// place of reading, the plan started last. Storage opens with this page.
class BiblePlansEntry extends ConsumerStatefulWidget {
  const BiblePlansEntry({super.key, required this.location});

  final String location;

  @override
  ConsumerState<BiblePlansEntry> createState() => _BiblePlansEntryState();
}

class _BiblePlansEntryState extends ConsumerState<BiblePlansEntry> {
  var _opening = false;

  Future<void> _continue(String runId) async {
    if (_opening) return;
    _opening = true;
    try {
      await continueBiblePlan(context, ref, runId);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(biblePlanChangesProvider);
    // An unavailable storage is explained on the plans screen.
    final active = ref
        .watch(biblePlanStoreProvider)
        .valueOrNull
        ?.runs()
        .where((item) => item.status == BiblePlanRunStatus.active)
        .firstOrNull;
    final cs = Theme.of(context).colorScheme;
    final title = Theme.of(
      context,
    ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600);
    return PersonalGroup(
      children: [
        if (active != null)
          ListTile(
            key: const Key('personal-continue-plan'),
            leading: PersonalRowIcon(
              PhosphorIconsRegular.playCircle,
              color: cs.tertiary,
            ),
            title: Text('Працягнуць план', style: title),
            subtitle: Text(
              '${active.run.title}\n'
              'Пройдзена дзён: ${active.closedDays}${active.run.cyclic ? '' : ' з ${active.run.dayCount}'}',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: cs.onSurfaceVariant,
            ),
            onTap: () => _continue(active.run.id),
          ),
        ListTile(
          key: const Key('personal-open-plans'),
          leading: PersonalRowIcon(
            PhosphorIconsRegular.listChecks,
            color: cs.tertiary,
          ),
          title: Text('Біблійныя планы', style: title),
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: cs.onSurfaceVariant,
          ),
          onTap: () => context.push(widget.location),
        ),
      ],
    );
  }
}
