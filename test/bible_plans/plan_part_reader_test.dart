import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/reader/plan_part_reader.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';

const _bel = BiblePlanVersion.bel;
const _ru = BiblePlanVersion.ru;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    directory = await Directory.systemTemp.createTemp('plan-reader-');
    Hive.init(directory.path);
    await Hive.openBox('settings', bytes: Uint8List(0));
    await BibleRepository.ensureVersion('bel');
    await BibleRepository.ensureVersion('ru');
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  BiblePlanPart part(
    String book,
    int chapter, {
    BiblePlanVersion version = _bel,
    int? first,
    int? last,
    int reading = 0,
    int index = 0,
    String? seed,
  }) => BiblePlanPart(
    version: version,
    seedSha256: seed ?? BibleRepository.loadedSeedSha256(version.name)!,
    bookId: book,
    chapter: chapter,
    sourceReadingIndex: reading,
    partIndex: index,
    numbers: [
      for (final verse in BibleRepository.getChapter(
        version.name,
        book,
        chapter,
      ))
        if (verse.verse >= (first ?? 1) && verse.verse <= (last ?? 999))
          verse.verse,
    ],
  );

  Finder verse(int number) => find.byKey(Key('bible-verse-$number'));
  final continueButton = find.byKey(const Key('bible-plan-continue'));

  late MemoryBiblePersonalBox personal;
  late ProviderContainer container;
  late List<int> positions;
  late List<BiblePlanVersion> versions;

  Future<void> pump(
    WidgetTester tester,
    BiblePlanPart part, {
    int partCount = 1,
    int readingCount = 1,
    int? initialVerse,
    bool confirmed = false,
    Future<void> Function()? onContinue,
    VoidCallback? onPrevious,
    Size size = const Size(390, 844),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    personal = MemoryBiblePersonalBox();
    positions = [];
    versions = [];
    container = ProviderContainer(
      overrides: [biblePersonalBoxProvider.overrideWithValue(personal)],
    );
    addTearDown(container.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigator,
          theme: ThemeData(
            platform: TargetPlatform.android,
            brightness: brightness,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: Text('ДЗЕНЬ')),
        ),
      ),
    );
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => BiblePlanPartReader(
            part: part,
            partCount: partCount,
            readingCount: readingCount,
            initialVerse: initialVerse,
            confirmed: confirmed,
            onPrevious: onPrevious,
            onContinue: onContinue ?? () async {},
            onVersionChanged: versions.add,
            onPosition: positions.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows exactly the range with reference and counter', (
    tester,
  ) async {
    await pump(
      tester,
      part('jn', 1, first: 3, last: 5, reading: 1),
      readingCount: 3,
    );
    expect(verse(2), findsNothing);
    expect(verse(3), findsOneWidget);
    expect(verse(5), findsOneWidget);
    expect(verse(6), findsNothing);
    expect(find.text('Тэкст 2 з 3'), findsOneWidget);
    expect(
      find.textContaining('Яна 1,\u00A03–\u20605', findRichText: true),
      findsOneWidget,
    );
    expect(find.byKey(const Key('bible-next-chapter')), findsNothing);
    expect(positions, [3]);
  });

  testWidgets('a single verse and a range with an intentional gap', (
    tester,
  ) async {
    await pump(tester, part('jn', 1, first: 1, last: 1));
    expect(verse(1), findsOneWidget);
    expect(verse(2), findsNothing);
    final gap = part('mt', 17, first: 20, last: 22);
    expect(gap.numbers, [20, 22]);
    await pump(tester, gap);
    expect(verse(20), findsOneWidget);
    expect(verse(21), findsNothing);
    expect(verse(22), findsOneWidget);
    expect(find.byKey(const Key('bible-plan-part-unavailable')), findsNothing);
  });

  testWidgets('both parts of a ru psalm are whole chapters of their own', (
    tester,
  ) async {
    for (final (index, chapter) in [(0, 146), (1, 147)]) {
      await pump(
        tester,
        part('ps', chapter, version: _ru, index: index),
        partCount: 2,
      );
      expect(
        find.text('Тэкст 1 з 1 · Частка ${index + 1} з 2'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Псалом $chapter', findRichText: true),
        findsOneWidget,
      );
      expect(verse(1), findsOneWidget);
    }
  });

  testWidgets('damaged or replaced text stops the reader, never substitutes', (
    tester,
  ) async {
    for (final broken in [
      // The text before 02C, where ru Ps 114 had no ninth verse.
      part(
        'ps',
        114,
        version: _ru,
        seed:
            '2d22792001d78b06a6c5794e035def93faae940b8447be96d8c4e2c05ed8f956',
      ),
      part('jn', 1, seed: '0' * 64),
    ]) {
      await pump(tester, broken);
      expect(
        find.byKey(const Key('bible-plan-part-unavailable')),
        findsOneWidget,
      );
      expect(verse(1), findsNothing);
      expect(continueButton, findsNothing);
      expect(positions, isEmpty);
      await tester.tap(find.byKey(const Key('bible-plan-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bible-plan-retry')), findsOneWidget);
    }
  });

  testWidgets('one explicit mark per tap; a failed save can be repeated', (
    tester,
  ) async {
    var calls = 0;
    var gate = Completer<void>();
    await pump(
      tester,
      part('jn', 1, first: 1, last: 3),
      onContinue: () {
        calls++;
        return gate.future;
      },
      size: const Size(320, 500),
      textScale: 1.6,
    );
    expect(calls, 0);
    await tester.ensureVisible(continueButton);
    expect(find.text('Прачытана · Далей'), findsOneWidget);
    await tester.tap(continueButton);
    await tester.tap(continueButton);
    await tester.pump();
    await tester.tap(continueButton, warnIfMissed: false);
    expect(calls, 1);
    gate.completeError(const FileSystemException('synthetic'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bible-plan-save-error')), findsOneWidget);
    // The message must not push the button off a small screen.
    expect(tester.getBottomLeft(continueButton).dy, lessThan(480));
    gate = Completer<void>()..complete();
    await tester.tap(continueButton);
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byKey(const Key('bible-plan-save-error')), findsNothing);
  });

  testWidgets(
    'a marked part moves on without a new mark, previous is offered',
    (tester) async {
      var previous = 0;
      await pump(
        tester,
        part('jn', 1, first: 1, last: 3),
        confirmed: true,
        onPrevious: () => previous++,
      );
      expect(find.text('Далей'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bible-plan-previous')));
      expect(previous, 1);
    },
  );

  testWidgets('a restored verse keeps its place, scrolling reports a new one', (
    tester,
  ) async {
    await pump(tester, part('jn', 1), initialVerse: 20);
    expect(positions, [20]);
    final top = tester.getTopLeft(verse(20)).dy;
    expect(top, closeTo(76, 1));
    await tester.drag(verse(22), const Offset(0, 300));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    expect(positions, hasLength(2));
    expect(positions.last, lessThan(20));
    // Leaving at once still reports the last place.
    await tester.drag(verse(positions.last + 2), const Offset(0, -900));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(positions.last, greaterThan(20));
    expect(find.text('ДЗЕНЬ'), findsOneWidget);
    // An unknown number opens the beginning.
    await pump(tester, part('jn', 1), initialVerse: 999);
    expect(positions, [1]);
  });

  testWidgets('verse actions use real numbers, Back clears the choice first, '
      'and nothing of the ordinary reader is written', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(tester, part('jn', 15, first: 9, last: 12));
    await tester.tap(verse(9));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bible-highlight-palette')), findsNothing);
    expect(verse(9), findsOneWidget);

    Future<void> act(String key) async {
      await tester.tap(verse(9));
      await tester.pumpAndSettle();
      await tester.tap(verse(10));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    await act('bible-selection-copy');
    expect(copied, contains('15, 9–10'));
    await act('bible-selection-bookmark');
    expect(
      container.read(biblePersonalProvider).bookmarks.single.anchor,
      BibleAnchor(versionId: 'bel', bookId: 'jn', chapter: 15, verses: [9, 10]),
    );
    await act('bible-highlight-sky');
    final settings = Hive.box('settings');
    expect(settings.keys, ['bibleHighlight:bel:jn:15']);
    expect((settings.values.single as Map).keys, {'9', '10'});
    await settings.clear();
    expect(container.read(biblePersonalProvider).history, isEmpty);
  });

  testWidgets('a changed translation is only requested', (tester) async {
    await pump(tester, part('jn', 1, first: 1, last: 3));
    await tester.tap(find.text('РУС'));
    await tester.pumpAndSettle();
    expect(versions, [_ru]);
    expect(Hive.box('settings').keys, isEmpty);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('large text fits ${width.toInt()} px in both themes', (
      tester,
    ) async {
      for (final brightness in Brightness.values) {
        await pump(
          tester,
          part('ps', 147, version: _ru, index: 1),
          partCount: 2,
          size: Size(width, 700),
          textScale: 2,
          brightness: brightness,
          onPrevious: () {},
        );
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(continueButton);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(continueButton).height, greaterThanOrEqualTo(48));
      }
    });
  }
}
