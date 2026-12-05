/// On-device storage of «Мая Біблія»: its own Hive box of JSON strings.
///
/// ```text
/// schema              number of the newest schema that wrote this box
/// b:<id>              bookmark
/// n:<id>              note
/// h:<day>|<v>|<b>|<c> chapter opened on a local day (reading history)
/// hm:<v>:<b>:<c>      when verses of a chapter were last highlighted
/// p:history           'off' when reading history is not recorded
/// ```
///
/// Highlights themselves stay in the `settings` box (see
/// `BibleHighlightStore`); only their change times live here. The box is
/// separate from downloadable content, so clearing or migrating content never
/// touches it. A record that cannot be read is skipped and left in place, a
/// newer schema is read field by field, and nothing here is synchronized,
/// measured or logged.
library;

import 'dart:convert';
import 'dart:math';

import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';

const kBiblePersonalBoxName = 'biblePersonal';

/// Calendar days of reading history kept: today and the 89 before it.
const kBibleHistoryDays = 90;

/// The few operations the store needs (Hive in the app, memory in tests).
abstract class BiblePersonalBox {
  Iterable<String> get keys;
  String? read(String key);
  Future<void> write(String key, String value);
  Future<void> writeAll(Map<String, String> values);
  Future<void> remove(String key);
  Future<void> removeAll(Iterable<String> keys);
}

class HiveBiblePersonalBox implements BiblePersonalBox {
  HiveBiblePersonalBox(this._box);
  final Box<String> _box;

  static Future<void> open() => Hive.openBox<String>(kBiblePersonalBoxName);

  @override
  Iterable<String> get keys => _box.keys.map((key) => '$key');
  @override
  String? read(String key) => _box.get(key);
  @override
  Future<void> write(String key, String value) async {
    await _box.put(key, value);
    await _box.flush();
  }

  @override
  Future<void> writeAll(Map<String, String> values) async {
    await _box.putAll(values);
    await _box.flush();
  }

  @override
  Future<void> remove(String key) async {
    await _box.delete(key);
    await _box.flush();
  }

  @override
  Future<void> removeAll(Iterable<String> keys) async {
    await _box.deleteAll(keys.toList());
    await _box.flush();
  }
}

class MemoryBiblePersonalBox implements BiblePersonalBox {
  final Map<String, String> values = {};

  /// Tests: the next write fails.
  bool failNextWrite = false;

  void _check() {
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('write failed');
    }
  }

  @override
  Iterable<String> get keys => values.keys;
  @override
  String? read(String key) => values[key];
  @override
  Future<void> write(String key, String value) async {
    _check();
    values[key] = value;
  }

  @override
  Future<void> writeAll(Map<String, String> entries) async {
    _check();
    values.addAll(entries);
  }

  @override
  Future<void> remove(String key) async {
    _check();
    values.remove(key);
  }

  @override
  Future<void> removeAll(Iterable<String> keys) async {
    _check();
    keys.toList().forEach(values.remove);
  }
}

class BiblePersonalState {
  const BiblePersonalState({
    this.available = true,
    this.bookmarks = const [],
    this.notes = const [],
    this.history = const [],
    this.historyEnabled = true,
    this.highlightTimes = const {},
    this.unreadable = 0,
  });

  /// False when the box could not be opened: nothing can be saved.
  final bool available;

  /// Newest first.
  final List<BibleBookmark> bookmarks;

  /// Most recently changed first.
  final List<BibleNote> notes;

  /// Most recently opened first.
  final List<BibleHistoryEntry> history;
  final bool historyEnabled;

  /// `chapterKey` → verse → last highlight change (UTC).
  final Map<String, Map<int, DateTime>> highlightTimes;

  /// Records skipped because they could not be read.
  final int unreadable;

  BibleBookmark? bookmarkFor(BibleAnchor anchor) =>
      bookmarks.where((item) => item.anchor.key == anchor.key).firstOrNull;

  List<BibleNote> notesFor(BibleAnchor anchor) => [
    for (final note in notes)
      if (note.anchor.key == anchor.key) note,
  ];

  BibleNote? note(String id) =>
      notes.where((item) => item.id == id).firstOrNull;

  /// Saves of one chapter, by their own anchors.
  List<BibleBookmark> bookmarksInChapter(String chapterKey) => [
    for (final item in bookmarks)
      if (item.anchor.chapterKey == chapterKey) item,
  ];

  List<BibleNote> notesInChapter(String chapterKey) => [
    for (final item in notes)
      if (item.anchor.chapterKey == chapterKey) item,
  ];
}

/// Reads and writes of one [BiblePersonalBox]. Changes run one after another,
/// so a double tap cannot save twice or lose an update.
class BiblePersonalStore {
  BiblePersonalStore(this.box, {Random? random, DateTime Function()? clock})
    : _random = random ?? Random.secure(),
      _clock = clock ?? DateTime.now;

  final BiblePersonalBox? box;
  final Random _random;
  final DateTime Function() _clock;
  Future<void> _tail = Future<void>.value();

  static const schemaKey = 'schema';
  static const _bookmark = 'b:';
  static const _note = 'n:';
  static const _history = 'h:';
  static const _highlightTime = 'hm:';
  static const _historySetting = 'p:history';

  DateTime now() => _clock();

  Map? _decode(String key) {
    final raw = box?.read(key);
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw);
      return value is Map ? value : null;
    } on FormatException {
      return null;
    }
  }

  BiblePersonalState read() {
    final store = box;
    if (store == null) return const BiblePersonalState(available: false);
    final bookmarks = <BibleBookmark>[];
    final notes = <BibleNote>[];
    final history = <BibleHistoryEntry>[];
    final times = <String, Map<int, DateTime>>{};
    var unreadable = 0;
    for (final key in store.keys.toList()) {
      if (key.startsWith(_bookmark)) {
        final item = BibleBookmark.tryParse(_decode(key));
        item == null ? unreadable++ : bookmarks.add(item);
      } else if (key.startsWith(_note)) {
        final item = BibleNote.tryParse(_decode(key));
        item == null ? unreadable++ : notes.add(item);
      } else if (key.startsWith(_history)) {
        final item = BibleHistoryEntry.tryParse(_decode(key));
        item == null ? unreadable++ : history.add(item);
      } else if (key.startsWith(_highlightTime)) {
        final data = _decode(key);
        if (data == null) continue;
        final verses = <int, DateTime>{};
        data.forEach((verse, time) {
          final number = int.tryParse('$verse');
          final parsed = time is String ? DateTime.tryParse(time) : null;
          if (number != null && parsed != null) {
            verses[number] = parsed.toUtc();
          }
        });
        times[key.substring(_highlightTime.length)] = verses;
      }
    }
    bookmarks.sort((a, b) => _newest(a.createdAt, b.createdAt, a.id, b.id));
    notes.sort((a, b) => _newest(a.updatedAt, b.updatedAt, a.id, b.id));
    history.sort(
      (a, b) => _newest(a.lastOpenedAt, b.lastOpenedAt, a.key, b.key),
    );
    return BiblePersonalState(
      bookmarks: List.unmodifiable(bookmarks),
      notes: List.unmodifiable(notes),
      history: List.unmodifiable(history),
      historyEnabled: store.read(_historySetting) != 'off',
      highlightTimes: Map.unmodifiable(times),
      unreadable: unreadable,
    );
  }

  static int _newest(DateTime a, DateTime b, String idA, String idB) {
    final byTime = b.compareTo(a);
    return byTime != 0 ? byTime : idB.compareTo(idA);
  }

  Future<T> _serial<T>(Future<T> Function(BiblePersonalBox box) action) {
    final store = box;
    if (store == null) {
      return Future.error(StateError('Bible personal storage is unavailable'));
    }
    final result = _tail.then((_) async {
      if (store.read(schemaKey) == null) {
        await store.write(schemaKey, '$kBiblePersonalSchema');
      }
      return action(store);
    });
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Sortable by creation time; random, never sent anywhere.
  String _newId() =>
      '${_clock().microsecondsSinceEpoch.toString().padLeft(18, '0')}'
      '-${_random.nextInt(1 << 30).toRadixString(16)}';

  Future<void> _put(String key, Map<String, Object?> data) =>
      box!.write(key, jsonEncode(data));

  // Bookmarks ---------------------------------------------------------------

  /// Saves [anchor]; the existing bookmark of the same reference is returned
  /// instead of a duplicate.
  Future<BibleBookmark> addBookmark(BibleAnchor anchor, {String? title}) =>
      _serial((box) async {
        final existing = read().bookmarkFor(anchor);
        if (existing != null) return existing;
        final time = _clock().toUtc();
        final bookmark = BibleBookmark(
          id: _newId(),
          anchor: anchor,
          title: _clean(title),
          createdAt: time,
          updatedAt: time,
        );
        await _put('$_bookmark${bookmark.id}', bookmark.toMap());
        return bookmark;
      });

  Future<BibleBookmark?> removeBookmark(String id) => _serial((box) async {
    final existing = BibleBookmark.tryParse(_decode('$_bookmark$id'));
    if (box.read('$_bookmark$id') == null) return null;
    await box.remove('$_bookmark$id');
    return existing;
  });

  /// Undo of a removal: the same record again, unless the reference was
  /// saved anew meanwhile.
  Future<void> restoreBookmark(BibleBookmark bookmark) => _serial((box) async {
    if (read().bookmarkFor(bookmark.anchor) != null) return;
    await _put('$_bookmark${bookmark.id}', bookmark.toMap());
  });

  Future<BibleBookmark?> renameBookmark(String id, String? title) =>
      _serial((box) async {
        final existing = BibleBookmark.tryParse(_decode('$_bookmark$id'));
        if (existing == null) return null;
        final clean = _clean(title);
        final updated = existing.copyWith(
          title: clean,
          clearTitle: clean == null,
          updatedAt: _clock().toUtc(),
        );
        await _put('$_bookmark$id', updated.toMap());
        return updated;
      });

  // Notes -------------------------------------------------------------------

  Future<BibleNote> addNote(
    BibleAnchor anchor, {
    String? title,
    required String body,
  }) => _serial((box) async {
    if (body.trim().isEmpty) throw ArgumentError('A note needs text');
    final time = _clock().toUtc();
    final note = BibleNote(
      id: _newId(),
      anchor: anchor,
      title: _clean(title),
      body: body,
      createdAt: time,
      updatedAt: time,
    );
    await _put('$_note${note.id}', note.toMap());
    return note;
  });

  /// Keeps id, reference and creation time.
  Future<BibleNote> updateNote(
    String id, {
    String? title,
    required String body,
  }) => _serial((box) async {
    if (body.trim().isEmpty) throw ArgumentError('A note needs text');
    final existing = BibleNote.tryParse(_decode('$_note$id'));
    if (existing == null) throw StateError('The note is gone');
    final note = BibleNote(
      id: existing.id,
      anchor: existing.anchor,
      title: _clean(title),
      body: body,
      createdAt: existing.createdAt,
      updatedAt: _clock().toUtc(),
      extra: existing.extra,
    );
    await _put('$_note$id', note.toMap());
    return note;
  });

  Future<BibleNote?> removeNote(String id) => _serial((box) async {
    final existing = BibleNote.tryParse(_decode('$_note$id'));
    if (box.read('$_note$id') == null) return null;
    await box.remove('$_note$id');
    return existing;
  });

  Future<void> restoreNote(BibleNote note) =>
      _serial((box) => _put('$_note${note.id}', note.toMap()));

  // History -----------------------------------------------------------------

  /// An actual opening of a valid chapter. Repeated openings of the same
  /// chapter and translation on one local day update one entry.
  Future<void> recordOpen({
    required String versionId,
    required String bookId,
    required int chapter,
  }) => _serial((box) async {
    if (box.read(_historySetting) == 'off') return;
    final time = _clock();
    final day = localDayKey(time);
    final key = '$_history${historyKey(day, versionId, bookId, chapter)}';
    final existing = BibleHistoryEntry.tryParse(_decode(key));
    final entry = BibleHistoryEntry(
      versionId: versionId,
      bookId: bookId,
      chapter: chapter,
      day: day,
      firstOpenedAt: existing?.firstOpenedAt ?? time.toUtc(),
      lastOpenedAt: time.toUtc(),
      extra: existing?.extra ?? const {},
    );
    await _put(key, entry.toMap());
    await _pruneHistory(box, time);
  });

  /// Removes history older than [kBibleHistoryDays] local calendar days.
  Future<int> pruneHistory() => _serial((box) => _pruneHistory(box, _clock()));

  Future<int> _pruneHistory(BiblePersonalBox box, DateTime now) async {
    final local = now.toLocal();
    final oldest = localDayKey(
      DateTime(local.year, local.month, local.day - (kBibleHistoryDays - 1)),
    );
    final expired = [
      for (final key in box.keys)
        if (key.startsWith(_history) &&
            key.length > _history.length + 10 &&
            key
                    .substring(_history.length, _history.length + 10)
                    .compareTo(oldest) <
                0)
          key,
    ];
    if (expired.isNotEmpty) await box.removeAll(expired);
    return expired.length;
  }

  Future<void> clearHistory() => _serial((box) async {
    final keys = [
      for (final key in box.keys)
        if (key.startsWith(_history)) key,
    ];
    if (keys.isNotEmpty) await box.removeAll(keys);
  });

  /// Off stops recording; entries already kept stay until cleared or expired.
  Future<void> setHistoryEnabled(bool enabled) => _serial(
    (box) => enabled
        ? box.remove(_historySetting)
        : box.write(_historySetting, 'off'),
  );

  // Highlight times -----------------------------------------------------------

  /// Remembers when [verses] of [chapterKey] got or lost a color. Old
  /// highlights simply have no time; none is invented for them.
  Future<void> markHighlights(
    String chapterKey,
    Iterable<int> verses, {
    bool removed = false,
  }) {
    final time = removed ? null : _clock().toUtc();
    return setHighlightTimes(chapterKey, {
      for (final verse in verses) verse: time,
    });
  }

  /// Sets the change time of each verse in [times]; null removes it (a verse
  /// without a color, or an old highlight that never had a time).
  Future<void> setHighlightTimes(
    String chapterKey,
    Map<int, DateTime?> times,
  ) => _serial((box) async {
    final key = '$_highlightTime$chapterKey';
    final data = <String, Object?>{...?_decode(key)?.cast<String, Object?>()};
    times.forEach((verse, time) {
      if (time == null) {
        data.remove('$verse');
      } else {
        data['$verse'] = time.toUtc().toIso8601String();
      }
    });
    if (data.isEmpty) {
      if (box.read(key) != null) await box.remove(key);
    } else {
      await _put(key, data);
    }
  });

  static String? _clean(String? title) {
    final trimmed = title?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
