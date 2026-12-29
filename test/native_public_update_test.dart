// A public Content Release V1 that lands between two daily access checks
// reaches the lists at once, next to an open protected prayer.
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/object_cache.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/providers/prayer_categories_provider.dart';
import 'package:mybrev_flutter/providers/prayers_provider.dart';
import 'package:mybrev_flutter/providers/priest_access_provider.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/services/firebase_priest_access.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/priest_access_gateway.dart';
import 'package:mybrev_flutter/services/protected_catalog_storage.dart';

import 'priest_access_test.dart' show MemoryStorage;
import 'support/release_v1_access.dart';
import 'support/release_v1_builder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('public update between daily checks', () {
    late Directory directory;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('public-update-');
      await HiveService.init(path: directory.path);
      ContentStore.instance.releaseV1Mode = true;
    });
    tearDown(() async {
      await ContentStore.instance.idle();
      await Hive.close();
      await directory.delete(recursive: true);
    });

    test('new prayer and category appear in lists and search', () async {
      final transport = FakeTransport();
      final updater = ContentReleaseV1Updater(
        transport: transport,
        cache: MemoryReleaseV1ObjectCache(),
      );
      final first = build(corpus(), seq: 1)..publish(transport);
      await updater.update();

      String? key;
      final gateway = V1PublicGateway(updater)
        ..uid = 'device'
        ..exists = true
        ..active = true;
      final container = ProviderContainer(
        overrides: [
          priestAccessGatewayProvider.overrideWithValue(gateway),
          priestAccessStorageProvider.overrideWithValue(MemoryStorage()),
          protectedCatalogStorageProvider.overrideWithValue(
            SealedProtectedCatalogStorage(
              directory: () async => directory,
              readKey: () async => key,
              writeKey: (value) async => key = value,
              deleteKey: () async => key = null,
            ),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await gateway.close();
      });
      final lists = container.listen(filteredPrayersProvider, (_, _) {});
      container.listen(visibleGlobalPrayerCategoriesProvider, (_, _) {});
      Future<void> until(bool Function() done) async {
        for (var i = 0; i < 300 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(done(), isTrue);
      }

      PriestAccessState access() => container.read(priestAccessProvider);
      await until(() => access().offlineReady && !access().catalogLoading);
      container.read(settingsProvider.notifier).toggleFavorite('single');
      final open = access().content!.prayers['single'];
      final before = access();
      final reads = gateway.reads;
      expect(open, isNotNull);

      final next = corpus();
      next['prayerCategories']!['fresh'] = {'id': 'fresh', 'name': 'Свежая'};
      next['prayers']!['fresh-prayer'] = {
        'id': 'fresh-prayer',
        'title': 'Свежая малітва',
        'text': 'Сінтэтычны тэкст',
        'categoryId': 'fresh',
        'tags': <String>[],
      };
      build(next, seq: 2, parent: first).publish(transport);
      await updater.update();
      await until(() => lists.read().any((p) => p.id == 'fresh-prayer'));

      container.read(prayersFilterProvider.notifier).setSearch('свежая');
      expect(lists.read().map((p) => p.id), ['fresh-prayer']);
      expect(
        container
            .read(visibleGlobalPrayerCategoriesProvider)
            .requireValue
            .map((c) => c.id),
        contains('fresh'),
      );
      // The reader keeps an open protected prayer while the generation stays
      // (its scroll is covered by offline_prayer_reader_test).
      expect(access().content!.prayers['single'], open);
      expect(access().generation, before.generation);
      expect(access().allowedSets, before.allowedSets);
      expect(access().offlineReady, isTrue);
      expect(gateway.reads, reads);
      expect(
        container.read(favoritePrayersProvider).map((p) => p.id),
        contains('single'),
      );
    });
  });

  group('a denied profile read', () {
    Future<String?> denied() => Future.error(
      FirebaseException(plugin: 'firestore', code: 'permission-denied'),
    );
    const grant = (codeId: 'ABCDEFGHJKLMNPQR', active: true);

    test('is a loss of rights only while the own grant is readable', () async {
      expect(await readUnlessRightsDenied(denied, () async => grant), isNull);
      await expectLater(
        readUnlessRightsDenied(
          denied,
          () async => throw const PriestAccessException('GRANT_UNREADABLE'),
        ),
        throwsA(
          isA<PriestAccessException>()
              .having((e) => e.code, 'code', 'GRANT_UNREADABLE')
              .having((e) => e.revoked, 'revoked', isFalse),
        ),
      );
    });

    test('other failures never ask for the grant', () async {
      var asked = false;
      await expectLater(
        readUnlessRightsDenied<String>(
          () => Future.error(
            FirebaseException(plugin: 'firestore', code: 'unavailable'),
          ),
          () async {
            asked = true;
            return grant;
          },
        ),
        throwsA(isA<FirebaseException>()),
      );
      expect(asked, isFalse);
    });
  });
}
