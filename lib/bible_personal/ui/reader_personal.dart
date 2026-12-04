/// Reader-side pieces of «Мая Біблія»: the sheet of saves at a place and the
/// way into notes. The reader keeps its own selection and verse renderer.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/theme/platform_design.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// A note to [anchor]: the editor at once, or — when notes to exactly this
/// place exist — a short list of them with «Новая нататка».
Future<void> openNoteFor(
  BuildContext context,
  WidgetRef ref,
  BibleAnchor anchor,
) async {
  final existing = ref.read(biblePersonalProvider).notesFor(anchor);
  if (existing.isEmpty) {
    await context.push(bibleNewNoteLocation(anchor));
    return;
  }
  await showSavedSheet(
    context,
    title: anchorReference(anchor),
    bookmarks: const [],
    notes: existing,
    newNoteAnchor: anchor,
  );
}

/// Saves that start at one verse (or belong to a whole chapter): every one is
/// listed, none is chosen at random.
Future<void> showSavedSheet(
  BuildContext context, {
  required String title,
  required List<BibleBookmark> bookmarks,
  required List<BibleNote> notes,
  BibleAnchor? newNoteAnchor,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: usesCupertinoGlass(context)
      ? Theme.of(context).colorScheme.surface
      : Theme.of(context).colorScheme.surfaceContainerLow,
  builder: (sheetContext) => _SavedSheet(
    title: title,
    bookmarks: bookmarks,
    notes: notes,
    newNoteAnchor: newNoteAnchor,
    // Routes are pushed on the Bible branch, not on the sheet's navigator.
    branchContext: context,
  ),
);

class _SavedSheet extends ConsumerWidget {
  const _SavedSheet({
    required this.title,
    required this.bookmarks,
    required this.notes,
    required this.newNoteAnchor,
    required this.branchContext,
  });

  final String title;
  final List<BibleBookmark> bookmarks;
  final List<BibleNote> notes;
  final BibleAnchor? newNoteAnchor;
  final BuildContext branchContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // Live: a removal from this sheet updates it at once.
    final state = ref.watch(biblePersonalProvider);
    final liveBookmarks = [
      for (final item in bookmarks)
        if (state.bookmarks.any((b) => b.id == item.id)) item,
    ];
    final liveNotes = [for (final item in notes) ?state.note(item.id)];
    void go(String location) {
      Navigator.pop(context);
      branchContext.push(location);
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 620,
        maxHeight: MediaQuery.sizeOf(context).height * .8,
      ),
      child: ListView(
        key: const Key('bible-saved-sheet'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
            child: Text(
              title,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          for (final bookmark in liveBookmarks)
            ListTile(
              key: Key('saved-bookmark-${bookmark.id}'),
              leading: PhosphorIcon(
                bookmark.anchor.isChapter
                    ? PhosphorIconsFill.bookBookmark
                    : PhosphorIconsFill.bookmarkSimple,
                color: cs.tertiary,
                size: 20,
              ),
              title: Text(bookmark.title ?? anchorReference(bookmark.anchor)),
              subtitle: Text(
                bookmark.anchor.isChapter
                    ? 'Закладка раздзела · ${personalDate(bookmark.createdAt)}'
                    : 'Закладка · ${personalDate(bookmark.createdAt)}',
              ),
              trailing: IconButton(
                tooltip: 'Выдаліць закладку',
                icon: const PhosphorIcon(PhosphorIconsRegular.trash, size: 20),
                onPressed: () async {
                  final controller = ref.read(biblePersonalProvider.notifier);
                  final removed = await runPersonalChange(
                    branchContext,
                    () => controller.removeBookmark(bookmark.id),
                  );
                  if (removed == null || !branchContext.mounted) return;
                  showPersonalMessage(
                    branchContext,
                    'Закладка выдалена',
                    onUndo: () => controller.restoreBookmark(removed),
                  );
                },
              ),
              onTap: () => go(kBibleBookmarksLocation),
            ),
          for (final note in liveNotes)
            ListTile(
              key: Key('saved-note-${note.id}'),
              leading: PhosphorIcon(
                PhosphorIconsRegular.notePencil,
                color: cs.tertiary,
                size: 20,
              ),
              title: Text(
                note.title ?? shorten(note.body, 80),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${anchorReference(note.anchor)} · ${personalDate(note.updatedAt)}',
              ),
              onTap: () => go(bibleNoteLocation(note.id)),
            ),
          if (newNoteAnchor != null)
            ListTile(
              key: const Key('saved-new-note'),
              leading: const PhosphorIcon(PhosphorIconsRegular.plus, size: 20),
              title: const Text('Новая нататка'),
              onTap: () => go(bibleNewNoteLocation(newNoteAnchor!)),
            ),
        ],
      ),
    );
  }
}
