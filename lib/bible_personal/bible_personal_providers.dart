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

  /// Change times of verse highlights. They live in this box while the colors
  /// live in `settings`, so the two are not written atomically: a failure
  /// here leaves the colors as stored and the state shows the times that
  /// were really written (a verse may then simply have no time).
  Future<void> setHighlightTimes(
    String chapterKey,
    Map<int, DateTime?> times,
  ) async {
    if (!state.available || times.isEmpty) return;
    try {
      await _apply(_store.setHighlightTimes(chapterKey, times));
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

/// Colors and change times of some verses of one chapter before a change,
/// for undo. A null color or time means the verse had none.
class BibleHighlightSnapshot {
  const BibleHighlightSnapshot(this.chapterKey, this.colors, this.times);

  final String chapterKey;
  final Map<int, String?> colors;
  final Map<int, DateTime?> times;
}

class _HighlightChange {
  _HighlightChange(this.chapterKey, this.colors, this.times);

  final String chapterKey;
  final Map<int, String?> colors;
  final Map<int, DateTime?> times;
}

/// All verse highlights, shared by the reader and «Вылучаныя вершы».
///
/// Changes are shown at once and written in the order they were made. The
/// state is what is stored plus the changes still waiting, so a failed write
/// takes back only its own verses and never a later change or another
/// chapter.
/// A change time is written only after its color was stored.
class BibleHighlightsController
    extends Notifier<Map<String, Map<int, String>>> {
  BibleHighlightStore get _store =>
      BibleHighlightStore(ref.read(bibleHighlightBoxProvider));

  Map<String, Map<int, String>> _stored = const {};
  final List<_HighlightChange> _waiting = [];

  @override
  Map<String, Map<int, String>> build() {
    _stored = BibleHighlightStore(
      ref.watch(bibleHighlightBoxProvider),
    ).readAll();
    _waiting.clear();
    return _stored;
  }

  Map<int, String> chapter(String chapterKey) => state[chapterKey] ?? const {};

  /// Gives [verses] of one chapter [color]; null removes their color. Returns
  /// what the verses had before, for [restore].
  Future<BibleHighlightSnapshot> apply(
    String chapterKey,
    Iterable<int> verses,
    String? color,
  ) async {
    final list = verses.toSet().toList()..sort();
    final colors = chapter(chapterKey);
    final times =
        ref.read(biblePersonalProvider).highlightTimes[chapterKey] ?? const {};
    final before = BibleHighlightSnapshot(
      chapterKey,
      {for (final verse in list) verse: colors[verse]},
      {for (final verse in list) verse: times[verse]},
    );
    final now = color == null
        ? null
        : ref.read(biblePersonalClockProvider)().toUtc();
    await _enqueue(
      _HighlightChange(
        chapterKey,
        {for (final verse in list) verse: color},
        {for (final verse in list) verse: now},
      ),
    );
    return before;
  }

  /// Puts back the colors and change times of [snapshot] (undo).
  Future<void> restore(BibleHighlightSnapshot snapshot) => _enqueue(
    _HighlightChange(snapshot.chapterKey, snapshot.colors, snapshot.times),
  );

  Future<void> _enqueue(_HighlightChange change) {
    _waiting.add(change);
    state = _view();
    return _commit(change);
  }

  /// Starts the write at once: Hive shows a put immediately and writes puts
  /// to disk in the order they were made, so changes keep their order
  /// without waiting for the previous disk write.
  Future<void> _commit(_HighlightChange change) async {
    final key = change.chapterKey;
    try {
      await _store.writeChapter(key, _view()[key] ?? const {});
      _setStored(key, _merge(_stored[key], change.colors));
    } catch (_) {
      _waiting.remove(change);
      // Later writes may already carry this change: write the chapter again
      // from what is stored and what is still waiting.
      final repaired = _view()[key] ?? const {};
      try {
        await _store.writeChapter(key, repaired);
      } catch (_) {
        _stored = _store.readAll();
      }
      state = _view();
      rethrow;
    }
    _waiting.remove(change);
    state = _view();
    // The color is stored; only now its change time.
    await ref
        .read(biblePersonalProvider.notifier)
        .setHighlightTimes(key, change.times);
  }

  void _setStored(String key, Map<int, String> verses) {
    _stored = {
      for (final entry in _stored.entries)
        if (entry.key != key) entry.key: entry.value,
      if (verses.isNotEmpty) key: Map.unmodifiable(verses),
    };
  }

  Map<String, Map<int, String>> _view() {
    if (_waiting.isEmpty) return _stored;
    final view = {..._stored};
    for (final change in _waiting) {
      final verses = _merge(view[change.chapterKey], change.colors);
      if (verses.isEmpty) {
        view.remove(change.chapterKey);
      } else {
        view[change.chapterKey] = Map.unmodifiable(verses);
      }
    }
    return view;
  }

  static Map<int, String> _merge(
    Map<int, String>? base,
    Map<int, String?> colors,
  ) {
    final verses = {...?base};
    colors.forEach((verse, color) {
      if (color == null) {
        verses.remove(verse);
      } else {
        verses[verse] = color;
      }
    });
    return verses;
  }

  /// Total highlighted verses (not grouped rows).
  int get verseCount =>
      state.values.fold(0, (sum, verses) => sum + verses.length);
}

final bibleHighlightsProvider =
    NotifierProvider<BibleHighlightsController, Map<String, Map<int, String>>>(
      BibleHighlightsController.new,
    );
