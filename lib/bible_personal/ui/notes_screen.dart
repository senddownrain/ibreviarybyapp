import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/ui/journal/journal_provider.dart';
import 'package:mybrev_flutter/bible_plans/ui/journal/journal_widgets.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

enum NoteSort { updated, created, bible }

/// Search covers the reference, the title and the whole body, also the part
/// the preview does not show.
List<BibleNote> visibleNotes(
  List<BibleNote> notes, {
  String query = '',
  NoteSort sort = NoteSort.updated,
}) {
  final result = [
    for (final note in notes)
      if (matchesSearch(query, [
        ...anchorSearchFields(note.anchor),
        note.title,
        note.body,
      ]))
        note,
  ];
  switch (sort) {
    case NoteSort.updated:
      break; // the store's order
    case NoteSort.created:
      result.sort((a, b) {
        final byTime = b.createdAt.compareTo(a.createdAt);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });
    case NoteSort.bible:
      result.sort((a, b) {
        final order = compareBibleOrder(a.anchor, b.anchor);
        if (order != 0) return order;
        final byTime = a.createdAt.compareTo(b.createdAt);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
  }
  return result;
}

class BibleNotesScreen extends ConsumerStatefulWidget {
  const BibleNotesScreen({super.key});

  @override
  ConsumerState<BibleNotesScreen> createState() => _BibleNotesScreenState();
}

class _BibleNotesScreenState extends ConsumerState<BibleNotesScreen> {
  final _search = TextEditingController();
  var _sort = NoteSort.updated;
  var _plans = false;

  static const _sortLabels = {
    NoteSort.updated: 'Нядаўна змененыя',
    NoteSort.created: 'Па даце стварэння',
    NoteSort.bible: 'Па парадку кніг Бібліі',
  };

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(biblePersonalProvider).notes;
    final withPlans = ref.watch(biblePlanNotesEnabledProvider);
    final plans = withPlans && _plans;
    final items = visibleNotes(all, query: _search.text, sort: _sort);
    final mixed = mixedTranslations(all.map((note) => note.anchor));
    return PersonalPage(
      title: 'Нататкі',
      actions: [
        PopupMenuButton<NoteSort>(
          key: const Key('personal-sort'),
          tooltip: 'Сартаванне: ${_sortLabels[_sort]}',
          icon: const PhosphorIcon(
            PhosphorIconsRegular.sortAscending,
            size: 22,
          ),
          initialValue: _sort,
          onSelected: (value) => setState(() => _sort = value),
          itemBuilder: (context) => [
            for (final option in _sortLabels.entries)
              // The note of a day has no single place in the Bible.
              if (!plans || option.key != NoteSort.bible)
                CheckedPopupMenuItem(
                  value: option.key,
                  checked: option.key == _sort,
                  child: Text(option.value),
                ),
          ],
        ),
      ],
      header: all.isEmpty && !withPlans
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PersonalSearchField(
                  controller: _search,
                  hint: 'Пошук у нататках',
                  onChanged: (_) => setState(() {}),
                ),
                if (withPlans)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          key: const Key('notes-filter-verses'),
                          label: const Text('Да вершаў'),
                          selected: !_plans,
                          onSelected: (_) => setState(() => _plans = false),
                        ),
                        ChoiceChip(
                          key: const Key('notes-filter-plans'),
                          label: const Text('Планы'),
                          selected: _plans,
                          onSelected: (_) => setState(() => _plans = true),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
      children: [
        if (plans)
          BiblePlanNotesList(
            query: _search.text,
            byCreation: _sort == NoteSort.created,
          )
        else if (all.isEmpty)
          const PersonalEmptyState(
            icon: PhosphorIconsRegular.notePencil,
            title: 'Нататак пакуль няма',
            message:
                'Націсніце на верш у чытанні і выберыце «Нататка». Да ўсяго '
                'раздзела нататку можна дадаць праз меню «⋯».',
          )
        else if (items.isEmpty)
          const PersonalEmptyState(
            icon: PhosphorIconsRegular.magnifyingGlass,
            title: 'Нічога не знойдзена',
            message: 'Пошук праглядае спасылку, назву і ўвесь тэкст нататак.',
          )
        else
          PersonalGroup(
            children: [
              for (final note in items)
                NoteTile(
                  key: ValueKey(note.id),
                  note: note,
                  showTranslation: mixed,
                ),
            ],
          ),
      ],
    );
  }
}

class NoteTile extends StatelessWidget {
  const NoteTile({
    super.key,
    required this.note,
    required this.showTranslation,
    this.compact = false,
  });

  final BibleNote note;
  final bool showTranslation;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final anchor = note.anchor;
    final excerpt = anchor.isChapter ? 'Увесь раздзел' : anchorExcerpt(anchor);
    return InkWell(
      key: Key('note-${note.id}'),
      // The note itself first, not the Bible.
      onTap: () => context.push(bibleNoteLocation(note.id)),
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
                    anchorReference(anchor),
                    style: text.labelLarge?.copyWith(
                      color: cs.tertiary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (showTranslation) ...[
                  const SizedBox(width: 6),
                  TranslationTag(anchor.versionId),
                ],
                const SizedBox(width: 8),
                Text(
                  personalDate(note.updatedAt),
                  style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
            if (excerpt.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.only(left: 10),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: cs.outlineVariant, width: 2),
                  ),
                ),
                child: Text(
                  excerpt,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            if (note.title != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  note.title!,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                note.body.trim(),
                maxLines: compact ? 2 : 3,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
