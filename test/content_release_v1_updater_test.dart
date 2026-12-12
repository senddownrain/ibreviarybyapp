// Content Release V1 updater on a real Hive store in a temporary
// directory: full 13-collection synthetic generations built with the
// parity-checked Dart encoder (format identical to C3, see
// content_release_v1_codec_test.dart), served by an in-memory transport.
// No network, no Firestore.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/object_cache.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';
import 'package:mybrev_flutter/providers/priest_access_provider.dart';
import 'package:mybrev_flutter/services/hive_service.dart';

import 'support/release_v1_access.dart';
import 'support/release_v1_builder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late FakeTransport transport;
  late MemoryReleaseV1ObjectCache cache;
  final store = ContentStore.instance;

  ContentReleaseV1Updater updater() =>
      ContentReleaseV1Updater(transport: transport, cache: cache);

  Map<String, dynamic>? effective(String collection, String id) {
    final value = store.collection(collection).get(id);
    return value == null ? null : Map<String, dynamic>.from(value as Map);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('release-v1-');
    await HiveService.init(path: directory.path);
    store.releaseV1Mode = true;
    transport = FakeTransport();
    cache = MemoryReleaseV1ObjectCache();
  });
  tearDown(() async {
    await store.idle();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test(
    'N → N+1 → N+2: one shard downloaded, compensation reuses all',
    () async {
      final one = build(corpus(), seq: 1)..publish(transport);
      final first = await updater().update();
      expect(first.status, ReleaseV1Status.installed);
      expect(first.downloaded, transport.objectRequests);
      expect(effective('days', 'day-3')!['laudesAnt1'], 'Ant. 1');
      expect(
        store.collection('prayers').keys,
        unorderedEquals(['pr-1', 'pr-2']),
      );
      expect(store.activeGeneration!['releaseSeq'], 1);
      expect(store.activeGeneration!['manifestSha'], one.manifestSha);

      // Same pointer again: one revalidated pointer request, nothing else.
      transport.requests.clear();
      expect((await updater().update()).status, ReleaseV1Status.current);
      expect(transport.requests, ['current.json']);

      final two = build(
        corpus(antiphon: 'Ant. 1 (выпраўлена)'),
        seq: 2,
        parent: one,
        publishedAt: '2026-12-11T11:00:00.000Z',
      )..publish(transport);
      transport.requests.clear();
      final second = await updater().update();
      expect(second.status, ReleaseV1Status.installed);
      expect(second.downloaded, 1, reason: 'only the changed days shard');
      expect(effective('days', 'day-3')!['laudesAnt1'], 'Ant. 1 (выпраўлена)');

      build(
        corpus(),
        seq: 3,
        parent: two,
        restores: 1,
        publishedAt: '2026-12-11T12:00:00.000Z',
      ).publish(transport);
      transport.requests.clear();
      final third = await updater().update();
      expect(third.status, ReleaseV1Status.installed);
      expect(third.downloaded, 0, reason: 'all SHAs of release 1 are cached');
      expect(effective('days', 'day-3')!['laudesAnt1'], 'Ant. 1');
      expect(store.activeGeneration!['releaseSeq'], 3);
      expect(store.activeGeneration!['contentVersion'], isNot(isNull));
    },
  );

  test('a skipped intermediate release is not required', () async {
    final one = build(corpus(), seq: 1);
    final two = build(corpus(antiphon: 'two'), seq: 2, parent: one);
    build(corpus(antiphon: 'five'), seq: 5, parent: two).publish(transport);
    expect((await updater().update()).status, ReleaseV1Status.installed);
    expect(effective('days', 'day-3')!['laudesAnt1'], 'five');
  });

  test(
    'older seq is ignored, same seq with other bytes is a conflict',
    () async {
      final one = build(corpus(), seq: 1);
      final two = build(corpus(antiphon: 'two'), seq: 2, parent: one)
        ..publish(transport);
      await updater().update();
      one.publish(transport);
      expect((await updater().update()).status, ReleaseV1Status.stale);
      expect(effective('days', 'day-3')!['laudesAnt1'], 'two');
      build(corpus(antiphon: 'other'), seq: 2, parent: one).publish(transport);
      await expectLater(
        updater().update(),
        throwsA(
          isA<ReleaseV1Error>().having((e) => e.code, 'code', 'conflict'),
        ),
      );
      expect(effective('days', 'day-3')!['laudesAnt1'], 'two');
      expect(store.activeGeneration!['manifestSha'], two.manifestSha);
    },
  );

  test(
    'corrupt, missing or oversized objects keep the previous generation',
    () async {
      final one = build(corpus(), seq: 1)..publish(transport);
      await updater().update();
      final two = build(corpus(antiphon: 'two'), seq: 2, parent: one)
        ..publish(transport);
      final changed = two.files.keys
          .where(
            (path) =>
                path.startsWith('objects/') && !one.files.containsKey(path),
          )
          .toList();
      expect(changed, hasLength(1));
      final path = changed.single;
      final bad = Uint8List.fromList(two.files[path]!);
      bad[bad.length ~/ 2] ^= 1;
      transport.corrupt[path] = bad;
      await expectLater(updater().update(), throwsA(isA<ReleaseV1Error>()));
      transport.corrupt[path] = Uint8List(ReleaseV1Limits.object + 1);
      await expectLater(updater().update(), throwsA(isA<ReleaseV1Error>()));
      transport.corrupt.remove(path);
      transport.files.remove(path);
      await expectLater(updater().update(), throwsA(isA<ReleaseV1Error>()));
      expect(effective('days', 'day-3')!['laudesAnt1'], 'Ant. 1');
      expect(store.activeGeneration!['releaseSeq'], 1);
    },
  );

  test('an incompatible release downloads no objects', () async {
    build(
      corpus(),
      seq: 1,
      requires: {
        'minReaderVersion': 2,
        'codecVersions': [1],
        'liturgyDataVersion': 1,
      },
    ).publish(transport);
    final result = await updater().update();
    expect(result.status, ReleaseV1Status.appReleaseRequired);
    expect(transport.objectRequests, 0);
    expect(store.activeGeneration, isNull);
    build(
      corpus(),
      seq: 2,
      requires: {
        'minReaderVersion': 1,
        'codecVersions': [1, 2],
        'liturgyDataVersion': 1,
      },
    ).publish(transport);
    expect(
      (await updater().update()).status,
      ReleaseV1Status.appReleaseRequired,
    );
  });

  test('forms the #370 builder never publishes are rejected', () async {
    final one = build(corpus(), seq: 1)..publish(transport);
    await updater().update();
    Future<void> rejects(
      String name,
      String id,
      Map<String, dynamic> row,
      String code,
    ) async {
      final records = corpus();
      records[name]![id] = {'id': id, ...row};
      // Everything else of the release is consistent.
      build(
        records,
        seq: 2,
        parent: one,
        lookupOf: corpus(),
      ).publish(transport);
      await expectLater(
        updater().update(),
        throwsA(isA<ReleaseV1Error>().having((e) => e.code, 'code', code)),
        reason: '$name/$id',
      );
      expect(store.activeGeneration!['releaseSeq'], 1);
      expect(store.collection(name).get(id), isNull);
    }

    await rejects('readings', 'old', {
      '_date': '08.12',
      '_obsolete': true,
    }, 'lookup');
    for (final service in ['_obsoleteReason', '_supersededBy']) {
      for (final name in ['days', 'liturgicalProperTexts']) {
        await rejects(name, 'old', {
          '_date': '08.12',
          if (name == 'liturgicalProperTexts') ...{
            '_schema': 2,
            '_celebrationId': 'cel-1',
          },
          '_obsolete': true,
          service: 'x',
        }, 'field');
      }
    }
    await rejects('liturgicalCelebrations', 'off', {
      'rank': 'feast',
      'scope': 'universal',
      'title': 'x',
      'dateRule': {'type': 'fixed', 'month': 1, 'day': 2},
      'enabled': false,
    }, 'field');
    await rejects('liturgicalDioceseOverrides', 'off', {
      'action': 'suppress',
      'celebrationId': 'cel-1',
      'dioceseId': 'pinsk',
      'enabled': false,
    }, 'field');
    await rejects('liturgicalYearOverrides', 'off', {
      'action': 'suppress',
      'scope': 'universal',
      'year': 2027,
      'enabled': false,
    }, 'field');
  });

  test('protected prayers never enter the public cache', () async {
    final records = corpus();
    records['prayers']!['pr-2']!['priestOnly'] = true;
    build(records, seq: 1).publish(transport);
    await expectLater(
      updater().update(),
      throwsA(
        isA<ReleaseV1Error>().having(
          (e) => e.code,
          'code',
          // The C3 field allowlist rejects access fields first; the
          // protected-prayer policy stays as a second guard.
          anyOf('field', 'protected'),
        ),
      ),
    );
    expect(store.collection('prayers').keys, isEmpty);
    expect(store.activeGeneration, isNull);
  });

  test(
    'a deletion removes the record; other collections and user data stay',
    () async {
      await store.collection('songs').put('s-1', {
        'id': 's-1',
        'title': 'Song',
      });
      await HiveService.settingsBox.put('fontScale', 1.3);
      final one = build(corpus(), seq: 1)..publish(transport);
      await updater().update();
      build(corpus(withPrayer: false), seq: 2, parent: one).publish(transport);
      await updater().update();
      expect(store.collection('prayers').keys, ['pr-1']);
      expect(effective('songs', 's-1'), {'id': 's-1', 'title': 'Song'});
      expect(HiveService.settingsBox.get('fontScale'), 1.3);
    },
  );

  test('prayer catalogue and tag revision come from one generation', () async {
    final one = build(corpus(), seq: 1, tagRevision: 4)..publish(transport);
    final catalog = await updater().prayerCatalog();
    expect(catalog.releaseSeq, 1);
    expect(catalog.manifestSha, one.manifestSha);
    expect(catalog.tagRevision, 4);
    expect(catalog.prayers.keys, unorderedEquals(['pr-1', 'pr-2']));
    expect(catalog.categories['cat-1']!['comment'], 'Каментар');
    // Offline: the pointer cannot be confirmed, no silent fallback.
    transport.files.remove('current.json');
    await expectLater(
      updater().prayerCatalog(),
      throwsA(isA<ReleaseV1Error>()),
    );
  });

  test('a late catalogue of N is never written over generation N+1', () async {
    final one = build(corpus(), seq: 1)..publish(transport);
    final shared = updater();
    final old = await shared.prayerCatalog();
    build(corpus(withPrayer: false), seq: 2, parent: one).publish(transport);
    await shared.update();
    // The Prayers refresh that started on N finishes after the install.
    await persistPublicPrayerContent(
      PrayerAccessContent(old.prayers, old.categories).publicOnly,
    );
    expect(store.activeGeneration!['releaseSeq'], 2);
    expect(store.collection('prayers').keys, ['pr-1']);
  });

  test(
    'Access Sets revocation in V1 mode: private gone, public stays',
    () async {
      build(corpus(), seq: 1, tagRevision: 1).publish(transport);
      final result = await runAccessRevocation(updater());
      expect(result['guest'], ['pr-1', 'pr-2']);
      expect(result['granted'], containsAll(['marian-one', 'pr-1', 'shared']));
      expect(result['grantedPrivate'], isTrue);
      expect(result['registeredAfter'], isFalse);
      expect(result['privateAfter'], isFalse);
      expect(result['contentAfter'], isNot(contains('marian-one')));
      expect(result['publicAfter'], ['pr-1', 'pr-2']);
      expect(result['readerAfter'], isFalse);
      expect(result['legacyProtectedReads'], 0);
      expect(result['storage'], isFalse);
      expect(
        store.collection('prayers').keys,
        unorderedEquals(['pr-1', 'pr-2']),
      );
    },
  );

  test(
    'READY generation interrupted before the overlays finishes at restart',
    () async {
      await store.commit(
        {
          'days': {
            'day-x': {
              'd': {'id': 'day-x', '_date': '01.01'},
              'h': 'h',
              'v': 1,
            },
          },
        },
        1,
        generation: {'schema': 1, 'releaseSeq': 7, 'manifestSha': 'a' * 64},
        stopAfter: ContentCommitPhase.ready,
      );
      expect(store.activeGeneration, isNull);
      expect(store.collection('days').get('day-x'), isNull);
      await store.idle();
      await Hive.close();
      await HiveService.init(path: directory.path);
      expect(store.activeGeneration!['releaseSeq'], 7);
      expect(store.collection('days').get('day-x'), isNotNull);
    },
  );

  test('staged without READY is dropped at restart', () async {
    await store.commit(
      {
        'days': {
          'day-x': {
            'd': {'id': 'day-x'},
            'h': 'h',
            'v': 1,
          },
        },
      },
      1,
      generation: {'schema': 1, 'releaseSeq': 7, 'manifestSha': 'a' * 64},
      stopAfter: ContentCommitPhase.staged,
    );
    await store.idle();
    await Hive.close();
    await HiveService.init(path: directory.path);
    expect(store.activeGeneration, isNull);
    expect(store.collection('days').get('day-x'), isNull);
  });

  test('the trusted root accepts only the V1 path on HTTPS', () {
    expect(
      trustedReleaseRoot(kReleaseV1DefaultRoot).toString(),
      kReleaseV1DefaultRoot,
    );
    for (final root in [
      'http://malitounik.by/content-release/v1/',
      'https://malitounik.by/',
      'https://user@malitounik.by/content-release/v1/',
      'https://malitounik.by/content-release/v1/?x=1',
    ]) {
      expect(() => trustedReleaseRoot(root), throwsA(isA<ReleaseV1Error>()));
    }
    expect(kReleaseV1PathPattern.hasMatch('../current.json'), isFalse);
    expect(kReleaseV1PathPattern.hasMatch('objects/${'a' * 64}.json'), isTrue);
  });
}
