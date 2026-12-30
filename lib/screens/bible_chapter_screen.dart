import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_personal/ui/reader_personal.dart';
import 'package:mybrev_flutter/bible_personal/ui/verse_selection.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/models/source_documents.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:mybrev_flutter/navigation/bible_navigation.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/widgets/adaptive_segmented_control.dart';
import 'package:mybrev_flutter/theme/platform_design.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';
import 'package:mybrev_flutter/widgets/reading_scaffold.dart';
import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/analytics/local_analytics.dart'
    show analyticsBibleBook, analyticsFeature;

class BibleChapterScreen extends ConsumerStatefulWidget {
  final String versionId;
  final String bookId;
  final int chapter;

  const BibleChapterScreen({
    super.key,
    required this.versionId,
    required this.bookId,
    required this.chapter,
  });

  @override
  ConsumerState<BibleChapterScreen> createState() => _BibleChapterScreenState();
}

class _BibleChapterScreenState extends ConsumerState<BibleChapterScreen>
    with BibleVerseSelection {
  static const double _compactThreshold = 180;
  bool _didRequestCompact = false;

  int? _requestedVerse;
  bool _bottomSlotInitialized = false;
  late ScrollController _scrollController;
  Timer? _scrollSaveTimer;
  AppRouteEntryScope? _routeScope;

  BibleLocation get _location => BibleLocation(
    versionId: widget.versionId,
    bookId: widget.bookId,
    chapter: widget.chapter,
  );

  @override
  BibleAnchor get chapterAnchor => BibleAnchor.chapter(
    versionId: widget.versionId,
    bookId: widget.bookId,
    chapter: widget.chapter,
  );

  @override
  void initState() {
    super.initState();
    _createScrollController();
    _loadState();
    analyticsBibleBook(widget.versionId, widget.bookId);
  }

  @override
  void didUpdateWidget(covariant BibleChapterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    analyticsBibleBook(widget.versionId, widget.bookId);
    if (oldWidget.versionId != widget.versionId ||
        oldWidget.bookId != widget.bookId ||
        oldWidget.chapter != widget.chapter) {
      _didRequestCompact = false;
      final chrome = ReaderChromeModeScope.maybeControllerOf(context);
      final initialMode =
          AppRouteEntryScope.maybeOf(
            context,
          )?.entry.descriptor.defaultChromeMode ??
          ReaderChromeMode.full;
      final versionId = widget.versionId;
      final bookId = widget.bookId;
      final chapter = widget.chapter;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.versionId == versionId &&
            widget.bookId == bookId &&
            widget.chapter == chapter) {
          chrome?.value = initialMode;
        }
      });
      selected.clear();
      AppRouteEntryScope.maybeOf(context)?.showContextualBottomBar(false);
      verseKeys.clear();
      _disposeScrollController();
      _createScrollController();
      _loadState();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeScope = AppRouteEntryScope.maybeOf(context);
    if (!_bottomSlotInitialized) {
      _bottomSlotInitialized = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          AppRouteEntryScope.maybeOf(context)?.showContextualBottomBar(false);
        }
      });
    }
    final verse = int.tryParse(
      GoRouterState.of(context).uri.queryParameters['verse'] ?? '',
    );
    if (verse == null || verse == _requestedVerse) return;
    _requestedVerse = verse;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = verseKeys[verse]?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.5,
          duration: const Duration(milliseconds: 320),
        );
      }
    });
  }

  void _loadState() {
    _recordHistory();
    unawaited(
      HiveService.settingsBox.put(
        BibleNavigation.lastLocationKey(widget.versionId),
        {'bookId': widget.bookId, 'chapter': widget.chapter},
      ),
    );
  }

  /// A real opening of a valid chapter enters the reading history (once per
  /// chapter, translation and day). Rebuilds, theme or tab changes and the
  /// return from «Мая Біблія» keep this state and record nothing.
  void _recordHistory() {
    final book = BibleRepository.getBook(widget.versionId, widget.bookId);
    if (book == null ||
        widget.chapter < 1 ||
        widget.chapter > book.chapterCount) {
      return;
    }
    final versionId = widget.versionId;
    final bookId = widget.bookId;
    final chapter = widget.chapter;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref
            .read(biblePersonalProvider.notifier)
            .recordOpen(versionId: versionId, bookId: bookId, chapter: chapter),
      );
    });
  }

  void _createScrollController() {
    final raw = HiveService.settingsBox.get(
      BibleNavigation.scrollKey(_location),
    );
    final initialOffset = raw is num && raw.isFinite
        ? raw.toDouble().clamp(0, double.maxFinite).toDouble()
        : 0.0;
    _scrollController = ScrollController(initialScrollOffset: initialOffset)
      ..addListener(_scheduleScrollSave);
  }

  void _scheduleScrollSave() {
    _scrollSaveTimer?.cancel();
    _scrollSaveTimer = Timer(const Duration(milliseconds: 250), _saveScroll);
  }

  void _saveScroll() {
    if (!_scrollController.hasClients) return;
    unawaited(
      HiveService.settingsBox.put(
        BibleNavigation.scrollKey(_location),
        _scrollController.offset,
      ),
    );
  }

  void _disposeScrollController() {
    _scrollSaveTimer?.cancel();
    _saveScroll();
    _scrollController
      ..removeListener(_scheduleScrollSave)
      ..dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (!_didRequestCompact &&
        notification.metrics.axis == Axis.vertical &&
        notification.metrics.pixels >= _compactThreshold &&
        notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      _didRequestCompact = true;
      ReaderChromeModeScope.maybeControllerOf(context)?.value =
          ReaderChromeMode.compact;
    }
    return false;
  }

  @override
  void dispose() {
    _routeScope?.showContextualBottomBar(false);
    _disposeScrollController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = BibleRepository.getBook(widget.versionId, widget.bookId);
    if (book == null ||
        widget.chapter < 1 ||
        widget.chapter > book.chapterCount) {
      return ReaderScaffold(
        showAmbient: false,
        semanticLabel: 'Памылка адкрыцця Бібліі',
        showBack:
            !(AppRouteEntryScope.maybeOf(
                  context,
                )?.entry.descriptor.isBranchRoot ??
                true),
        content: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Кніга або раздзел Бібліі не знойдзены.'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/bible'),
                child: const Text('Адкрыць бібліятэку'),
              ),
            ],
          ),
        ),
      );
    }
    final verses = BibleRepository.getChapter(
      widget.versionId,
      widget.bookId,
      widget.chapter,
    );
    final isSearchResult = GoRouterState.of(
      context,
    ).uri.path.startsWith('/bible/search/result');
    final personal = ref.watch(biblePersonalProvider);
    final chapterBookmark = personal.bookmarkFor(chapterAnchor);
    final chapterNotes = personal.notesFor(chapterAnchor);
    return PopScope<void>(
      canPop: selected.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && selected.isNotEmpty) clearSelection();
      },
      child: ReadingScaffold(
        builder: (context, textStyle) => Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ReaderScaffold(
                onSwipePrevious: selected.isEmpty && _relative(-1) != null
                    ? () => _goRelative(-1)
                    : null,
                onSwipeNext: selected.isEmpty && _relative(1) != null
                    ? () => _goRelative(1)
                    : null,
                showAmbient: false,
                enableDoubleTapFullscreen: false,
                scrollController: _scrollController,
                scrollKey: PageStorageKey(
                  'bible-${chapterAnchor.chapterKey}-scroll',
                ),
                semanticLabel: '${book.name}, раздзел ${widget.chapter}',
                chromeMode: ReaderChromeMode.compact,
                showBack: isSearchResult,
                actions: [
                  _ChromeAction(
                    key: const Key('bible-search-open'),
                    tooltip: 'Пошук у Бібліі',
                    icon: PhosphorIconsRegular.magnifyingGlass,
                    onPressed: () => _openSearch(book),
                  ),
                  _ChromeAction(
                    key: const Key('bible-personal-open'),
                    tooltip: 'Мая Біблія',
                    icon: PhosphorIconsRegular.bookOpenUser,
                    onPressed: _openPersonal,
                  ),
                ],
                secondaryActions: [
                  ReaderSecondaryAction(
                    label: 'Мая Біблія',
                    icon: PhosphorIconsRegular.bookOpenUser,
                    onSelected: _openPersonal,
                  ),
                  if (ref.watch(biblePlansAvailableProvider))
                    ReaderSecondaryAction(
                      label: 'Біблійныя планы',
                      icon: PhosphorIconsRegular.listChecks,
                      onSelected: _openPlans,
                      isBiblePlans: true,
                    ),
                  ReaderSecondaryAction(
                    label: chapterBookmark == null
                        ? 'Дадаць раздзел у закладкі'
                        : 'Выдаліць закладку раздзела',
                    icon: chapterBookmark == null
                        ? PhosphorIconsRegular.bookBookmark
                        : PhosphorIconsFill.bookBookmark,
                    onSelected: () => toggleBookmark(chapterAnchor),
                  ),
                  ReaderSecondaryAction(
                    label: 'Дадаць нататку да раздзела',
                    icon: PhosphorIconsRegular.notePencil,
                    onSelected: () => openNote(chapterAnchor),
                  ),
                ],
                contextHeader: ReaderContextHeader(
                  eyebrow: book.isNewTestament
                      ? 'НОВЫ ЗАПАВЕТ'
                      : 'СТАРЫ ЗАПАВЕТ',
                  title: book.name,
                  titleActionLabel:
                      'Выбраць кнігу або раздзел. Зараз ${book.name} ${widget.chapter}',
                  subtitle: 'Раздзел ${widget.chapter}',
                  metadata:
                      ref
                          .watch(sourceRegistryProvider)
                          .valueOrNull
                          ?.bibleLabel(widget.versionId, book.isNewTestament) ??
                      '',
                  onTitleTap: () => _openPicker(book),
                  details: chapterBookmark == null && chapterNotes.isEmpty
                      ? null
                      : _ChapterSaves(
                          bookmarked: chapterBookmark != null,
                          noteCount: chapterNotes.length,
                          onTap: () => showSavedSheet(
                            context,
                            title: '${book.name} ${widget.chapter}',
                            bookmarks: [?chapterBookmark],
                            notes: chapterNotes,
                            newNoteAnchor: chapterAnchor,
                          ),
                        ),
                  actions: [
                    BibleTranslationControl(
                      value: widget.versionId,
                      onChanged: _changeLanguage,
                    ),
                  ],
                ),
                content: Padding(
                  key: const Key('bible-selection-content-reserve'),
                  padding: EdgeInsets.only(bottom: selectionReserve(context)),
                  child: Column(
                    children: [
                      if (verses.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(
                            child: Text('У гэтым раздзеле няма тэксту.'),
                          ),
                        )
                      else
                        ...verseRows(verses, textStyle),
                      const SizedBox(height: 24),
                      _ChapterNavBar(
                        book: book,
                        chapter: widget.chapter,
                        hasPrevious: _relative(-1) != null,
                        hasNext: _relative(1) != null,
                        onPrevious: () => _goRelative(-1),
                        onCurrent: () => _openPicker(book),
                        onNext: () => _goRelative(1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (selected.isNotEmpty) selectionPalette(),
          ],
        ),
      ),
    );
  }

  void _openPlans() {
    clearSelection();
    context.push(kBiblePlansLocation);
  }

  void _openPersonal() {
    clearSelection();
    context.push(kBiblePersonalLocation);
  }

  _BibleLocation? _relative(int direction) {
    final location = BibleNavigation.relative(_location, direction);
    return location == null
        ? null
        : _BibleLocation(location.bookId, location.chapter);
  }

  void _goRelative(int direction) {
    final location = _relative(direction);
    if (location != null) _navigate(location.bookId, location.chapter);
  }

  void _navigate(String bookId, int chapter, {int? verse}) {
    analyticsFeature('bible_chapter_nav');
    final searchResult = GoRouterState.of(
      context,
    ).uri.path.startsWith('/bible/search/result');
    context.replace(
      BibleNavigation.route(
        BibleLocation(
          versionId: widget.versionId,
          bookId: bookId,
          chapter: chapter,
          verse: verse,
        ),
        searchResult: searchResult,
      ),
    );
  }

  void _changeLanguage(String versionId) {
    if (versionId == widget.versionId) return;
    final saved = HiveService.settingsBox.get('bibleLastLocation:$versionId');
    final target = BibleNavigation.switchTranslation(
      current: _location,
      targetVersionId: versionId,
      targetSaved: saved is Map ? saved : null,
    );
    if (target == null) return;
    ref.read(settingsProvider.notifier).setBibleVersion(versionId);
    final searchResult = GoRouterState.of(
      context,
    ).uri.path.startsWith('/bible/search/result');
    context.replace(BibleNavigation.route(target, searchResult: searchResult));
  }

  Future<void> _openPicker(BibleBookInfo currentBook) async {
    var newTestament = currentBook.isNewTestament;
    var filter = '';
    String? expandedBookId = currentBook.id;
    final result = await showModalBottomSheet<_BibleLocation>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final books = BibleRepository.getBooks(widget.versionId).where((
            book,
          ) {
            return book.isNewTestament == newTestament &&
                (filter.isEmpty || book.name.toLowerCase().contains(filter));
          }).toList();
          return SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.88,
            child: Column(
              children: [
                _SheetHeader(
                  eyebrow: 'БІБЛІЯТЭКА',
                  title: 'Кнігі і раздзелы',
                  onClose: () => Navigator.pop(sheetContext),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Column(
                    children: [
                      AdaptiveSegmentedControl<bool>(
                        segments: const [
                          AdaptiveSegment(
                            value: false,
                            label: Text('Стары Запавет'),
                          ),
                          AdaptiveSegment(
                            value: true,
                            label: Text('Новы Запавет'),
                          ),
                        ],
                        value: newTestament,
                        onChanged: (value) => setSheetState(() {
                          newTestament = value;
                          expandedBookId = null;
                        }),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        decoration: const InputDecoration(
                          hintText: 'Знайсці кнігу',
                          prefixIcon: PhosphorIcon(
                            PhosphorIconsRegular.magnifyingGlass,
                            size: 19,
                          ),
                        ),
                        onChanged: (value) => setSheetState(
                          () => filter = value.trim().toLowerCase(),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 28),
                    itemCount: books.length,
                    itemBuilder: (context, index) {
                      final book = books[index];
                      final expanded = expandedBookId == book.id;
                      return Column(
                        children: [
                          ListTile(
                            key: Key('bible-book-${book.id}'),
                            title: Text(book.name),
                            trailing: Badge(
                              label: Text('${book.chapterCount}'),
                            ),
                            selected: expanded,
                            onTap: () => setSheetState(
                              () => expandedBookId = expanded ? null : book.id,
                            ),
                          ),
                          if (expanded) _chapterGrid(sheetContext, book),
                          Divider(
                            height: 1,
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (result != null && mounted) _navigate(result.bookId, result.chapter);
  }

  Widget _chapterGrid(BuildContext sheetContext, BibleBookInfo book) =>
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 52,
          mainAxisSpacing: 7,
          crossAxisSpacing: 7,
        ),
        itemCount: book.chapterCount,
        itemBuilder: (context, index) {
          final chapter = index + 1;
          final active = book.id == widget.bookId && chapter == widget.chapter;
          void onPressed() =>
              Navigator.pop(sheetContext, _BibleLocation(book.id, chapter));
          return active
              ? FilledButton(
                  key: Key('bible-chapter-${book.id}-$chapter'),
                  onPressed: onPressed,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                  ),
                  child: Text('$chapter'),
                )
              : OutlinedButton(
                  key: Key('bible-chapter-${book.id}-$chapter'),
                  onPressed: onPressed,
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                  ),
                  child: Text('$chapter'),
                );
        },
      );

  Future<void> _openSearch(BibleBookInfo currentBook) => context.push(
    Uri(
      path: '/bible/search',
      queryParameters: {'version': widget.versionId, 'book': currentBook.id},
    ).toString(),
  );
}

class _ChromeAction extends StatelessWidget {
  const _ChromeAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AdaptiveChromeSurface(
    role: ChromeSurfaceRole.control,
    borderRadius: BorderRadius.circular(24),
    child: SizedBox.square(
      dimension: 48,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: PhosphorIcon(icon, size: 22),
      ),
    ),
  );
}

class _ChapterNavBar extends StatelessWidget {
  final BibleBookInfo book;
  final int chapter;
  final bool hasPrevious;
  final bool hasNext;
  final VoidCallback onPrevious;
  final VoidCallback onCurrent;
  final VoidCallback onNext;

  const _ChapterNavBar({
    required this.book,
    required this.chapter,
    required this.hasPrevious,
    required this.hasNext,
    required this.onPrevious,
    required this.onCurrent,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    key: const Key('bible-chapter-navigation'),
    top: false,
    bottom: false,
    child: AdaptiveChromeSurface(
      role: ChromeSurfaceRole.group,
      borderRadius: BorderRadius.circular(30),
      child: SizedBox(
        height: 60,
        child: Row(
          children: [
            SizedBox(
              width: 54,
              child: IconButton(
                key: const Key('bible-previous-chapter'),
                tooltip: 'Папярэдні раздзел',
                onPressed: hasPrevious ? onPrevious : null,
                icon: const PhosphorIcon(PhosphorIconsBold.caretLeft, size: 22),
              ),
            ),
            VerticalDivider(
              width: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            Expanded(
              child: TextButton.icon(
                key: const Key('bible-book-chapter-picker'),
                onPressed: onCurrent,
                icon: const PhosphorIcon(
                  PhosphorIconsRegular.bookOpenText,
                  size: 20,
                ),
                label: Text(
                  '${book.name} $chapter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            VerticalDivider(
              width: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            SizedBox(
              width: 54,
              child: IconButton(
                key: const Key('bible-next-chapter'),
                tooltip: 'Наступны раздзел',
                onPressed: hasNext ? onNext : null,
                icon: const PhosphorIcon(
                  PhosphorIconsBold.caretRight,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SheetHeader extends StatelessWidget {
  final String eyebrow;
  final String title;
  final VoidCallback onClose;

  const _SheetHeader({
    required this.eyebrow,
    required this.title,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.tertiary,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
              Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Закрыць',
          onPressed: onClose,
          icon: const PhosphorIcon(PhosphorIconsRegular.x, size: 21),
        ),
      ],
    ),
  );
}

class _BibleLocation {
  final String bookId;
  final int chapter;
  const _BibleLocation(this.bookId, this.chapter);
}

/// Marks of a saved whole chapter, beside its title.
class _ChapterSaves extends StatelessWidget {
  const _ChapterSaves({
    required this.bookmarked,
    required this.noteCount,
    required this.onTap,
  });

  final bool bookmarked;
  final int noteCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final parts = [
      if (bookmarked) 'Раздзел у закладках',
      if (noteCount > 0) '${notesWord(noteCount)} да раздзела',
    ];
    return Semantics(
      button: true,
      label: '${parts.join(', ')}. Паказаць',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('bible-chapter-saves'),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (bookmarked)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PhosphorIcon(
                        PhosphorIconsFill.bookBookmark,
                        size: 16,
                        color: cs.tertiary,
                      ),
                      const SizedBox(width: 6),
                      Text('Раздзел у закладках', style: style),
                    ],
                  ),
                if (noteCount > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PhosphorIcon(
                        PhosphorIconsFill.notePencil,
                        size: 16,
                        color: cs.tertiary,
                      ),
                      const SizedBox(width: 6),
                      Text(notesWord(noteCount), style: style),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
