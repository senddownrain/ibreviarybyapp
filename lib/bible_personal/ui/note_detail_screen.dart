import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class BibleNoteDetailScreen extends ConsumerWidget {
  const BibleNoteDetailScreen({super.key, required this.noteId});

  final String noteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = ref.watch(
      biblePersonalProvider.select((state) => state.note(noteId)),
    );
    if (note == null) {
      return const PersonalPage(
        title: 'Нататка',
        children: [
          PersonalEmptyState(
            icon: PhosphorIconsRegular.notePencil,
            title: 'Нататкі няма',
            message: 'Яна была выдалена.',
          ),
        ],
      );
    }
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final anchor = note.anchor;
    final excerpt = anchor.isChapter
        ? ''
        : anchorExcerpt(anchor, maxLength: 420);
    final version = kBibleVersionMeta[anchor.versionId]?.name;
    final edited = note.updatedAt.difference(note.createdAt).inMinutes >= 1;

    Future<void> delete() async {
      final controller = ref.read(biblePersonalProvider.notifier);
      final removed = await runPersonalChange(
        context,
        () => controller.removeNote(note.id),
      );
      if (removed == null || !context.mounted) return;
      showPersonalMessage(
        context,
        'Нататка выдалена',
        onUndo: () => controller.restoreNote(removed),
      );
      Navigator.maybePop(context);
    }

    return PersonalPage(
      title: 'Нататка',
      actions: [
        IconButton(
          key: const Key('note-edit'),
          tooltip: 'Рэдагаваць',
          onPressed: () => context.push(bibleNoteEditLocation(note.id)),
          icon: const PhosphorIcon(PhosphorIconsRegular.pencilSimple, size: 22),
        ),
      ],
      children: [
        Semantics(
          link: true,
          child: InkWell(
            key: const Key('note-open-bible'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => openAnchorInBible(context, ref, anchor),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      anchorReference(anchor),
                      style: text.titleMedium?.copyWith(
                        color: cs.tertiary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  PhosphorIcon(
                    PhosphorIconsRegular.arrowSquareOut,
                    size: 18,
                    color: cs.tertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
        Text(
          [if (anchor.isChapter) 'Увесь раздзел', ?version].join(' · '),
          style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        if (excerpt.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: cs.outlineVariant, width: 2),
              ),
            ),
            child: Text(
              excerpt,
              style: text.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
                fontStyle: FontStyle.italic,
                height: 1.4,
              ),
            ),
          ),
        const SizedBox(height: 20),
        if (note.title != null) ...[
          Text(
            note.title!,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
        ],
        SelectableText(
          note.body,
          key: const Key('note-body'),
          style: text.bodyLarge?.copyWith(height: 1.5),
        ),
        const SizedBox(height: 16),
        Text(
          'Створана ${personalDate(note.createdAt)}, '
          '${personalTime(note.createdAt)}'
          '${edited ? ' · Зменена ${personalDate(note.updatedAt)}, ${personalTime(note.updatedAt)}' : ''}',
          style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => openAnchorInBible(context, ref, anchor),
              icon: const PhosphorIcon(
                PhosphorIconsRegular.bookOpenText,
                size: 18,
              ),
              label: const Text('Адкрыць у Бібліі'),
            ),
            OutlinedButton.icon(
              onPressed: () => context.push(bibleNoteEditLocation(note.id)),
              icon: const PhosphorIcon(
                PhosphorIconsRegular.pencilSimple,
                size: 18,
              ),
              label: const Text('Рэдагаваць'),
            ),
            OutlinedButton.icon(
              key: const Key('note-delete'),
              onPressed: delete,
              icon: const PhosphorIcon(PhosphorIconsRegular.trash, size: 18),
              label: const Text('Выдаліць'),
            ),
          ],
        ),
      ],
    );
  }
}
