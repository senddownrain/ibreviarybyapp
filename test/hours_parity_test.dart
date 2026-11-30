// Web ↔ Flutter parity of the Hours: the same legal Office cards, the same
// assemblies («З дня» / Commons), the same Proper source and the same
// Office text (hash) as the web pipeline on the same snapshot, 2025–2035 ×
// 4 dioceses (fixture: mybrev `npm run ordo:flutter-fixture`).
//
// HOURS_PARITY_REPORT=1 also writes reports/flutter-hours-parity.json.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/constants/liturgical.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/models/day.dart';
import 'package:mybrev_flutter/ordo/dates.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';
import 'package:mybrev_flutter/utils/office_assembly.dart';

import 'support/ordo_fixture.dart';

/// Office text of an assembled document (mybrev `officeHash`).
String officeHash(LiturgicalDay day) {
  final fields = <String, dynamic>{};
  for (final field in [
    ...kOfficeFieldSlots.keys,
    ...kFirstVesperFields,
    'officeOfReadingsTeDeum',
  ]) {
    final value = day.data[field];
    if (value == null || value == '') continue;
    fields[field] = value;
  }
  return sha256
      .convert(utf8.encode(canonicalJson(fields)))
      .toString()
      .substring(0, 16);
}

/// Accepted differences (`test/parity/known_differences.json`).
List<Map<String, dynamic>> knownHoursDifferences() =>
    ((jsonDecode(File('test/parity/known_differences.json').readAsStringSync())
                as Map<String, dynamic>)['hours']
            as List)
        .cast<Map<String, dynamic>>();

String sourceName(LiturgicalOptionSource source) => switch (source) {
  LiturgicalOptionSource.period => 'period',
  LiturgicalOptionSource.dynamic => 'dynamic',
  LiturgicalOptionSource.fixed => 'fixed',
  LiturgicalOptionSource.officeForDead => 'office-for-dead',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('hours-parity-');
    await HiveService.init(path: directory.path, loadBundle: true);
    await ContentStore.instance.ensureLoaded(kContentCollections);
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test(
    'Hours cards and assemblies equal the web, 2025–2035 × 4 dioceses',
    () {
      final fixture = ordoParityFixture();
      final days = (fixture['days'] as Map).cast<String, dynamic>();
      final service = LiturgicalContentService();
      final known = knownHoursDifferences();
      final seen = {for (final item in known) item['id'] as String: 0};
      Map<String, dynamic>? knownText(String templateId) => known
          .where(
            (item) =>
                item['kind'] == 'text' &&
                (item['templateId'] == templateId ||
                    (item['templateIds'] as List?)?.contains(templateId) ==
                        true),
          )
          .firstOrNull;
      final structure = <String>[];
      final text = <String>[];
      var compared = 0;
      var templatesCompared = 0;
      final properSources = <String, int>{};
      for (final MapEntry(key: diocese, value: list) in days.entries) {
        for (final record in (list as List).cast<Map<String, dynamic>>()) {
          final expected = (record['hours'] as List?)
              ?.cast<Map<String, dynamic>>();
          if (expected == null) continue;
          final date = dateOfIso(record['date'] as String);
          final content = service.contentForDate(date, diocese: diocese);
          compared++;
          if (Platform.environment['HOURS_PARITY_REPORT'] == '1' &&
              '${record['date']}'.endsWith('-12-31')) {
            stdout.writeln(
              'Hours parity: $diocese ${record['date']} ($compared dates)',
            );
          }
          final actual = content.options;
          String shape(Map<String, dynamic> item) => jsonEncode({
            'key': item['key'],
            'optionId': item['optionId'],
            'source': item['source'],
            'properSource': item['properSource'],
            'missingProper': item['missingProper'] ?? false,
            'templates': [
              for (final t in (item['templates'] as List).cast<Map>())
                [t['id'], t['label'], t['choice'], t['integrity']],
            ],
          });
          String shapeOf(DayOption option) => shape({
            'key': option.key,
            'optionId': option.ordo?.optionId ?? 'office-for-dead',
            'source': sourceName(option.source),
            'properSource': option.properSource,
            'missingProper': option.missingProper,
            'templates': [
              for (final t in option.templates)
                {
                  'id': t.id,
                  'label': t.label,
                  'choice': t.choice,
                  'integrity': (t.day.data['_integrityErrors'] as List?)
                      ?.map((e) => (e as Map)['field'])
                      .toList(),
                },
            ],
          });
          // A known difference leaves the comparison only when it is really
          // there, and is counted (test/parity/known_differences.json).
          final skipped = <String>{};
          for (final item in known.where((k) => k['kind'] == 'option')) {
            final optionId = item['optionId'] as String;
            final web = expected
                .where((o) => o['optionId'] == optionId)
                .map(shape)
                .join();
            final app = actual
                .where((o) => o.ordo?.optionId == optionId)
                .map(shapeOf)
                .join();
            if (web == app) continue;
            skipped.add(optionId);
            seen[item['id'] as String] = seen[item['id'] as String]! + 1;
          }
          final wantOptions = [
            for (final o in expected)
              if (!skipped.contains(o['optionId'])) o,
          ];
          final gotOptions = [
            for (final o in actual)
              if (!skipped.contains(o.ordo?.optionId)) o,
          ];
          final want = wantOptions.map(shape).toList();
          final got = gotOptions.map(shapeOf).toList();
          for (final option in actual) {
            final source = option.properSource ?? '-';
            properSources[source] = (properSources[source] ?? 0) + 1;
          }
          if (jsonEncode(want) != jsonEncode(got)) {
            structure.add(
              '${record['date']} $diocese\n  web:     $want\n  flutter: $got',
            );
            continue;
          }
          for (var i = 0; i < gotOptions.length; i++) {
            final wantTemplates = (wantOptions[i]['templates'] as List)
                .cast<Map>();
            for (var j = 0; j < gotOptions[i].templates.length; j++) {
              templatesCompared++;
              final hash = officeHash(gotOptions[i].templates[j].day);
              if (hash != wantTemplates[j]['hash']) {
                final accepted = knownText(gotOptions[i].templates[j].id);
                if (accepted != null) {
                  final id = accepted['id'] as String;
                  seen[id] = seen[id]! + 1;
                  continue;
                }
                text.add(
                  '${record['date']} $diocese ${gotOptions[i].templates[j].id}',
                );
              }
            }
          }
        }
      }
      if (Platform.environment['HOURS_PARITY_REPORT'] == '1') {
        File('reports/flutter-hours-parity.json').writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert({
            'heads': {'web': Platform.environment['WEB_HEAD'], 'flutter': Platform.environment['FLUTTER_HEAD'], 'flutterSdk': '3.41.4'},
            'fixtureSnapshot': fixture['snapshot'],
            'bundleContentVersion': (jsonDecode(File('assets/content/manifest.json').readAsStringSync()) as Map)['contentVersion'],
            'daysCompared': compared,
            'assembliesCompared': templatesCompared,
            'structureMismatches': structure.length,
            'mismatchesByDioceseYear': {
              for (final diocese in (fixture['dioceses'] as List).cast<String>()) diocese: {
                  for (var year = 2025; year <= 2035; year++) '$year': {'structure': structure.where((m) => m.startsWith('$year-') && m.split('\n').first.contains(diocese)).length, 'text': text.where((m) => m.startsWith('$year-') && m.split('\n').first.contains(diocese)).length},
                },
            },
            'officeTextMismatches': text.length,
            'structureExamples': structure.take(10).toList(),
            'officeTextExamples': text.take(20).toList(),
            'optionsByProperSource': properSources,
          })}\n',
        );
      }
      expect(compared, 16068);
      expect(structure, isEmpty, reason: structure.take(6).join('\n'));
      expect(text, isEmpty, reason: text.take(20).join('\n'));
      expect(seen, {
        for (final item in known)
          item['id']: item['mayBeFixed'] == true && seen[item['id']] == 0
              ? 0
              : item['count'],
      }, reason: 'test/parity/known_differences.json is out of date');
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
