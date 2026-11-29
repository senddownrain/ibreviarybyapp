import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/ordo/definitions.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';
import 'package:mybrev_flutter/utils/liturgical_alternatives.dart';
import 'package:mybrev_flutter/utils/liturgical_blocks.dart';
import 'package:mybrev_flutter/utils/liturgical_html.dart';
import 'package:mybrev_flutter/utils/liturgical_vespers.dart';

import 'support/ordo_fixture.dart';

String _text(String html) =>
    (parseFragment(html).text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    '2025–2032 offline Office dates, Vespers, cycles and assemblies',
    () async {
      final directory = await Directory.systemTemp.createTemp('advent-office-');
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      await HiveService.init(path: directory.path, loadBundle: true);
      await ContentStore.instance.ensureLoaded(kLiturgicalCollections);
      final service = LiturgicalContentService();
      final counts = <String, int>{};
      final examples = <String, Set<String>>{};
      final antiphons = <String, List<LiturgicalAlternative>>{};
      final inspected = <(String, String)>{};
      final pater = <String>{};

      void count(String key) =>
          counts.update(key, (n) => n + 1, ifAbsent: () => 1);
      void flag(String issue, String source) {
        count(issue);
        final samples = examples.putIfAbsent(issue, () => {});
        if (samples.length < 20) samples.add(source);
      }

      void checkCycle(String? html, String cycle, String source) {
        if (html == null || html.isEmpty) return;
        final options = antiphons.putIfAbsent(
          html,
          () => getLiturgicalAlternatives(html, kind: 'gospel-antiphon'),
        );
        if (options.length < 2) return;
        count('alternative Gospel antiphon');
        final label = RegExp(
          {'A': r'^Год [AА]$', 'B': r'^Год [BВ]$', 'C': r'^Год [CС]$'}[cycle]!,
        );
        if (options.where((option) => label.hasMatch(option.title)).length !=
            1) {
          flag('alternative antiphon without unique current cycle', source);
          return;
        }
        expect(
          label.hasMatch(options[gospelCycleIndex(html, cycle)].title),
          true,
        );
      }

      void inspect(String field, String html, String source) {
        if (html.trim().isEmpty || !inspected.add((field, html))) return;
        if (field.endsWith('Inter')) {
          for (final option in getLiturgicalAlternatives(
            html,
            kind: 'intercession',
          )) {
            final pruned = omitTrailingPaterNoster(option.html);
            if (pruned != option.html) {
              pater.add('$source/$field');
              expect(_text(pruned), isNot(matches(r'Ойча\s+наш\s*\.?$')));
            }
          }
        } else if (RegExp(r'R[12]?$|^compResp$').hasMatch(field)) {
          final long = field.startsWith('officeOfReadings');
          final options = long
              ? getReadingChoices(html).options
              : getLiturgicalAlternatives(html, kind: 'reading');
          for (final option in options) {
            final root = parseFragment(
              normalizeOfficeHtml(option.html, officeReading: long),
            );
            final headings = root.querySelectorAll('.liturgical-heading');
            final reading = headings.where((h) => h.text == 'Кароткае чытанне');
            final response = headings.where(
              (h) => h.text.toLowerCase().endsWith('рэспансорый'),
            );
            if (reading.length > 1) {
              flag(
                'multiple short reading headings in one option',
                '$source/$field',
              );
            }
            if (response.length > 1) {
              flag(
                'multiple responsory headings in one option',
                '$source/$field',
              );
            }
            if (response.isNotEmpty &&
                root.querySelector('.responsory-turn') == null) {
              flag('responsory without К./Н. turns', '$source/$field');
            }
          }
        } else if (field.endsWith('Pr')) {
          for (final option in getLiturgicalAlternatives(
            html,
            kind: 'prayer',
          )) {
            final lines = parseFragment(option.html)
                .querySelectorAll('p, div')
                .where((node) => node.querySelector('p, div') == null)
                .map(
                  (node) => node.text
                      .replaceAll(RegExp(r'\s+'), ' ')
                      .trim()
                      .toLowerCase(),
                )
                .where((line) => line.isNotEmpty)
                .toList();
            for (var i = 1; i < lines.length; i++) {
              if (lines[i] == lines[i - 1]) {
                flag(
                  'identical adjacent paragraphs in a concluding prayer',
                  '$source/$field',
                );
              }
            }
            if (RegExp(
              r'(?:^|\s)Амэн[.!]?\s*Амэн(?:\s|[.!]|$)',
              caseSensitive: false,
            ).hasMatch(_text(option.html))) {
              flag('adjacent Amen in a concluding prayer', '$source/$field');
            }
          }
        } else if (RegExp(r'Ant(?:[1-3S]|Ben|Mag)?$').hasMatch(field)) {
          for (final option in getLiturgicalAlternatives(
            html,
            kind: field.endsWith('Ben') || field.endsWith('Mag')
                ? 'gospel-antiphon'
                : 'psalm-antiphon',
          )) {
            expect(
              _text(normalizeAntiphonColor(option.html)),
              _text(option.html),
            );
          }
        } else if (RegExp(r'Ps[1-6]$').hasMatch(field)) {
          final text = _text(html).toLowerCase();
          if (RegExp(
                r'хвала айцу і сыну,? і духу святому',
              ).allMatches(text).length >
              1) {
            flag(
              'more than one explicit doxology inside one psalm field',
              '$source/$field',
            );
          }
        }
      }

      for (final collection in [
        'days',
        'liturgicalProperTexts',
        'liturgicalTemplates',
        'invitatoriums',
        'completoriums',
      ]) {
        final docs = bundledCollection(collection);
        counts['source records / $collection'] = docs.length;
        for (final MapEntry(key: id, value: document) in docs.entries) {
          for (final MapEntry(key: field, value: html) in document.entries) {
            if (html is String) inspect(field, html, '$collection/$id');
          }
        }
      }

      for (final diocese in kDioceses) {
        var date = DateTime(2025);
        var today = service.contentForDate(date, diocese: diocese);
        while (date.year <= 2032) {
          final tomorrowDate = DateTime(date.year, date.month, date.day + 1);
          final tomorrow = service.contentForDate(
            tomorrowDate,
            diocese: diocese,
          );
          final ordo = today.ordo;
          final period = ordo.period;
          final cycle = ordo.readingCycle.sunday;
          final iso = ordo.date;
          count('diocese-days');
          count('period / $period');
          final changesCycle = cycle != tomorrow.ordo.readingCycle.sunday;
          if (changesCycle) {
            expect(
              tomorrow.ordo.date,
              tomorrow.ordo.season.anchors.firstAdventSunday,
            );
            count('Advent boundaries');
          }
          for (final option in today.options) {
            count('Office options');
            final kind = option.ordo?.officeKind ?? option.source.name;
            count('office kind / $kind');
            final primary = option.day;
            if (primary == null) continue;
            for (final day in [
              primary,
              ...option.templates.map((template) => template.day),
            ]) {
              count('Office assemblies');
              final id = day.id;
              for (final MapEntry(key: field, value: html)
                  in day.data.entries) {
                if (html is String) inspect(field, html, id);
              }
              checkCycle(
                day.field('laudesAntBen'),
                cycle,
                '$iso $diocese $id/Benedictus',
              );
              final evening = resolveEveningOffice(
                date: date,
                selected: day,
                today: today,
                tomorrow: tomorrow,
              );
              if (evening.isFirst) count('first Vespers');
              if (evening.isSecond) count('second Vespers');
              if (changesCycle && option.ordo?.role == 'primary') {
                expect(evening.isFirst, isTrue, reason: '$iso $diocese');
                expect(evening.day.field('vesperAntMag'), isNotEmpty);
              }
              checkCycle(
                evening.day.field('vesperAntMag'),
                evening.isFirst ? tomorrow.ordo.readingCycle.sunday : cycle,
                '$iso $diocese $id/Magnificat',
              );
            }
          }
          today = tomorrow;
          date = tomorrowDate;
        }
      }

      final report = {
        'counts': counts,
        'unique field variants': inspected.length,
        'suppressed trailing Pater Noster sources': pater.toList()..sort(),
        'structural examples for review': examples.map(
          (key, value) => MapEntry(key, value.toList()),
        ),
      };
      final path = Platform.environment['ADVENT_OFFICE_REPORT'];
      if (path != null) {
        File(
          path,
        ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
      }
      expect(counts['diocese-days'], 11688);
      expect(counts['Advent boundaries'], 32);
      expect(
        pater.where((source) => source.contains('30-11-sv-andrew-apostle')),
        hasLength(2),
      );
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
