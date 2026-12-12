// The shared G1 wire fixture (senddownrain/mybrev@44034a2a, the same SHA
// as Web C4): exact bytes of the C1.2a Publisher chain N → N+1 → N+2, the
// V1 coverage chain (profile A) and the 51 negative overlays, installed
// through the real updater into a temporary Hive store.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/content/release_v1/object_cache.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';
import 'package:mybrev_flutter/ordo/readings_runtime.dart';
import 'package:mybrev_flutter/services/days_index.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';

const _root = 'test/fixtures/content_release_v1/g1';

/// The Flutter client does not read the legacy alias (a Web/old-client
/// artifact); these overlays only change the alias.
const _aliasOnly = {'alias-no-lf', 'alias-crlf', 'alias-diverges'};

/// The C1.2a chain publishes `'2'/'3'` and `2/3` for one period day. The
/// Web would show the string document, the Dart index the numeric one, so
/// the app rejects it (see the period keys test). The vectors here check
/// the WIRE contract and run without that engine guard.
void _wireOnly(Map<String, Map<String, Map<String, dynamic>>> records) {}

/// A Hosting root: `hosting/` (+ overlay) and the pointer of one state.
class DirectoryTransport implements ReleaseV1Transport {
  DirectoryTransport(this.hosting, this.pointer);
  final List<String> hosting;
  String pointer;
  final Set<String> removed = {};
  final List<String> requests = [];

  @override
  Future<Uint8List> fetch(
    String path, {
    required int maxBytes,
    bool revalidate = false,
  }) async {
    requests.add(path);
    final File file;
    if (path == 'current.json') {
      file = File(pointer);
    } else {
      if (removed.contains('content-release/v1/$path')) {
        throw const ReleaseV1Error('transport', 'HTTP 404');
      }
      file = hosting
          .map((dir) => File('$dir/content-release/v1/$path'))
          .firstWhere(
            (candidate) => candidate.existsSync(),
            orElse: () => throw const ReleaseV1Error('transport', 'HTTP 404'),
          );
    }
    final bytes = file.readAsBytesSync();
    if (bytes.length > maxBytes) {
      throw const ReleaseV1Error('limit', 'Artifact exceeds its limit');
    }
    return bytes;
  }

  int get objects => requests.where((p) => p.startsWith('objects/')).length;
}

Map<String, dynamic> _json(String path) =>
    jsonDecode(File('$_root/$path').readAsStringSync()) as Map<String, dynamic>;

String _state(String chain, int seq) =>
    '$_root/$chain/states/$seq/content-release/v1/current.json';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final store = ContentStore.instance;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('g1-fixture-');
    await HiveService.init(path: directory.path);
    store.releaseV1Mode = true;
  });
  tearDown(() async {
    await store.idle();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  void expectRecords(String chain, int seq) {
    final expected = _json('$chain/expected/$seq.records.json');
    for (final MapEntry(key: name, value: rows) in expected.entries) {
      final collection = store.collection(name);
      expect(
        collection.keys.toSet(),
        (rows as Map).keys.toSet(),
        reason: '$chain $seq $name',
      );
      for (final MapEntry(key: id, value: row) in rows.entries) {
        expect(
          Map<String, dynamic>.from(collection.get(id) as Map),
          row,
          reason: '$chain $seq $name/$id',
        );
      }
    }
  }

  for (final chain in ['synthetic-c12a', 'coverage-v1/profile-a']) {
    test('$chain: N → N+1 → N+2 equals the expected records', () async {
      final fixture = _json('FIXTURE.json');
      expect(fixture['partitionProfile'] ?? 'A', 'A');
      final transport = DirectoryTransport([
        '$_root/$chain/hosting',
      ], _state(chain, 1));
      final updater = ContentReleaseV1Updater(
        transport: transport,
        cache: MemoryReleaseV1ObjectCache(),
        checkPeriodKeys: _wireOnly,
      );
      final downloaded = <int>[];
      for (final seq in [1, 2, 3]) {
        transport.pointer = _state(chain, seq);
        final result = await updater.update();
        expect(result.status, ReleaseV1Status.installed, reason: '$seq');
        downloaded.add(result.downloaded);
        final expected = _json('$chain/expected/$seq.json');
        expect(store.activeGeneration!['releaseSeq'], seq);
        expect(
          store.activeGeneration!['manifestSha'],
          expected['manifest']['sha256'],
        );
        expect(
          store.activeGeneration!['contentVersion'],
          expected['contentVersion'],
        );
        expectRecords(chain, seq);
      }
      // N+2 restores the objects of N: all reused from the verified cache.
      expect(downloaded.last, 0);
      expect(downloaded[1], lessThan(downloaded[0]));
      // The catalogue of the active generation matches the records.
      final catalog = await updater.prayerCatalog();
      final records = _json('$chain/expected/3.records.json');
      expect(
        catalog.prayers.keys.toSet(),
        (records['prayers'] as Map? ?? {}).keys.toSet(),
      );
    });
  }

  final index =
      (jsonDecode(File('$_root/negative/INDEX.json').readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>();
  for (final item in index) {
    final id = item['id'] as String;
    test(
      'negative $id → ${item['client']}',
      skip: _aliasOnly.contains(id) ? 'Flutter does not read the alias' : null,
      () async {
        final cases = _json('negative/$id/case.json');
        final base = cases['base'] as String;
        final hosting = '$_root/synthetic-c12a/hosting';
        final head = cases['head'] as Map?;
        ContentReleaseV1Updater updater(DirectoryTransport transport) =>
            ContentReleaseV1Updater(
              transport: transport,
              cache: MemoryReleaseV1ObjectCache(),
              checkPeriodKeys: _wireOnly,
            );
        String? headSha;
        if (head != null) {
          final seq = head['releaseSeq'] as int;
          final installed = await updater(
            DirectoryTransport([hosting], _state('synthetic-c12a', seq)),
          ).update();
          expect(installed.status, ReleaseV1Status.installed);
          headSha = store.activeGeneration!['manifestSha'] as String;
          expect(headSha, head['sha256']);
        }
        final transport = DirectoryTransport(
          ['$_root/negative/$id/hosting', hosting],
          cases['pointerOverride'] == true
              ? '$_root/negative/$id/content-release/v1/current.json'
              : '$_root/$base/content-release/v1/current.json',
        )..removed.addAll((cases['removed'] as List).cast<String>());
        final run = updater(transport).update();
        final expected = cases['expect'] as Map;
        expect(item['client'], expected['client']);
        switch (expected['client']) {
          case 'reject':
            await expectLater(run, throwsA(isA<ReleaseV1Error>()));
          case 'keep-previous':
            expect((await run).status, ReleaseV1Status.appReleaseRequired);
            expect(transport.objects, 0);
          case 'ignore':
            expect((await run).status, ReleaseV1Status.stale);
          case 'accept':
            expect((await run).status, ReleaseV1Status.installed);
            return;
          default:
            fail('Unknown expectation ${expected['client']}');
        }
        if (expected['fetchObjects'] == false) expect(transport.objects, 0);
        expect(store.activeGeneration?['manifestSha'], headSha);
      },
    );
  }

  test(
    'lookup-missing with the verified objects of N stored → accept',
    () async {
      final cases = _json('negative/lookup-missing/case.json');
      expect((cases['expect'] as Map)['byStoredObjects'], {
        'none': 'reject', // the vector above
        'release-1': 'accept',
      });
      const hosting = '$_root/synthetic-c12a/hosting';
      final cache = MemoryReleaseV1ObjectCache();
      ContentReleaseV1Updater updater(ReleaseV1Transport transport) =>
          ContentReleaseV1Updater(
            transport: transport,
            cache: cache,
            checkPeriodKeys: _wireOnly,
          );
      await updater(
        DirectoryTransport([hosting], _state('synthetic-c12a', 1)),
      ).update();
      final removed = (cases['removed'] as List).cast<String>();
      final transport = DirectoryTransport(
        ['$_root/negative/lookup-missing/hosting', hosting],
        '$_root/${cases['base']}/content-release/v1/current.json',
      )..removed.addAll(removed);
      final result = await updater(transport).update();
      expect(result.status, ReleaseV1Status.installed);
      expect(store.activeGeneration!['releaseSeq'], 2);
      expect(removed, isNotEmpty);
      for (final path in removed) {
        expect(
          transport.requests,
          isNot(contains(path.replaceFirst('content-release/v1/', ''))),
        );
      }
    },
  );

  test('positive-v1: installs with every record and lookup answer', () async {
    final cache = MemoryReleaseV1ObjectCache();
    // The production guard stays on.
    final result = await ContentReleaseV1Updater(
      transport: DirectoryTransport([
        '$_root/positive-v1/hosting',
      ], _state('positive-v1', 1)),
      cache: cache,
    ).update();
    expect(result.status, ReleaseV1Status.installed);
    final expected = _json('positive-v1/expected/1.json');
    expect(
      store.activeGeneration!['manifestSha'],
      expected['manifest']['sha256'],
    );
    expect(
      store.activeGeneration!['contentVersion'],
      expected['contentVersion'],
    );
    expectRecords('positive-v1', 1);
    bool has(String path) {
      final [name, id] = path.split('/');
      return store.collection(name).get(id) != null;
    }

    final retired = (expected['retired'] as List).cast<String>();
    expect(retired, hasLength(5));
    expect(retired.every(has), isTrue, reason: 'readable by ID');
    expect((expected['absent'] as List).cast<String>().any(has), isFalse);

    // The verified lookup object answers every query exactly.
    final lookup =
        parseCanonical((await cache.get(expected['lookup']['sha256']))!)!
            as Map;
    expect(lookup['entries'], expected['lookupEntries']);
    final answers = {
      for (final entry in lookup['entries'] as List)
        jcsEncode((entry as List)[0]): entry[1],
    };
    final queries = (expected['lookupQueries'] as List).cast<Map>();
    expect(queries, hasLength(14));
    for (final query in queries) {
      expect(
        answers[jcsEncode(query['selector'])] ?? const [],
        query['ids'],
        reason: '${query['selector']}',
      );
    }

    // The app's own indexes: one key per period day whatever the JSON type,
    // so compare the union of the typed queries (as the Web does).
    final wanted = <String, Set<String>>{};
    final found = <String, Set<String>>{};
    for (final query in queries) {
      final [name, kind, ...key] = query['selector'] as List;
      final id = '$name $kind ${key.map((v) => v ?? 0).join('|')}';
      (wanted[id] ??= {}).addAll((query['ids'] as List).cast<String>());
      int number(Object? value) => int.parse('${value ?? 0}');
      found[id] = switch ('$name/$kind') {
        'days/date' => DaysIndex.idsByDate(['${key[0]}']).toSet(),
        'days/feast' => DaysIndex.idsByFeast(['${key[0]}']).toSet(),
        'days/period' => {
          ?DaysIndex.idByPeriod('${key[0]}', number(key[1]), number(key[2])),
        },
        'liturgicalProperTexts/date' => ProperTextsIndex.idsByDate([
          '${key[0]}',
        ]).toSet(),
        'readings/date' => {
          for (final doc in executeReadingQuery(
            ReadingQuery('_date', '${key[0]}'),
          ))
            doc.id,
        },
        'readings/period' => {
          for (final doc in executeReadingQuery(
            ReadingQuery('period', (
              '${key[0]}',
              number(key[1]),
              number(key[2]),
            )),
          ))
            doc.id,
        },
        final other => fail('Unknown query $other'),
      };
    }
    expect(found, wanted);
  });
}
