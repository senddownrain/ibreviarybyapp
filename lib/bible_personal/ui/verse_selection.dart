/// Verses of a Bible reader with the reader's own actions on them: selection,
/// highlight, bookmark, note, copy and share. Shared by the chapter reader and
/// the reading plans; keeps no history, position or progress.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_personal/ui/reader_personal.dart';
import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/theme/platform_design.dart';
import 'package:mybrev_flutter/theme/reader.dart';
import 'package:mybrev_flutter/utils/system_insets.dart';
import 'package:mybrev_flutter/widgets/adaptive_segmented_control.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';

mixin BibleVerseSelection<W extends ConsumerStatefulWidget>
    on ConsumerState<W> {
  /// The chapter on screen. Verse numbers below are the real ones in it.
  BibleAnchor get chapterAnchor;

  final Set<int> selected = {};
  final Map<int, GlobalKey> verseKeys = {};
  final GlobalKey _paletteMeasureKey = GlobalKey();
  double _paletteHeight = 0;

  BibleAnchor get selectionAnchor => BibleAnchor(
    versionId: chapterAnchor.versionId,
    bookId: chapterAnchor.bookId,
    chapter: chapterAnchor.chapter,
    verses: selected,
  );

  /// Highlights of this chapter from the shared source (also used by
  /// «Вылучаныя вершы»), stored in the existing `settings` keys.
  Map<int, String> get _highlights =>
      ref.watch(bibleHighlightsProvider)[chapterAnchor.chapterKey] ?? const {};

  String get _bookName => anchorBook(chapterAnchor)?.name ?? '';

  void _measurePalette() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || selected.isEmpty) return;
      final height = _paletteMeasureKey.currentContext?.size?.height;
      if (height != null && height != _paletteHeight) {
        setState(() => _paletteHeight = height);
      }
    });
  }

  List<Widget> verseRows(Iterable<BibleVerse> verses, TextStyle textStyle) {
    final highlights = _highlights;
    final personal = ref.watch(biblePersonalProvider);
    // Saves of verses are marked once, at their first verse.
    final verseBookmarks = <int, List<BibleBookmark>>{};
    for (final item in personal.bookmarksInChapter(chapterAnchor.chapterKey)) {
      if (item.anchor.firstVerse case final verse?) {
        verseBookmarks.putIfAbsent(verse, () => []).add(item);
      }
    }
    final verseNotes = <int, List<BibleNote>>{};
    for (final item in personal.notesInChapter(chapterAnchor.chapterKey)) {
      if (item.anchor.firstVerse case final verse?) {
        verseNotes.putIfAbsent(verse, () => []).add(item);
      }
    }
    return [
      for (final verse in verses)
        BibleVerseRow(
          key: verseKeys.putIfAbsent(verse.verse, GlobalKey.new),
          verseNum: verse.verse,
          text: verse.text,
          textStyle: textStyle,
          highlightColor: _resolvedColor(highlights[verse.verse]),
          highlightName: kBibleHighlightNames[highlights[verse.verse]],
          selected: selected.contains(verse.verse),
          onTap: () => toggleVerse(verse.verse),
          bookmarked: verseBookmarks.containsKey(verse.verse),
          noteCount: verseNotes[verse.verse]?.length ?? 0,
          onSavesTap: () => showSavedSheet(
            context,
            title: '$_bookName ${chapterAnchor.chapter}, ${verse.verse}',
            bookmarks: verseBookmarks[verse.verse] ?? const [],
            notes: verseNotes[verse.verse] ?? const [],
          ),
        ),
    ];
  }

  /// Blank space below the text while the palette covers it.
  double selectionReserve(BuildContext context) => selected.isEmpty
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
      : 72;

  /// Place it in a [Stack] above the reader while something is [selected].
  Widget selectionPalette() {
    _measurePalette();
    final edge = MediaQuery.sizeOf(context).width <= 340 ? 4.0 : 12.0;
    return Positioned(
      left: edge,
      right: edge,
      // The shell hides its navigation dock while the palette is open. In that
      // transition SafeArea can inherit an already consumed inset, so anchor
      // explicitly above system gestures.
      bottom: floatingOverlayBottom(context, gap: floatingPaletteGap(context)),
      child: KeyedSubtree(
        key: _paletteMeasureKey,
        child: _colorBar(_highlights),
      ),
    );
  }

  Color? _resolvedColor(String? id) => savedBibleHighlightColors.containsKey(id)
      ? bibleHighlightTint(context, id!)
      : null;

  void toggleVerse(int verse) {
    setState(() {
      if (!selected.add(verse)) selected.remove(verse);
    });
    AppRouteEntryScope.maybeOf(
      context,
    )?.showContextualBottomBar(selected.isNotEmpty);
    if (selected.contains(verse)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = verseKeys[verse]?.currentContext;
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

  Widget _colorBar(Map<int, String> highlights) {
    final anchor = selectionAnchor;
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
        onTap: () => toggleBookmark(anchor, fromSelection: true),
      ),
      _PaletteActionData(
        key: const Key('bible-selection-note'),
        label: 'Нататка',
        semanticLabel: 'Нататка да вылучаных вершаў',
        icon: PhosphorIconsRegular.notePencil,
        onTap: () => openNote(anchor, fromSelection: true),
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
                          '$_bookName ${placeReference(anchor.chapter, anchor.verseLabel)}',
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
                      onPressed: clearSelection,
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
                            selected.isNotEmpty &&
                            selected.every(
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
                                    selected.every(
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

  void clearSelection() {
    setState(selected.clear);
    AppRouteEntryScope.maybeOf(context)?.showContextualBottomBar(false);
  }

  Future<void> _applyColor(String? color) async {
    final verses = selected.toList();
    clearSelection();
    await runPersonalChange(context, () async {
      await ref
          .read(bibleHighlightsProvider.notifier)
          .apply(chapterAnchor.chapterKey, verses, color);
      return true;
    });
  }

  /// One tap saves; the same tap on a saved exact reference removes only that
  /// bookmark. Both can be undone.
  Future<void> toggleBookmark(
    BibleAnchor anchor, {
    bool fromSelection = false,
  }) async {
    if (fromSelection) clearSelection();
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

  Future<void> openNote(BibleAnchor anchor, {bool fromSelection = false}) {
    if (fromSelection) clearSelection();
    return openNoteFor(context, ref, anchor);
  }

  Future<void> _copySelection(BibleAnchor anchor) async {
    clearSelection();
    await Clipboard.setData(ClipboardData(text: anchorShareText(anchor)));
    if (mounted) showPersonalMessage(context, 'Тэкст скапіяваны');
  }

  Future<void> _shareSelection(BibleAnchor anchor) async {
    clearSelection();
    await Share.share(anchorShareText(anchor), subject: plainReference(anchor));
  }
}

/// «БЕЛ / РУС» in the header of a Bible reader.
class BibleTranslationControl extends StatelessWidget {
  const BibleTranslationControl({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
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
      value: value,
      onChanged: onChanged,
    ),
  );
}

class BibleVerseRow extends StatelessWidget {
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

  const BibleVerseRow({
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
