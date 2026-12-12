// Wave 2 decision 5: the original period forms ('2' and 2, week null and 0)
// stay as published. Goldens compare the Dart indexes with the release
// lookup of the shared G1 fixture over a liturgical year × 4 dioceses; forms
// the Dart coercion would merge differently from the Web are rejected.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/engine_keys.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/content/release_v1/object_cache.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/ordo/readings_runtime.dart';
import 'package:mybrev_flutter/ordo/runtime.dart';
import 'package:mybrev_flutter/services/days_index.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';
import 'package:mybrev_flutter/utils/readings_index.dart';

import 'support/release_v1_builder.dart';

const _g1 = 'test/fixtures/content_release_v1/g1-136eac8c';
const _root = '$_g1/coverage-v1/profile-a';
const _dioceses = ['minsk-mohilev', 'pinsk', 'grodno', 'vitebsk'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late FakeTransport transport;
  final store = ContentStore.instance;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('period-keys-');
    await HiveService.init(path: directory.path);
    store.releaseV1Mode = true;
    transport = FakeTransport();
  });
  tearDown(() async {
    await store.idle();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  ContentReleaseV1Updater updater() => ContentReleaseV1Updater(
    transport: transport,
    cache: MemoryReleaseV1ObjectCache(),
  );

  Map<String, Set<String>> installedLookup(Map expected) => {
    for (final entry in expected['lookupEntries'] as List)
      jcsEncode((entry as List)[0]): {...(entry[1] as List).cast<String>()},
  };

  void serve(String root) {
    const base = 'content-release/v1';
    for (final file in Directory(
      '$root/hosting/$base',
    ).listSync(recursive: true).whereType<File>()) {
      transport.files[file.path.split('$base/').last] = file.readAsBytesSync();
    }
    transport.files['current.json'] = File(
      '$root/states/1/$base/current.json',
    ).readAsBytesSync();
  }

  Future<Map<String, Set<String>>> installG1() async {
    serve(_root);
    await updater().update();
    return installedLookup(
      jsonDecode(File('$_root/expected/1.json').readAsStringSync()) as Map,
    );
  }

  test('every G1 selector finds the same documents in the index', () async {
    final lookup = await installG1();
    var strings = 0, numbers = 0, nulls = 0;
    for (final MapEntry(:key, value: ids) in lookup.entries) {
      final selector = jsonDecode(key) as List;
      final kind = '${selector[0]}/${selector[1]}';
      final Set<String> found;
      switch (kind) {
        case 'days/period':
          selector[3] is String ? strings++ : numbers++;
          found = {
            ?DaysIndex.idByPeriod(
              selector[2] as String,
              int.parse('${selector[3]}'),
              int.parse('${selector[4]}'),
            ),
          };
        case 'days/date':
          found = DaysIndex.idsByDate([selector[2] as String]).toSet();
        case 'days/feast':
          found = DaysIndex.idsByFeast([selector[2] as String]).toSet();
        case 'readings/period':
          if (selector[3] == null) nulls++;
          found = ReadingsIndex.lookupByPeriod(
            selector[2] as String,
            (selector[3] as int?) ?? 0,
            selector[4] as int,
          ).toSet();
        case 'readings/date':
          found = ReadingsIndex.lookupByDate(selector[2] as String).toSet();
        case 'readings/feast':
          found = ReadingsIndex.lookupByFeast(selector[2] as String).toSet();
        case 'readings/dayId':
          found = ReadingsIndex.lookupByDayId(selector[2] as String).toSet();
        default:
          continue;
      }
      expect(found, ids, reason: key);
    }
    expect([strings, numbers, nulls], [1, 4, 2]);
  });

  test(
    'a year × 4 dioceses: engine queries equal the release lookup',
    () async {
      final lookup = await installG1();
      Set<String> of(List<Object?> selector) =>
          lookup[jcsEncode(selector)] ?? const {};
      final hit = <String>{};
      var checked = 0;
      for (final diocese in _dioceses) {
        for (
          var date = DateTime(2026, 11, 29);
          date.isBefore(DateTime(2027, 11, 28));
          date = DateTime(date.year, date.month, date.day + 1)
        ) {
          final day = OrdoRuntime.engine.resolve(date, diocese: diocese);
          final ref = day.season;
          // Web: the union of the string and the numeric query.
          final wanted = {
            ...of([
              'days',
              'period',
              ref.period,
              ref.periodWeek,
              ref.dayOfWeek,
            ]),
            ...of([
              'days',
              'period',
              ref.period,
              '${ref.periodWeek}',
              '${ref.dayOfWeek}',
            ]),
          };
          final found = {
            ?DaysIndex.idByPeriod(ref.period, ref.periodWeek, ref.dayOfWeek),
          };
          expect(found, wanted, reason: '$diocese $date');
          for (final query in readingQueriesOfPlan(day.readingsPlan)) {
            if (query.field != 'period') continue;
            final (type, week, weekday) = query.value as (String, int?, int);
            // Week 0 is always asked as [0, null] (both engines).
            final ids = {
              if (week == null || week == 0) ...[
                ...of(['readings', 'period', type, 0, weekday]),
                ...of(['readings', 'period', type, null, weekday]),
              ] else
                ...of(['readings', 'period', type, week, weekday]),
            };
            expect(
              {for (final doc in executeReadingQuery(query)) doc.id},
              ids,
              reason: '$diocese $date $query',
            );
            hit.addAll(ids);
          }
          hit.addAll(found);
          checked++;
        }
      }
      expect(checked, 4 * 364);
      expect(
        hit,
        containsAll([
          'advent-w2-d5-legacy', // '2'/'5'
          'advent-w2-d4', // 2/4
          'lent-w0-d4', // week 0
          'r-lent-w0-d4', // week null
        ]),
      );
      // The synthetic fixture keys Palm Sunday holyweek/null/1; the engine
      // (like the Web) asks holyweek/1/1, so no null/0 rule may surface it.
      expect(hit, isNot(contains('r-palm-sunday')));
    },
  );

  test('the string and the number form reach the Hours, 4 dioceses', () async {
    await installG1();
    for (final diocese in _dioceses) {
      for (final (date, id) in [
        (DateTime(2026, 12, 9), 'advent-w2-d4'),
        (DateTime(2026, 12, 10), 'advent-w2-d5-legacy'),
        (DateTime(2027, 2, 10), 'lent-w0-d4'),
      ]) {
        final content = LiturgicalContentService().contentForDate(
          date,
          diocese: diocese,
        );
        expect(content.itemsDays.keys, contains(id), reason: diocese);
      }
    }
    // Nothing was normalized on the way to the device.
    final legacy = store.collection('days').get('advent-w2-d5-legacy') as Map;
    expect(legacy['_periodWeekNumber'], '2');
    final ash = store.collection('readings').get('r-lent-w0-d4') as Map;
    expect(ash.containsKey('_periodWeekNumber'), isTrue);
    expect(ash['_periodWeekNumber'], isNull);
  });

  group('conflicts fail closed with a diagnosis', () {
    Map<String, dynamic> period(String id, Object? week, Object? day) => {
      'id': id,
      '_periodType': 'advent',
      '_periodWeekNumber': week,
      '_dayOfWeek': day,
    };

    test('proven forms are accepted', () {
      expect(
        periodKeyConflicts({
          'days': {
            'a': period('a', 2, 4),
            'b': period('b', '2', '5'),
            // A feast document is never a period day in DaysIndex.
            'f': {...period('f', '2', '4'), '_feast': 'feast-x'},
          },
          'readings': {
            'r0': period('r0', 0, 4),
            'rn': period('rn', null, 4),
            'absent': {'id': 'absent', '_periodType': 'advent'},
          },
        }),
        isEmpty,
      );
    });

    test("'2' and 2 for one day, mixed types, string readings", () {
      final conflicts = periodKeyConflicts({
        'days': {
          'a': period('a', 2, 4),
          'b': period('b', '2', '4'),
          'c': period('c', 3, '1'),
        },
        'readings': {'r': period('r', '2', 4)},
      });
      expect(conflicts, hasLength(3));
      expect(
        conflicts.join('\n'),
        contains("a (advent|2|4), b (advent|'2'|'4')"),
      );
      expect(conflicts.join('\n'), contains('days/c'));
      expect(conflicts.join('\n'), contains('readings/r'));
    });

    test('the shared C1.2a chain is rejected, nothing is stored', () async {
      serve('$_g1/synthetic-c12a');
      await expectLater(
        updater().update(),
        throwsA(
          isA<ReleaseV1Error>()
              .having((e) => e.code, 'code', 'selector')
              .having((e) => e.message, 'message', contains('fixture-string')),
        ),
      );
      expect(store.activeGeneration, isNull);
      expect(store.collection('days').keys, isEmpty);
    });

    test('the updater keeps the previous generation', () async {
      final one = build(corpus(), seq: 1)..publish(transport);
      await updater().update();
      final bad = corpus();
      bad['days']!['a'] = period('a', 2, 4);
      bad['days']!['b'] = period('b', '2', '4');
      build(bad, seq: 2, parent: one).publish(transport);
      await expectLater(
        updater().update(),
        throwsA(
          isA<ReleaseV1Error>()
              .having((e) => e.code, 'code', 'selector')
              .having((e) => e.message, 'message', contains('a (advent|2|4)')),
        ),
      );
      expect(store.activeGeneration!['releaseSeq'], 1);
      expect(store.collection('days').get('a'), isNull);
    });
  });
}
