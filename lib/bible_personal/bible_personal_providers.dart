import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';

/// Null when storage is not available: saving then reports an error.
final biblePersonalBoxProvider = Provider<BiblePersonalBox?>(
  (ref) => Hive.isBoxOpen(kBiblePersonalBoxName)
      ? HiveBiblePersonalBox(Hive.box<String>(kBiblePersonalBoxName))
      : null,
);

/// The device clock (replaced in tests).
final biblePersonalClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final biblePersonalStoreProvider = Provider<BiblePersonalStore>(
  (ref) => BiblePersonalStore(
    ref.watch(biblePersonalBoxProvider),
    clock: ref.watch(biblePersonalClockProvider),
  ),
);

/// The one source of bookmarks, notes, history and highlight times. Every
/// change updates the state from what was actually stored, also on failure.
class BiblePersonalController extends Notifier<BiblePersonalState> {
  BiblePersonalStore get _store => ref.read(biblePersonalStoreProvider);

  @override
  BiblePersonalState build() => ref.watch(biblePersonalStoreProvider).read();

  Future<T> _apply<T>(Future<T> action) async {
    try {
      return await action;
    } finally {
      state = _store.read();
    }
  }

  Future<BibleBookmark> addBookmark(BibleAnchor anchor) =>
      _apply(_store.addBookmark(anchor));

  Future<BibleBookmark?> removeBookmark(String id) =>
      _apply(_store.removeBookmark(id));

  Future<void> restoreBookmark(BibleBookmark bookmark) =>
      _apply(_store.restoreBookmark(bookmark));

  Future<BibleBookmark?> renameBookmark(String id, String? title) =>
      _apply(_store.renameBookmark(id, title));

  Future<BibleNote> addNote(
    BibleAnchor anchor, {
    String? title,
    required String body,
  }) => _apply(_store.addNote(anchor, title: title, body: body));

  Future<BibleNote> updateNote(
    String id, {
    String? title,
    required String body,
  }) => _apply(_store.updateNote(id, title: title, body: body));

  Future<BibleNote?> removeNote(String id) => _apply(_store.removeNote(id));

  Future<void> restoreNote(BibleNote note) => _apply(_store.restoreNote(note));

  /// Quiet: the reader keeps working when history cannot be written.
  Future<void> recordOpen({
    required String versionId,
    required String bookId,
    required int chapter,
  }) async {
    if (!state.available || !state.historyEnabled) return;
    try {
      await _apply(
        _store.recordOpen(
          versionId: versionId,
          bookId: bookId,
          chapter: chapter,
        ),
      );
    } catch (_) {}
  }

  Future<void> pruneHistory() async {
    if (!state.available) return;
    try {
      await _apply(_store.pruneHistory());
    } catch (_) {}
  }

  Future<void> clearHistory() => _apply(_store.clearHistory());

  Future<void> setHistoryEnabled(bool enabled) =>
      _apply(_store.setHistoryEnabled(enabled));

  Future<void> markHighlights(
    String chapterKey,
    Iterable<int> verses, {
    bool removed = false,
  }) async {
    if (!state.available) return;
    try {
      await _apply(_store.markHighlights(chapterKey, verses, removed: removed));
    } catch (_) {}
  }
}

final biblePersonalProvider =
    NotifierProvider<BiblePersonalController, BiblePersonalState>(
      BiblePersonalController.new,
    );

/// Null when the settings box is not open.
final bibleHighlightBoxProvider = Provider<Box?>(
  (ref) => Hive.isBoxOpen('settings') ? Hive.box('settings') : null,
);

/// All verse highlights, shared by the reader and «Вылучаныя вершы».
class BibleHighlightsController
    extends Notifier<Map<String, Map<int, String>>> {
  BibleHighlightStore get _store =>
      BibleHighlightStore(ref.read(bibleHighlightBoxProvider));

  @override
  Map<String, Map<int, String>> build() =>
      BibleHighlightStore(ref.watch(bibleHighlightBoxProvider)).readAll();

  Map<int, String> chapter(String chapterKey) => state[chapterKey] ?? const {};

  /// Gives [verses] of one chapter [color]; null removes their color.
  Future<void> apply(
    String chapterKey,
    Iterable<int> verses,
    String? color,
  ) async {
    final list = verses.toList();
    final current = {...chapter(chapterKey)};
    for (final verse in list) {
      if (color == null) {
        current.remove(verse);
      } else {
        current[verse] = color;
      }
    }
    // The change time is kept beside the color; neither waits for the other.
    final mark = ref
        .read(biblePersonalProvider.notifier)
        .markHighlights(chapterKey, list, removed: color == null);
    await Future.wait([_write(chapterKey, current), mark]);
  }

  /// Puts back an earlier state of some verses (undo).
  Future<void> restore(String chapterKey, Map<int, String?> previous) async {
    final current = {...chapter(chapterKey)};
    previous.forEach((verse, color) {
      if (color == null) {
        current.remove(verse);
      } else {
        current[verse] = color;
      }
    });
    await _write(chapterKey, current);
  }

  /// Shown at once (as the reader always did); a failed write puts the
  /// previous state back and reports the error.
  Future<void> _write(String chapterKey, Map<int, String> verses) async {
    final previous = state;
    state = {
      for (final entry in state.entries)
        if (entry.key != chapterKey) entry.key: entry.value,
      if (verses.isNotEmpty) chapterKey: Map.unmodifiable(verses),
    };
    try {
      await _store.writeChapter(chapterKey, verses);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }

  /// Total highlighted verses (not grouped rows).
  int get verseCount =>
      state.values.fold(0, (sum, verses) => sum + verses.length);
}

final bibleHighlightsProvider =
    NotifierProvider<BibleHighlightsController, Map<String, Map<int, String>>>(
      BibleHighlightsController.new,
    );
