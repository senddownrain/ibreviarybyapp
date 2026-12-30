import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';

import 'plan_reminders.dart';

class PlanReminderControl extends ConsumerStatefulWidget {
  const PlanReminderControl({super.key, required this.runId});
  final String runId;

  @override
  ConsumerState<PlanReminderControl> createState() =>
      _PlanReminderControlState();
}

class _PlanReminderControlState extends ConsumerState<PlanReminderControl> {
  bool _busy = false;
  int _minute = 9 * 60;

  Future<void> _save(int? minute) async {
    setState(() => _busy = true);
    await ref.read(planRemindersProvider).set(widget.runId, minute);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(planRemindersProvider);
    final saved = ref
        .watch(biblePlanStoreProvider)
        .valueOrNull
        ?.reminderMinute(widget.runId);
    final minute = saved ?? _minute;
    final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    final denied = service.problem == ReminderProblem.denied;
    final enabled = saved != null && !denied;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile.adaptive(
          key: const Key('plan-reminder-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Штодзённы напамін'),
          value: enabled,
          onChanged: _busy ? null : (value) => _save(value ? minute : null),
        ),
        OutlinedButton.icon(
          key: const Key('plan-reminder-time'),
          icon: const Icon(Icons.schedule),
          label: Text('Час: ${time.format(context)}'),
          onPressed: _busy
              ? null
              : () async {
                  // The two rings of the 24-hour dial overlap at narrow widths.
                  final compact =
                      MediaQuery.sizeOf(context).shortestSide < 360 ||
                      MediaQuery.textScalerOf(context).scale(16) > 20;
                  final picked = await showTimePicker(
                    initialEntryMode: compact
                        ? TimePickerEntryMode.inputOnly
                        : TimePickerEntryMode.dial,
                    context: context,
                    initialTime: time,
                  );
                  if (!mounted || picked == null) return;
                  setState(() => _minute = picked.hour * 60 + picked.minute);
                  if (enabled) await _save(_minute);
                },
        ),
        if (service.problem != null)
          Text(
            denied
                ? 'Апавяшчэнні забароненыя. Дазвольце іх у наладах прылады.'
                : 'Не ўдалося абнавіць напамін. Паспрабуйце яшчэ раз.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (denied && saved != null)
          TextButton(
            onPressed: _busy ? null : () => _save(null),
            child: const Text('Выдаліць напамін'),
          ),
      ],
    );
  }
}
