@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/io_client.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/asset/legacy_dev.dart';
import 'package:mybrev_flutter/bible_plans/delivery/remote_packages.dart';
import 'package:mybrev_flutter/bible_plans/delivery/plan_cache.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/platform/bible_plan_private_storage.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';

// The widget test binding substitutes synthetic 400 responses. Only this
// opt-in VM smoke test uses a real client, scoped to the fixed DEV transport.
class _LiveHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const expected = {
    'legacy-nt-chronological-92': 92,
    'legacy-bible-beginners': 364,
  };
  test(
    'DEV v2 live HTTPS, verified activation, recovery and private offline restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('dev-v2-');
      Hive.init(dir.path);
      final client = IOClient(_LiveHttp().createHttpClient(null));
      addTearDown(() async {
        client.close();
        await Hive.close();
        await dir.delete(recursive: true);
      });
      final assets = BundledBiblePlans();
      final corpus = (await assets.corpus(bundledBiblePlanCorpusSha256))!;
      final cache = HiveBiblePlanCache();
      final store = cache.packages(corpus);
      final remote = RemoteBiblePackages(
        store,
        client,
        cache.acceptIndex,
        () => cache.clean(corpus),
      );
      final index = await remote.list();
      final local = await BiblePackageIndex.open(
        legacyRoot,
        (key, _) async => utf8.encode(legacyObjects[key]!),
        corpus,
      );
      expect(
        index.entries.keys.where((id) => id.startsWith('legacy-')),
        unorderedEquals(expected.keys),
      );
      final access = BiblePlanStorageReady(
        path: dir.path,
        hiveKey: Uint8List(32),
      );
      Future<BiblePlanStore> open() async => BiblePlanStore.open(
        await HiveBiblePlanBox.open(access),
        corpus: assets.corpus,
      );
      var personal = await open();
      final runs = <String, String>{};
      for (final id in expected.keys) {
        expect(index.entries[id], local.entries[id]);
        await remote.install(index, id);
        final plan = (await store.saved(id))!;
        expect(plan.planSha256, index.entries[id]!['manifest']);
        expect(plan.plan.days.length, expected[id]);
        final session = await personal.start(
          plan,
          actionId: newBiblePlanActionId(),
        );
        final run = runs[id] = session.run.id;
        const day = 'd0001';
        for (var i = 0; i < plan.plan.days.first.readings.length; i++) {
          await personal.confirmPart(
            session,
            dayId: day,
            reading: i,
            version: id == expected.keys.first
                ? BiblePlanVersion.bel
                : BiblePlanVersion.ru,
            part: 0,
            actionId: newBiblePlanActionId(),
            expectedRev: personal.day(run, day).rev,
          );
        }
        await personal.closeDay(
          session,
          dayId: day,
          actionId: newBiblePlanActionId(),
          expectedRev: personal.day(run, day).rev,
        );
        await personal.saveNote(
          run,
          day,
          session: session,
          text: 'Мая нататка $id',
          actionId: newBiblePlanActionId(),
          expectedRev: null,
        );
        await store.write(plan.objects.keys.last, utf8.encode('damaged'));
        expect(await store.saved(id), isNull);
        await remote.install(index, id);
      }
      await personal.close();
      client.close();
      await Hive.close();
      final restored = await HiveBiblePlanCache().installed(
        await assets.catalog(),
        corpus,
      );
      personal = await open();
      for (final id in expected.keys) {
        final session = await personal.session(runs[id]!);
        final plan = restored.plansById[id]!;
        expect(plan.planSha256, local.entries[id]!['manifest']);
        expect(
          personal.journal(session.run.id, 'd0001').note!.text,
          'Мая нататка $id',
        );
        for (final v in BiblePlanVersion.values) {
          expect(personal.resume(session, v)!.dayId, 'd0002');
        }
        for (final day in plan.plan.days) {
          expect(session.displayDay(day.id).prayer, endsWith('Амэн.'));
          expect(session.displayDay(day.id).after, day.after);
        }
      }
      await personal.close();
    },
    skip: Platform.environment['BIBLE_08_LIVE_DEV'] != '1'
        ? 'Opt in to the fixed DEV Hosting origin'
        : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
