// The two public routes in the explicit V1 mode: the legacy patch path
// never touches the thirteen V1 collections, and the public prayer
// catalogue + tag revision come from one V1 generation without Firestore.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/content_updater.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/mode.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/services/firebase_priest_access.dart';
import 'package:mybrev_flutter/services/priest_access_gateway.dart';

class _RecordingRemote implements ContentRemote {
  final List<String> manifests = [];

  @override
  Future<Map<String, dynamic>?> fetchCurrent() async => {
    'schemaVersion': kContentSchemaVersion,
    'contentVersion': 1,
    'collections': {
      for (final name in kContentCollections)
        name: {'digest': 'changed', 'version': 1},
    },
  };

  @override
  Future<Map<String, dynamic>?> fetchCollectionManifest(String c) async {
    manifests.add(c);
    return null; // "being republished": nothing to patch
  }

  @override
  Future<Map<String, Map<String, dynamic>>> fetchDocuments(
    String collection,
    List<String> ids,
  ) => throw StateError('no document reads expected');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default mode is legacy and patches every collection', () {
    expect(kContentDeliveryMode, ContentDeliveryMode.legacy);
    expect(
      legacyPatchCollections(ContentDeliveryMode.legacy),
      kContentCollections,
    );
  });

  test('V1 mode: legacy patches only collections outside V1', () {
    final legacy = legacyPatchCollections(ContentDeliveryMode.releaseV1);
    expect(legacy, containsAll(['songs', 'compendium', 'compendiumMeta']));
    expect(legacy, contains('novenaDefinitions'));
    expect(legacy.where(kReleaseV1Collections.contains), isEmpty);
    expect(
      kReleaseV1Collections.every(kContentCollections.contains),
      isTrue,
      reason: 'every V1 collection is a bundled ContentStore collection',
    );
  });

  test('V1 public catalogue: one generation, no Firestore', () async {
    var calls = 0;
    final gateway = FirebasePriestAccess(
      publicCatalog: () async {
        calls++;
        return const ReleaseV1PrayerCatalog(
          releaseSeq: 3,
          manifestSha: 'x',
          prayers: {
            'pr-1': {'id': 'pr-1', 'title': 'Ойча наш'},
            'pr-2': {'id': 'pr-2', 'priestOnly': true},
          },
          categories: {
            'cat-1': {'id': 'cat-1', 'name': 'Асноўныя'},
          },
          tagRevision: 9,
        );
      },
    );
    expect(await gateway.publicPrayerTagRevision(), 9);
    final content = await gateway.publicContent();
    expect(content.prayers.keys, ['pr-1'], reason: 'policy still applied');
    expect(content.categories.keys, ['cat-1']);
    expect(calls, 1);
    gateway.beginCatalogCheck();
    expect(await gateway.publicPrayerTagRevision(), 9);
    expect(calls, 2);
  });

  test(
    'V1 public catalogue failure is OFFLINE, never a Firestore read',
    () async {
      final gateway = FirebasePriestAccess(
        publicCatalog: () async => throw StateError('CDN down'),
      );
      await expectLater(
        gateway.publicContent(),
        throwsA(isA<PriestAccessException>()),
      );
      await expectLater(
        gateway.publicPrayerTagRevision(),
        throwsA(isA<PriestAccessException>()),
      );
    },
  );

  test('legacy updater with the V1 filter never reads V1 manifests', () async {
    final remote = _RecordingRemote();
    final updater = ContentUpdater(
      remote: remote,
      collections: legacyPatchCollections(ContentDeliveryMode.releaseV1),
    );
    final directory = await Directory.systemTemp.createTemp('routes-');
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    await HiveService.init(path: directory.path);
    final result = await updater.check();
    expect(result.kind, ContentCheckKind.current);
    expect(
      remote.manifests,
      legacyPatchCollections(ContentDeliveryMode.releaseV1),
    );
    expect(remote.manifests.where(kReleaseV1Collections.contains), isEmpty);
  });
}
