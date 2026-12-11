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
import 'package:mybrev_flutter/content/release_v1/codec.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/content/release_v1/lookup.dart';
import 'package:mybrev_flutter/content/release_v1/object_cache.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';
import 'package:mybrev_flutter/content/release_v1/verifier.dart';
import 'package:mybrev_flutter/services/hive_service.dart';

typedef Records = Map<String, Map<String, Map<String, dynamic>>>;

/// Path → bytes of a pretend Hosting root; `current.json` is mutable.
class FakeTransport implements ReleaseV1Transport {
  final Map<String, Uint8List> files = {};
  final List<String> requests = [];
  final Map<String, Uint8List> corrupt = {};

  @override
  Future<Uint8List> fetch(
    String path, {
    required int maxBytes,
    bool revalidate = false,
  }) async {
    requests.add(path);
    expect(kReleaseV1PathPattern.hasMatch(path), isTrue, reason: path);
    final bytes = corrupt[path] ?? files[path];
    if (bytes == null) throw const ReleaseV1Error('transport', 'HTTP 404');
    if (bytes.length > maxBytes) {
      throw const ReleaseV1Error('limit', 'Artifact exceeds its limit');
    }
    return bytes;
  }

  int get objectRequests =>
      requests.where((path) => path.startsWith('objects/')).length;
}

class Release {
  Release(this.seq, this.manifestSha, this.pointer, this.files);
  final int seq;
  final String manifestSha;
  final Uint8List pointer;
  final Map<String, Uint8List> files;

  void publish(FakeTransport transport) {
    transport.files.addAll(files);
    transport.files['current.json'] = pointer;
  }
}

Release build(
  Records records, {
  required int seq,
  Release? parent,
  int? restores,
  int? tagRevision,
  Map<String, dynamic>? requires,
  String publishedAt = '2026-12-11T10:00:00.000Z',
}) {
  final files = <String, Uint8List>{};
  Map<String, dynamic> add(Object value) {
    final bytes = jcsBytes(value);
    final sha = sha256Hex(bytes);
    files[objectPath(sha)] = bytes;
    return {'sha256': sha, 'bytes': bytes.length};
  }

  final collections = <String, dynamic>{};
  final digests = <String, String>{};
  for (final name in kReleaseV1Collections) {
    final rows = records[name] ?? const {};
    final groups = <String, Map<String, Map<String, dynamic>>>{};
    for (final MapEntry(:key, :value) in rows.entries) {
      (groups[partitionOf(key, kReleaseV1ProfileA[name]!)] ??= {})[key] = value;
    }
    final partitions = groups.keys.toList()..sort();
    digests[name] = collectionDigest(rows);
    collections[name] = {
      'count': rows.length,
      'digest': digests[name],
      'objects': [
        for (final partition in partitions)
          {
            ...add(encodeShard(name, partition, groups[partition]!)),
            'partition': partition,
            'count': groups[partition]!.length,
          },
      ],
    };
  }
  final manifest = jcsBytes({
    'schemaVersion': 1,
    'releaseSeq': seq,
    'parent': parent == null
        ? null
        : {'releaseSeq': parent.seq, 'sha256': parent.manifestSha},
    'publishedAt': publishedAt,
    'requires':
        requires ??
        {
          'minReaderVersion': 1,
          'codecVersions': [1],
          'liturgyDataVersion': 1,
        },
    'collections': collections,
    'lookup': add(makeLookup(records)),
    'contentVersion': contentVersionOf(digests, tagRevision),
    'catalogTagRevision': ?tagRevision,
    'restoresReleaseSeq': ?restores,
  });
  final sha = sha256Hex(manifest);
  files[releasePath(seq, sha)] = manifest;
  final pointer = jcsBytes({
    'schemaVersion': 1,
    'releaseSeq': seq,
    'manifest': {'sha256': sha, 'bytes': manifest.length},
  });
  return Release(seq, sha, pointer, files);
}

Records corpus({String antiphon = 'Ant. 1', bool withPrayer = true}) => {
  'days': {
    for (var i = 1; i <= 20; i++)
      'day-$i': {
        'id': 'day-$i',
        '_date': '${i.toString().padLeft(2, '0')}.12',
        'laudesAnt1': i == 3 ? antiphon : 'Ant. ${'Хвала Богу. ' * 4}$i',
      },
    'office-for-dead': {'id': 'office-for-dead', 'title': 'За памерлых'},
  },
  'readings': {
    'r-1': {
      'id': 'r-1',
      '_date': '25.12',
      '_dayIds': ['day-1'],
      'title': 'Слова Божага ${'ў' * 40}',
    },
  },
  'liturgicalProperTexts': {
    'p-1': {
      'id': 'p-1',
      '_date': '08.12',
      '_schema': 2,
      '_celebrationId': 'cel-1',
    },
  },
  'liturgicalTemplates': {
    't-1': {'id': 't-1', '_kind': 'common', 'title': 'Template'},
  },
  'invitatoriums': {
    'i-1': {'id': 'i-1', 'invitatoriumAnt': 'Invitatory'},
  },
  'completoriums': {
    'c-1': {'id': 'c-1', '_periodType': 'any', 'compAnt1': 'Compline'},
  },
  'liturgicalCalendarMeta': {
    'current': {'id': 'current', 'schemaVersion': 1, 'revision': 2},
  },
  'liturgicalCelebrations': {
    'cel-1': {
      'id': 'cel-1',
      'rank': 'feast',
      'scope': 'universal',
      'title': 'Свята',
      'dateRule': {'type': 'fixed', 'month': 12, 'day': 8},
    },
  },
  'liturgicalDioceseOverrides': {},
  'liturgicalYearOverrides': {},
  'liturgicalOrdoNotes': {
    'n-1': {
      'id': 'n-1',
      'title': 'Note',
      'selector': {'date': '08.12'},
      'scope': {'level': 'universal'},
    },
  },
  'prayers': {
    'pr-1': {
      'id': 'pr-1',
      'title': 'Ойча наш',
      'categoryIds': ['cat-1'],
    },
    if (withPrayer)
      'pr-2': {
        'id': 'pr-2',
        'title': 'Багародзіца',
        'categoryIds': ['cat-1'],
      },
  },
  'prayerCategories': {
    'cat-1': {'id': 'cat-1', 'name': 'Асноўныя', 'comment': 'Каментар'},
  },
};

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
