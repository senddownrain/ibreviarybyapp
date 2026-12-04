// «Мая Біблія» visual acceptance harness (iOS Simulator / Android emulator).
//
// Runs the real app, walks the personal Bible states and at each one asks
// `scripts/bible_personal_capture_server.py` (started by
// `scripts/bible_personal_capture.sh`) to capture the device screen
// (`xcrun simctl io … screenshot` or `adb exec-out screencap`), holding the
// frame until the PNG is saved.
//
// The fixture is fictional and exists only in this harness: it clears the
// personal box and verse highlights of the test device first, then adds
// made-up bookmarks, notes, highlights and history. Verse texts come from the
// bundled Bible corpus.
//
// Pass: --dart-define=BP_PASS=main|dark|large|narrow (text size and device
// width are set by the host; the pass only picks the states and theme).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/main.dart' as app;
import 'package:mybrev_flutter/navigation/bible_navigation.dart';
import 'package:mybrev_flutter/router/router.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/theme/app_theme_controller.dart';
import 'package:mybrev_flutter/theme/app_theme_preference.dart';

const _pass = String.fromEnvironment('BP_PASS', defaultValue: 'main');

/// `host:port` of scripts/bible_personal_capture_server.py; empty: only log.
const _captureHost = String.fromEnvironment('BP_HOST');

/// Asks the host to capture the screen and waits until the PNG is saved.
Future<void> _host(String path) async {
  if (_captureHost.isEmpty) return;
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse('http://$_captureHost$path'));
    final response = await request.close();
    await response.drain<void>();
  } catch (error) {
    // ignore: avoid_print
    print('BP_HOST_ERROR::$path::$error');
  } finally {
    client.close();
  }
}

BibleAnchor _a(
  String book,
  int chapter,
  List<int> verses, [
  String v = 'bel',
]) => BibleAnchor(versionId: v, bookId: book, chapter: chapter, verses: verses);

String _reader(String book, int chapter, {int? verse, String v = 'bel'}) =>
    BibleNavigation.route(
      BibleLocation(versionId: v, bookId: book, chapter: chapter, verse: verse),
    );

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Мая Біблія screens ($_pass)', (tester) async {
    final h = _Harness(tester);
    app.main();
    await h.start();
    if (_pass == 'dark') {
      appThemePreferenceController.value = AppThemePreference.dark;
    } else {
      appThemePreferenceController.value = AppThemePreference.light;
    }
    await h.settle();
    await h.clearAll();

    switch (_pass) {
      case 'main':
        await h.mainPass();
      default:
        await h.extraPass(_pass);
    }
    h.log('BP_DONE::$_pass');
  }, timeout: const Timeout(Duration(minutes: 20)));
}

class _Harness {
  _Harness(this.tester);

  final WidgetTester tester;

  void log(String line) {
    // ignore: avoid_print
    print(line);
    if (!line.startsWith('BP_SHOT::')) {
      unawaited(_host('/log/${Uri.encodeComponent(line)}'));
    }
  }

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp).first));

  BiblePersonalController get personal =>
      container.read(biblePersonalProvider.notifier);

  BibleHighlightsController get highlights =>
      container.read(bibleHighlightsProvider.notifier);

  Future<void> settle([
    Duration duration = const Duration(milliseconds: 1400),
  ]) async {
    final end = DateTime.now().add(duration);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<bool> waitFor(Finder finder, Duration timeout, String label) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      if (finder.evaluate().isNotEmpty) return true;
    }
    log('BP_BLOCKED::$label::not visible after ${timeout.inSeconds}s');
    return false;
  }

  /// App started, first-launch choice and the tour invitation out of the way.
  Future<void> start() async {
    await waitFor(find.byType(MaterialApp), const Duration(seconds: 60), 'app');
    await settle(const Duration(seconds: 3));
    if (HiveService.needsOnboarding) {
      await HiveService.settingsBox.put(
        HiveService.onboardingKey,
        HiveService.onboardingDone,
      );
    }
    router.go(_reader('jn', 15));
    await waitFor(
      find.byKey(const Key('bible-verse-1')),
      const Duration(seconds: 60),
      'reader',
    );
    await settle(const Duration(seconds: 2));
    final decline = find.byKey(const Key('tour-invite-decline'));
    if (decline.evaluate().isNotEmpty) {
      await tester.tap(decline.first, warnIfMissed: false);
      await settle();
    }
  }

  /// Test device only: starts from no personal data at all.
  Future<void> clearAll() async {
    if (Hive.isBoxOpen(kBiblePersonalBoxName)) {
      await Hive.box<String>(kBiblePersonalBoxName).clear();
    }
    final settings = HiveService.settingsBox;
    for (final key in settings.keys.toList()) {
      if (key is String && key.startsWith(kBibleHighlightPrefix)) {
        await settings.delete(key);
      }
    }
    container
      ..invalidate(biblePersonalProvider)
      ..invalidate(bibleHighlightsProvider);
    await settle(const Duration(milliseconds: 400));
  }

  Future<void> shot(String name) async {
    await settle(const Duration(milliseconds: 900));
    log('BP_SHOT::$name');
    if (_captureHost.isEmpty) {
      await settle(const Duration(milliseconds: 2800));
    } else {
      await _host('/shot/$name');
    }
  }

  void clearMessages() {
    for (final element in find.byType(ScaffoldMessenger).evaluate()) {
      (element as StatefulElement).state is ScaffoldMessengerState
          ? (element.state as ScaffoldMessengerState).clearSnackBars()
          : null;
    }
  }

  Future<void> go(String location) async {
    clearMessages();
    router.go(location);
    await settle(const Duration(milliseconds: 1800));
  }

  Future<void> push(String location) async {
    clearMessages();
    router.push(location);
    await settle(const Duration(milliseconds: 1800));
  }

  Future<bool> tapKey(String key, [String? state]) async {
    final finder = find.byKey(Key(key));
    if (finder.evaluate().isEmpty) {
      log('BP_BLOCKED::${state ?? key}::missing $key');
      return false;
    }
    await tester.ensureVisible(finder.first);
    await tester.pump();
    await tester.tap(finder.first, warnIfMissed: false);
    await settle();
    return true;
  }

  Future<bool> tapText(String text, [String? state]) async {
    final finder = find.text(text);
    if (finder.evaluate().isEmpty) {
      log('BP_BLOCKED::${state ?? text}::missing "$text"');
      return false;
    }
    await tester.tap(finder.last, warnIfMissed: false);
    await settle();
    return true;
  }

  Future<void> back() async {
    clearMessages();
    await tester.binding.handlePopRoute();
    await settle();
  }

  Future<void> select(List<int> verses) async {
    for (final verse in verses) {
      final row = find.byKey(Key('bible-verse-$verse'));
      if (row.evaluate().isEmpty) {
        log('BP_BLOCKED::select::missing verse $verse');
        return;
      }
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row, warnIfMissed: false);
      await settle(const Duration(milliseconds: 500));
    }
    await settle();
  }

  Future<void> cancelSelection() async {
    final cancel = find.byKey(const Key('bible-highlight-cancel'));
    if (cancel.evaluate().isNotEmpty) {
      await tester.tap(cancel.first, warnIfMissed: false);
      await settle();
    }
  }

  Future<void> scrollReader(double dy) async {
    final row = find.byKey(const Key('bible-verse-2'));
    if (row.evaluate().isEmpty) return;
    await tester.drag(row, Offset(0, -dy), warnIfMissed: false);
    await settle();
  }

  /// Fictional saves on different days; verse text comes from the corpus.
  Future<void> seed({bool historyDays = true}) async {
    final box = container.read(biblePersonalBoxProvider);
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

    await at(const Duration(days: 8)).addNote(
      _a('rom', 8, [38, 39]),
      title: 'Нішто не аддзеліць',
      body:
          'Перачытваю гэтыя словы, калі цяжка. Ні смерць, ні жыццё — і '
          'ніякае іншае стварэнне.\nЗапомніць на кожны дзень.',
    );
    await at(const Duration(days: 3)).addNote(
      BibleAnchor.chapter(versionId: 'bel', bookId: 'ps', chapter: 23),
      body:
          'Псальм на вечар: спакой і давер. Прачытаць павольна, '
          'з паўзамі пасля кожнага верша.',
    );
    await at(const Duration(hours: 5)).addNote(
      _a('jn', 15, [9, 10]),
      title: 'Заставацца ў любові',
      body:
          'Не толькі адчуванне, але і вернасць запаведзям. '
          'Што гэта значыць для мяне сёння?',
    );

    if (historyDays) {
      for (final (ago, book, chapter) in [
        (const Duration(days: 1), 'rom', 8),
        (const Duration(days: 1, hours: 2), 'ps', 23),
        (const Duration(days: 4), 'mt', 5),
        (const Duration(days: 11), 'jn', 3),
      ]) {
        await at(
          ago,
        ).recordOpen(versionId: 'bel', bookId: book, chapter: chapter);
      }
    }
    container.invalidate(biblePersonalProvider);

    await highlights.apply('bel:jn:15', [9, 10], 'amber');
    await highlights.apply('bel:jn:15', [12], 'rose');
    await highlights.apply('bel:jn:15', [13], 'sky');
    await highlights.apply('bel:jn:15', [5], 'leaf');
    await highlights.apply('bel:rom:8', [28], 'sky');
    await highlights.apply('bel:ps:23', [1, 2, 3], 'leaf');
    await settle(const Duration(milliseconds: 600));
  }

  Future<void> mainPass() async {
    // Empty states first: a clean installation.
    await go(_reader('jn', 15));
    await push(kBiblePersonalLocation);
    await shot('09-personal-home-empty');
    await push(kBibleBookmarksLocation);
    await shot('27-empty-bookmarks');
    await go(kBibleNotesLocation);
    await shot('28-empty-notes');
    await go(kBibleHighlightsLocation);
    await shot('29-empty-highlights');
    await go(kBibleHistoryLocation);
    await personal.clearHistory();
    await settle();
    await shot('30-empty-history');

    await seed();

    // Reader.
    await go(_reader('jn', 15));
    await shot('02-reader-entry-full');
    await scrollReader(260);
    await shot('01-reader-entry-compact');
    await go(_reader('jn', 15));
    if (await tapKey('app-overflow-open', '03-reader-overflow')) {
      await shot('03-reader-overflow');
      if (await tapText('Дадаць раздзел у закладкі', '06-chapter-bookmarked')) {
        await settle(const Duration(milliseconds: 600));
        await shot('06-chapter-bookmarked');
      }
    }
    clearMessages();
    await select([11]);
    await shot('04-selection-single');
    await cancelSelection();
    await select([14, 15, 16]);
    await shot('05-selection-multiple');
    await cancelSelection();
    await go(_reader('jn', 15, verse: 9));
    await shot('07-reader-annotations');

    // Home and bookmarks.
    await push(kBiblePersonalLocation);
    await shot('08-personal-home');
    await push(kBibleBookmarksLocation);
    await shot('10-bookmarks-all');
    if (await tapText('Раздзелы', '11-bookmarks-chapters')) {
      await shot('11-bookmarks-chapters');
      await tapText('Усе');
    }
    if (await tapKey('bookmark-menu-bel:mt:5:3,5,9', '12-bookmark-actions')) {
      await shot('12-bookmark-actions');
      if (await tapText('Змяніць назву', '12b-bookmark-rename')) {
        await shot('12b-bookmark-rename');
        await back();
      }
    }

    // Notes.
    await go(_reader('jn', 15));
    await select([4, 5]);
    if (await tapKey('bible-selection-note', '13-note-create-verses')) {
      await settle(const Duration(milliseconds: 1200));
      await shot('13-note-create-verses');
      await tester.tap(
        find.byKey(const Key('note-body-field')),
        warnIfMissed: false,
      );
      await settle();
      await tester.enterText(
        find.byKey(const Key('note-body-field')),
        'Без Яго нічога не магу. Трымацца лазы — '
        'гэта штодзённая малітва.',
      );
      await settle();
      await shot('15-note-editor-keyboard');
      await back();
      await tapKey('note-leave-discard');
    }
    await go(_reader('jn', 15));
    if (await tapKey('app-overflow-open', '14-note-create-chapter')) {
      if (await tapText('Дадаць нататку да раздзела')) {
        await settle(const Duration(milliseconds: 1200));
        await shot('14-note-create-chapter');
        await back();
      }
    }
    await go(kBibleNotesLocation);
    await shot('16-notes-list');
    final notes = container.read(biblePersonalProvider).notes;
    final romans = notes.where((n) => n.anchor.bookId == 'rom').firstOrNull;
    if (romans != null) {
      await push(bibleNoteLocation(romans.id));
      await shot('17-note-detail');
      if (await tapKey('note-edit', '18-note-edit')) {
        await settle(const Duration(milliseconds: 800));
        await shot('18-note-edit');
        await back();
      }
    }
    await go(kBibleNotesLocation);
    final search = find.byKey(const Key('personal-search'));
    if (search.evaluate().isNotEmpty) {
      await tester.enterText(search.first, 'псальм');
      await settle();
      await shot('26-personal-search');
    }

    // Highlights.
    await go(kBibleHighlightsLocation);
    await shot('19-highlights-all');
    if (await tapKey('highlight-filter-amber', '20-highlights-filter')) {
      await shot('20-highlights-filter');
    }

    // History: a real opening today (the reader had stayed on John 15).
    await go(_reader('jn', 14));
    await go(_reader('jn', 15));
    await push(kBibleHistoryLocation);
    await shot('21-history');
    if (await tapKey('history-menu', '22-history-settings')) {
      await shot('22-history-settings');
      if (await tapText('Захоўваць гісторыю чытання')) {
        await shot('22b-history-disabled');
        await personal.setHistoryEnabled(true);
        await settle();
      }
    }

    // Opening saves.
    await go(kBibleBookmarksLocation);
    if (await tapKey('bookmark-bel:rom:8:38,39', '23-open-saved-verse')) {
      await settle(const Duration(milliseconds: 1200));
      await shot('23-open-saved-verse');
    }
    await go(kBibleBookmarksLocation);
    if (await tapKey('bookmark-bel:ps:23:chapter', '24-open-saved-chapter')) {
      await settle(const Duration(milliseconds: 1200));
      await shot('24-open-saved-chapter');
    }

    // Both translations.
    await personal.addBookmark(_a('jo', 3, [16], 'ru'));
    await personal.addNote(
      _a('jo', 3, [16], 'ru'),
      body: 'Параўнаць з беларускім перакладам.',
    );
    await go(kBibleBookmarksLocation);
    await tapKey('personal-sort');
    await tapText('Па парадку кніг Бібліі');
    await shot('25-mixed-translations');
  }

  /// Dark, 200 % text and narrow devices: the key states only.
  Future<void> extraPass(String pass) async {
    await seed();
    await go(_reader('jn', 15));
    await shot('$pass-01-reader-entry');
    if (await tapKey('app-overflow-open')) {
      await shot('$pass-02-reader-overflow');
      await back();
    }
    await go(_reader('jn', 15));
    await select([12, 13]);
    await shot('$pass-03-selection');
    if (pass == 'large') {
      // Every toolbar action reachable: the lower part of the toolbar.
      await scrollReader(200);
      await shot('$pass-03b-selection-scrolled');
    }
    await cancelSelection();
    await push(kBiblePersonalLocation);
    await shot('$pass-04-personal-home');
    if (pass != 'dark') {
      final scrollable = find.byType(Scrollable).hitTestable();
      if (scrollable.evaluate().isNotEmpty) {
        await tester.drag(scrollable.first, const Offset(0, -500));
        await settle();
        await shot('$pass-04b-personal-home-scrolled');
      }
    }
    await go(kBibleBookmarksLocation);
    await shot('$pass-05-bookmarks');
    await go(kBibleNotesLocation);
    await shot('$pass-06-notes');
    await go(_reader('jn', 15));
    await select([4, 5]);
    if (await tapKey('bible-selection-note')) {
      await settle(const Duration(milliseconds: 1200));
      await tester.tap(
        find.byKey(const Key('note-body-field')),
        warnIfMissed: false,
      );
      await settle();
      await tester.enterText(
        find.byKey(const Key('note-body-field')),
        'Без Яго нічога не магу.',
      );
      await settle();
      await shot('$pass-07-note-editor-keyboard');
      await back();
      await tapKey('note-leave-discard');
    }
    await go(kBibleHighlightsLocation);
    await shot('$pass-08-highlights');
    await go(_reader('jn', 14));
    await go(_reader('jn', 15));
    await push(kBibleHistoryLocation);
    await shot('$pass-09-history');
  }
}
