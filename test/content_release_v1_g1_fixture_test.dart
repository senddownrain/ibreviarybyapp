// Shared G1 fixture, exercised through the production VM HTTP transport
// and updater against loopback with an isolated Hive store.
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
import 'package:mybrev_flutter/ordo/readings_runtime.dart';
import 'package:mybrev_flutter/services/days_index.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';

import 'support/release_v1_fixture_server.dart';

const _root = 'test/fixtures/content_release_v1/g1';

String? aliasFailure(Uint8List bytes, Map expected) {
  if (bytes.isEmpty || bytes.last != 0x0a) return 'alias-bytes';
  try {
    parseCanonical(Uint8List.sublistView(bytes, 0, bytes.length - 1));
  } on ReleaseV1Error {
    return 'alias-bytes';
  }
  return bytes.length == expected['bytes'] &&
          sha256Hex(bytes) == expected['sha256']
      ? null
      : 'alias-projection';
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

  Future<FixtureServer> serve(List<String> hosting, String pointer) async {
    final fixture = FixtureServer(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      hosting,
      pointer,
    );
    addTearDown(() async {
      await fixture.server.close(force: true);
      expect(fixture.badRequests, isEmpty);
    });
    return fixture;
  }

  ContentReleaseV1Updater updater(
    FixtureServer fixture, {
    ReleaseV1ObjectCache? cache,
  }) {
    final transport = fixture.transport();
    addTearDown(transport.close);
    return ContentReleaseV1Updater(
      transport: transport,
      cache: cache ?? MemoryReleaseV1ObjectCache(),
    );
  }

  test('immutable import: 371 checksums and 54 overlays', () {
    final sums = File('$_root/SHA256SUMS');
    expect(
      sha256Hex(sums.readAsBytesSync()),
      '485b13c2008668f66fbdd7d570cdd5cc2d694349706fc1cfc4b0069970f1e5fd',
    );
    final lines = sums.readAsLinesSync();
    expect(lines, hasLength(371));
    for (final line in lines) {
      final match = RegExp(r'^([0-9a-f]{64})  (.+)$').firstMatch(line)!;
      final path = match[2]!;
      expect(
        sha256Hex(File('$_root/$path').readAsBytesSync()),
        match[1],
        reason: path,
      );
    }
    expect(_overlayIndex(), hasLength(54));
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
      final server = await serve(['$_root/$chain/hosting'], _state(chain, 1));
      final client = updater(server);
      final downloaded = <int>[];
      for (final seq in [1, 2, 3]) {
        server.pointer = _state(chain, seq);
        final result = await client.update();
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
      final catalog = await client.prayerCatalog();
      final records = _json('$chain/expected/3.records.json');
      expect(
        catalog.prayers.keys.toSet(),
        (records['prayers'] as Map? ?? {}).keys.toSet(),
      );
    });
  }

  for (final item in _overlayIndex()) {
    final id = item['id'] as String;
    test('overlay $id → ${item['client']}', () async {
      final cases = _json('negative/$id/case.json');
      final base = cases['base'] as String;
      final hosting = '$_root/synthetic-c12a/hosting';
      final head = cases['head'] as Map?;
      final expected = cases['expect'] as Map;
      expect(item['client'], expected['client']);
      String? headSha;
      if (head != null) {
        final seq = head['releaseSeq'] as int;
        final baseline = await serve([hosting], _state('synthetic-c12a', seq));
        final installed = await updater(baseline).update();
        expect(installed.status, ReleaseV1Status.installed);
        headSha = store.activeGeneration!['manifestSha'] as String;
        expect(headSha, head['sha256']);
      }
      final server = await serve(
        ['$_root/negative/$id/hosting', hosting],
        cases['pointerOverride'] == true
            ? '$_root/negative/$id/content-release/v1/current.json'
            : '$_root/$base/content-release/v1/current.json',
      );
      server.removed.addAll((cases['removed'] as List).cast<String>());
      final run = updater(server).update();
      if (cases['aliasOverride'] == true) {
        // G7 owns Hosting alias parity. Flutter's catalogue comes from the
        // generation; check the shared alias vectors separately and prove
        // that this runtime does not request either alias.
        const alias = 'content-release/v1/public-prayers-v1.json';
        final seq = int.parse(base.split('/').last);
        final receipt =
            _json('synthetic-c12a/expected/$seq.json')['alias'] as Map;
        expect(
          aliasFailure(File('$_root/$base/$alias').readAsBytesSync(), receipt),
          isNull,
        );
        expect(
          aliasFailure(
            File('$_root/negative/$id/$alias').readAsBytesSync(),
            receipt,
          ),
          expected['reason'],
        );
        expect((await run).status, ReleaseV1Status.installed);
        expect(
          server.requests.where(
            (path) => path.endsWith('public-prayers-v1.json'),
          ),
          isEmpty,
        );
        return;
      }
      switch (expected['client']) {
        case 'reject':
          await expectLater(
            run,
            throwsA(
              isA<ReleaseV1Error>().having(
                (error) => error.code,
                'code',
                id.startsWith('period-day-') ? 'selector' : isNotEmpty,
              ),
            ),
          );
        case 'keep-previous':
          expect((await run).status, ReleaseV1Status.appReleaseRequired);
          expect(server.objects, 0);
        case 'ignore':
          expect((await run).status, ReleaseV1Status.stale);
        case 'accept':
          expect((await run).status, ReleaseV1Status.installed);
          return;
        default:
          fail('Unknown expectation ${expected['client']}');
      }
      if (expected['fetchObjects'] == false) expect(server.objects, 0);
      expect(store.activeGeneration?['manifestSha'], headSha);
    });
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
      final baseline = await serve([hosting], _state('synthetic-c12a', 1));
      await updater(baseline, cache: cache).update();
      final removed = (cases['removed'] as List).cast<String>();
      final candidate = await serve([
        '$_root/negative/lookup-missing/hosting',
        hosting,
      ], '$_root/${cases['base']}/content-release/v1/current.json');
      candidate.removed.addAll(removed);
      final result = await updater(candidate, cache: cache).update();
      expect(result.status, ReleaseV1Status.installed);
      expect(store.activeGeneration!['releaseSeq'], 2);
      expect(removed, isNotEmpty);
      for (final path in removed) {
        expect(candidate.requests, isNot(contains('/$path')));
      }
    },
  );

  test('HTTP faults preserve the active generation', () async {
    const chain = 'coverage-v1/profile-a';
    final server = await serve(['$_root/$chain/hosting'], _state(chain, 1));
    final client = updater(server);
    await client.update();
    final expected = store.activeGeneration;
    server.pointer = _state(chain, 2);
    for (final (fault, code) in [
      ('redirect', 'transport'),
      ('html', 'transport'),
      ('oversize', 'limit'),
      ('truncate', 'bytes'),
    ]) {
      server.fault = fault;
      await expectLater(
        client.update(),
        throwsA(
          isA<ReleaseV1Error>().having((error) => error.code, 'code', code),
        ),
      );
      expect(store.activeGeneration, expected);
    }
    expect(server.requests, isNot(contains('${fixtureBasePath}redirected')));
    server.fault = null;
    expect((await client.update()).status, ReleaseV1Status.installed);
  });

  test('positive-v1: installs with every record and lookup answer', () async {
    final cache = MemoryReleaseV1ObjectCache();
    final server = await serve([
      '$_root/positive-v1/hosting',
    ], _state('positive-v1', 1));
    final result = await updater(server, cache: cache).update();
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
    expect(queries, hasLength(20));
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
        'readings/dayId' => {
          for (final doc in executeReadingQuery(
            ReadingQuery('_dayId', '${key[0]}'),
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

    final flat = executeReadingQuery(
      const ReadingQuery('period', ('advent', 2, 4)),
    ).single;
    expect(flat.reading1?.text, isNotEmpty);
    expect(flat.reading1?.title, isNull);
    expect(flat.reading1?.bible, isNull);
    expect(flat.reading1?.comment, isNull);
    expect(flat.alleluia?.text, isNull);
    expect(flat.alleluia?.verse, isNotEmpty);

    final structured = executeReadingQuery(
      const ReadingQuery('_date', '10.12'),
    ).single.massReadings!.sets.single.sections.first;
    expect(structured.text, isNotEmpty);
    expect(structured.bible, isNull);
    expect(structured.alternatives.single.title, isNull);
    expect(structured.alternatives.single.text, isNotEmpty);
  });
}

Iterable<Map<String, dynamic>> _overlayIndex() =>
    (jsonDecode(File('$_root/negative/INDEX.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
