@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';
import 'package:mybrev_flutter/bible_plans/platform/bible_plan_private_storage.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

const _bel = BiblePlanVersion.bel;
const _ru = BiblePlanVersion.ru;

Matcher fails(BiblePlanStoreError code) =>
    throwsA(isA<BiblePlanStoreException>().having((e) => e.code, 'code', code));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BiblePlanCorpusIndex corpus;
  late ValidatedBiblePlan plan;
  late ValidatedBiblePlan revised;
  late ValidatedBiblePlan other;
  var now = DateTime(2027, 1, 1, 8);

  Map<String, Object> source(String id, int revision, {String? before}) => {
    'id': id,
    'kind': 'thematic',
    'revision': revision,
    'title': 'Тэст $id',
    'description': 'Праверка',
    'days': [
      {
        'id': 'one',
        'title': 'Першы',
        'before': ?before,
        'readings': [
          {'book': 'jn', 'chapter': 1, 'firstVerse': 1, 'lastVerse': 5},
          {
            'book': 'ps',
            'chapter': 116,
            'byVersion': {
              'ru': [
                {'book': 'ps', 'chapter': 115},
                {'book': 'ps', 'chapter': 116},
              ],
            },
          },
        ],
      },
      {
        'id': 'two',
        'readings': [
          {'book': 'mk', 'chapter': 1},
        ],
      },
    ],
  };

  setUpAll(() async {
    corpus = BiblePlanCorpusIndex.fromBytes(
      Uint8List.fromList(
        GZipDecoder().decodeBytes(
          File('tool/bible_plans/reference-02c.json.gz').readAsBytesSync(),
        ),
      ),
      expectedCorpusSha256: biblePlanCorpusSha256,
    );
    Future<List<ValidatedBiblePlan>> load(List<Object> plans) async {
      final result = await loadBiblePlanCatalog(
        jcsBytes({
          'schemaVersion': 2,
          'locale': 'be',
          'bookIdScheme': 'bel',
          'bookIdsByVersion': biblePlanBookIdsByVersion,
          'plans': plans,
        }),
        corpus: corpus,
        expectedCorpusSha256: biblePlanCorpusSha256,
      );
      expect(result.issues.map((i) => i.toJson()), isEmpty);
      return result.catalog!.plans;
    }

    [plan, other] = await load([source('demo', 1), source('other', 1)]);
    revised = (await load([source('demo', 2, before: 'Новае')])).single;
  });

  Future<BiblePlanStore> openStore(BiblePlanBox box, {bool edition = true}) =>
      BiblePlanStore.open(
        box,
        corpus: (sha) async =>
            edition && sha == biblePlanCorpusSha256 ? corpus : null,
        clock: () => now,
      );

  Future<void> readDay(
    BiblePlanStore store,
    BiblePlanSession session,
    String dayId, {
    bool close = true,
  }) async {
    final readings = session.plan.plan.daysById[dayId]!.readings.length;
    for (var i = 0; i < readings; i++) {
      await store.confirmPart(
        session,
        dayId: dayId,
        reading: i,
        version: _bel,
        part: 0,
        actionId: newBiblePlanActionId(),
        expectedRev: store.day(session.run.id, dayId).rev,
      );
    }
    if (close) {
      await store.closeDay(
        session,
        dayId: dayId,
        actionId: newBiblePlanActionId(),
        expectedRev: store.day(session.run.id, dayId).rev,
      );
    }
  }

  group('in memory', () {
    late MemoryBiblePlanBox box;
    late BiblePlanStore store;
    setUp(() async {
      now = DateTime(2027, 1, 1, 8);
      box = MemoryBiblePlanBox();
      store = await openStore(box);
    });

    Future<BiblePlanSession> start(
      ValidatedBiblePlan plan, {
      bool confirm = false,
    }) => store.start(
      plan,
      actionId: newBiblePlanActionId(),
      confirmRestart: confirm,
    );

    test('BIBLE-07 incompatibility anywhere keeps every pinned day', () async {
      final pinned = await start(plan);
      final id = pinned.run.id;
      Future<BiblePlanCatalog> replacement(Map<String, Object> value) async {
        final result = await loadBiblePlanCatalog(
          jcsBytes({
            'schemaVersion': 2,
            'locale': 'be',
            'bookIdScheme': 'bel',
            'bookIdsByVersion': biblePlanBookIdsByVersion,
            'plans': [value],
          }),
          corpus: corpus,
          expectedCorpusSha256: biblePlanCorpusSha256,
        );
        expect(
          result.catalog,
          isNotNull,
          reason: result.issues.map((i) => i.toJson()).toString(),
        );
        return result.catalog!;
      }

      for (final update in <void Function(Map p, List days, Map first)>[
        (p, d, r) => p['id'] = 'other',
        (p, d, r) => p['revision'] = 1,
        (p, d, r) => p['title'] = 'Іншы',
        (p, d, r) => p['description'] = 'Іншае',
        (p, d, r) => d[1]['id'] = 'three',
        (p, d, r) => d.removeLast(),
        (p, d, r) => d.insert(0, d.removeLast()),
        (p, d, r) => d[0]['groups'] = [
          {'kind': 'newTestament', 'count': 1},
          {'kind': 'wisdom', 'count': 1},
        ],
        (p, d, r) => r['book'] = 'lk',
        (p, d, r) => r['chapter'] = 2,
        (p, d, r) => r['lastVerse'] = 4,
        (p, d, r) => d[0]['readings'][1]['byVersion']['ru'].removeLast(),
      ]) {
        final raw =
            jsonDecode(jsonEncode(source('demo', 2, before: 'Новае')))
                as Map<String, dynamic>;
        final days = raw['days'] as List;
        update(raw, days, days[0]['readings'][0] as Map);
        final loaded = await replacement(raw.cast<String, Object>());
        final result = await store.readingSession(id, () async => loaded);
        expect(result.displayDay('one').before, isNull);
      }
    });

    test(
      'BIBLE-07 archived, completed and replacement runs stay pinned',
      () async {
        final s = await start(plan);
        Future<BiblePlanCatalog> never() async {
          fail('historical catalog access');
        }

        await store.setArchived(
          s.run.id,
          archived: true,
          actionId: newBiblePlanActionId(),
          expectedRev: s.run.rev,
        );
        var calls = 0;
        Future<BiblePlanCatalog> counting() {
          calls++;
          return never();
        }

        await store.readingSession(s.run.id, counting);
        final next = await start(plan, confirm: true);
        await readDay(store, next, 'one');
        await readDay(store, next, 'two');
        await store.readingSession(next.run.id, counting);
        final fresh = await start(revised, confirm: true);
        expect(fresh.displayDay('one').before, 'Новае');
        await start(revised, confirm: true);
        await store.readingSession(fresh.run.id, counting);
        expect(calls, 0);
      },
    );

    test('L01 parts of two translations are never added up', () async {
      final session = await start(plan);
      final id = session.run.id;
      Future<BiblePlanDayState> confirm(BiblePlanVersion v, int part) =>
          store.confirmPart(
            session,
            dayId: 'one',
            reading: 1,
            version: v,
            part: part,
            actionId: newBiblePlanActionId(),
            expectedRev: store.day(id, 'one').rev,
          );
      await store.savePosition(
        session,
        const BiblePlanPosition(
          dayId: 'one',
          reading: 1,
          version: _ru,
          part: 1,
          verse: 1,
        ),
      );
      expect((await confirm(_ru, 0)).read, isEmpty);
      expect(store.resume(session, _ru)!.position!.part, 1);
      // Another language starts the same source reading from its beginning.
      final changed = store.resume(session, _bel)!.position!;
      expect(
        [changed.reading, changed.part, changed.verse, changed.version],
        [1, 0, null, _bel],
      );
      expect((await confirm(_ru, 1)).read, {1});
      expect(store.resume(session, _ru)!.position!.reading, 0);
      final undone = await store.undoReading(
        session,
        dayId: 'one',
        reading: 1,
        actionId: newBiblePlanActionId(),
        expectedRev: store.day(id, 'one').rev,
      );
      expect(undone.read, isEmpty);
      expect(undone.partsOf(_ru, 1), isEmpty);
      await expectLater(confirm(_bel, 1), fails(BiblePlanStoreError.invalid));
    });

    test('L02 the conclusion stays open until it is closed; undo reopens and '
        'keeps the note', () async {
      final session = await start(plan);
      final id = session.run.id;
      await expectLater(
        store.closeDay(
          session,
          dayId: 'one',
          actionId: newBiblePlanActionId(),
          expectedRev: null,
        ),
        fails(BiblePlanStoreError.invalid),
      );
      await readDay(store, session, 'one', close: false);
      expect(store.resume(session, _bel), (dayId: 'one', position: null));
      now = DateTime(2027, 1, 2, 0, 30);
      final note = await store.saveNote(
        session.run.id,
        'one',
        session: session,
        text: 'асабістае',
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      final events = <BiblePlanChangeKind>[];
      final sub = store.changes.listen((change) => events.add(change.kind));
      await readDay(store, session, 'two');
      expect(store.resume(session, _bel)!.dayId, 'one');
      final closed = await store.closeDay(
        session,
        dayId: 'one',
        actionId: newBiblePlanActionId(),
        expectedRev: store.day(id, 'one').rev,
      );
      expect(closed.closedOn, '2027-01-02');
      expect(store.resume(session, _bel), isNull);
      expect(store.runs().single.status, BiblePlanRunStatus.completed);
      await store.undoReading(
        session,
        dayId: 'one',
        reading: 0,
        actionId: newBiblePlanActionId(),
        expectedRev: closed.rev,
      );
      expect(store.day(id, 'one').closed, isFalse);
      expect(store.resume(session, _bel)!.position!.reading, 0);
      expect(store.journal(id, 'one').note!.rev, note.rev);
      expect(note.readings.map((r) => r.book), ['jn', 'ps']);
      expect([note.dayNumber, note.dayTitle], [1, 'Першы']);
      await pumpEventQueue();
      expect(events, [
        BiblePlanChangeKind.progress,
        BiblePlanChangeKind.dayClosed,
        BiblePlanChangeKind.dayClosed,
        BiblePlanChangeKind.completed,
        BiblePlanChangeKind.dayReopened,
      ]);
      await sub.cancel();
    });

    test(
      'L03 restart is explicit, keeps the old run, plan and notes',
      () async {
        final first = await start(plan);
        await readDay(store, first, 'one');
        await store.saveNote(
          first.run.id,
          'one',
          session: first,
          text: 'першае',
          actionId: newBiblePlanActionId(),
          expectedRev: null,
        );
        final second = await start(other);
        await expectLater(
          start(revised),
          fails(BiblePlanStoreError.activeExists),
        );
        final again = await start(revised, confirm: true);
        expect(store.activeRun('demo')!.id, again.run.id);
        expect(store.activeRun('other')!.id, second.run.id);
        expect(store.day(again.run.id, 'one').read, isEmpty);
        final old = store.runs().firstWhere((r) => r.run.id == first.run.id);
        expect([old.status, old.closedDays], [BiblePlanRunStatus.archived, 1]);
        expect(store.notes().single.text, 'першае');
        await expectLater(
          readDay(store, first, 'two'),
          fails(BiblePlanStoreError.archived),
        );
        // The archived run still opens with the revision it was started with.
        store = await openStore(box);
        expect((await store.session(first.run.id)).plan.plan.revision, 1);
        expect((await store.session(again.run.id)).plan.plan.revision, 2);
      },
    );

    test('a completed run needs confirmation and cannot come back beside an '
        'active one', () async {
      final first = await start(plan);
      await readDay(store, first, 'one');
      await readDay(store, first, 'two');
      await expectLater(
        start(plan),
        fails(BiblePlanStoreError.restartNeedsConfirmation),
      );
      await start(plan, confirm: true);
      expect(store.runs().map((r) => r.status), {
        BiblePlanRunStatus.active,
        BiblePlanRunStatus.completed,
      });
      await expectLater(
        store.undoReading(
          first,
          dayId: 'two',
          reading: 0,
          actionId: newBiblePlanActionId(),
          expectedRev: store.day(first.run.id, 'two').rev,
        ),
        fails(BiblePlanStoreError.activeExists),
      );
      expect(store.day(first.run.id, 'two').closed, isTrue);
    });

    test(
      'a repeated action is not applied twice, a stale one conflicts',
      () async {
        final action = newBiblePlanActionId();
        final a = await store.start(plan, actionId: action);
        final b = await store.start(plan, actionId: action);
        expect(b.run.id, a.run.id);
        expect(store.runs(), hasLength(1));
        final mark = newBiblePlanActionId();
        Future<BiblePlanDayState> confirm(String action, int reading) =>
            store.confirmPart(
              a,
              dayId: 'one',
              reading: reading,
              version: _bel,
              part: 0,
              actionId: action,
              expectedRev: null,
            );
        final results = await Future.wait([confirm(mark, 0), confirm(mark, 0)]);
        expect(results.map((r) => r.rev), [mark, mark]);
        await expectLater(
          confirm(newBiblePlanActionId(), 1),
          fails(BiblePlanStoreError.conflict),
        );
        expect(store.day(a.run.id, 'one').read, {0});
      },
    );

    test('notes: draft, failed save, retry, conflict and delete', () async {
      final session = await start(plan);
      final id = session.run.id;
      Future<BiblePlanNote> save(String text, String action, String? rev) =>
          store.saveNote(
            session.run.id,
            'one',
            session: session,
            text: text,
            actionId: action,
            expectedRev: rev,
          );
      await store.saveDraft(id, 'one', text: 'чарнавік', baseRev: null);
      box.writesLeft = 0;
      final action = newBiblePlanActionId();
      await expectLater(
        save('чарнавік', action, null),
        fails(BiblePlanStoreError.write),
      );
      expect(store.journal(id, 'one').note, isNull);
      expect(store.journal(id, 'one').draft!.text, 'чарнавік');
      box.writesLeft = null;
      final saved = await save('чарнавік', action, null);
      expect(box.reopened, 1);
      expect(store.journal(id, 'one').draft, isNull);
      await store.saveDraft(id, 'one', text: 'іншы', baseRev: saved.rev);
      now = now.add(const Duration(hours: 1));
      final next = await save('змена', newBiblePlanActionId(), saved.rev);
      // Editing needs no plan and keeps the heading.
      final edited = await store.saveNote(
        id,
        'one',
        text: 'змена',
        actionId: next.rev,
        expectedRev: next.rev,
      );
      expect([edited.planTitle, edited.dayTitle], ['Тэст demo', 'Першы']);
      expect(next.createdAt, saved.createdAt);
      expect(next.updatedAt.isAfter(saved.updatedAt), isTrue);
      await expectLater(
        save('старое', newBiblePlanActionId(), saved.rev),
        fails(BiblePlanStoreError.conflict),
      );
      await store.saveDraft(id, 'one', text: 'x', baseRev: saved.rev);
      expect(store.journal(id, 'one').draftOutdated, isTrue);
      await expectLater(
        store.deleteNote(id, 'one', expectedRev: saved.rev),
        fails(BiblePlanStoreError.conflict),
      );
      await store.deleteNote(id, 'one', expectedRev: next.rev);
      expect(store.journal(id, 'one'), (
        note: null,
        draft: null,
        draftOutdated: false,
      ));
    });

    test('L04 a start interrupted at any write shows no run and can be '
        'repeated', () async {
      for (var allowed = 0; allowed < 3; allowed++) {
        final box = MemoryBiblePlanBox();
        final store = await openStore(box);
        box.writesLeft = allowed;
        final action = newBiblePlanActionId();
        await expectLater(
          store.start(plan, actionId: action),
          fails(BiblePlanStoreError.write),
        );
        expect(store.runs(), isEmpty);
        box.writesLeft = null;
        final reopened = await openStore(box);
        expect(reopened.runs(), isEmpty);
        await reopened.start(plan, actionId: action);
        expect(
          (await (await openStore(box)).session(action)).plan.planSha256,
          plan.planSha256,
        );
      }
    });

    test('damaged data is reported and left in place', () async {
      final session = await start(plan);
      final id = session.run.id;
      await readDay(store, session, 'one');
      final sha = plan.planSha256;
      final blob = box.blobs['s:$sha:0']!;
      box.blobs['s:$sha:0'] = blob.replaceFirst('Тэст', 'Тест');
      await expectLater(
        (await openStore(box)).session(id),
        fails(BiblePlanStoreError.corrupt),
      );
      box.blobs['s:$sha:0'] = blob;
      await expectLater(
        (await openStore(box, edition: false)).session(id),
        fails(BiblePlanStoreError.corpusUnavailable),
      );
      box.records['d:$id:one'] = '{"v":2}';
      final damaged = await openStore(box);
      expect(damaged.damagedRecords, 1);
      expect(() => damaged.day(id, 'one'), fails(BiblePlanStoreError.corrupt));
      await expectLater(
        readDay(damaged, await damaged.session(id), 'one'),
        fails(BiblePlanStoreError.corrupt),
      );
      expect(box.records['d:$id:one'], '{"v":2}');
      box.records['schema'] = '2';
      await expectLater(openStore(box), fails(BiblePlanStoreError.unavailable));
    });

    test(
      'rapid positions are merged and events carry no private text',
      () async {
        final session = await start(plan);
        final writes = <Future<void>>[];
        for (var verse = 1; verse <= 5; verse++) {
          writes.add(
            store.savePosition(
              session,
              BiblePlanPosition(
                dayId: 'one',
                reading: 0,
                version: _bel,
                verse: verse,
              ),
            ),
          );
        }
        box.writesLeft = 1;
        await Future.wait(writes);
        expect(store.resume(session, _bel)!.position!.verse, 5);
        const error = BiblePlanStoreException(BiblePlanStoreError.write);
        expect('$error', 'BiblePlanStoreException(write)');
      },
    );
  });

  group('on disk', () {
    late Directory dir;
    late BiblePlanStorageReady access;
    HiveBiblePlanBox? box;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('bible-plan-store-');
      access = BiblePlanStorageReady(path: dir.path, hiveKey: Uint8List(32));
    });
    tearDown(() async {
      await box?.close();
      await dir.delete(recursive: true);
    });
    Future<BiblePlanStore> open([BiblePlanStorageReady? other]) async {
      box = await HiveBiblePlanBox.open(other ?? access);
      return openStore(box!);
    }

    File records() => File('${dir.path}/${HiveBiblePlanBox.recordsName}.hive');

    test('survives a restart and is encrypted', () async {
      var store = await open();
      final session = await store.start(plan, actionId: newBiblePlanActionId());
      await readDay(store, session, 'one');
      await store.saveNote(
        session.run.id,
        'one',
        session: session,
        text: 'synthetic secret',
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      await store.close();
      final raw = latin1.decode(records().readAsBytesSync());
      expect(raw, isNot(contains('synthetic secret')));
      store = await open();
      final again = await store.session(session.run.id);
      expect(again.plan.canonicalBytes, plan.canonicalBytes);
      expect(store.day(session.run.id, 'one').closed, isTrue);
      expect(store.resume(again, _bel)!.dayId, 'two');
      expect(store.notes().single.text, 'synthetic secret');
    });

    test('a kill at every byte of the last write shows the previous or the new '
        'state', () async {
      var store = await open();
      final session = await store.start(plan, actionId: newBiblePlanActionId());
      final before = records().lengthSync();
      await store.confirmPart(
        session,
        dayId: 'one',
        reading: 0,
        version: _bel,
        part: 0,
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      await store.close();
      final full = records().readAsBytesSync();
      expect(full.length, greaterThan(before + 8));
      for (var size = before; size <= full.length; size += 1) {
        records().writeAsBytesSync(full.sublist(0, size), flush: true);
        store = await open();
        expect(
          store.day(session.run.id, 'one').read,
          size == full.length ? {0} : isEmpty,
        );
        expect(store.runs(), hasLength(1));
        await store.close();
      }
      expect(
        File('${records().path}.tail').readAsBytesSync(),
        full.sublist(before, full.length - 1),
      );
    });

    test(
      'a wrong key or damage in the middle is refused, bytes stay',
      () async {
        final store = await open();
        await store.start(plan, actionId: newBiblePlanActionId());
        await store.close();
        final original = records().readAsBytesSync();
        final wrong = BiblePlanStorageReady(
          path: dir.path,
          hiveKey: Uint8List.fromList(List.filled(32, 7)),
        );
        await expectLater(open(wrong), throwsStateError);
        expect(records().readAsBytesSync(), original);
        final damaged = Uint8List.fromList(original);
        damaged[original.length - 20] ^= 0xff;
        records().writeAsBytesSync(damaged, flush: true);
        await expectLater(open(), throwsStateError);
        expect(records().readAsBytesSync(), damaged);
        records().writeAsBytesSync(original, flush: true);
        expect((await open()).runs(), hasLength(1));
        expect(Hive.isBoxOpen(HiveBiblePlanBox.recordsName), isTrue);
      },
    );

    test(
      'a write to a closed box fails and the same action can be retried',
      () async {
        final store = await open();
        final session = await store.start(
          plan,
          actionId: newBiblePlanActionId(),
        );
        await Hive.box<String>(HiveBiblePlanBox.recordsName).close();
        final action = newBiblePlanActionId();
        Future<BiblePlanDayState> confirm() => store.confirmPart(
          session,
          dayId: 'one',
          reading: 0,
          version: _bel,
          part: 0,
          actionId: action,
          expectedRev: null,
        );
        await expectLater(confirm(), fails(BiblePlanStoreError.write));
        expect(store.day(session.run.id, 'one').read, isEmpty);
        expect((await confirm()).read, {0});
      },
    );

    test(
      'the approved annual plan is pinned in chunks and reopens',
      () async {
        final path = Platform.environment['BIBLE_PLAN_ANNUAL'];
        final value = jsonDecode(File(path!).readAsStringSync()) as Map;
        // Only the size matters here: 02C has to unblock the three real days.
        final days = [
          for (final day in value['days'] as List)
            if (!{'d267', 'd283', 'd291'}.contains(day['id'])) day,
        ];
        final result = await loadBiblePlanCatalog(
          jcsBytes({
            'schemaVersion': 2,
            'locale': 'be',
            'bookIdScheme': 'bel',
            'bookIdsByVersion': biblePlanBookIdsByVersion,
            'plans': [
              {...value.cast<String, Object?>(), 'days': days},
            ],
          }),
          corpus: corpus,
          expectedCorpusSha256: biblePlanCorpusSha256,
        );
        final annual = result.catalog!.plans.single;
        var store = await open();
        final run = (await store.start(
          annual,
          actionId: newBiblePlanActionId(),
        )).run;
        await store.close();
        store = await open();
        final session = await store.session(run.id);
        expect(session.plan.plan.days, hasLength(362));
        expect(session.plan.planSha256, annual.planSha256);
      },
      skip: Platform.environment['BIBLE_PLAN_ANNUAL'] == null,
    );
  });
}
