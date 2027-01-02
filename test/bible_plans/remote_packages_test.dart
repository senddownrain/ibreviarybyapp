import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/asset/legacy_dev.dart';
import 'package:mybrev_flutter/bible_plans/delivery/remote_packages.dart';
import 'package:mybrev_flutter/bible_plans/delivery/plan_cache.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'DEV HTTPS selection, Hive cleanup, repair and offline restart with real Belarusian data',
    () async {
      final dir = await Directory.systemTemp.createTemp('plan-v2-');
      Hive.init(dir.path);
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      final cache = HiveBiblePlanCache();
      final assets = BundledBiblePlans();
      final corpus = (await assets.corpus(bundledBiblePlanCorpusSha256))!;
      final store = cache.packages(corpus);
      const id = 'legacy-nt-chronological-92';
      var seq = 2;
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        expect(request.url.origin, 'https://malitounik-dev.web.app');
        expect(request.url.path, startsWith('/bible-plans/v2/'));
        final name = request.url.pathSegments.last.split('.').first;
        final data = name == 'current'
            ? jsonEncode({
                'format': 2,
                'seq': seq,
                'root': legacyRoot,
                'corpus': corpus.corpusSha256,
              })
            : legacyObjects[name]!;
        return http.Response.bytes(
          utf8.encode(data),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final remote = RemoteBiblePackages(
        store,
        client,
        cache.acceptIndex,
        () => cache.clean(corpus),
      );
      final index = await remote.list();
      expect(requests, hasLength(2));
      final orphan = 'f' * 64;
      await store.write(orphan, utf8.encode('unused'));
      await remote.install(index, id);
      expect(await store.read(orphan, 100), isNull);
      final plan = (await store.saved(id))!;
      expect(plan.plan.days.length, 92);
      expect(plan.plan.days.last.prayer, endsWith('Амэн.'));
      expect(requests, hasLength(3 + plan.objects.length));
      final box = MemoryBiblePlanBox();
      var personal = await BiblePlanStore.open(box, corpus: assets.corpus);
      final started = await personal.start(
        plan,
        actionId: newBiblePlanActionId(),
      );
      await personal.close();
      final hash = plan.objects.keys.last;
      await store.write(hash, utf8.encode('corrupt'));
      expect(await store.saved(id), isNull);
      await remote.install(index, id);
      expect((await store.saved(id))!.planSha256, plan.planSha256);
      seq = 1;
      await expectLater(remote.list(), throwsFormatException);
      client.close();
      final count = requests.length;
      await Hive.close();
      final restored = await HiveBiblePlanCache().installed(
        await assets.catalog(),
        corpus,
      );
      expect(restored.plansById[id]!.planSha256, plan.planSha256);
      personal = await BiblePlanStore.open(box, corpus: assets.corpus);
      final session = await personal.session(started.run.id);
      expect(session.displayDay('d0092').after, plan.plan.days.last.after);
      await personal.close();
      expect(requests.length, count);
    },
  );
}
