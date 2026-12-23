import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/plans_screen.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';

/// Shows what the journey asked for and offers its callbacks as buttons.
class _FakeReader extends StatefulWidget {
  const _FakeReader(this.request);
  final BiblePlanReaderRequest request;

  @override
  State<_FakeReader> createState() => _FakeReaderState();
}

class _FakeReaderState extends State<_FakeReader> {
  String error = '';

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    return Scaffold(
      body: ListView(
        children: [
          Text(
            'reader ${r.part.version.name} ${r.part.bookId}'
            ' ${r.part.chapter} part ${r.part.partIndex + 1}/${r.partCount}'
            ' verse ${r.initialVerse}${r.confirmed ? ' marked' : ''}$error',
          ),
          TextButton(
            onPressed: () async {
              try {
                await r.onContinue();
                error = '';
              } on Exception {
                setState(() => error = ' FAILED');
              }
            },
            child: const Text('next'),
          ),
          TextButton(onPressed: r.onPrevious, child: const Text('previous')),
          TextButton(
            onPressed: () => r.onVersionChanged(
              r.part.version == BiblePlanVersion.bel
                  ? BiblePlanVersion.ru
                  : BiblePlanVersion.bel,
            ),
            child: const Text('language'),
          ),
          TextButton(
            onPressed: () => r.onPosition(r.part.numbers[1]),
            child: const Text('scroll'),
          ),
        ],
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late BiblePlanCorpusIndex corpus;
  late BiblePlanCatalog catalog;
  late BiblePlanCatalog real;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    directory = await Directory.systemTemp.createTemp('plan-journey-');
    Hive.init(directory.path);
    await Hive.openBox('settings', bytes: Uint8List(0));
    await BibleRepository.ensureVersion('bel');
    await BibleRepository.ensureVersion('ru');
    corpus = BiblePlanCorpusIndex.fromBytes(
      Uint8List.fromList(
        GZipDecoder().decodeBytes(
          File('tool/bible_plans/reference-01k.json.gz').readAsBytesSync(),
        ),
      ),
      expectedCorpusSha256: biblePlanOriginalCorpusSha256,
    );
    Future<BiblePlanCatalog> load(List<Object?> plans, [Object? extra]) async {
      final result = await loadBiblePlanCatalog(
        jcsBytes({
          'schemaVersion': 2,
          'locale': 'be',
          'bookIdScheme': 'bel',
          'bookIdsByVersion': biblePlanBookIdsByVersion,
          'plans': plans,
          'recommendations': ?extra,
        }),
        corpus: corpus,
        expectedCorpusSha256: biblePlanOriginalCorpusSha256,
      );
      expect(
        result.catalog,
        isNotNull,
        reason: '${result.issues.map((i) => i.toJson())}',
      );
      return result.catalog!;
    }

    Map<String, Object> plan(
      String id,
      List<Object> days, {
      String description = 'Апісанне',
    }) => {
      'id': id,
      'kind': 'thematic',
      'revision': 1,
      'title': 'План $id',
      'description': description,
      'days': days,
    };
    catalog = await load(
      [
        plan('other', description: 'Тэкст\nhttps://example.org/x', [
          {
            'id': 'x',
            'readings': [
              {'book': 'mk', 'chapter': 1},
            ],
          },
        ]),
        plan('demo', [
          {
            'id': 'one',
            'title': 'Першы',
            'before': 'УСТУП',
            'after': 'РОЗДУМ',
            'question': 'ПРА ШТО ДУМАЮ',
            'prayer': 'АМЭН',
            'readings': [
              {'book': 'jn', 'chapter': 1, 'firstVerse': 1, 'lastVerse': 5},
              {
                'book': 'ps',
                'chapter': 147,
                'byVersion': {
                  'ru': [
                    {'book': 'ps', 'chapter': 146},
                    {'book': 'ps', 'chapter': 147},
                  ],
                },
              },
            ],
            'groups': [
              {'kind': 'newTestament', 'count': 1},
              {'kind': 'wisdom', 'count': 1},
            ],
          },
          {
            'id': 'two',
            'readings': [
              {'book': 'lk', 'chapter': 2},
            ],
          },
        ]),
      ],
      [
        {'planId': 'demo', 'from': '12-26', 'through': '01-07'},
      ],
    );
    // The approved annual text; the three days wait for BIBLE-02C.
    final path = Platform.environment['BIBLE_PLAN_ANNUAL'];
    if (path != null) {
      final annual = (jsonDecode(File(path).readAsStringSync()) as Map)
          .cast<String, Object?>();
      real = await load([
        {
          ...annual,
          'days': [
            for (final day in annual['days']! as List)
              if (!{'d267', 'd283', 'd291'}.contains(day['id'])) day,
          ],
        },
      ]);
    }
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  late MemoryBiblePlanBox box;
  late BiblePlanStore store;

  Future<void> pump(
    WidgetTester tester, {
    MemoryBiblePlanBox? reuse,
    BiblePlanCatalog? plans,
    bool unavailable = false,
    Size size = const Size(390, 1600),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    box = reuse ?? MemoryBiblePlanBox();
    store = await BiblePlanStore.open(box, corpus: (_) async => corpus);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          biblePlanStoreProvider.overrideWith((ref) async {
            if (unavailable) {
              throw const BiblePlanStoreException(
                BiblePlanStoreError.unavailable,
              );
            }
            return store;
          }),
          biblePlanClockProvider.overrideWithValue(
            () => DateTime(2027, 1, 2, 9),
          ),
          biblePlanCatalogProvider.overrideWith(
            (ref) async => plans ?? catalog,
          ),
          biblePlanJourneyHooksProvider.overrideWithValue(
            BiblePlanJourneyHooks(
              reader: (_, request) => _FakeReader(request),
              journal: (_, _, dayId) => Text('journal $dayId'),
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const BiblePlansScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Object target) async {
    Finder resolve() => target is String
        ? (find.byKey(Key(target)).evaluate().isNotEmpty
              ? find.byKey(Key(target))
              : find.text(target))
        : target as Finder;
    // Lists are lazy: a row far below exists only after scrolling to it.
    for (var i = 0; i < 40 && resolve().evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    final finder = resolve();
    // In the middle: not under the floating bar.
    await Scrollable.ensureVisible(tester.element(finder.first), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  Finder reader(String text) => find.textContaining('reader $text');
  FilledButton close(WidgetTester tester) =>
      tester.widget(find.byKey(const Key('bible-plan-close-day')));
  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> startDemo(WidgetTester tester) async {
    await tap(tester, 'bible-plan-demo');
    await tap(tester, 'bible-plan-start');
  }

  testWidgets('season first, start, both readings, conclusion, next day, end', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('На гэты час'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('bible-plan-demo'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('bible-plan-other'))).dy),
    );
    await startDemo(tester);
    // before → readings with groups → after → question → prayer → journal
    final order = [
      'УСТУП',
      'Новы Запавет',
      'Псальмы і кнігі мудрасці',
      'РОЗДУМ',
      'ПРА ШТО ДУМАЮ',
      'АМЭН',
      'journal one',
      'Завяршыць дзень',
    ];
    final tops = [
      for (final text in order) tester.getTopLeft(find.text(text)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(close(tester).onPressed, isNull);
    await tap(tester, 'Чытаць');
    expect(reader('bel jn 1 part 1/1 verse null'), findsOneWidget);
    await tap(tester, 'next');
    expect(reader('bel ps 147 part 1/1'), findsOneWidget);
    await tap(tester, 'next');
    // Back at the conclusion; the day is still open.
    expect(find.text('РОЗДУМ'), findsOneWidget);
    expect(store.day(store.runs().single.run.id, 'one').closed, isFalse);
    expect(close(tester).onPressed, isNotNull);
    await tap(tester, 'bible-plan-close-day');
    expect(find.text('Дзень завершаны.'), findsOneWidget);
    // Two days in a row are allowed.
    await tap(tester, 'bible-plan-next-day');
    expect(find.text('Пасля чытання'.toUpperCase()), findsNothing);
    expect(find.text('Малітва'.toUpperCase()), findsNothing);
    await tap(tester, 'Чытаць');
    await tap(tester, 'next');
    await tap(tester, 'bible-plan-close-day');
    expect(find.textContaining('План пройдзены цалкам'), findsOneWidget);
    await back(tester);
    expect(find.text('Завершаны · дзён: 2 з 2'), findsOneWidget);
    expect(find.text('Працягнуць план'), findsNothing);
  });

  testWidgets('a pause between two ru parts is resumed after a restart', (
    tester,
  ) async {
    await pump(tester);
    await startDemo(tester);
    await tap(tester, 'bible-plan-reading-1');
    await tap(tester, 'language');
    expect(reader('ru ps 146 part 1/2'), findsOneWidget);
    await tap(tester, 'next');
    expect(reader('ru ps 147 part 2/2'), findsOneWidget);
    await tap(tester, 'scroll');
    await back(tester);
    expect(find.text('Прачытана частак: 1 з 2'), findsOneWidget);
    expect(find.text('Прачытана'), findsNothing);

    await pump(tester, reuse: box);
    // The pinned plan is validated in an isolate, outside the fake clock.
    await tester.runAsync(() => store.session(store.runs().single.run.id));
    await tap(tester, 'Працягнуць план');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Працягнуць');
    expect(reader('ru ps 147 part 2/2 verse 2'), findsOneWidget);
    // The other language starts the same reading over, marks are not mixed.
    await tap(tester, 'language');
    expect(reader('bel ps 147 part 1/1 verse null'), findsOneWidget);
    await tap(tester, 'language');
    expect(reader('ru ps 146 part 1/2 verse null marked'), findsOneWidget);
    await tap(tester, 'next');
    await tap(tester, 'next');
    // The first text was passed over: it is offered, not skipped.
    expect(reader('ru jo 1 part 1/1'), findsOneWidget);
    // The reader's ordinary Bible setting is not touched.
    expect(Hive.box('settings').keys, isEmpty);
  });

  testWidgets('undo reopens the day; reading a closed day adds no mark', (
    tester,
  ) async {
    await pump(tester);
    await startDemo(tester);
    final id = store.runs().single.run.id;
    await tap(tester, 'Чытаць');
    await tap(tester, 'next');
    await tap(tester, 'next');
    await tap(tester, 'bible-plan-close-day');
    final rev = store.day(id, 'one').rev;
    await tap(tester, 'bible-plan-reading-0');
    expect(reader('bel jn 1 part 1/1 verse null marked'), findsOneWidget);
    await tap(tester, 'next');
    await tap(tester, 'next');
    expect(store.day(id, 'one').rev, rev);
    await tap(tester, 'bible-plan-undo-0');
    expect(store.day(id, 'one').closed, isFalse);
    expect(find.text('Дзень завершаны.'), findsNothing);
    expect(close(tester).onPressed, isNull);
  });

  testWidgets('a failed write confirms nothing and can be repeated', (
    tester,
  ) async {
    await pump(tester);
    await startDemo(tester);
    final id = store.runs().single.run.id;
    await tap(tester, 'Чытаць');
    box.writesLeft = 0;
    await tap(tester, 'next');
    expect(find.textContaining('FAILED'), findsOneWidget);
    expect(store.day(id, 'one').read, isEmpty);
    box.writesLeft = null;
    await tap(tester, 'next');
    expect(reader('bel ps 147'), findsOneWidget);
    await tap(tester, 'next');
    box.writesLeft = 0;
    await tap(tester, 'bible-plan-close-day');
    expect(find.text('Не ўдалося захаваць. Паспрабуйце яшчэ.'), findsOneWidget);
    expect(find.text('Дзень завершаны.'), findsNothing);
    box.writesLeft = null;
    await tap(tester, 'bible-plan-close-day');
    expect(store.day(id, 'one').closed, isTrue);
  });

  testWidgets('a double tap starts one run; a repeat needs confirmation', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'bible-plan-demo');
    final start = find.byKey(const Key('bible-plan-start'));
    await tester.tap(start);
    await tester.tap(start, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(store.runs(), hasLength(1));
    await back(tester);
    await tap(tester, 'bible-plan-demo');
    expect(start, findsNothing);
    await tap(tester, 'bible-plan-restart');
    await tap(tester, 'Скасаваць');
    expect(store.runs(), hasLength(1));
    await tap(tester, 'bible-plan-restart');
    await tap(tester, 'bible-plan-confirm');
    expect(store.runs(), hasLength(2));
    await back(tester);
    expect(find.text('Працягнуць план'), findsOneWidget);
    expect(find.text('У архіве · дзён: 0 з 2'), findsOneWidget);
  });

  testWidgets('archive and restore keep the run', (tester) async {
    await pump(tester);
    await startDemo(tester);
    await tap(tester, 'bible-plan-all-days');
    await tap(tester, 'bible-plan-run-menu');
    await tap(tester, 'Перанесці ў архіў');
    await tap(tester, 'bible-plan-confirm');
    expect(store.runs().single.status, BiblePlanRunStatus.archived);
    await tap(tester, 'bible-plan-day-one');
    expect(find.byKey(const Key('bible-plan-close-day')), findsNothing);
    await tap(tester, 'bible-plan-reading-0');
    await tap(tester, 'scroll');
    await tap(tester, 'next');
    await tap(tester, 'next');
    final id = store.runs().single.run.id;
    expect(store.day(id, 'one').rev, isNull);
    await back(tester);
    await tap(tester, 'bible-plan-run-menu');
    await tap(tester, 'Вярнуць з архіва');
    expect(store.runs().single.status, BiblePlanRunStatus.active);
  });

  testWidgets('an address in another description is never a link', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'bible-plan-other');
    expect(find.textContaining('https://example.org/x'), findsOneWidget);
    expect(find.byKey(const Key('bible-plan-attribution-link')), findsNothing);
  });

  testWidgets('without storage plans can be viewed but not started', (
    tester,
  ) async {
    await pump(tester, unavailable: true);
    expect(find.byKey(const Key('bible-plans-storage-error')), findsOneWidget);
    await tap(tester, 'bible-plan-demo');
    expect(find.byKey(const Key('bible-plan-start')), findsNothing);
    expect(find.text('Апісанне'), findsOneWidget);
  });

  testWidgets('large text on a narrow screen, with button semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, size: const Size(320, 640), textScale: 2);
    await startDemo(tester);
    expect(tester.takeException(), isNull);
    await tap(tester, 'bible-plan-all-days');
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tap(tester, 'bible-plan-day-one');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    for (final key in ['bible-plan-read', 'bible-plan-close-day']) {
      await tester.scrollUntilVisible(
        find.byKey(Key(key)),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        tester.getSize(find.byKey(Key(key))).height,
        greaterThanOrEqualTo(48),
      );
    }
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets(
    'the annual plan opens and scrolls to its last day',
    (tester) async {
      await pump(tester, plans: real, size: const Size(390, 844));
      await tap(tester, 'bible-plan-bible-365-malitounik');
      // The approved attribution: the paragraph as text, the address as a link.
      expect(find.textContaining('афіцыйны пераклад'), findsOneWidget);
      expect(find.textContaining('https://'), findsNothing);
      expect(find.text('The Bible in a Year · Ascension'), findsOneWidget);
      await tap(tester, 'bible-plan-start');
      await tap(tester, 'bible-plan-all-days');
      // Rows are built lazily.
      expect(find.byKey(const Key('bible-plan-day-d365')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('bible-plan-day-d365')),
        3000,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.takeException(), isNull);
    },
    skip: Platform.environment['BIBLE_PLAN_ANNUAL'] == null,
  );
}
