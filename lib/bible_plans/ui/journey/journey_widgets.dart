import 'package:flutter/material.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/widgets/reading_scaffold.dart';

/// What the reader is told. Never a reason with private details.
String biblePlanErrorText(Object error) {
  final code = error is BiblePlanStoreException ? error.code : null;
  return switch (code) {
    BiblePlanStoreError.unavailable =>
      'Сховішча планаў зараз недаступнае. Запісы не выдаленыя.',
    BiblePlanStoreError.conflict =>
      'Дзень ужо зменены. Паказаны захаваны стан, паспрабуйце яшчэ.',
    BiblePlanStoreError.corpusUnavailable =>
      'Гэты план створаны для іншай рэдакцыі тэксту Бібліі, якой няма ў '
          'праграме. Адзнакі і нататкі захаваныя.',
    BiblePlanStoreError.corrupt || BiblePlanStoreError.missing =>
      'Не ўдалося прачытаць захаваны план. Нічога не выдалена.',
    BiblePlanStoreError.activeExists =>
      'Ужо ёсць іншае актыўнае праходжанне гэтага плана.',
    BiblePlanStoreError.archived =>
      'Гэта праходжанне ў архіве. Каб працягнуць, вярніце яго.',
    _ => kPersonalSaveError,
  };
}

/// Runs a stored change; an error is said and never hidden.
Future<T?> runBiblePlanChange<T>(
  BuildContext context,
  Future<T> Function() change,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    return await change();
  } on Exception catch (error) {
    showPersonalMessageOn(messenger, biblePlanErrorText(error));
    return null;
  }
}

/// One tap, one action: a repeat after a failed write reuses its id, so the
/// change cannot be applied twice.
final class BiblePlanTap {
  String? _id;
  Object? _target;
  bool busy = false;

  Future<T?> run<T>(
    BuildContext context,
    Object target,
    Future<T> Function(String actionId) change,
  ) async {
    if (busy) return null;
    busy = true;
    if (_target != target) _id = null;
    _target = target;
    final id = _id ??= newBiblePlanActionId();
    try {
      return await runBiblePlanChange(context, () async {
        try {
          final result = await change(id);
          _id = null;
          return result;
        } on BiblePlanStoreException catch (error) {
          if (error.code != BiblePlanStoreError.write) _id = null;
          rethrow;
        }
      });
    } finally {
      busy = false;
    }
  }
}

Future<bool> confirmBiblePlan(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасаваць'),
          ),
          FilledButton(
            key: const Key('bible-plan-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// «3 з 7 дзён» with a bar; the numbers carry the meaning, not the color.
class BiblePlanProgress extends StatelessWidget {
  const BiblePlanProgress({super.key, required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Завершана дзён: $done з $total',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: total == 0 ? 0 : done / total,
              backgroundColor: theme.colorScheme.outlineVariant,
              color: theme.colorScheme.tertiary,
            ),
          ),
        ),
      ],
    );
  }
}

/// A block of the day in the font and size of the reader's prayers; absent
/// text leaves no empty heading.
class BiblePlanText extends StatelessWidget {
  const BiblePlanText(this.text, {super.key, this.heading});

  final String? text;
  final String? heading;

  @override
  Widget build(BuildContext context) {
    final value = text;
    if (value == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading case final heading?) PersonalSectionLabel(heading),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: ReadingScaffold(
            builder: (_, textStyle) => Text(value, style: textStyle),
          ),
        ),
      ],
    );
  }
}
