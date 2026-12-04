import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/content/content_migration.dart';

BibleAnchor verses(List<int> numbers, {String version = 'bel'}) =>
    BibleAnchor(versionId: version, bookId: 'jn', chapter: 15, verses: numbers);

BibleAnchor chapter({String version = 'bel'}) =>
    BibleAnchor.chapter(versionId: version, bookId: 'jn', chapter: 15);

void main() {
  group('BibleAnchor', () {
    test('normalizes order and duplicates; keys differ by kind', () {
      final a = verses([12, 9, 9, 13]);
      expect(a.verses, [9, 12, 13]);
      expect(a.verseLabel, '9.12–13');
      expect(a.key, 'bel:jn:15:9,12,13');
      expect(chapter().key, 'bel:jn:15:chapter');
      expect(chapter().isChapter, isTrue);
      expect(verses([9, 10, 11, 12]).verseLabel, '9–12');
      expect(verses([9]).verseLabel, '9');
      expect(verses([9]) == verses([9], version: 'ru'), isFalse);
      expect(chapter() == verses([1]), isFalse);
    });

    test('round-trips and rejects records that name no place', () {
      for (final anchor in [
        chapter(),
        verses([9]),
        verses([1, 3, 4]),
      ]) {
        final copy = BibleAnchor.tryParse(
          jsonDecode(jsonEncode(anchor.toMap())),
        );
        expect(copy, anchor);
        expect(copy!.kind, anchor.kind);
      }
      expect(BibleAnchor.tryParse({'version': 'bel', 'book': 'jn'}), isNull);
      expect(
        BibleAnchor.tryParse({
          'version': 'bel',
          'book': 'jn',
          'chapter': 1,
          'verses': ['x'],
        }),
        isNull,
      );
    });
  });

  group('BiblePersonalStore', () {
    late MemoryBiblePersonalBox box;
    late BiblePersonalStore store;
    var now = DateTime(2026, 12, 4, 10);

    setUp(() {
      box = MemoryBiblePersonalBox();
      now = DateTime(2026, 12, 4, 10);
      store = BiblePersonalStore(box, random: Random(1), clock: () => now);
    });

    test('bookmarks: chapter, verse, range and set are independent', () async {
      await store.addBookmark(chapter());
      now = now.add(const Duration(minutes: 1));
      await store.addBookmark(verses([9]));
      now = now.add(const Duration(minutes: 1));
      await store.addBookmark(verses([9, 10, 11, 12]));
      now = now.add(const Duration(minutes: 1));
      await store.addBookmark(verses([9, 12, 13]));
      final state = store.read();
      expect(state.bookmarks, hasLength(4));
      expect(state.bookmarks.first.anchor.verses, [9, 12, 13]);
      expect(state.bookmarkFor(chapter()), isNotNull);
      expect(box.read(BiblePersonalStore.schemaKey), '1');
    });

    test(
      'the same reference is not saved twice, even on a double tap',
      () async {
        final results = await Future.wait([
          store.addBookmark(verses([9])),
          store.addBookmark(verses([9])),
        ]);
        expect(results[0].id, results[1].id);
        expect(store.read().bookmarks, hasLength(1));
        await store.addBookmark(verses([9], version: 'ru'));
        expect(store.read().bookmarks, hasLength(2));
      },
    );

    test('remove, undo and rename touch only that bookmark', () async {
      final whole = await store.addBookmark(chapter());
      final one = await store.addBookmark(verses([9]));
      final removed = await store.removeBookmark(one.id);
      expect(removed?.id, one.id);
      expect(store.read().bookmarks.single.id, whole.id);
      await store.restoreBookmark(removed!);
      expect(store.read().bookmarks, hasLength(2));
      expect(store.read().bookmarkFor(verses([9]))?.createdAt, one.createdAt);

      await store.renameBookmark(whole.id, '  Пра любоў  ');
      expect(store.read().bookmarkFor(chapter())?.title, 'Пра любоў');
      await store.renameBookmark(whole.id, '   ');
      expect(store.read().bookmarkFor(chapter())?.title, isNull);
    });

    test('notes: several per place, text kept, edit keeps identity', () async {
      final first = await store.addNote(
        verses([9]),
        body: 'Першая\nдругі радок ё ў',
      );
      now = now.add(const Duration(minutes: 5));
      final second = await store.addNote(
        verses([9]),
        title: 'Заставацца',
        body: 'Яшчэ адна',
      );
      await store.addNote(chapter(), body: 'Да ўсяго раздзела');
      expect(store.read().notesFor(verses([9])), hasLength(2));
      expect(store.read().note(first.id)?.body, 'Першая\nдругі радок ё ў');
      expect(store.read().note(first.id)?.title, isNull);

      now = now.add(const Duration(hours: 1));
      final edited = await store.updateNote(
        first.id,
        title: 'Назва',
        body: 'Новы',
      );
      expect(edited.id, first.id);
      expect(edited.createdAt, first.createdAt);
      expect(edited.updatedAt.isAfter(first.updatedAt), isTrue);
      expect(store.read().notes, hasLength(3));
      expect(store.read().notes.first.id, first.id);
      expect(store.read().note(second.id)?.title, 'Заставацца');
    });

    test('an empty note is refused and nothing is written', () async {
      expect(
        () => store.addNote(verses([9]), body: '  \n '),
        throwsArgumentError,
      );
      await Future<void>.delayed(Duration.zero);
      expect(store.read().notes, isEmpty);
    });

    test('a failed write reports an error and stores nothing', () async {
      await store.addNote(verses([9]), body: 'x');
      box.failNextWrite = true;
      await expectLater(
        store.addNote(verses([10]), body: 'y'),
        throwsStateError,
      );
      expect(store.read().notes, hasLength(1));
      // The queue continues after a failure.
      await store.addNote(verses([10]), body: 'y');
      expect(store.read().notes, hasLength(2));
    });

    test('deleting a note leaves bookmarks, history and other notes', () async {
      await store.addBookmark(verses([9]));
      await store.recordOpen(versionId: 'bel', bookId: 'jn', chapter: 15);
      final note = await store.addNote(verses([9]), body: 'a');
      await store.addNote(verses([9]), body: 'b');
      final removed = await store.removeNote(note.id);
      final state = store.read();
      expect(state.notes.single.body, 'b');
      expect(state.bookmarks, hasLength(1));
      expect(state.history, hasLength(1));
      await store.restoreNote(removed!);
      expect(store.read().notes, hasLength(2));
    });

    test('a damaged record is skipped and kept; the rest still read', () async {
      await store.addBookmark(verses([9]));
      box.values['b:broken'] = '{not json';
      box.values['n:partial'] = jsonEncode({'id': 'partial'});
      final state = store.read();
      expect(state.bookmarks, hasLength(1));
      expect(state.unreadable, 2);
      expect(box.values.containsKey('b:broken'), isTrue);
    });

    test('a record from a newer schema is read and its fields kept', () async {
      box.values['n:future'] = jsonEncode({
        'v': 7,
        'id': 'future',
        'anchor': {
          'version': 'bel',
          'book': 'jn',
          'chapter': 15,
          'verses': [9],
          'translationHint': 'x',
        },
        'body': 'Тэкст',
        'createdAt': '2026-01-01T10:00:00.000Z',
        'mood': 'joy',
        'tags': ['a'],
      });
      final note = store.read().note('future')!;
      expect(note.body, 'Тэкст');
      expect(note.updatedAt, note.createdAt);
      await store.updateNote('future', body: 'Новы тэкст');
      final stored = jsonDecode(box.values['n:future']!) as Map;
      expect(stored['mood'], 'joy');
      expect(stored['tags'], ['a']);
      expect(stored['body'], 'Новы тэкст');
    });
  });

  group('Reading history', () {
    late MemoryBiblePersonalBox box;
    late BiblePersonalStore store;
    late DateTime now;

    setUp(() {
      box = MemoryBiblePersonalBox();
      now = DateTime(2026, 12, 4, 10);
      store = BiblePersonalStore(box, clock: () => now);
    });

    Future<void> open(String book, int chapter, {String version = 'bel'}) =>
        store.recordOpen(versionId: version, bookId: book, chapter: chapter);

    test('same chapter on one day is one entry; others are separate', () async {
      await open('jn', 15);
      now = now.add(const Duration(hours: 2));
      await open('jn', 15);
      await open('jn', 16);
      await open('jo', 15, version: 'ru');
      final history = store.read().history;
      expect(history, hasLength(3));
      final john = history.firstWhere(
        (e) => e.bookId == 'jn' && e.chapter == 15,
      );
      expect(john.lastOpenedAt, now.toUtc());
      expect(john.firstOpenedAt, DateTime(2026, 12, 4, 10).toUtc());
    });

    test('midnight starts a new day entry', () async {
      now = DateTime(2026, 12, 4, 23, 59, 30);
      await open('jn', 15);
      now = DateTime(2026, 12, 5, 0, 0, 30);
      await open('jn', 15);
      final days = store.read().history.map((e) => e.day).toList();
      expect(days, ['2026-12-05', '2026-12-04']);
    });

    test('keeps 90 calendar days and drops older ones', () async {
      now = DateTime(2026, 9, 5, 12); // 91 days before 4 December
      await open('gn', 1);
      now = DateTime(2026, 9, 6, 12); // the 90th day back, inclusive
      await open('gn', 2);
      now = DateTime(2026, 12, 4, 12);
      await store.recordOpen(versionId: 'bel', bookId: 'gn', chapter: 3);
      final chapters = store.read().history.map((e) => e.chapter).toList();
      expect(chapters, [3, 2]);
    });

    test('pruning on launch removes only history', () async {
      now = DateTime(2026, 1, 1);
      await open('gn', 1);
      await store.addBookmark(verses([1]));
      await store.addNote(verses([1]), body: 'x');
      now = DateTime(2026, 12, 4);
      expect(await store.pruneHistory(), 1);
      final state = store.read();
      expect(state.history, isEmpty);
      expect(state.bookmarks, hasLength(1));
      expect(state.notes, hasLength(1));
    });

    test(
      'off stops recording, keeps entries; clear removes only history',
      () async {
        await open('jn', 15);
        await store.setHistoryEnabled(false);
        expect(store.read().historyEnabled, isFalse);
        await open('jn', 16);
        expect(store.read().history, hasLength(1));
        await store.setHistoryEnabled(true);
        await open('jn', 17);
        expect(store.read().history, hasLength(2));

        await store.addBookmark(chapter());
        await store.markHighlights('bel:jn:15', [9]);
        await store.clearHistory();
        final state = store.read();
        expect(state.history, isEmpty);
        expect(state.bookmarks, hasLength(1));
        expect(state.highlightTimes['bel:jn:15']?.keys, [9]);
        expect(state.historyEnabled, isTrue);
      },
    );

    test('highlight times record changes and drop removed verses', () async {
      await store.markHighlights('bel:jn:15', [9, 10]);
      await store.markHighlights('bel:jn:15', [9], removed: true);
      expect(store.read().highlightTimes['bel:jn:15']!.keys, [10]);
      await store.markHighlights('bel:jn:15', [10], removed: true);
      expect(store.read().highlightTimes, isEmpty);
    });
  });

  group('On-disk persistence', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('bible-personal-');
      Hive.init(directory.path);
    });

    tearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });

    test('saves survive closing and reopening the box (no network)', () async {
      await HiveBiblePersonalBox.open();
      var store = BiblePersonalStore(
        HiveBiblePersonalBox(Hive.box<String>(kBiblePersonalBoxName)),
      );
      await store.addBookmark(chapter());
      await store.addBookmark(verses([9, 12]));
      await store.addNote(
        verses([9]),
        title: 'Назва',
        body: 'Радок 1\nРадок 2',
      );
      await store.recordOpen(versionId: 'ru', bookId: 'jo', chapter: 15);
      await store.setHistoryEnabled(false);

      await Hive.close();
      Hive.init(directory.path);
      await HiveBiblePersonalBox.open();
      store = BiblePersonalStore(
        HiveBiblePersonalBox(Hive.box<String>(kBiblePersonalBoxName)),
      );
      final state = store.read();
      expect(state.bookmarks.map((b) => b.anchor.key).toSet(), {
        'bel:jn:15:chapter',
        'bel:jn:15:9,12',
      });
      expect(state.notes.single.body, 'Радок 1\nРадок 2');
      expect(state.history.single.bookId, 'jo');
      expect(state.historyEnabled, isFalse);
    });

    test('a future schema in the box is read without clearing it', () async {
      final box = await Hive.openBox<String>(kBiblePersonalBoxName);
      await box.put(BiblePersonalStore.schemaKey, '5');
      await box.put(
        'b:later',
        jsonEncode({
          'v': 5,
          'id': 'later',
          'anchor': chapter().toMap(),
          'createdAt': '2027-02-01T00:00:00.000Z',
          'color': 'gold',
        }),
      );
      await box.put('x:unknown-kind', 'whatever');
      final store = BiblePersonalStore(HiveBiblePersonalBox(box));
      expect(store.read().bookmarks.single.id, 'later');
      await store.addBookmark(verses([1]));
      expect(box.get(BiblePersonalStore.schemaKey), '5');
      expect(box.get('x:unknown-kind'), 'whatever');
      expect(box.length, 4);
    });

    test('content migration and cache cleanup never name this box', () {
      expect(kLegacyContentBoxes, isNot(contains(kBiblePersonalBoxName)));
      expect(kLegacyDerivedBoxes, isNot(contains(kBiblePersonalBoxName)));
    });
  });
}
