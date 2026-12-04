import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/main.dart' show buildAppTheme;
import 'package:mybrev_flutter/navigation/bible_navigation.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/screens/bible_chapter_screen.dart';
import 'package:mybrev_flutter/services/bible_seed_loader.dart';
import 'package:mybrev_flutter/theme/app_theme.dart';
import 'package:mybrev_flutter/theme/app_theme_preference.dart';

/// «Мая Біблія» web smoke (AGENTS.md: Chrome visual check of Flutter Web).
///
///   flutter run -d chrome -t tool/bible_personal_smoke.dart --web-port 5241
///   http://localhost:5241/#/bible?version=bel&book=jn&chapter=15
///   …?theme=dark for the dark theme
///
/// The real reader and «Мая Біблія» screens on the bundled Bible text. Never
/// connects to Firebase; all saves are a fictional fixture kept in memory.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await Hive.initFlutter();
  await Hive.openBox('settings', bytes: Uint8List(0));
  for (final lang in ['bel', 'ru']) {
    BibleRepository.setData(lang, await BibleSeedLoader.load(lang: lang));
  }

  final box = MemoryBiblePersonalBox();
  await _seed(box);

  final dark =
      Uri.base.queryParameters['theme'] == 'dark' ||
      Uri.base.fragment.contains('theme=dark');
  final preference = dark ? AppThemePreference.dark : AppThemePreference.light;
  final schemes = AppPalette.schemesFor(preference);

  BibleChapterScreen reader(GoRouterState state) => BibleChapterScreen(
    versionId: state.uri.queryParameters['version'] ?? 'bel',
    bookId: state.uri.queryParameters['book'] ?? 'jn',
    chapter: int.tryParse(state.uri.queryParameters['chapter'] ?? '') ?? 15,
  );
  final router = GoRouter(
    initialLocation: BibleNavigation.route(
      BibleLocation(versionId: 'bel', bookId: 'jn', chapter: 15),
    ),
    routes: [
      GoRoute(
        path: '/bible',
        builder: (_, state) => reader(state),
        routes: biblePersonalRoutes(
          (state, child) =>
              MaterialPage<void>(key: state.pageKey, child: child),
        ),
      ),
    ],
  );

  runApp(
    ProviderScope(
      overrides: [biblePersonalBoxProvider.overrideWithValue(box)],
      child: MaterialApp.router(
        title: 'Мая Біблія — smoke',
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        theme: buildAppTheme(schemes.theme, preference: preference),
        darkTheme: buildAppTheme(schemes.darkTheme, preference: preference),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('be')],
        locale: const Locale('be'),
      ),
    ),
  );
}

BibleAnchor _a(
  String book,
  int chapter,
  List<int> verses, [
  String v = 'bel',
]) => BibleAnchor(versionId: v, bookId: book, chapter: chapter, verses: verses);

/// Fictional saves on different days (no real personal data).
Future<void> _seed(MemoryBiblePersonalBox box) async {
  final now = DateTime.now();
  BiblePersonalStore at(Duration ago) =>
      BiblePersonalStore(box, clock: () => now.subtract(ago));
  await at(const Duration(days: 12)).addBookmark(_a('rom', 8, [38, 39]));
  await at(const Duration(days: 6)).addBookmark(_a('jn', 3, [16]));
  await at(const Duration(days: 2)).addBookmark(_a('mt', 5, [3, 5, 9]));
  await at(const Duration(days: 1)).addBookmark(_a('jn', 15, [12]));
  await at(const Duration(days: 9)).addBookmark(
    BibleAnchor.chapter(versionId: 'bel', bookId: 'ps', chapter: 23),
  );
  await at(const Duration(days: 4)).addBookmark(_a('jo', 3, [16], 'ru'));
  await at(const Duration(days: 8)).addNote(
    _a('rom', 8, [38, 39]),
    title: 'Нішто не аддзеліць',
    body: 'Перачытваю гэтыя словы, калі цяжка.\nЗапомніць на кожны дзень.',
  );
  await at(const Duration(hours: 5)).addNote(
    _a('jn', 15, [9, 10]),
    title: 'Заставацца ў любові',
    body: 'Не толькі адчуванне, але і вернасць запаведзям.',
  );
  for (final (ago, book, chapter) in [
    (const Duration(days: 1), 'rom', 8),
    (const Duration(days: 4), 'mt', 5),
  ]) {
    await at(ago).recordOpen(versionId: 'bel', bookId: book, chapter: chapter);
  }
  final highlights = BibleHighlightStore(Hive.box('settings'));
  await highlights.writeChapter('bel:jn:15', {
    5: 'leaf',
    9: 'amber',
    10: 'amber',
    12: 'rose',
    13: 'sky',
  });
}
