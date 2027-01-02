import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final assets = BundledBiblePlans();
  final path = Platform.environment['BIBLE_08_CATALOG'];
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
      final result = await check(jsonDecode(File(path!).readAsStringSync()));
      expect(
        result.catalog,
        isNotNull,
        reason: result.issues.take(3).map((i) => i.code).toString(),
      );
      for (final entry in result.catalog!.plans) {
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
    skip: path == null,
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
