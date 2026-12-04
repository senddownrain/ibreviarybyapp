import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/widgets/adaptive_segmented_control.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';

enum BookmarkFilter { all, chapters, verses }

enum PersonalSort { newest, bible }

/// Filtered and ordered bookmarks; search covers the reference (full book
/// name, «15, 9» and «15:9»), the optional title and the shown text.
List<BibleBookmark> visibleBookmarks(
  List<BibleBookmark> bookmarks, {
  String query = '',
  BookmarkFilter filter = BookmarkFilter.all,
  PersonalSort sort = PersonalSort.newest,
}) {
  final result = [
    for (final item in bookmarks)
      if (switch (filter) {
            BookmarkFilter.all => true,
            BookmarkFilter.chapters => item.anchor.isChapter,
            BookmarkFilter.verses => !item.anchor.isChapter,
          } &&
          matchesSearch(query, [
            ...anchorSearchFields(item.anchor),
            item.title,
            if (query.trim().isNotEmpty && !item.anchor.isChapter)
              anchorExcerpt(item.anchor, maxLength: 400),
          ]))
        item,
  ];
  if (sort == PersonalSort.bible) {
    result.sort((a, b) {
      final order = compareBibleOrder(a.anchor, b.anchor);
      return order != 0 ? order : a.id.compareTo(b.id);
    });
  }
  // newest: the store's order (created, newest first; id breaks ties).
  return result;
}

class BibleBookmarksScreen extends ConsumerStatefulWidget {
  const BibleBookmarksScreen({super.key});

  @override
  ConsumerState<BibleBookmarksScreen> createState() =>
      _BibleBookmarksScreenState();
}

class _BibleBookmarksScreenState extends ConsumerState<BibleBookmarksScreen> {
  final _search = TextEditingController();
  var _filter = BookmarkFilter.all;
  var _sort = PersonalSort.newest;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(biblePersonalProvider).bookmarks;
    final items = visibleBookmarks(
      all,
      query: _search.text,
      filter: _filter,
      sort: _sort,
    );
    final mixed = mixedTranslations(all.map((item) => item.anchor));
    return PersonalPage(
      title: 'Закладкі',
      actions: [
        PersonalSortButton(
          value: _sort,
          onChanged: (value) => setState(() => _sort = value),
        ),
      ],
      header: all.isEmpty
          ? null
          : Column(
              children: [
                PersonalSearchField(
                  controller: _search,
                  hint: 'Пошук у закладках',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: AdaptiveSegmentedControl<BookmarkFilter>(
                    key: const Key('bookmark-filter'),
                    showSelectedIcon: false,
                    segments: const [
                      AdaptiveSegment(
                        value: BookmarkFilter.all,
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Усе'),
                        ),
                      ),
                      AdaptiveSegment(
                        value: BookmarkFilter.chapters,
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Раздзелы'),
                        ),
                      ),
                      AdaptiveSegment(
                        value: BookmarkFilter.verses,
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Вершы'),
                        ),
                      ),
                    ],
                    value: _filter,
                    onChanged: (value) => setState(() => _filter = value),
                  ),
                ),
              ],
            ),
      children: [
        if (all.isEmpty)
          const PersonalEmptyState(
            icon: PhosphorIconsRegular.bookmarkSimple,
            title: 'Закладак пакуль няма',
            message:
                'Каб захаваць верш, націсніце на яго ў чытанні і выберыце '
                '«Закладка». Увесь раздзел дадаецца праз меню «⋯» → '
                '«Дадаць раздзел у закладкі».',
          )
        else if (items.isEmpty)
          const PersonalEmptyState(
            icon: PhosphorIconsRegular.magnifyingGlass,
            title: 'Нічога не знойдзена',
            message: 'Змяніце пошук або фільтр.',
          )
        else
          PersonalGroup(
            children: [
              for (final bookmark in items)
                BookmarkTile(
                  key: ValueKey(bookmark.id),
                  bookmark: bookmark,
                  showTranslation: mixed,
                ),
            ],
          ),
      ],
    );
  }
}

/// «Новыя спачатку» or «Па парадку кніг».
class PersonalSortButton extends StatelessWidget {
  const PersonalSortButton({
    super.key,
    required this.value,
    required this.onChanged,
    this.options = const {
      PersonalSort.newest: 'Новыя спачатку',
      PersonalSort.bible: 'Па парадку кніг Бібліі',
    },
  });

  final PersonalSort value;
  final ValueChanged<PersonalSort> onChanged;
  final Map<PersonalSort, String> options;

  @override
  Widget build(BuildContext context) => PopupMenuButton<PersonalSort>(
    key: const Key('personal-sort'),
    tooltip: 'Сартаванне: ${options[value]}',
    icon: const PhosphorIcon(PhosphorIconsRegular.sortAscending, size: 22),
    initialValue: value,
    onSelected: onChanged,
    itemBuilder: (context) => [
      for (final option in options.entries)
        CheckedPopupMenuItem(
          value: option.key,
          checked: option.key == value,
          child: Text(option.value),
        ),
    ],
  );
}

class BookmarkTile extends ConsumerWidget {
  const BookmarkTile({
    super.key,
    required this.bookmark,
    required this.showTranslation,
    this.compact = false,
  });

  final BibleBookmark bookmark;
  final bool showTranslation;

  /// Home: no menu, one line of text.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final anchor = bookmark.anchor;
    final reference = anchorReference(anchor);
    final available = anchorAvailable(anchor);
    final excerpt = anchor.isChapter ? '' : anchorExcerpt(anchor);
    final date = personalDate(bookmark.createdAt);
    final title = bookmark.title;
    final muted = text.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    return InkWell(
      key: Key('bookmark-${anchor.key}'),
      onTap: () => openAnchorInBible(context, ref, anchor),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 10, compact ? 14 : 2, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: PersonalRowIcon(
                anchor.isChapter
                    ? PhosphorIconsFill.bookBookmark
                    : PhosphorIconsFill.bookmarkSimple,
                color: cs.tertiary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          title ?? reference,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (showTranslation) ...[
                        const SizedBox(width: 6),
                        TranslationTag(anchor.versionId),
                      ],
                    ],
                  ),
                  if (title != null)
                    Text(
                      reference,
                      style: text.bodySmall?.copyWith(
                        color: cs.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (anchor.isChapter)
                    Text('Увесь раздзел · $date', style: muted)
                  else ...[
                    if (excerpt.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          excerpt,
                          maxLines: compact ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(height: 1.35),
                        ),
                      ),
                    Text(date, style: muted),
                  ],
                  if (!available)
                    Text('Месца няма ў тэксце на прыладзе', style: muted),
                ],
              ),
            ),
            if (!compact) BookmarkMenu(bookmark: bookmark),
          ],
        ),
      ),
    );
  }
}

enum _BookmarkAction { open, rename, copy, share, delete }

class BookmarkMenu extends ConsumerWidget {
  const BookmarkMenu({super.key, required this.bookmark});

  final BibleBookmark bookmark;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      PopupMenuButton<_BookmarkAction>(
        key: Key('bookmark-menu-${bookmark.anchor.key}'),
        tooltip: 'Дзеянні з закладкай',
        icon: const PhosphorIcon(PhosphorIconsRegular.dotsThreeVertical),
        onSelected: (action) => _run(context, ref, action),
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: _BookmarkAction.open,
            child: Text('Адкрыць у Бібліі'),
          ),
          const PopupMenuItem(
            value: _BookmarkAction.rename,
            child: Text('Змяніць назву'),
          ),
          const PopupMenuItem(
            value: _BookmarkAction.copy,
            child: Text('Капіяваць тэкст'),
          ),
          const PopupMenuItem(
            value: _BookmarkAction.share,
            child: Text('Падзяліцца'),
          ),
          const PopupMenuItem(
            value: _BookmarkAction.delete,
            child: Text('Выдаліць'),
          ),
        ],
      );

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    _BookmarkAction action,
  ) async {
    final controller = ref.read(biblePersonalProvider.notifier);
    switch (action) {
      case _BookmarkAction.open:
        openAnchorInBible(context, ref, bookmark.anchor);
      case _BookmarkAction.rename:
        final title = await showRenameDialog(context, bookmark.title);
        if (title == null || !context.mounted) return;
        await runPersonalChange(
          context,
          () => controller.renameBookmark(bookmark.id, title),
        );
      case _BookmarkAction.copy:
        await Clipboard.setData(
          ClipboardData(text: anchorShareText(bookmark.anchor)),
        );
        if (context.mounted) showPersonalMessage(context, 'Скапіявана');
      case _BookmarkAction.share:
        await Share.share(
          anchorShareText(bookmark.anchor),
          subject: plainReference(bookmark.anchor),
        );
      case _BookmarkAction.delete:
        final messenger = ScaffoldMessenger.maybeOf(context);
        final removed = await runPersonalChange(
          context,
          () => controller.removeBookmark(bookmark.id),
        );
        if (removed == null) return;
        showPersonalMessageOn(
          messenger,
          'Закладка выдалена',
          onUndo: () => controller.restoreBookmark(removed),
        );
    }
  }
}

/// The optional title of a bookmark: '' clears it, null cancels.
Future<String?> showRenameDialog(BuildContext context, String? current) =>
    showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(current: current ?? ''),
    );

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.current});

  final String current;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Назва закладкі'),
    content: TextField(
      key: const Key('bookmark-title-field'),
      controller: _controller,
      autofocus: true,
      maxLength: 120,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        hintText: 'Неабавязкова',
        helperText: 'Пустое поле прыбірае назву',
        helperMaxLines: 2,
      ),
      onSubmitted: (value) => Navigator.pop(context, value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Скасаваць'),
      ),
      FilledButton(
        key: const Key('bookmark-title-save'),
        onPressed: () => Navigator.pop(context, _controller.text),
        child: const Text('Захаваць'),
      ),
    ],
  );
}
