import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/asset/legacy_dev.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final assets = BundledBiblePlans();
  final box = MemoryBiblePlanBox();
  Future<BiblePlanStore> open() =>
      BiblePlanStore.open(box, corpus: assets.corpus);
  Future<BiblePlanCatalogResult> check(Object raw) async {
    final corpus = (await assets.corpus(bundledBiblePlanCorpusSha256))!;
    return loadBiblePlanCatalog(
      jcsBytes(raw),
      corpus: corpus,
      expectedCorpusSha256: corpus.corpusSha256,
    );
  }

  Future<Map<String, dynamic>> base() async =>
      jsonDecode(utf8.decode((await assets.catalog()).canonicalBytes))
          as Map<String, dynamic>;
  test(
    'Legacy schedules resolve every part offline in both versions',
    () async {
      final original = await assets.catalog();
      final preview = await assets.withLegacyDrafts(original);
      expect(preview.plans, hasLength(original.plans.length + 6));
      expect(await assets.withLegacyDrafts(preview), same(preview));
      for (final before in original.plans) {
        expect(
          preview.plansById[before.plan.id]!.planSha256,
          before.planSha256,
        );
      }
      final two = preview.plansById['legacy-bible-two-years']!.plan;
      expect(two.days.where((day) => day.isRest), hasLength(103));
      final cycle = preview.plansById['legacy-eight-bookmarks']!.plan;
      expect(cycle.days, hasLength(1328));
      final fixture = await base();
      final marked = jsonDecode(legacyDevJson).last as Map<String, dynamic>;
      for (final entry in marked['days'] as List) {
        entry['title'] = entry['id'];
      }
      fixture['plans'] = [marked];
      final rotating = (await check(fixture)).catalog!.plans.single.plan;
      final seen = {for (var i = 0; i < 64 * 310; i++) rotating.dayAt(i).title};
      expect(seen, equals(cycle.daysById.keys.toSet()));
      for (final (i, length) in [
        117,
        187,
        100,
        310,
        150,
        163,
        258,
        43,
      ].indexed) {
        expect(
          cycle.dayAt(length).readings[i],
          same(cycle.dayAt(0).readings[i]),
        );
      }
      for (final entry in preview.plans) {
        for (final day in entry.plan.days) {
          for (var i = 0; i < day.readings.length; i++) {
            for (final v in BiblePlanVersion.values) {
              expect(
                entry.partsFor(day.id, i, v).every((p) => p.numbers.isNotEmpty),
                isTrue,
              );
            }
          }
        }
      }
    },
  );

  test(
    'Rest and eight independent wraps survive restart, journal and partial progress',
    () async {
      final raw = await base();
      final template = (raw['plans'] as List).first as Map<String, dynamic>;
      Map<String, dynamic> row(String id, int chapter) => {
        'id': id,
        'readings': [
          {'book': 'mt', 'chapter': chapter},
        ],
      };
      raw['plans'] = [
        {
          ...template,
          'id': 'rest-demo',
          'kind': 'sequential',
          'days': [
            row('a', 1),
            {'id': 'rest', 'rest': true, 'readings': []},
            row('b', 2),
          ],
        },
        {
          ...template,
          'id': 'cycle-demo',
          'kind': 'cyclic',
          'days': [
            for (int g = 1; g <= 8; g++)
              for (int n = 1; n <= g; n++) row('g$g-p000$n', n),
          ],
        },
      ];
      final catalog = (await check(raw)).catalog!;
      var store = await open();
      final finite = await store.start(
        catalog.plans.first,
        actionId: newBiblePlanActionId(),
      );
      final cycle = await store.start(
        catalog.plans.last,
        actionId: newBiblePlanActionId(),
      );
      await store.setReminder(cycle.run.id, 525);
      expect(store.runs().length, 2);
      await store.closeDay(
        finite,
        dayId: 'rest',
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      expect(store.day(finite.run.id, 'a').read, isEmpty);
      expect(store.resume(finite, BiblePlanVersion.bel)!.dayId, 'a');
      expect(store.day(finite.run.id, 'rest').read, isEmpty);
      await store.saveNote(
        finite.run.id,
        'rest',
        session: finite,
        text: 'Адпачынак',
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      final id = cycle.run.id;
      for (var i = 0; i < 400; i++) {
        final due = cycle.run.dueOn(i);
        expect(DateTime.parse(due).weekday, isNot(DateTime.sunday));
        expect(cycle.run.calendarDay(due), i + 1);
        if (DateTime.parse(due).weekday == DateTime.saturday) {
          final sunday = DateTime.parse(due).add(const Duration(days: 1));
          expect(cycle.run.calendarDay(sunday.toIso8601String()), i + 1);
          expect(store.currentCycle(id), 0);
        }
      }
      for (int g = 1; g <= 8; g++) {
        expect(
          cycle.plan.plan.dayAt(1092).readings[g - 1].address.chapter,
          1092 % g + 1,
        );
      }
      for (int i = 0; i < 8; i++) {
        await store.confirmPart(
          cycle,
          dayId: 'cycle-1',
          reading: i,
          part: 0,
          version: BiblePlanVersion.values[i % 2],
          actionId: newBiblePlanActionId(),
          expectedRev: store.day(id, 'cycle-1').rev,
        );
        if (i == 2) {
          await store.close();
          store = await open();
          final restored = await store.session(id);
          expect(
            store.resume(restored, BiblePlanVersion.ru)!.position!.reading,
            3,
          );
          expect(store.reminderMinute(id), 525);
          expect(store.journal(finite.run.id, 'rest').note!.text, 'Адпачынак');
          expect((await store.session(finite.run.id)).run.hasRest, isTrue);
        }
      }
      await store.closeDay(
        cycle,
        dayId: 'cycle-1',
        actionId: newBiblePlanActionId(),
        expectedRev: store.day(id, 'cycle-1').rev,
      );
      expect(store.chaptersRead(id), 8);
      expect(store.resume(cycle, BiblePlanVersion.bel)!.dayId, 'cycle-2');
      expect(store.activeRun('cycle-demo')!.cyclic, isTrue);
      final note = await store.saveNote(
        id,
        'cycle-2',
        session: cycle,
        text: 'Слова',
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      expect(note.dayNumber, 2);
      expect(note.readings.length, 8);
      await store.close();
      (raw['plans'][1]['days'] as List).removeLast();
      expect((await check(raw)).catalog, isNotNull);
      (raw['plans'][1]['days'] as List).removeAt(0);
      expect((await check(raw)).catalog, isNull);
      raw['plans'].removeLast();
      raw['plans'][0]['days'][1].remove('rest');
      expect((await check(raw)).catalog, isNull);
    },
  );
}
