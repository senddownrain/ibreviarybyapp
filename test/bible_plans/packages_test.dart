import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/asset/legacy_dev.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'package >512 KiB, interrupted update, repair, rollback and offline BIBLE-07',
    () async {
      final assets = BundledBiblePlans();
      final corpus = (await assets.corpus(bundledBiblePlanCorpusSha256))!;
      const id = 'legacy-bible-three-years';
      final remote = <String, Uint8List>{};
      var requests = 0;
      Future<Uint8List?> download(String key, int max) async {
        requests++;
        return remote[key] ?? utf8.encode(legacyObjects[key]!);
      }

      String put(Object raw) {
        final bytes = jcsBytes(raw);
        final key = sha256Hex(bytes);
        remote[key] = bytes;
        return key;
      }

      final index = await BiblePackageIndex.open(legacyRoot, download, corpus);
      final disk = <String, Uint8List>{};
      var roots = <String>[];
      var fail = false;
      final storage = BiblePackageStore(
        (k, _) async => disk[k],
        (k, v) async {
          if (fail) throw StateError('interrupted');
          disk[k] = v;
        },
        (_) async => roots,
        (_, r) async {
          roots = r;
        },
        corpus,
      );
      final old = await storage.install(index, id, download);
      final box = MemoryBiblePlanBox();
      Future<BiblePlanStore> open() =>
          BiblePlanStore.open(box, corpus: assets.corpus);
      var store = await open();
      final run = (await store.start(
        old,
        actionId: newBiblePlanActionId(),
      )).run;
      await store.setReminder(run.id, 555);
      await store.saveNote(
        run.id,
        'd0001',
        session: await store.session(run.id),
        text: 'Нататка',
        actionId: newBiblePlanActionId(),
        expectedRev: null,
      );
      await store.close();
      final schedule =
          jsonDecode(utf8.decode(old.scheduleBytes)) as Map<String, dynamic>;
      final revision = old.plan.revision + 1;
      schedule['revision'] = revision;
      final parts = <String>[];
      final days = schedule['days'] as List;
      for (var i = 0; i < days.length; i += 50) {
        parts.add(
          put([
            for (final day in days.skip(i).take(50))
              {
                'id': day['id'],
                'title': 'Test ${day['id']}',
                'after': 'x' * 900,
              },
          ]),
        );
      }
      Future<BiblePackageIndex> makeIndex() async {
        final manifest = put({
          'format': 2,
          'id': id,
          'corpus': corpus.corpusSha256,
          'revision': revision,
          'schedule': put(schedule),
          'parts': parts,
        });
        return BiblePackageIndex.open(
          put({
            'format': 2,
            'corpus': corpus.corpusSha256,
            'plans': [
              {
                'id': id,
                'revision': revision,
                'manifest': manifest,
                'title': old.plan.title,
              },
            ],
          }),
          download,
          corpus,
        );
      }

      final next = await makeIndex();
      fail = true;
      await expectLater(storage.install(next, id, download), throwsStateError);
      expect(roots.single, old.planSha256);
      fail = false;
      final watch = Stopwatch()..start();
      final large = await storage.install(next, id, download);
      final bytes = large.objects.values.fold<int>(0, (n, b) => n + b.length);
      expect(bytes, greaterThan(524288));
      debugPrint(
        'BIBLE08G bytes=$bytes parts=${parts.length} installMs=${watch.elapsedMilliseconds}',
      );
      final before = requests;
      store = await open();
      final base = await assets.catalog();
      final session = await store.readingSession(
        run.id,
        () async => base.withPackages([large]),
      );
      expect(session.displayDay('d1092').title, 'Test d1092');
      expect(session.plan.planSha256, old.planSha256);
      expect(store.reminderMinute(run.id), 555);
      expect(store.journal(run.id, 'd0001').note!.text, 'Нататка');
      await store.close();
      expect(requests, before);
      disk[parts.last] = Uint8List(0);
      expect((await storage.saved(id))!.planSha256, old.planSha256);
      await storage.install(next, id, download);
      expect((await storage.saved(id))!.planSha256, large.planSha256);
      await storage.install(index, id, download, rollback: true);
      expect((await storage.saved(id))!.planSha256, old.planSha256);
      parts[0] = put([
        {'id': 'd0001', 'readings': []},
      ]);
      await expectLater(
        storage.install(await makeIndex(), id, download),
        throwsA(anything),
      );
      expect(roots.first, old.planSha256);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
