import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/navigation/bible_navigation.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/screens/bible_chapter_screen.dart';
import 'package:mybrev_flutter/services/bible_seed_loader.dart';

class _App {
  _App(this.router, this.container, this.box);
  final GoRouter router;
  final ProviderContainer container;
  final MemoryBiblePersonalBox box;

  /// The top-most route, also after `push` (which keeps the address).
  Uri get uri => router.state.uri;
  BiblePersonalStore get store => container.read(biblePersonalStoreProvider);
  BiblePersonalController get personal =>
      container.read(biblePersonalProvider.notifier);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory hiveDirectory;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    hiveDirectory = await Directory.systemTemp.createTemp('bible-personal-ui-');
    Hive.init(hiveDirectory.path);
    // In memory: writes finish inside the fake clock of widget tests.
    await Hive.openBox('settings', bytes: Uint8List(0));
    BibleRepository.setData('bel', await BibleSeedLoader.load(lang: 'bel'));
    BibleRepository.setData('ru', await BibleSeedLoader.load(lang: 'ru'));
  });

  Future<_App> pump(
    WidgetTester tester, {
    String version = 'bel',
    String book = 'jn',
    int chapter = 15,
    double textScale = 1,
    Size? size,
    Brightness brightness = Brightness.light,
    MemoryBiblePersonalBox? box,
    DateTime? now,
  }) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    final personalBox = box ?? MemoryBiblePersonalBox();
    final clock = now ?? DateTime(2026, 12, 4, 10);
    BibleChapterScreen chapterScreen(GoRouterState state) => BibleChapterScreen(
      versionId: state.uri.queryParameters['version'] ?? version,
      bookId: state.uri.queryParameters['book'] ?? book,
      chapter: int.tryParse(state.uri.queryParameters['chapter'] ?? '') ?? 1,
    );
    final router = GoRouter(
      initialLocation: BibleNavigation.route(
        BibleLocation(versionId: version, bookId: book, chapter: chapter),
      ),
      routes: [
        GoRoute(
          path: '/bible',
          builder: (_, state) => chapterScreen(state),
          routes: biblePersonalRoutes(
            (state, child) =>
                MaterialPage<void>(key: state.pageKey, child: child),
          ),
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        biblePersonalBoxProvider.overrideWithValue(personalBox),
        biblePersonalClockProvider.overrideWithValue(() => clock),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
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
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      container.dispose();
    });
    return _App(router, container, personalBox);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> overflow(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(const Key('app-overflow-open')));
    await settle(tester);
    await tester.tap(find.text(label).last);
    // The menu closes first, then a pushed page slides in.
    await settle(tester);
    await settle(tester);
  }

  Future<void> select(WidgetTester tester, List<int> verses) async {
    for (final verse in verses) {
      final row = find.byKey(Key('bible-verse-$verse'));
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pump(const Duration(milliseconds: 300));
    }
    await settle(tester);
  }

  group('Entry', () {
    testWidgets('header icon opens «Мая Біблія»; Back returns to the place', (
      tester,
    ) async {
      final app = await pump(tester);
      final entry = find.byKey(const Key('bible-personal-open'));
      expect(entry, findsOneWidget);
      expect(find.byTooltip('Мая Біблія'), findsOneWidget);
      expect(tester.getSize(entry).width, greaterThanOrEqualTo(48));
      await tester.tap(entry);
      await settle(tester);
      expect(app.uri.path, kBiblePersonalLocation);
      for (final title in [
        'Закладкі',
        'Нататкі',
        'Вылучаныя вершы',
        'Гісторыя чытання',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.byKey(const Key('personal-home-hint')), findsOneWidget);
      expect(find.byKey(const Key('personal-continue')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(app.uri.queryParameters, containsPair('chapter', '15'));
      expect(app.uri.queryParameters, containsPair('book', 'jn'));
      expect(find.byKey(const Key('bible-verse-1')), findsOneWidget);
    });

    testWidgets('overflow has the entry, chapter bookmark and chapter note', (
      tester,
    ) async {
      final app = await pump(tester);
      await tester.tap(find.byKey(const Key('app-overflow-open')));
      await settle(tester);
      expect(find.text('Мая Біблія'), findsOneWidget);
      expect(find.text('Дадаць раздзел у закладкі'), findsOneWidget);
      expect(find.text('Дадаць нататку да раздзела'), findsOneWidget);
      await tester.tap(find.text('Дадаць раздзел у закладкі'));
      await settle(tester);

      final saved = app.store.read().bookmarks.single;
      expect(saved.anchor.isChapter, isTrue);
      expect(saved.anchor.key, 'bel:jn:15:chapter');
      expect(find.text('Раздзел дададзены ў закладкі'), findsOneWidget);
      expect(find.byKey(const Key('bible-chapter-saves')), findsOneWidget);
      // A chapter bookmark marks the chapter, not every verse.
      expect(find.byKey(const Key('bible-verse-saves-1')), findsNothing);

      await tester.tap(find.byKey(const Key('app-overflow-open')));
      await settle(tester);
      expect(find.text('Выдаліць закладку раздзела'), findsOneWidget);
      await tester.tap(find.text('Выдаліць закладку раздзела'));
      await settle(tester);
      expect(app.store.read().bookmarks, isEmpty);
      // The earlier message leaves before this one comes in.
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      expect(find.text('Закладка раздзела выдалена'), findsOneWidget);
      await tester.tap(find.text('Адмяніць').last);
      await settle(tester);
      expect(app.store.read().bookmarks.single.id, saved.id);
    });
  });

  group('Selection toolbar', () {
    testWidgets('keeps colors and adds labelled, reachable actions', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      await select(tester, [9, 10]);
      expect(
        find.byKey(const Key('bible-selection-reference')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('bible-selection-reference')))
            .data,
        endsWith('15,\u00A09–\u206010'),
      );
      for (final key in [
        'bible-highlight-amber',
        'bible-highlight-rose',
        'bible-highlight-sky',
        'bible-highlight-leaf',
        'bible-highlight-clear',
        'bible-highlight-cancel',
        'bible-selection-bookmark',
        'bible-selection-note',
        'bible-selection-copy',
        'bible-selection-share',
      ]) {
        final finder = find.byKey(Key(key));
        expect(finder, findsOneWidget, reason: key);
        expect(tester.getSize(finder).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));
      }
      expect(
        tester
            .getSemantics(find.byKey(const Key('bible-selection-bookmark')))
            .label,
        'Дадаць у закладкі',
      );
      semantics.dispose();
    });

    testWidgets('bookmark of a verse set keeps exact verses; undo removes it', (
      tester,
    ) async {
      final app = await pump(tester);
      await select(tester, [9, 12, 13]);
      await tester.tap(find.byKey(const Key('bible-selection-bookmark')));
      await settle(tester);
      final bookmark = app.store.read().bookmarks.single;
      expect(bookmark.anchor.verses, [9, 12, 13]);
      expect(find.text('Закладка дададзена'), findsOneWidget);
      expect(find.byKey(const Key('bible-verse-saves-9')), findsOneWidget);
      expect(find.byKey(const Key('bible-highlight-palette')), findsNothing);

      // The same exact selection shows the saved state and removes only it.
      await app.personal.addBookmark(
        BibleAnchor(versionId: 'bel', bookId: 'jn', chapter: 15, verses: [9]),
      );
      await select(tester, [12, 13, 9]);
      final semantics = tester.ensureSemantics();
      expect(
        tester
            .getSemantics(find.byKey(const Key('bible-selection-bookmark')))
            .label,
        'Выдаліць з закладак',
      );
      semantics.dispose();
      await tester.tap(find.byKey(const Key('bible-selection-bookmark')));
      await settle(tester);
      expect(app.store.read().bookmarks.single.anchor.verses, [9]);
      await tester.tap(find.text('Адмяніць').last);
      await settle(tester);
      expect(app.store.read().bookmarks, hasLength(2));
    });

    testWidgets('color from the toolbar keeps bookmarks and notes', (
      tester,
    ) async {
      final app = await pump(tester);
      await app.personal.addBookmark(
        BibleAnchor(versionId: 'bel', bookId: 'jn', chapter: 15, verses: [9]),
      );
      await select(tester, [9]);
      await tester.tap(find.byKey(const Key('bible-highlight-rose')));
      await settle(tester);
      expect(
        Hive.box('settings').get('bibleHighlight:bel:jn:15'),
        containsPair('9', 'rose'),
      );
      expect(app.store.read().bookmarks, hasLength(1));
      expect(app.store.read().highlightTimes['bel:jn:15']?.keys, [9]);
    });
  });

  group('Notes', () {
    testWidgets('new note from a selection; empty body cannot be saved', (
      tester,
    ) async {
      final app = await pump(tester);
      await select(tester, [9, 10]);
      await tester.tap(find.byKey(const Key('bible-selection-note')));
      await settle(tester);
      expect(find.text('Новая нататка'), findsOneWidget);
      expect(
        find.text('Нататка захоўваецца на гэтай прыладзе'),
        findsOneWidget,
      );
      final save = find.byKey(const Key('note-save'));
      expect(tester.widget<TextButton>(save).onPressed, isNull);

      await tester.enterText(find.byKey(const Key('note-body-field')), '   ');
      await tester.pump();
      expect(tester.widget<TextButton>(save).onPressed, isNull);

      await tester.enterText(
        find.byKey(const Key('note-body-field')),
        'Заставацца ў любові.\nДругі радок',
      );
      await tester.enterText(
        find.byKey(const Key('note-title-field')),
        'Любоў',
      );
      await tester.pump();
      await tester.tap(save);
      await tester.tap(save); // a quick second tap saves nothing more
      await settle(tester);
      final note = app.store.read().notes.single;
      expect(note.body, 'Заставацца ў любові.\nДругі радок');
      expect(note.title, 'Любоў');
      expect(note.anchor.verses, [9, 10]);
      // Back where the editor was opened: the reader, now marked.
      expect(app.uri.path, '/bible');
      expect(find.byKey(const Key('bible-verse-saves-9')), findsOneWidget);
    });

    testWidgets('Back with a draft asks; unchanged editor leaves at once', (
      tester,
    ) async {
      final app = await pump(tester);
      await overflow(tester, 'Дадаць нататку да раздзела');
      expect(find.text('Увесь раздзел'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('note-body-field')),
        'Чарнавік',
      );
      await tester.pump();
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Захаваць нататку?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('note-leave-stay')));
      await settle(tester);
      expect(find.text('Чарнавік'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.tap(find.byKey(const Key('note-leave-discard')));
      await settle(tester);
      expect(app.store.read().notes, isEmpty);
      expect(app.uri.path, '/bible');

      await overflow(tester, 'Дадаць нататку да раздзела');
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Захаваць нататку?'), findsNothing);
      expect(app.uri.path, '/bible');
    });

    testWidgets('a write failure keeps the text and confirms nothing', (
      tester,
    ) async {
      final app = await pump(tester);
      await overflow(tester, 'Дадаць нататку да раздзела');
      await tester.enterText(
        find.byKey(const Key('note-body-field')),
        'Важнае',
      );
      await tester.pump();
      app.box.failNextWrite = true;
      await tester.tap(find.byKey(const Key('note-save')));
      await settle(tester);
      expect(
        find.text('Не ўдалося захаваць. Паспрабуйце яшчэ.'),
        findsOneWidget,
      );
      expect(find.text('Нататка захавана'), findsNothing);
      expect(find.text('Важнае'), findsOneWidget);
      expect(app.store.read().notes, isEmpty);
    });

    testWidgets('a second note to the same place: list, view, edit, delete', (
      tester,
    ) async {
      final app = await pump(tester);
      final anchor = BibleAnchor(
        versionId: 'bel',
        bookId: 'jn',
        chapter: 15,
        verses: [9],
      );
      final first = await app.personal.addNote(anchor, body: 'Першая');
      await app.personal.addNote(
        anchor,
        body: 'Доўгі тэкст ${'слова ' * 80} канцавое-слова',
      );
      await settle(tester);
      await select(tester, [9]);
      await tester.tap(find.byKey(const Key('bible-selection-note')));
      await settle(tester);
      expect(find.byKey(const Key('bible-saved-sheet')), findsOneWidget);
      expect(find.byKey(Key('saved-note-${first.id}')), findsOneWidget);
      expect(find.byKey(const Key('saved-new-note')), findsOneWidget);
      await tester.tap(find.byKey(Key('saved-note-${first.id}')));
      await settle(tester);
      expect(app.uri.path, bibleNoteLocation(first.id));
      expect(find.text('Першая'), findsOneWidget);

      await tester.tap(find.byKey(const Key('note-edit')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const Key('note-body-field')),
        'Змененая',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('note-save')));
      await settle(tester);
      expect(app.store.read().notes, hasLength(2));
      expect(app.store.read().note(first.id)?.body, 'Змененая');
      expect(app.store.read().note(first.id)?.createdAt, first.createdAt);

      // Search reaches the end of a long note.
      app.router.go(kBibleNotesLocation);
      await settle(tester);
      await tester.enterText(
        find.byKey(const Key('personal-search')),
        'канцавое',
      );
      await settle(tester);
      expect(find.byKey(Key('note-${first.id}')), findsNothing);
      expect(find.textContaining('Доўгі тэкст'), findsOneWidget);

      app.router.go(bibleNoteLocation(first.id));
      await settle(tester);
      await tester.tap(find.byKey(const Key('note-delete')));
      await settle(tester);
      expect(app.store.read().notes, hasLength(1));
    });
  });

  group('Lists', () {
    testWidgets('home counts, recent bookmarks and the last note', (
      tester,
    ) async {
      final app = await pump(tester);
      await app.personal.addBookmark(
        BibleAnchor.chapter(versionId: 'bel', bookId: 'jn', chapter: 15),
      );
      await app.personal.addBookmark(
        BibleAnchor(versionId: 'bel', bookId: 'jn', chapter: 15, verses: [9]),
      );
      await app.personal.addNote(
        BibleAnchor(versionId: 'bel', bookId: 'jn', chapter: 15, verses: [12]),
        body: 'Апошняя думка',
      );
      Hive.box('settings').put('bibleHighlight:bel:jn:15', {
        '1': 'amber',
        '2': 0, // legacy numeric value
      });
      app.container.invalidate(bibleHighlightsProvider);
      app.router.push(kBiblePersonalLocation);
      await settle(tester);
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel('Закладкі, 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Вылучаныя вершы, 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Гісторыя чытання'), findsOneWidget);
      semantics.dispose();
      expect(find.text('АПОШНІЯ ЗАКЛАДКІ'), findsOneWidget);
      expect(find.text('Апошняя думка'), findsOneWidget);
      expect(find.byKey(const Key('personal-home-hint')), findsNothing);
    });

    testWidgets('bookmarks: filters, search, rename, delete and open', (
      tester,
    ) async {
      final app = await pump(tester);
      final store = app.store;
      await app.personal.addBookmark(
        BibleAnchor.chapter(versionId: 'bel', bookId: 'jn', chapter: 15),
      );
      await app.personal.addBookmark(
        BibleAnchor(
          versionId: 'bel',
          bookId: 'rom',
          chapter: 8,
          verses: [38, 39],
        ),
      );
      app.router.push(kBibleBookmarksLocation);
      await settle(tester);
      expect(
        find.byKey(const Key('bookmark-bel:jn:15:chapter')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('bookmark-bel:rom:8:38,39')), findsOneWidget);
      expect(find.textContaining('Увесь раздзел'), findsOneWidget);

      await tester.tap(find.text('Раздзелы'));
      await settle(tester);
      expect(find.byKey(const Key('bookmark-bel:rom:8:38,39')), findsNothing);
      await tester.tap(find.text('Вершы'));
      await settle(tester);
      expect(find.byKey(const Key('bookmark-bel:jn:15:chapter')), findsNothing);
      await tester.tap(find.text('Усе'));
      await settle(tester);

      await tester.enterText(find.byKey(const Key('personal-search')), '8:38');
      await settle(tester);
      expect(find.byKey(const Key('bookmark-bel:jn:15:chapter')), findsNothing);
      await tester.enterText(
        find.byKey(const Key('personal-search')),
        'зусім іншае',
      );
      await settle(tester);
      expect(find.text('Нічога не знойдзена'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('personal-search')), '');
      await settle(tester);

      await tester.tap(
        find.byKey(const Key('bookmark-menu-bel:jn:15:chapter')),
      );
      await settle(tester);
      await tester.tap(find.text('Змяніць назву'));
      await settle(tester);
      await tester.enterText(
        find.byKey(const Key('bookmark-title-field')),
        'Лоза',
      );
      await tester.tap(find.byKey(const Key('bookmark-title-save')));
      await settle(tester);
      expect(find.text('Лоза'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('bookmark-menu-bel:jn:15:chapter')),
      );
      await settle(tester);
      await tester.tap(find.text('Выдаліць'));
      await settle(tester);
      expect(store.read().bookmarks.single.anchor.bookId, 'rom');

      await tester.tap(find.byKey(const Key('bookmark-bel:rom:8:38,39')));
      await settle(tester);
      expect(app.uri.path, '/bible');
      expect(app.uri.queryParameters, {
        'version': 'bel',
        'book': 'rom',
        'chapter': '8',
        'verse': '38',
      });
    });

    testWidgets('a save of the other translation opens that translation', (
      tester,
    ) async {
      final app = await pump(tester);
      await app.personal.addBookmark(
        BibleAnchor(versionId: 'ru', bookId: 'jo', chapter: 3, verses: [16]),
      );
      await app.personal.addBookmark(
        BibleAnchor(versionId: 'bel', bookId: 'jn', chapter: 3, verses: [16]),
      );
      app.router.push(kBibleBookmarksLocation);
      await settle(tester);
      expect(find.text('РУС'), findsOneWidget);
      expect(find.text('БЕЛ'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bookmark-ru:jo:3:16')));
      await settle(tester);
      expect(app.uri.queryParameters, {
        'version': 'ru',
        'book': 'jo',
        'chapter': '3',
        'verse': '16',
      });
      expect(find.text('Иоанна'), findsNothing); // not a guessed label
    });

    testWidgets('a place missing from the text is reported, save kept', (
      tester,
    ) async {
      final app = await pump(tester);
      await app.personal.addBookmark(
        BibleAnchor(versionId: 'bel', bookId: 'zzz', chapter: 2, verses: [1]),
      );
      app.router.push(kBibleBookmarksLocation);
      await settle(tester);
      await tester.tap(find.byKey(const Key('bookmark-bel:zzz:2:1')));
      await settle(tester);
      expect(app.uri.path, kBibleBookmarksLocation);
      expect(find.textContaining('Запіс захаваны'), findsOneWidget);
      expect(app.store.read().bookmarks, hasLength(1));
    });

    testWidgets(
      'highlights: groups, filter, change from list shows in reader',
      (tester) async {
        final app = await pump(tester);
        Hive.box('settings').put('bibleHighlight:bel:jn:15', {
          '9': 'amber',
          '10': 'amber',
          '12': 'amber',
          '13': 'sky',
        });
        app.container.invalidate(bibleHighlightsProvider);
        app.router.push(kBibleHighlightsLocation);
        await settle(tester);
        expect(
          find.byKey(const Key('highlight-bel:jn:15:9,10')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('highlight-bel:jn:15:12')), findsOneWidget);
        expect(find.byKey(const Key('highlight-bel:jn:15:13')), findsOneWidget);

        await tester.tap(find.byKey(const Key('highlight-filter-sky')));
        await settle(tester);
        expect(find.byKey(const Key('highlight-bel:jn:15:9,10')), findsNothing);
        await tester.tap(find.byKey(const Key('highlight-filter-all')));
        await settle(tester);

        await tester.tap(
          find.byKey(const Key('highlight-menu-bel:jn:15:9,10')),
        );
        await settle(tester);
        await tester.tap(find.text('Колер: ружовы'));
        await settle(tester);
        expect(Hive.box('settings').get('bibleHighlight:bel:jn:15'), {
          '9': 'rose',
          '10': 'rose',
          '12': 'amber',
          '13': 'sky',
        });
        await tester.tap(find.byKey(const Key('highlight-menu-bel:jn:15:12')));
        await settle(tester);
        await tester.tap(find.text('Прыбраць вылучэнне'));
        await settle(tester);
        expect(app.container.read(bibleHighlightsProvider)['bel:jn:15'], {
          9: 'rose',
          10: 'rose',
          13: 'sky',
        });
        await tester.pump(const Duration(milliseconds: 500));
        await settle(tester);
        expect(find.text('Вылучэнне прыбрана'), findsOneWidget);
        await tester.tap(find.text('Адмяніць').last);
        await settle(tester);
        expect(
          app.container.read(bibleHighlightsProvider)['bel:jn:15']?[12],
          'amber',
        );
      },
    );
  });

  group('History', () {
    testWidgets('records the opened chapter; off and clear keep other data', (
      tester,
    ) async {
      final app = await pump(tester);
      await settle(tester);
      expect(app.store.read().history.single.chapter, 15);
      // Opening «Мая Біблія» and coming back records nothing new.
      await tester.tap(find.byKey(const Key('bible-personal-open')));
      await settle(tester);
      await tester.tap(find.text('Гісторыя чытання'));
      await settle(tester);
      expect(find.text('СЁННЯ'), findsOneWidget);
      expect(find.text('15 раздзел'), findsWidgets);
      await app.personal.addBookmark(
        BibleAnchor.chapter(versionId: 'bel', bookId: 'jn', chapter: 15),
      );

      await tester.tap(find.byKey(const Key('history-menu')));
      await settle(tester);
      await tester.tap(find.text('Захоўваць гісторыю чытання'));
      await settle(tester);
      expect(find.byKey(const Key('history-disabled')), findsOneWidget);
      expect(app.store.read().history, hasLength(1));

      await tester.tap(find.byKey(const Key('history-menu')));
      await settle(tester);
      await tester.tap(find.text('Ачысціць гісторыю'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('history-clear-confirm')));
      await settle(tester);
      final state = app.store.read();
      expect(state.history, isEmpty);
      expect(state.bookmarks, hasLength(1));
      expect(state.historyEnabled, isFalse);
      expect(find.byKey(const Key('history-last-place')), findsOneWidget);
    });
  });

  group('Layout', () {
    for (final (width, scale) in [(320.0, 1.0), (360.0, 2.0), (320.0, 2.0)]) {
      testWidgets('no overflow at $width dp and ${scale * 100}% text', (
        tester,
      ) async {
        final app = await pump(
          tester,
          size: Size(width, 720),
          textScale: scale,
        );
        await app.personal.addBookmark(
          BibleAnchor.chapter(versionId: 'bel', bookId: 'jn', chapter: 15),
        );
        await app.personal.addNote(
          BibleAnchor(versionId: 'bel', bookId: 'jn', chapter: 15, verses: [9]),
          title: 'Доўгая назва нататкі, каб праверыць перанос радкоў',
          body: 'Тэкст ' * 40,
        );
        await select(tester, [9]);
        expect(tester.takeException(), isNull);
        for (final key in [
          'bible-selection-bookmark',
          'bible-selection-note',
          'bible-selection-copy',
          'bible-selection-share',
          'bible-highlight-clear',
        ]) {
          final rect = tester.getRect(find.byKey(Key(key)));
          expect(rect.left, greaterThanOrEqualTo(0), reason: key);
          expect(rect.right, lessThanOrEqualTo(width), reason: key);
        }
        await tester.tap(find.byKey(const Key('bible-highlight-cancel')));
        await settle(tester);
        for (final location in [
          kBiblePersonalLocation,
          kBibleBookmarksLocation,
          kBibleNotesLocation,
          kBibleHighlightsLocation,
          kBibleHistoryLocation,
          bibleNewNoteLocation(
            BibleAnchor(
              versionId: 'bel',
              bookId: 'jn',
              chapter: 15,
              verses: [9, 10],
            ),
          ),
        ]) {
          app.router.go(location);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: location);
        }
      });
    }

    testWidgets('dark theme renders the home and the toolbar', (tester) async {
      final app = await pump(tester, brightness: Brightness.dark);
      await select(tester, [3]);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('bible-highlight-cancel')));
      await settle(tester);
      app.router.push(kBiblePersonalLocation);
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
