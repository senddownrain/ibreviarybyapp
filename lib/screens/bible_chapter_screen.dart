import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_personal/ui/reader_personal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/models/source_documents.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:mybrev_flutter/navigation/bible_navigation.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/theme/reader.dart';
import 'package:mybrev_flutter/widgets/adaptive_segmented_control.dart';
import 'package:mybrev_flutter/theme/platform_design.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';
import 'package:mybrev_flutter/widgets/reading_scaffold.dart';
import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/utils/system_insets.dart';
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

class _BibleChapterScreenState extends ConsumerState<BibleChapterScreen> {
  static const double _compactThreshold = 180;
  bool _didRequestCompact = false;

  /// Highlights of this chapter from the shared source (also used by
  /// «Вылучаныя вершы»), stored in the existing `settings` keys.
  Map<int, String> get _highlights =>
      ref.watch(bibleHighlightsProvider)[_location.documentKey] ?? const {};
  final Set<int> _selected = {};
  final GlobalKey _paletteMeasureKey = GlobalKey();
  double _paletteHeight = 0;

  void _measurePalette() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _selected.isEmpty) return;
      final height = _paletteMeasureKey.currentContext?.size?.height;
      if (height != null && height != _paletteHeight) {
        setState(() => _paletteHeight = height);
      }
    });
  }

  final Map<int, GlobalKey> _verseKeys = {};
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

  BibleAnchor get _chapterAnchor => BibleAnchor.chapter(
    versionId: widget.versionId,
    bookId: widget.bookId,
    chapter: widget.chapter,
  );

  BibleAnchor get _selectionAnchor => BibleAnchor(
    versionId: widget.versionId,
    bookId: widget.bookId,
    chapter: widget.chapter,
    verses: _selected,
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
      _selected.clear();
      AppRouteEntryScope.maybeOf(context)?.showContextualBottomBar(false);
      _verseKeys.clear();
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
      final target = _verseKeys[verse]?.currentContext;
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
    if (_selected.isNotEmpty) _measurePalette();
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
    final highlights = _highlights;
    final personal = ref.watch(biblePersonalProvider);
    final chapterBookmark = personal.bookmarkFor(_chapterAnchor);
    final chapterNotes = personal.notesFor(_chapterAnchor);
    // Saves of verses are marked once, at their first verse.
    final verseBookmarks = <int, List<BibleBookmark>>{};
    for (final item in personal.bookmarksInChapter(_location.documentKey)) {
      if (item.anchor.firstVerse case final verse?) {
        verseBookmarks.putIfAbsent(verse, () => []).add(item);
      }
    }
    final verseNotes = <int, List<BibleNote>>{};
    for (final item in personal.notesInChapter(_location.documentKey)) {
      if (item.anchor.firstVerse case final verse?) {
        verseNotes.putIfAbsent(verse, () => []).add(item);
      }
    }
    return PopScope<void>(
      canPop: _selected.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _selected.isNotEmpty) _clearSelection();
      },
      child: ReadingScaffold(
        builder: (context, textStyle) => Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ReaderScaffold(
                onSwipePrevious: _selected.isEmpty && _relative(-1) != null
                    ? () => _goRelative(-1)
                    : null,
                onSwipeNext: _selected.isEmpty && _relative(1) != null
                    ? () => _goRelative(1)
                    : null,
                showAmbient: false,
                enableDoubleTapFullscreen: false,
                scrollController: _scrollController,
                scrollKey: PageStorageKey(
                  'bible-${_location.documentKey}-scroll',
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
                  ReaderSecondaryAction(
                    label: chapterBookmark == null
                        ? 'Дадаць раздзел у закладкі'
                        : 'Выдаліць закладку раздзела',
                    icon: chapterBookmark == null
                        ? PhosphorIconsRegular.bookBookmark
                        : PhosphorIconsFill.bookBookmark,
                    onSelected: () => _toggleBookmark(_chapterAnchor),
                  ),
                  ReaderSecondaryAction(
                    label: 'Дадаць нататку да раздзела',
                    icon: PhosphorIconsRegular.notePencil,
                    onSelected: () => _openNote(_chapterAnchor),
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
                            newNoteAnchor: _chapterAnchor,
                          ),
                        ),
                  actions: [_translationControl(book)],
                ),
                content: Padding(
                  key: const Key('bible-selection-content-reserve'),
                  padding: EdgeInsets.only(
                    bottom: _selected.isEmpty
                        ? 0
                        : Theme.of(context).platform == TargetPlatform.android
                        ? floatingOverlayContentReserve(
                            overlayHeight: _paletteHeight,
                            overlayBottom: floatingOverlayBottom(
                              context,
                              gap: floatingPaletteGap(context),
                            ),
                            readerBottomPadding:
                                ReaderContentSurface.bottomSpacing +
                                MediaQuery.paddingOf(context).bottom,
                            contentGap: 24,
                          )
                        : 72,
                  ),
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
                        for (final verse in verses)
                          _VerseRow(
                            key: _verseKeys.putIfAbsent(
                              verse.verse,
                              GlobalKey.new,
                            ),
                            verseNum: verse.verse,
                            text: verse.text,
                            textStyle: textStyle,
                            highlightColor: _resolvedColor(
                              highlights[verse.verse],
                            ),
                            highlightName:
                                kBibleHighlightNames[highlights[verse.verse]],
                            selected: _selected.contains(verse.verse),
                            onTap: () => _toggleVerse(verse.verse),
                            bookmarked: verseBookmarks.containsKey(verse.verse),
                            noteCount: verseNotes[verse.verse]?.length ?? 0,
                            onSavesTap: () => showSavedSheet(
                              context,
                              title:
                                  '${book.name} ${widget.chapter}, ${verse.verse}',
                              bookmarks:
                                  verseBookmarks[verse.verse] ?? const [],
                              notes: verseNotes[verse.verse] ?? const [],
                            ),
                          ),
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
            if (_selected.isNotEmpty)
              Positioned(
                left: MediaQuery.sizeOf(context).width <= 340 ? 4 : 12,
                right: MediaQuery.sizeOf(context).width <= 340 ? 4 : 12,
                // The shell hides its navigation dock while the palette is
                // open. In that transition SafeArea can inherit an already
                // consumed inset, so anchor explicitly above system gestures.
                bottom: floatingOverlayBottom(
                  context,
                  gap: floatingPaletteGap(context),
                ),
                child: KeyedSubtree(
                  key: _paletteMeasureKey,
                  child: _colorBar(book, highlights),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _translationControl(BibleBookInfo book) => SizedBox(
    width: 136,
    child: AdaptiveSegmentedControl<String>(
      showSelectedIcon: false,
      segments: [
        for (final version in kBibleVersionMeta.values)
          AdaptiveSegment(
            value: version.id,
            label: Text(
              version.shortLabel,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
            ),
          ),
      ],
      value: widget.versionId,
      onChanged: _changeLanguage,
    ),
  );

  Color? _resolvedColor(String? id) => savedBibleHighlightColors.containsKey(id)
      ? bibleHighlightTint(context, id!)
      : null;

  void _toggleVerse(int verse) {
    setState(() {
      if (!_selected.add(verse)) _selected.remove(verse);
    });
    AppRouteEntryScope.maybeOf(
      context,
    )?.showContextualBottomBar(_selected.isNotEmpty);
    if (_selected.contains(verse)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _verseKeys[verse]?.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            alignment: 0.5,
            duration: const Duration(milliseconds: 240),
          );
        }
      });
    }
  }

  Widget _colorBar(BibleBookInfo book, Map<int, String> highlights) {
    final anchor = _selectionAnchor;
    final bookmarked =
        ref.watch(biblePersonalProvider).bookmarkFor(anchor) != null;
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final actions = [
      _PaletteActionData(
        key: const Key('bible-selection-bookmark'),
        label: 'Закладка',
        semanticLabel: bookmarked ? 'Выдаліць з закладак' : 'Дадаць у закладкі',
        icon: bookmarked
            ? PhosphorIconsFill.bookmarkSimple
            : PhosphorIconsRegular.bookmarkSimple,
        selected: bookmarked,
        onTap: () => _toggleBookmark(anchor, fromSelection: true),
      ),
      _PaletteActionData(
        key: const Key('bible-selection-note'),
        label: 'Нататка',
        semanticLabel: 'Нататка да вылучаных вершаў',
        icon: PhosphorIconsRegular.notePencil,
        onTap: () => _openNote(anchor, fromSelection: true),
      ),
      _PaletteActionData(
        key: const Key('bible-selection-copy'),
        label: 'Капіяваць',
        semanticLabel: 'Капіяваць тэкст',
        icon: PhosphorIconsRegular.copy,
        onTap: () => _copySelection(anchor),
      ),
      _PaletteActionData(
        key: const Key('bible-selection-share'),
        label: 'Падзяліцца',
        semanticLabel: 'Падзяліцца тэкстам',
        icon: PhosphorIconsRegular.shareNetwork,
        onTap: () => _shareSelection(anchor),
      ),
    ];
    return AdaptiveChromeSurface(
      key: const Key('bible-highlight-palette'),
      role: ChromeSurfaceRole.group,
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.fromLTRB(8, 2, 4, 6),
      child: Material(
        color: Colors.transparent,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // One row of labelled actions while it fits; otherwise they wrap,
            // so every action stays reachable at 200% text on 320 dp.
            final oneRow = constraints.maxWidth >= 300 && scale <= 1.3;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          '${book.name} ${placeReference(widget.chapter, anchor.verseLabel)}',
                          key: const Key('bible-selection-reference'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('bible-highlight-cancel'),
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      tooltip: 'Скасаваць выбар',
                      onPressed: _clearSelection,
                      icon: const PhosphorIcon(
                        PhosphorIconsRegular.x,
                        size: 19,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final color in kBibleHighlightColors.entries)
                      Semantics(
                        button: true,
                        label: kBibleHighlightLabels[color.key],
                        selected:
                            _selected.isNotEmpty &&
                            _selected.every(
                              (verse) => highlights[verse] == color.key,
                            ),
                        child: InkWell(
                          key: Key('bible-highlight-${color.key}'),
                          customBorder: const CircleBorder(),
                          onTap: () => _applyColor(color.key),
                          child: SizedBox.square(
                            dimension: 48,
                            child: Center(
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: color.value,
                                  border: Border.all(
                                    color: theme.colorScheme.outlineVariant,
                                  ),
                                ),
                                child:
                                    _selected.every(
                                      (verse) => highlights[verse] == color.key,
                                    )
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    IconButton(
                      key: const Key('bible-highlight-clear'),
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      tooltip: 'Прыбраць вылучэнне',
                      onPressed: () => _applyColor(null),
                      icon: const PhosphorIcon(
                        PhosphorIconsRegular.eraser,
                        size: 20,
                      ),
                    ),
                  ],
                ),
                Divider(height: 9, color: theme.colorScheme.outlineVariant),
                if (oneRow)
                  Row(
                    children: [
                      for (final action in actions)
                        Expanded(child: _PaletteAction(action, vertical: true)),
                    ],
                  )
                else
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    children: [
                      for (final action in actions)
                        _PaletteAction(action, vertical: false),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _clearSelection() {
    setState(_selected.clear);
    AppRouteEntryScope.maybeOf(context)?.showContextualBottomBar(false);
  }

  Future<void> _applyColor(String? color) async {
    final verses = _selected.toList();
    _clearSelection();
    await runPersonalChange(context, () async {
      await ref
          .read(bibleHighlightsProvider.notifier)
          .apply(_location.documentKey, verses, color);
      return true;
    });
  }

  void _openPersonal() {
    _clearSelection();
    context.push(kBiblePersonalLocation);
  }

  /// One tap saves; the same tap on a saved exact reference removes only that
  /// bookmark. Both can be undone.
  Future<void> _toggleBookmark(
    BibleAnchor anchor, {
    bool fromSelection = false,
  }) async {
    if (fromSelection) _clearSelection();
    final controller = ref.read(biblePersonalProvider.notifier);
    final existing = ref.read(biblePersonalProvider).bookmarkFor(anchor);
    final chapter = anchor.isChapter;
    if (existing == null) {
      final added = await runPersonalChange(
        context,
        () => controller.addBookmark(anchor),
      );
      if (added == null || !mounted) return;
      showPersonalMessage(
        context,
        chapter ? 'Раздзел дададзены ў закладкі' : 'Закладка дададзена',
        onUndo: () => controller.removeBookmark(added.id),
      );
    } else {
      final removed = await runPersonalChange(
        context,
        () => controller.removeBookmark(existing.id),
      );
      if (removed == null || !mounted) return;
      showPersonalMessage(
        context,
        chapter ? 'Закладка раздзела выдалена' : 'Закладка выдалена',
        onUndo: () => controller.restoreBookmark(removed),
      );
    }
  }

  Future<void> _openNote(BibleAnchor anchor, {bool fromSelection = false}) {
    if (fromSelection) _clearSelection();
    return openNoteFor(context, ref, anchor);
  }

  Future<void> _copySelection(BibleAnchor anchor) async {
    _clearSelection();
    await Clipboard.setData(ClipboardData(text: anchorShareText(anchor)));
    if (mounted) showPersonalMessage(context, 'Тэкст скапіяваны');
  }

  Future<void> _shareSelection(BibleAnchor anchor) async {
    _clearSelection();
    await Share.share(anchorShareText(anchor), subject: plainReference(anchor));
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

class _VerseRow extends StatelessWidget {
  final int verseNum;
  final String text;
  final TextStyle textStyle;
  final Color? highlightColor;
  final String? highlightName;
  final bool selected;
  final VoidCallback onTap;
  final bool bookmarked;
  final int noteCount;
  final VoidCallback onSavesTap;

  const _VerseRow({
    super.key,
    required this.verseNum,
    required this.text,
    required this.textStyle,
    required this.highlightColor,
    required this.selected,
    required this.onTap,
    required this.onSavesTap,
    this.highlightName,
    this.bookmarked = false,
    this.noteCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final chromeController = ReaderChromeModeScope.maybeControllerOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final size = textStyle.fontSize ?? 16;
    final numberStyle = TextStyle(
      color: cs.tertiary,
      fontSize: size * .70,
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final hasSaves = bookmarked || noteCount > 0;
    final markSize = size * .70 + 2;
    final savesLabel = [
      if (bookmarked) 'Ёсць закладка.',
      if (noteCount == 1) 'Ёсць нататка.',
      if (noteCount > 1) '${notesWord(noteCount)}.',
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: highlightColor ?? Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: selected
              ? BorderSide(color: cs.primary, width: 1.25)
              : BorderSide.none,
        ),
        child: Semantics(
          button: true,
          selected: selected,
          label: [
            'Верш $verseNum. $text',
            if (highlightName != null) 'Вылучана: $highlightName.',
            if (hasSaves) savesLabel,
          ].join(' '),
          onTap: onTap,
          customSemanticsActions: hasSaves
              ? {
                  const CustomSemanticsAction(label: 'Паказаць захаванае'):
                      onSavesTap,
                }
              : null,
          excludeSemantics: true,
          child: InkWell(
            key: Key('bible-verse-$verseNum'),
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            onDoubleTap: chromeController?.toggleFullscreen,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  SizedBox(
                    width: scaler.scale(size) * 1.5,
                    child: Text('$verseNum', style: numberStyle),
                  ),
                  Expanded(
                    child: RichText(
                      key: Key('bible-verse-body-$verseNum'),
                      textScaler: scaler,
                      text: TextSpan(
                        style: textStyle.copyWith(
                          color: ReaderTheme.of(context).ink,
                          height: ReaderTheme.bodyHeight,
                        ),
                        children: [
                          // Small marks in the first line: they never add
                          // line spacing and open the saves of this verse.
                          if (hasSaves)
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: GestureDetector(
                                key: Key('bible-verse-saves-$verseNum'),
                                behavior: HitTestBehavior.opaque,
                                onTap: onSavesTap,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (bookmarked)
                                        PhosphorIcon(
                                          PhosphorIconsFill.bookmarkSimple,
                                          size: markSize,
                                          color: cs.tertiary,
                                        ),
                                      if (noteCount > 0)
                                        PhosphorIcon(
                                          PhosphorIconsFill.notePencil,
                                          size: markSize,
                                          color: cs.tertiary,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          TextSpan(text: text),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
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

class _PaletteActionData {
  const _PaletteActionData({
    required this.key,
    required this.label,
    required this.semanticLabel,
    required this.icon,
    required this.onTap,
    this.selected = false,
  });

  final Key key;
  final String label;
  final String semanticLabel;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;
}

class _PaletteAction extends StatelessWidget {
  const _PaletteAction(this.data, {required this.vertical});

  final _PaletteActionData data;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final icon = PhosphorIcon(
      data.icon,
      size: 21,
      color: data.selected ? cs.tertiary : cs.onSurface,
    );
    final label = Text(
      data.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelMedium,
    );
    return Semantics(
      button: true,
      selected: data.selected,
      label: data.semanticLabel,
      excludeSemantics: true,
      child: Tooltip(
        message: data.semanticLabel,
        child: InkWell(
          key: data.key,
          borderRadius: BorderRadius.circular(14),
          onTap: data.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52, minWidth: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: vertical ? 4 : 8,
                vertical: 4,
              ),
              child: vertical
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        icon,
                        const SizedBox(height: 3),
                        // A whole word slightly smaller, never «Падзяліц…».
                        FittedBox(fit: BoxFit.scaleDown, child: label),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [icon, const SizedBox(width: 8), label],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
