import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/providers/prayer_categories_provider.dart';
import 'package:mybrev_flutter/providers/prayers_provider.dart';
import 'package:mybrev_flutter/services/hive_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  final store = ContentStore.instance;
  final unavailable = throwsA(isA<StateError>());
  final version = DateTime.now().millisecondsSinceEpoch + 86400000;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('b9-review-');
  });

  Future<void> start() => HiveService.init(
    path: directory.path,
    loadBundle: true,
    detectFirstLaunch: false,
  );

  Future<void> stop() async {
    await store.idle();
    await Hive.close();
  }

  tearDown(() async {
    await stop();
    await directory.delete(recursive: true);
  });

  File boxFile(String name) =>
      File('${directory.path}/${name.toLowerCase()}.hive');

  // A directory in place of the box produces a local open failure and keeps
  // the original file available for the next launch.
  Future<Future<void> Function()> obstructBox(String name) async {
    final path = boxFile(name);
    final backup = await path.rename('${path.path}.saved');
    final obstruction = await Directory(path.path).create();
    return () async {
      await obstruction.delete();
      await backup.rename(path.path);
    };
  }

  for (final (box, oldMarker) in [
    ('content_prayers', false),
    ('content_prayerCategories', true),
    (ContentStore.stagingBoxName, true),
  ]) {
    test(
      'public catalog fails closed and retries cleanup after $box returns',
      () async {
        await start();
        await store.ensureLoaded(['prayers']);
        final cleanup = PriestCacheCleanup.fromManifest(store.bundleManifest);
        final prayerId = cleanup.prayers.first;
        final categoryId = cleanup.categories.first;
        final marker = 'priestPublicCacheSanitizedDurable${cleanup.digest}';
        await HiveService.prayersBox.put(prayerId, {
          'text': 'SYNTHETIC',
          'priestOnly': false,
        }, version: version);
        await HiveService.prayerCategoriesBox.put(categoryId, {
          'name': 'SYNTHETIC',
          'priestOnly': false,
        }, version: version);
        await HiveService.prayersBox.put('public-to-keep', {
          'text': 'PUBLIC',
        }, version: version);
        await HiveService.settingsBox.put('favoriteIds', [prayerId]);
        await HiveService.localPrayersBox.put('mine', {'text': 'PERSONAL'});
        await HiveService.metaBox.delete(marker);
        if (oldMarker) {
          await HiveService.metaBox.put(
            'priestPublicCacheSanitized${cleanup.digest}',
            true,
          );
        }
        await stop();

        final restore = await obstructBox(box);
        await start();
        expect(
          HiveService.storageIssues,
          contains(StorageIssue.contentVolatile),
        );
        await expectLater(store.ensureLoaded(['prayers']), unavailable);
        await expectLater(
          store.ensureLoaded(['prayerCategories']),
          unavailable,
        );
        final providers = ProviderContainer();
        try {
          expect(providers.read(allPrayersProvider), isEmpty);
          expect(
            providers.read(visibleGlobalPrayerCategoriesProvider).requireValue,
            isEmpty,
          );
          await expectLater(
            providers.read(prayersContentProvider.future),
            unavailable,
          );
        } finally {
          providers.dispose();
        }
        expect(HiveService.metaBox.get(marker), isNull);
        await stop();

        await restore();
        await start();
        await store.ensureLoaded(['prayers']);
        expect(HiveService.metaBox.get(marker), isTrue);
        expect(HiveService.prayersBox.containsKey(prayerId), isFalse);
        expect(
          HiveService.prayerCategoriesBox.containsKey(categoryId),
          isFalse,
        );
        expect(HiveService.prayersBox.get('public-to-keep'), {
          'text': 'PUBLIC',
        });
        expect(HiveService.settingsBox.get('favoriteIds'), [prayerId]);
        expect(HiveService.localPrayersBox.get('mine'), {'text': 'PERSONAL'});
      },
    );
  }

  Map<String, dynamic> document(String text) => {
    'd': {'text': text},
    'v': version,
  };

  final generation = <String, Map<String, Map<String, dynamic>?>>{
    'prayers': {'removed': null, 'added': document('NEW PRAYER')},
    'songs': {'added': document('NEW SONG')},
  };

  for (final box in ['content_prayers', ContentStore.stagingBoxName]) {
    test(
      'commit rejects unavailable $box without partial writes and can retry',
      () async {
        await start();
        await store.ensureLoaded(['prayers', 'songs']);
        await HiveService.prayersBox.put('removed', {
          'text': 'OLD',
        }, version: version);
        await stop();

        final restore = await obstructBox(box);
        await start();
        await expectLater(store.commit(generation, version), unavailable);
        expect(Hive.box(ContentStore.stagingBoxName).isEmpty, isTrue);
        expect(HiveService.songsBox.get('added'), isNull);
        await stop();

        await restore();
        await start();
        await store.ensureLoaded(['prayers', 'songs']);
        expect(HiveService.prayersBox.get('removed'), {'text': 'OLD'});
        await store.commit(generation, version);
        await stop();

        await start();
        await store.ensureLoaded(['prayers', 'songs']);
        expect(HiveService.prayersBox.get('removed'), isNull);
        expect(HiveService.prayersBox.get('added'), {'text': 'NEW PRAYER'});
        expect(HiveService.songsBox.get('added'), {'text': 'NEW SONG'});
        expect(Hive.box(ContentStore.stagingBoxName).isEmpty, isTrue);
      },
    );
  }

  for (final box in ['content_songs', ContentStore.stagingBoxName]) {
    test(
      'READY staged changes survive restart and retry with $box unavailable',
      () async {
        await start();
        await store.ensureLoaded(['prayers', 'songs']);
        final bundledId = HiveService.prayersBox.keys.first;
        final old = HiveService.prayersBox.get(bundledId) as Map;
        final ready = {
          ...generation,
          'prayers': {
            ...generation['prayers']!,
            bundledId: {'x': true, 'v': version},
          },
        };
        await HiveService.prayersBox.put('removed', old, version: version);
        await store.commit(
          ready,
          version,
          stopAfter: box == ContentStore.stagingBoxName
              ? ContentCommitPhase.written
              : ContentCommitPhase.ready,
        );
        await stop();

        final restore = await obstructBox(box);
        await start();
        await store.ensureLoaded(['songs']);
        expect(HiveService.songsBox.get('added'), isNull);
        await expectLater(store.ensureLoaded(['prayers']), unavailable);
        final next = {
          'songs': {'next': document('NEXT')},
        };
        await expectLater(store.commit(next, version), unavailable);
        if (box != ContentStore.stagingBoxName) {
          expect(
            Hive.box(ContentStore.stagingBoxName).containsKey('__ready__'),
            isTrue,
          );
        }
        await stop();

        await restore();
        await start();
        await store.ensureLoaded(['prayers', 'songs']);
        expect(HiveService.prayersBox.get('removed'), isNull);
        expect(HiveService.prayersBox.get(bundledId), isNull);
        expect(HiveService.prayersBox.get('added'), {'text': 'NEW PRAYER'});
        expect(HiveService.songsBox.get('added'), {'text': 'NEW SONG'});
        await store.commit(next, version);
        expect(HiveService.songsBox.get('next'), {'text': 'NEXT'});
        expect(Hive.box(ContentStore.stagingBoxName).isEmpty, isTrue);
      },
    );
  }
}
