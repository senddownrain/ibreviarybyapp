import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/plan_page.dart';
import 'package:mybrev_flutter/bible_plans/ui/plan_reference.dart';
import 'package:mybrev_flutter/widgets/reading_scaffold.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'journal_editor.dart';
import 'journal_provider.dart';

Future<void> _openEditor(
  BuildContext context,
  String runId,
  String dayId, [
  BiblePlanSession? session,
]) => openBiblePlanPage<void>(
  context,
  BiblePlanJournalEditor(runId: runId, dayId: dayId, session: session),
);

/// «Мая нататка да дня» at the end of a day. Always optional.
class BiblePlanJournalSlot extends ConsumerWidget {
  const BiblePlanJournalSlot({
    super.key,
    required this.session,
    required this.dayId,
  });

  final BiblePlanSession session;
  final String dayId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(biblePlanNoteChangesProvider);
    final store = ref.watch(biblePlanStoreProvider).valueOrNull;
    if (store == null) return const SizedBox.shrink();
    BiblePlanJournal? journal;
    try {
      journal = store.journal(session.run.id, dayId);
    } on BiblePlanStoreException {
      // The editor explains a damaged record.
    }
    final note = journal?.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PersonalSectionLabel('Мая нататка да дня'),
        PersonalGroup(
          children: [
            ListTile(
              key: const Key('plan-journal-open'),
              leading: const PersonalRowIcon(PhosphorIconsRegular.notePencil),
              title: note == null
                  ? const Text('Напісаць нататку')
                  : _NoteExcerpt(note.text),
              subtitle: journal?.draft != null
                  ? const Text('Ёсць незахаваны чарнавік')
                  : note == null
                  ? null
                  : Text(biblePlanNoteDate(note)),
              onTap: () => _openEditor(context, session.run.id, dayId, session),
            ),
          ],
        ),
      ],
    );
  }
}

class _NoteExcerpt extends StatelessWidget {
  const _NoteExcerpt(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => ReadingScaffold(
    builder: (_, textStyle) => Text(
      text.trim(),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: textStyle,
    ),
  );
}

/// Search covers the plan, the day, its readings and the whole text.
List<BiblePlanNote> visiblePlanNotes(
  List<BiblePlanNote> notes,
  String query, {
  bool byCreation = false,
}) {
  final result = [
    for (final note in notes)
      if (matchesSearch(query, [
        note.planTitle,
        biblePlanDayHeading(note.dayNumber, note.dayTitle),
        for (final address in note.readings)
          biblePlanAddressLabel(address, BiblePlanVersion.bel),
        note.text,
      ]))
        note,
  ];
  if (byCreation) result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return result;
}

class BiblePlanNoteTile extends StatelessWidget {
  const BiblePlanNoteTile({super.key, required this.note});

  final BiblePlanNote note;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => _openEditor(context, note.runId, note.dayId),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    note.planTitle,
                    style: text.labelLarge?.copyWith(
                      color: cs.tertiary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  biblePlanNoteDate(note),
                  style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              biblePlanDayHeading(note.dayNumber, note.dayTitle),
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 3),
            _NoteExcerpt(note.text),
          ],
        ),
      ),
    );
  }
}

/// The list under «Нататкі → Планы».
class BiblePlanNotesList extends ConsumerWidget {
  const BiblePlanNotesList({
    super.key,
    required this.query,
    required this.byCreation,
  });

  final String query;
  final bool byCreation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = ref.watch(biblePlanNotesProvider);
    final all = notes.valueOrNull;
    if (all == null) {
      return notes.hasError
          ? const PersonalEmptyState(
              icon: PhosphorIconsRegular.warningCircle,
              title: 'Нататкі планаў зараз недаступныя',
              message: 'Яны не выдаленыя. Паспрабуйце адкрыць пазней.',
            )
          : const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            );
    }
    final items = visiblePlanNotes(all, query, byCreation: byCreation);
    if (items.isEmpty) {
      return all.isEmpty
          ? const PersonalEmptyState(
              icon: PhosphorIconsRegular.notePencil,
              title: 'Нататак да дзён пакуль няма',
              message: 'Нататку можна напісаць у канцы дня плана чытання.',
            )
          : const PersonalEmptyState(
              icon: PhosphorIconsRegular.magnifyingGlass,
              title: 'Нічога не знойдзена',
              message: 'Пошук праглядае план, дзень, чытанні і тэкст.',
            );
    }
    return PersonalGroup(
      children: [
        for (final note in items)
          BiblePlanNoteTile(
            key: ValueKey(('plan-note', note.runId, note.dayId)),
            note: note,
          ),
      ],
    );
  }
}
