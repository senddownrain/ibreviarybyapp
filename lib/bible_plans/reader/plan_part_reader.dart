import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_personal/ui/verse_selection.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/domain/open_part.dart';
import 'package:mybrev_flutter/models/source_documents.dart';
import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';
import 'package:mybrev_flutter/widgets/reading_scaffold.dart';

/// One resolved part of a reading: exactly its verses, never the rest of the
/// chapter. The screen marks nothing by itself. It only asks its owner, and it
/// writes no Bible history, last place, translation or scroll position.
class BiblePlanPartReader extends StatelessWidget {
  const BiblePlanPartReader({
    super.key,
    required this.part,
    required this.partCount,
    required this.readingCount,
    required this.onContinue,
    required this.onVersionChanged,
    required this.onPosition,
    this.confirmed = false,
    this.initialVerse,
    this.onPrevious,
    this.onBack,
  });

  final BiblePlanPart part;

  /// Parts of this reading in the translation of [part].
  final int partCount;

  /// Original readings of the day.
  final int readingCount;

  /// This part (or the whole reading) was already marked: the button moves on
  /// without a new mark.
  final bool confirmed;

  /// An actual verse number of this translation. Others are ignored.
  final int? initialVerse;

  /// The reader's explicit «Прачытана · Далей». Completes after the mark was
  /// stored; an exception keeps the reader here with the option to repeat.
  final Future<void> Function() onContinue;
  final ValueChanged<BiblePlanVersion> onVersionChanged;

  /// The first visible verse, on opening and after scrolling stops.
  final ValueChanged<int> onPosition;
  final VoidCallback? onPrevious;

  /// Defaults to the ordinary Back of the route.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => _PartReader(
    // Another part or translation is another text: nothing carries over.
    key: ValueKey((
      part.version,
      part.seedSha256,
      part.sourceReadingIndex,
      part.partIndex,
      part.bookId,
      part.chapter,
      part.numbers.firstOrNull,
      part.numbers.lastOrNull,
    )),
    config: this,
  );
}

class _PartReader extends ConsumerStatefulWidget {
  const _PartReader({super.key, required this.config});

  final BiblePlanPartReader config;

  @override
  ConsumerState<_PartReader> createState() => _PartReaderState();
}

class _PartReaderState extends ConsumerState<_PartReader>
    with BibleVerseSelection {
  final _continueKey = GlobalKey();
  final _scroll = ScrollController(keepScrollOffset: false);
  AppRouteEntryScope? _routeScope;
  Timer? _positionTimer;
  List<BibleVerse>? _verses;
  bool _failed = false;
  bool _placing = false;
  bool _busy = false;
  bool _saveFailed = false;
  int? _position;

  BiblePlanPart get _part => widget.config.part;

  @override
  BibleAnchor get chapterAnchor => BibleAnchor.chapter(
    versionId: _part.version.name,
    bookId: _part.bookId,
    chapter: _part.chapter,
  );

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_open());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeScope = AppRouteEntryScope.maybeOf(context);
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    if (selected.isNotEmpty) _routeScope?.showContextualBottomBar(false);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    List<BibleVerse>? verses;
    try {
      verses = await openBiblePlanPart(_part);
    } on Exception {
      // Another text is never shown instead of the one in the plan.
    }
    if (!mounted) return;
    try {
      // The attribution is above the text: a later line would move the place.
      await ref.read(sourceRegistryProvider.future);
    } catch (_) {
      // The text stays readable without it, as in the chapter reader.
    }
    if (!mounted) return;
    setState(() {
      _verses = verses;
      _failed = verses == null;
    });
    if (verses == null) return;
    final wanted = widget.config.initialVerse;
    final verse = _part.numbers.contains(wanted)
        ? wanted!
        : _part.numbers.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (verse != _part.numbers.first) _place(verse);
      _report(verse);
    });
  }

  /// The line under the floating controls where reading continues.
  double get _readingLine => MediaQuery.paddingOf(context).top + 76;

  double? _bottomOf(int verse, {bool top = false}) {
    // Places in a plan are printed numbers, rows are found by their id.
    final id = _verses?.where((v) => v.verse == verse).firstOrNull?.id;
    final box = verseKeys[id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset(0, top ? 0 : box.size.height)).dy;
  }

  void _place(int verse) {
    final top = _bottomOf(verse, top: true);
    if (top == null || !_scroll.hasClients) return;
    final position = _scroll.position;
    // Restoring a place must not move it a verse back.
    _placing = true;
    _scroll.jumpTo(
      (position.pixels + top - _readingLine).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
    _placing = false;
  }

  void _onScroll() {
    if (_placing) return;
    _positionTimer?.cancel();
    _positionTimer = Timer(const Duration(milliseconds: 300), _findPosition);
  }

  /// Runs once after scrolling stopped, not on every scrolled pixel.
  void _findPosition() {
    _positionTimer?.cancel();
    _positionTimer = null;
    if (!mounted || _verses == null) return;
    final numbers = _part.numbers;
    var low = 0;
    var high = numbers.length - 1;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      final bottom = _bottomOf(numbers[middle]);
      if (bottom == null) return;
      if (bottom > _readingLine + 1) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    _report(numbers[low]);
  }

  void _report(int verse) {
    if (verse == _position) return;
    _position = verse;
    widget.config.onPosition(verse);
  }

  /// Reports a place that was reached just before leaving.
  void _flushPosition() {
    if (_positionTimer?.isActive ?? false) _findPosition();
  }

  Future<void> _continue() async {
    if (_busy) return;
    _flushPosition();
    if (selected.isNotEmpty) clearSelection();
    setState(() {
      _busy = true;
      _saveFailed = false;
    });
    var failed = false;
    try {
      await widget.config.onContinue();
    } on Exception {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _saveFailed = failed;
    });
    if (!failed) return;
    // The message pushes the button down: keep «repeat» on the screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final button = _continueKey.currentContext;
      if (button == null) return;
      Scrollable.ensureVisible(
        button,
        alignment: 0.8,
        duration: const Duration(milliseconds: 200),
      );
    });
  }

  String get _reference {
    final chapter = anchorReference(chapterAnchor);
    final whole = BibleRepository.getChapter(
      _part.version.name,
      _part.bookId,
      _part.chapter,
      seedSha256: _part.seedSha256,
    ).length;
    if (_part.numbers.isEmpty || whole == _part.numbers.length) return chapter;
    final first = _part.numbers.first;
    final last = _part.numbers.last;
    return '$chapter,\u00A0${first == last ? first : '$first–\u2060$last'}';
  }

  String get _counter {
    final config = widget.config;
    return [
      'Тэкст ${_part.sourceReadingIndex + 1} з ${config.readingCount}',
      if (config.partCount > 1)
        'Частка ${_part.partIndex + 1} з ${config.partCount}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final verses = _verses;
    final book = anchorBook(chapterAnchor);
    return PopScope<void>(
      canPop: selected.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _flushPosition();
        } else if (selected.isNotEmpty) {
          clearSelection();
        }
      },
      child: ReadingScaffold(
        builder: (context, textStyle) => Stack(
          children: [
            ReaderScaffold(
              measured: false,
              showAmbient: false,
              enableDoubleTapFullscreen: false,
              scrollController: _scroll,
              onBack: config.onBack == null
                  ? null
                  : () {
                      _flushPosition();
                      config.onBack!();
                    },
              semanticLabel: _reference,
              // Names and verse count are known once the text is open.
              contextHeader: verses == null && !_failed
                  ? null
                  : ReaderContextHeader(
                      eyebrow: _counter,
                      title: _reference,
                      metadata: book == null
                          ? null
                          : ref
                                .watch(sourceRegistryProvider)
                                .valueOrNull
                                ?.bibleLabel(
                                  _part.version.name,
                                  book.isNewTestament,
                                ),
                      actions: [
                        BibleTranslationControl(
                          value: _part.version.name,
                          onChanged: (id) {
                            if (id == _part.version.name || _busy) return;
                            config.onVersionChanged(
                              BiblePlanVersion.values.byName(id),
                            );
                          },
                        ),
                      ],
                    ),
              content: Padding(
                padding: EdgeInsets.only(bottom: selectionReserve(context)),
                child: _failed
                    ? _unavailable()
                    : verses == null
                    ? const Padding(
                        padding: EdgeInsets.all(48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...verseRows(verses, textStyle),
                          const SizedBox(height: 24),
                          _actions(context),
                        ],
                      ),
              ),
            ),
            if (selected.isNotEmpty) selectionPalette(),
          ],
        ),
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final config = widget.config;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_saveFailed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                kPersonalSaveError,
                key: const Key('bible-plan-save-error'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ),
        KeyedSubtree(
          key: _continueKey,
          child: FilledButton(
            key: const Key('bible-plan-continue'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
            onPressed: _busy ? null : _continue,
            child: Text(
              config.confirmed ? 'Далей' : 'Прачытана · Далей',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        if (config.onPrevious case final previous?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextButton(
              key: const Key('bible-plan-previous'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _busy
                  ? null
                  : () {
                      _flushPosition();
                      previous();
                    },
              child: const Text('Папярэдні тэкст', textAlign: TextAlign.center),
            ),
          ),
      ],
    );
  }

  Widget _unavailable() => Padding(
    key: const Key('bible-plan-part-unavailable'),
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Не ўдалося адкрыць гэты ўрывак. Адзнакі дня захаваныя.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          key: const Key('bible-plan-retry'),
          onPressed: () {
            setState(() => _failed = false);
            unawaited(_open());
          },
          child: const Text('Паспрабаваць яшчэ'),
        ),
      ],
    ),
  );
}
