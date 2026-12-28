import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';
import 'package:mybrev_flutter/bible_plans/domain/coverage.dart';
import 'package:mybrev_flutter/bible_plans/domain/diagnostic.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/domain/open_part.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';

const _bel = BiblePlanVersion.bel;
const _ru = BiblePlanVersion.ru;

Map<String, Object> reading(
  String book,
  int chapter, [
  int? first,
  int? last,
]) => {
  'book': book,
  'chapter': chapter,
  'firstVerse': ?first,
  'lastVerse': ?last,
};

Map<String, Object> day(String id, List<Map<String, Object>> readings) => {
  'id': id,
  'readings': readings,
};

Map<String, Object> catalog({
  List<Map<String, Object>>? days,
  String kind = 'thematic',
}) => {
  'schemaVersion': 2,
  'locale': 'be',
  'bookIdScheme': 'bel',
  'bookIdsByVersion': biblePlanBookIdsByVersion,
  'plans': [
    {
      'id': 'demo',
      'kind': kind,
      'revision': 1,
      'title': 'Тэст',
      'description': 'Праверка',
      'days':
          days ??
          [
            day('day-1', [reading('jn', 1, 1, 2)]),
          ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BiblePlanCorpusIndex corpus;

  /// The text before 02C, with its three known defects.
  late BiblePlanCorpusIndex original;
  late Uint8List indexBytes;

  setUpAll(() {
    indexBytes = File(
      'tool/bible_plans/reference-02c.json.gz',
    ).readAsBytesSync();
    corpus = BiblePlanCorpusIndex.fromBytes(
      Uint8List.fromList(GZipDecoder().decodeBytes(indexBytes, verify: true)),
      expectedCorpusSha256: biblePlanCorpusSha256,
    );
    original = BiblePlanCorpusIndex.fromBytes(
      Uint8List.fromList(
        GZipDecoder().decodeBytes(
          File('tool/bible_plans/reference-01k.json.gz').readAsBytesSync(),
          verify: true,
        ),
      ),
      expectedCorpusSha256: biblePlanOriginalCorpusSha256,
    );
  });

  Future<BiblePlanCatalogResult> load(
    Map<String, Object> data, {
    List<BiblePlanCoverageReview> reviews = const [],
    BiblePlanCatalogSource source = BiblePlanCatalogSource.published,
    BiblePlanCorpusIndex? index,
  }) => loadBiblePlanCatalog(
    jcsBytes(data),
    corpus: index ?? corpus,
    expectedCorpusSha256: (index ?? corpus).corpusSha256,
    source: source,
    reviews: reviews,
  );

  Future<Iterable<String>> codes(Map<String, Object> data) async =>
      (await load(data)).issues.map((issue) => issue.code);

  test('02C index reproduces the pinned bytes, map and all 16 gaps', () async {
    final built = BiblePlanCorpusIndex.fromSeeds(
      bel: File('assets/bible_seed_bel.json.gz').readAsBytesSync(),
      ru: File('assets/bible_seed_ru.json.gz').readAsBytesSync(),
    );
    expect(built.canonicalBytes(), corpus.canonicalBytes());
    expect(built.canonicalBytes(), hasLength(257881));
    expect(built.corpusSha256, biblePlanCorpusSha256);
    expect(
      built.versions[_bel]!.seedSha256,
      'e50ffa66647b4655f9e2f01a46e2a0a2348bce14967965582e41b4fa26aa7073',
    );
    expect(
      built.versions[_ru]!.seedSha256,
      'd2d6f2e09e224783644c02014148d74f526c7b6a7466d64779766802f3dea6b3',
    );
    expect(
      jcsDigest(biblePlanBookIdsByVersion),
      '68429b1179268303f638f51d6f20d29d5733c2e46e06222581f26db685ccb06b',
    );
    expect(jcsBytes(biblePlanBookIdsByVersion), hasLength(237));
    expect(built.addresses().length, 71211);
    final gaps = <(String, int, int)>{};
    for (final entry in built.versions[_bel]!.books.entries) {
      for (final (chapter, data) in entry.value.indexed) {
        for (var index = 1; index < data.numbers.length; index++) {
          for (
            var missing = data.numbers[index - 1] + 1;
            missing < data.numbers[index];
            missing++
          ) {
            gaps.add((entry.key, chapter + 1, missing));
          }
        }
      }
    }
    expect(gaps, {
      ('mt', 17, 21),
      ('mt', 18, 11),
      ('mt', 23, 14),
      ('mk', 7, 16),
      ('mk', 9, 44),
      ('mk', 9, 46),
      ('mk', 11, 26),
      ('mk', 15, 28),
      ('lk', 17, 36),
      ('lk', 23, 17),
      ('jn', 5, 4),
      ('acts', 8, 37),
      ('acts', 15, 34),
      ('acts', 24, 7),
      ('acts', 28, 29),
      ('rom', 16, 24),
    });
    expect(built.chapter(_ru, 'ps', 114)!.empty, isEmpty);
    // 02C completes three chapters and leaves every other one as it was.
    final changed = <(String, String, int), (int, int)>{};
    for (final version in BiblePlanVersion.values) {
      for (final entry in built.versions[version]!.books.entries) {
        for (final (i, chapter) in entry.value.indexed) {
          final before = original.versions[version]!.books[entry.key]![i];
          if (!listEquals(before.numbers, chapter.numbers) ||
              !listEquals(before.empty, chapter.empty)) {
            changed[(version.name, entry.key, i + 1)] = (
              before.numbers.length - before.empty.length,
              chapter.numbers.length,
            );
          }
        }
      }
    }
    expect(changed, {
      ('bel', 'ps', 119): (154, 176),
      ('bel', 'dn', 3): (33, 100),
      ('ru', 'ps', 114): (8, 9),
    });
    final decoded = await loadBiblePlanCorpusIndex(
      corpus.canonicalBytes(),
      expectedCorpusSha256: biblePlanCorpusSha256,
    );
    expect(decoded.corpusSha256, corpus.corpusSha256);
  });

  test(
    'C01 and C02 open only the requested translation with the same reading index',
    () async {
      final loaded = await load(catalog());
      expect(loaded.issues, isEmpty);
      final value = loaded.catalog!;
      expect(value.canonicalBytes, hasLength(510));
      expect(
        value.sha256,
        'c018169aa8e3c152d56cea2d8fc13ec885e442a5933c2322e1be2fe71ee8ae36',
      );
      final plan = value.plans.single;
      final bel = plan.partsFor('day-1', 0, _bel).single;
      final ru = plan.partsFor('day-1', 0, _ru).single;
      expect(bel.bookId, 'jn');
      expect(ru.bookId, 'jo');
      expect(bel.sourceReadingIndex, ru.sourceReadingIndex);
      expect(BibleRepository.loadedSeedSha256('ru'), isNull);
      expect((await openBiblePlanPart(bel)).map((verse) => verse.verse), [
        1,
        2,
      ]);
      expect(BibleRepository.loadedSeedSha256('ru'), isNull);
      expect((await openBiblePlanPart(ru)).map((verse) => verse.verse), [1, 2]);
      expect(
        BibleRepository.getChapter('ru', 'jo', 1, seedSha256: bel.seedSha256),
        isEmpty,
      );

      final restored = await restoreBiblePlanSnapshot(
        plan.canonicalBytes,
        expectedPlanSha256: plan.planSha256,
        corpus: corpus,
        expectedCorpusSha256: corpus.corpusSha256,
      );
      expect(
        restored.catalog!.plans.single.partsFor('day-1', 0, _ru).single.numbers,
        [1, 2],
      );
      final wrong = await restoreBiblePlanSnapshot(
        plan.canonicalBytes,
        expectedPlanSha256: value.sha256,
        corpus: corpus,
        expectedCorpusSha256: corpus.corpusSha256,
      );
      expect(wrong.issues.single.code, 'PLAN_MISMATCH');
    },
  );

  test(
    'C03 is a bijection for 73 IDs and resolves the lookalike names',
    () async {
      final ruIds = {
        for (final id in biblePlanBookIds) biblePlanBookId(id, _ru),
      };
      expect(ruIds, hasLength(73));
      for (final id in biblePlanBookIds) {
        expect(canonicalBiblePlanBookId(biblePlanBookId(id, _ru)!, _ru), id);
      }
      const ids = ['jon', 'jn', 'jdg', 'jud', '1jn', '2jn', '3jn'];
      const expected = ['jn', 'jo', 'jud', 'jd', '1jo', '2jo', '3jo'];
      final result = await load(
        catalog(
          days: [
            day('day-1', [for (final id in ids) reading(id, 1)]),
          ],
        ),
      );
      final plan = result.catalog!.plans.single;
      for (final (index, id) in expected.indexed) {
        expect(plan.partsFor('day-1', index, _ru).single.bookId, id);
      }
      await BibleRepository.ensureVersion('bel');
      await BibleRepository.ensureVersion('ru');
      expect(BibleRepository.getParallelBook('bel', '3jn', 'ru')?.id, '3jo');
      expect(BibleRepository.getParallelBook('ru', '1jo', 'bel')?.id, '1jn');
    },
  );

  test(
    'C04 groups count original references and C05 covers split Psalm once',
    () async {
      final input = day('day-1', [
        {
          ...reading('ps', 147),
          'byVersion': {
            'ru': [reading('ps', 146), reading('ps', 147)],
          },
        },
      ]);
      input['groups'] = [
        {'kind': 'wisdom', 'count': 1},
      ];
      final result = await load(catalog(days: [input]));
      final plan = result.catalog!.plans.single;
      expect(plan.plan.days.single.readings, hasLength(1));
      expect(plan.partsFor('day-1', 0, _ru).map((part) => part.chapter), [
        146,
        147,
      ]);
      input['groups'] = [
        {'kind': 'wisdom', 'count': 2},
      ];
      expect(await codes(catalog(days: [input])), contains('GROUP_COUNT'));

      final split = await load(
        catalog(
          days: [
            day('day-1', [
              {
                ...reading('ps', 9),
                'byVersion': {
                  'ru': [reading('ps', 9, 1, 21)],
                },
              },
            ]),
            day('day-2', [
              {
                ...reading('ps', 10),
                'byVersion': {
                  'ru': [reading('ps', 9, 22, 39)],
                },
              },
            ]),
          ],
        ),
      );
      final splitPlan = split.catalog!.plans.single;
      expect([
        ...splitPlan.partsFor('day-1', 0, _ru).single.numbers,
        ...splitPlan.partsFor('day-2', 0, _ru).single.numbers,
      ], List.generate(39, (index) => index + 1));
    },
  );

  test(
    'C06 maps override once, C07 reports gaps, C08 blocks empty text',
    () async {
      final override = await load(
        catalog(
          days: [
            day('day-1', [
              {
                ...reading('jn', 1),
                'byVersion': {
                  'ru': [reading('jon', 1)],
                },
              },
            ]),
          ],
        ),
      );
      expect(
        override.catalog!.plans.single.partsFor('day-1', 0, _ru).single.bookId,
        'jn',
      );
      final gapped = await load(
        catalog(
          days: [
            day('day-1', [reading('jn', 5, 1, 5)]),
          ],
        ),
      );
      final gap = gapped.issues.single;
      expect(
        (gap.code, gap.severity, gap.firstVerse),
        ('NUMBER_GAP', BiblePlanSeverity.warning, 4),
      );
      final part = gapped.catalog!.plans.single
          .partsFor('day-1', 0, _bel)
          .single;
      expect((await openBiblePlanPart(part)).map((verse) => verse.verse), [
        1,
        2,
        3,
        5,
      ]);
      expect(
        await codes(
          catalog(
            days: [
              day('day-1', [reading('jn', 5, 4, 5)]),
            ],
          ),
        ),
        contains('MISSING_BOUNDARY'),
      );

      final psalm = catalog(
        days: [
          day('day-1', [
            {
              ...reading('ps', 116),
              'byVersion': {
                'ru': [reading('ps', 114), reading('ps', 115)],
              },
            },
          ]),
        ],
      );
      final empty = await load(psalm, index: original);
      expect(empty.catalog, isNull);
      expect(empty.partCounts[_ru], 2);
      expect(empty.issues.single.toJson(), containsPair('firstVerse', 9));
      expect(empty.issues.single.code, 'EMPTY_VERSE');
      expect(empty.issues.single.partIndex, 0);
      final forged = BiblePlanPart(
        version: _ru,
        seedSha256: original.versions[_ru]!.seedSha256,
        bookId: 'ps',
        chapter: 114,
        sourceReadingIndex: 0,
        partIndex: 0,
        numbers: [9],
      );
      await expectLater(
        openBiblePlanPart(forged),
        throwsA(
          isA<BiblePlanFormatException>().having(
            (error) => error.issue.code,
            'code',
            'CORPUS_MISMATCH',
          ),
        ),
      );
      final repaired = (await load(
        psalm,
      )).catalog!.plans.single.partsFor('day-1', 0, _ru).first;
      final verses = await openBiblePlanPart(repaired);
      expect(verses, hasLength(9));
      expect(verses.every((verse) => verse.text.isNotEmpty), isTrue);
    },
  );

  test('C09 rejects invalid references and C10 opens one verse', () async {
    final result = await load(
      catalog(
        days: [
          day('day-1', [
            reading('2kgs', 36),
            reading('wrong', 1),
            reading('jn', 1, 1),
            reading('jn', 1, 7, 5),
          ]),
        ],
      ),
    );
    expect(result.catalog, isNull);
    expect(result.issues.map((item) => item.code), [
      'CHAPTER',
      'CHAPTER',
      'BOOK',
      'VERSE_PAIR',
      'VERSE_ORDER',
    ]);
    expect(result.issues.map((item) => item.readingIndex), [0, 0, 1, 2, 3]);
    final single = await load(
      catalog(
        days: [
          day('day-1', [reading('rev', 12, 17, 17)]),
        ],
      ),
    );
    final part = single.catalog!.plans.single.partsFor('day-1', 0, _ru).single;
    expect(part.bookId, 're');
    expect((await openBiblePlanPart(part)).map((verse) => verse.verse), [17]);
  });

  test(
    'C11 and C12 reject malformed days, private fields, altered map and duplicate keys',
    () async {
      final badDays = <(List<Map<String, Object>>, String)>[
        ([day('day-1', [])], 'READINGS'),
        (
          [
            day('day-1', [
              {
                ...reading('jn', 1),
                'byVersion': {'ru': []},
              },
            ]),
          ],
          'PARTS',
        ),
        (
          [
            day('day-1', [
              {
                ...reading('jn', 1),
                'byVersion': {
                  'ru': [
                    {
                      ...reading('jn', 1),
                      'byVersion': {
                        'bel': [reading('jn', 1)],
                      },
                    },
                  ],
                },
              },
            ]),
          ],
          'FIELD',
        ),
        (
          [
            day('day-1', [reading('jn', 1)]),
            day('day-1', [reading('jn', 2)]),
          ],
          'DUPLICATE_ID',
        ),
      ];
      for (final (days, code) in badDays) {
        expect(await codes(catalog(days: days)), contains(code));
      }
      for (final field in ['note', 'progress', 'uid', 'reminder']) {
        expect(
          await codes({...catalog(), field: 'private value'}),
          contains('FIELD'),
        );
      }
      expect(
        await codes({
          ...catalog(),
          'bookIdsByVersion': {
            'ru': {'jn': 'jn'},
          },
        }),
        contains('MAP'),
      );
      final html = {
        ...day('day-1', [reading('jn', 1)]),
        'title': '<b>Тэст</b>',
      };
      expect(await codes(catalog(days: [html])), contains('TEXT'));
      final json = jcsEncode(
        catalog(),
      ).replaceFirst('"locale":"be"', r'"locale":"be","\u006cocale":"be"');
      final duplicate = await loadBiblePlanCatalog(
        Uint8List.fromList(utf8.encode(json)),
        corpus: corpus,
        expectedCorpusSha256: corpus.corpusSha256,
      );
      expect(duplicate.issues.single.code, 'DUPLICATE_KEY');
    },
  );

  test(
    'C13 rejects size, depth, oversized text and too many readings',
    () async {
      expect(
        await codes(
          catalog(days: [day('day-1', List.filled(33, reading('jn', 1)))]),
        ),
        contains('LIMIT'),
      );
      final longQuestion = {
        ...day('day-1', [reading('jn', 1)]),
        'question': 'a' * 2049,
      };
      expect(await codes(catalog(days: [longQuestion])), contains('LIMIT'));
      final depth = ['[' * 17, '1', ']' * 17].join();
      for (final bytes in [
        Uint8List(2097153),
        Uint8List.fromList(utf8.encode(depth)),
      ]) {
        final result = await loadBiblePlanCatalog(
          bytes,
          corpus: corpus,
          expectedCorpusSha256: corpus.corpusSha256,
        );
        expect(result.issues.single.code, 'LIMIT');
      }
      final maxQuestion = {...longQuestion, 'question': 'а' * 1024};
      expect(await codes(catalog(days: [maxQuestion])), isEmpty);
    },
  );

  test(
    'C14 repeats are thematic warnings, selected requires approval, full rejects',
    () async {
      final input = catalog(
        days: [
          day('day-1', [reading('lk', 1, 46, 49)]),
          day('day-2', [reading('lk', 1, 46, 49)]),
        ],
      );
      final base = (await load(input)).catalog!.plans.single;
      final verses = [
        for (final version in BiblePlanVersion.values)
          for (var verse = 46; verse <= 49; verse++)
            (version: version, bookId: 'lk', chapter: 1, verse: verse),
      ];
      BiblePlanCoverageReview review(
        BiblePlanCoverageMode mode, {
        bool approved = false,
      }) => BiblePlanCoverageReview(
        planId: 'demo',
        revision: 1,
        planSha256: base.planSha256,
        corpusSha256: corpus.corpusSha256,
        mode: mode,
        expected: [
          ...verses,
          if (mode == BiblePlanCoverageMode.selected) ...verses,
        ],
        confirmedRepeats: {
          if (approved)
            for (final verse in verses) verse: 2,
        },
      );
      final thematic = await load(
        input,
        reviews: [review(BiblePlanCoverageMode.thematic)],
      );
      expect(thematic.catalog, isNotNull);
      expect(thematic.issues.map((item) => item.severity).toSet(), {
        BiblePlanSeverity.warning,
      });
      final selected = await load(
        input,
        reviews: [review(BiblePlanCoverageMode.selected)],
      );
      expect(selected.catalog, isNull);
      expect(selected.issues.map((item) => item.code).toSet(), {
        'COVERAGE_REPEAT',
      });
      final approved = await load(
        input,
        reviews: [review(BiblePlanCoverageMode.selected, approved: true)],
      );
      expect(approved.catalog, isNotNull);
      final full = await load(
        input,
        reviews: [review(BiblePlanCoverageMode.full)],
      );
      expect(full.catalog, isNull);
      expect(full.issues.map((item) => item.code).toSet(), {'COVERAGE_REPEAT'});
    },
  );

  test(
    'C15 seasons cross the year and C16 holds incomplete older chapters',
    () async {
      final rec = {'planId': 'demo', 'from': '12-29', 'through': '01-07'};
      final result = await load({
        ...catalog(),
        'recommendations': [rec],
      });
      final value = result.catalog!;
      final season = value.recommendations.single;
      expect(season.includes(DateTime(2026, 12, 29)), isTrue);
      expect(season.includes(DateTime(2027, 1, 7)), isTrue);
      expect(season.includes(DateTime(2027, 1, 8)), isFalse);
      expect(
        value.recommendedFirst(DateTime(2027, 7, 15)).single.plan.days,
        hasLength(1),
      );
      expect(
        await codes({
          ...catalog(),
          'recommendations': [rec, rec],
        }),
        contains('DUPLICATE_ID'),
      );
      expect(
        await codes({
          ...catalog(),
          'recommendations': [
            {...rec, 'from': '02-30'},
          ],
        }),
        contains('DATE'),
      );
      final chapters = catalog(
        days: [
          day('day-1', [reading('ps', 119), reading('dn', 3)]),
        ],
      );
      expect((await load(chapters)).issues, isEmpty);
      final held = await load(chapters, index: original);
      expect(held.catalog, isNull);
      expect(held.issues.map((item) => item.code), [
        'EDITORIAL_HOLD',
        'EDITORIAL_HOLD',
      ]);
    },
  );

  test('canonical empty catalog requires explicit archive source', () async {
    final empty = {...catalog(), 'plans': []};
    expect(await codes(empty), contains('EMPTY_CATALOG'));
    final archived = await load(
      empty,
      source: BiblePlanCatalogSource.approvedArchive,
    );
    expect(archived.catalog!.canonicalBytes, hasLength(322));
    expect(
      archived.catalog!.sha256,
      '3fd04715b5a402eb60b06b98e67df744e5a7125bf933d3a66e2b42ea0a2837ff',
    );
  });

  final draftPath = Platform.environment['BIBLE_PLAN_V3'];
  test(
    'V3 opt-in local draft audit',
    () async {
      final bytes = File(draftPath!).readAsBytesSync();
      expect(
        sha256Hex(bytes),
        '326959fe66c2a19aad7db182a064a7866c95da852c7f0a822091b1ec906987d5',
      );
      final canonical = jcsBytes(jsonDecode(utf8.decode(bytes)));
      expect(canonical, hasLength(159036));
      expect(
        sha256Hex(canonical),
        '6aeed1789b52f1c866f449f30a3ff14662fb28a005493435e7a7d5216fd671d6',
      );
      final result = await loadBiblePlanCatalog(
        bytes,
        corpus: original,
        expectedCorpusSha256: original.corpusSha256,
        source: BiblePlanCatalogSource.draft,
      );
      expect(result.planCount, 7);
      expect(result.dayCount, 856);
      expect(result.readingCount, 2106);
      expect(result.partCounts, {_bel: 2106, _ru: 2108});
      expect(result.catalog, isNull);
      final reportPath = Platform.environment['BIBLE_PLAN_V3_REPORT'];
      if (reportPath != null) {
        File(reportPath).writeAsBytesSync(
          jcsBytes({
            'corpusSha256': original.corpusSha256,
            'catalogSha256': sha256Hex(canonical),
            'plans': result.planCount,
            'days': result.dayCount,
            'readings': result.readingCount,
            'parts': result.partCounts.map(
              (version, count) => MapEntry(version.name, count),
            ),
            'issues': result.issues.map((item) => item.toJson()).toList(),
          }),
        );
      }
      final blockers = result.issues.where(
        (item) => item.severity == BiblePlanSeverity.blocker,
      );
      expect(blockers.map((item) => item.code).toSet(), {
        'EDITORIAL_HOLD',
        'EMPTY_VERSE',
      });
      expect(
        blockers
            .where((item) => item.code == 'EMPTY_VERSE')
            .map((item) => item.firstVerse),
        [9],
      );
      expect(
        result.issues.where((item) => item.code == 'NUMBER_GAP'),
        isNotEmpty,
      );
    },
    skip: draftPath == null
        ? 'Set BIBLE_PLAN_V3 to the pinned local draft'
        : false,
  );
}
