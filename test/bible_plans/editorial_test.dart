@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

const keys = ['title', 'before', 'after', 'question', 'prayer'];
const annual = 'bible-365-malitounik';
List<String?> texts(BiblePlanDay d) => [
  d.title,
  d.before,
  d.after,
  d.question,
  d.prayer,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final assets = BundledBiblePlans();
  late BiblePlanCatalog r2, r3;
  late MemoryBiblePlanBox box;
  late BiblePlanStore store;
  Future<BiblePlanStore> open() =>
      BiblePlanStore.open(box, corpus: assets.corpus);
  Future<BiblePlanCatalog> changed(void Function(Map plan) change) async {
    final root = jsonDecode(utf8.decode(r3.canonicalBytes)) as Map;
    change(
      (root['plans'] as List).singleWhere((p) => p['id'] == annual) as Map,
    );
    final result = await loadBiblePlanCatalog(
      jcsBytes(root),
      corpus: (await assets.corpus(r3.corpusSha256))!,
      expectedCorpusSha256: r3.corpusSha256,
    );
    expect(
      result.catalog,
      isNotNull,
      reason: result.issues.map((i) => i.toJson()).toString(),
    );
    return result.catalog!;
  }

  setUpAll(() async {
    r3 = await assets.catalog();
    final old =
        jsonDecode(
              File('test/bible_plans/annual_r2_texts.json').readAsStringSync(),
            )
            as Map;
    r2 = await changed((p) {
      p['revision'] = 2;
      for (final day in (p['days'] as List).cast<Map>()) {
        for (final key in keys) {
          day.remove(key);
        }
        if (old.containsKey(day['id'])) day.addAll(old[day['id']] as Map);
      }
    });
    expect(
      r2.plansById[annual]!.planSha256,
      '88fee121b8105c541fba5087a35066be10e07b7c2451f246f3570b5a1295485b',
    );
    expect(
      r3.plansById[annual]!.planSha256,
      'f1fb4b2ab990b0460604413b67ecd719962ed9893feb3e3c9c2a464460aec5a2',
    );
  });
  setUp(() async {
    box = MemoryBiblePlanBox();
    store = await open();
  });
  tearDown(() => store.close());
  test(
    'BIBLE-07 r2 to r3: all days, offline restart, progress and journal',
    () async {
      final old = r2.plansById[annual]!, latest = r3.plansById[annual]!;
      final start = await store.start(old, actionId: newBiblePlanActionId());
      final id = start.run.id;
      await store.setReminder(id, 485);
      await store.confirmPart(
        start,
        dayId: 'd001',
        reading: 0,
        version: BiblePlanVersion.bel,
        part: 0,
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      await store.savePosition(
        start,
        const BiblePlanPosition(
          dayId: 'd002',
          reading: 0,
          version: BiblePlanVersion.ru,
          part: 0,
          verse: 1,
        ),
      );
      final note = await store.saveNote(
        id,
        'd008',
        session: start,
        text: 'Запіс',
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      await store.saveDraft(id, 'd009', text: 'Чарнавік', baseRev: null);
      final records = Map.of(box.records), blobs = Map.of(box.blobs);
      await store.close();
      store = await open();
      int reads = 0;
      final view = await store.readingSession(id, () async {
        reads++;
        return r3;
      });
      expect(view.plan.planSha256, old.planSha256);
      expect(view.run.revision, 2);
      expect(view.plan.plan.days, hasLength(365));
      int count = 0;
      for (final day in view.plan.plan.days) {
        final shown = view.displayDay(day.id);
        expect(texts(shown), texts(latest.plan.daysById[day.id]!));
        for (final (i, reading) in day.readings.indexed) {
          count++;
          expect(shown.readings[i], same(reading));
          for (final v in BiblePlanVersion.values) {
            List<String> addresses(ValidatedBiblePlan p) => [
              for (final a in p.partsFor(day.id, i, v))
                '${a.bookId}/${a.chapter}/${a.numbers}',
            ];
            expect(addresses(view.plan), addresses(latest));
          }
        }
      }
      expect(count, 1433);
      expect(reads, 1);
      expect((await store.session(id)).displayDay('d008').title, isNull);
      expect(box.records, records);
      expect(box.blobs, blobs);
      await store.close();
      store = await open();
      final reopened = await store.readingSession(id, () async => r3);
      expect(box.records, records);
      expect(box.blobs, blobs);
      expect(store.reminderMinute(id), 485);
      final updated = await store.saveNote(
        id,
        'd008',
        session: reopened,
        text: 'Праўка',
        actionId: newBiblePlanActionId(),
        expectedRev: note.rev,
      );
      expect(updated.dayTitle, note.dayTitle);
      final created = await store.saveNote(
        id,
        'd010',
        session: reopened,
        text: 'Новы',
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      expect(created.dayTitle, latest.plan.daysById['d010']!.title);
    },
  );
  test(
    'BIBLE-07 r3 to r4: fields removed, catalog changes only on reopen, rollback and error',
    () async {
      final pinned = await store.start(
        r3.plansById[annual]!,
        actionId: newBiblePlanActionId(),
      );
      final id = pinned.run.id;
      final r4 = await changed((p) {
        p['revision'] = 4;
        for (final (i, k) in keys.indexed) {
          (p['days'][i] as Map).remove(k);
        }
      });
      var local = r4;
      Future<BiblePlanSession> resume() =>
          store.readingSession(id, () async => local);
      final current = await resume();
      local = r2;
      for (final (i, k) in keys.indexed) {
        final d = pinned.plan.plan.days[i];
        expect(texts(current.displayDay(d.id))[i], isNull, reason: k);
        expect(texts(d)[i], isNotNull);
      }
      expect((await resume()).displayDay('d001').title, isNotNull);
      local = r3;
      expect((await resume()).displayDay('d001').title, isNotNull);
      final offline = await store.readingSession(
        id,
        () async => throw const FormatException(),
      );
      expect(offline.displayDay('d001').title, isNotNull);
      local = await changed((p) {
        p['revision'] = 4;
        p['days'][0]['title'] = 'Праўка';
        final readings = p['days'].last['readings'] as List;
        readings.insert(0, readings.removeAt(1));
      });
      expect(
        (await resume()).displayDay('d001').title,
        pinned.displayDay('d001').title,
      );
    },
  );
}
