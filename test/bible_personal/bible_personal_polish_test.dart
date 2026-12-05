import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/services/bible_seed_loader.dart';

/// A `settings` box whose next [put] can be held or made to fail.
class _ControlledBox implements Box<dynamic> {
  _ControlledBox(this.inner);

  final Box<dynamic> inner;
  Completer<void>? hold;
  bool failNext = false;

  @override
  Iterable<dynamic> get keys => inner.keys;

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      inner.get(key, defaultValue: defaultValue);

  @override
  Future<void> put(dynamic key, dynamic value) async {
    final gate = hold;
    hold = null;
    final fail = failNext;
    failNext = false;
    if (gate != null) await gate.future;
    if (fail) throw StateError('write failed');
    await inner.put(key, value);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

BibleAnchor _jn(List<int> verses) =>
    BibleAnchor(versionId: 'bel', bookId: 'jn', chapter: 15, verses: verses);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    BibleRepository.setData('bel', await BibleSeedLoader.load(lang: 'bel'));
    BibleRepository.setData('ru', await BibleSeedLoader.load(lang: 'ru'));
  });

  group('Scripture references', () {
    test('a save is available only when every saved verse exists', () {
      expect(anchorAvailable(_jn([9, 10])), isTrue);
      expect(
        anchorAvailable(
          BibleAnchor.chapter(versionId: 'bel', bookId: 'jn', chapter: 15),
        ),
        isTrue,
      );
      expect(anchorAvailable(_jn([9, 999])), isFalse);
      expect(
        anchorAvailable(
          BibleAnchor.chapter(versionId: 'bel', bookId: 'jn', chapter: 99),
        ),
        isFalse,
      );
      expect(
        anchorAvailable(
          BibleAnchor(versionId: 'bel', bookId: 'zz', chapter: 1, verses: [1]),
        ),
        isFalse,
      );
    });

    test(
      'one psalm is cited in the singular; the book name still finds it',
      () {
        final bel = BibleAnchor.chapter(
          versionId: 'bel',
          bookId: 'ps',
          chapter: 23,
        );
        final ru = BibleAnchor.chapter(
          versionId: 'ru',
          bookId: 'ps',
          chapter: 23,
        );
        expect(anchorReference(bel), 'Псальм 23');
        expect(anchorReference(ru), 'Псалом 23');
        expect(matchesSearch('Псальмаў 23', anchorSearchFields(bel)), isTrue);
        expect(matchesSearch('псальм', anchorSearchFields(bel)), isTrue);
        expect(
          anchorReference(_jn([9, 10])),
          startsWith('Евангелле паводле Яна'),
        );
      },
    );
  });

  group('Verse highlights', () {
    late Box<dynamic> settings;
    late _ControlledBox box;
    late MemoryBiblePersonalBox personalBox;
    late ProviderContainer container;
    var now = DateTime.utc(2026, 12, 5, 10);
    const key = 'bel:jn:15';

    setUp(() async {
      settings = await Hive.openBox(
        'settings-${DateTime.now().microsecondsSinceEpoch}',
        bytes: Uint8List(0),
      );
      box = _ControlledBox(settings);
      personalBox = MemoryBiblePersonalBox();
      now = DateTime.utc(2026, 12, 5, 10);
      container = ProviderContainer(
        overrides: [
          bibleHighlightBoxProvider.overrideWithValue(box),
          biblePersonalBoxProvider.overrideWithValue(personalBox),
          biblePersonalClockProvider.overrideWithValue(() => now),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await settings.close();
    });

    BibleHighlightsController highlights() =>
        container.read(bibleHighlightsProvider.notifier);
    Map<int, DateTime> times() =>
        container.read(biblePersonalProvider).highlightTimes[key] ?? const {};

    test('an earlier failed write does not undo a later change', () async {
      final gate = Completer<void>();
      box
        ..hold = gate
        ..failNext = true;
      final first = highlights().apply(key, [5], 'amber');
      final second = highlights().apply(key, [7], 'sky');
      expect(container.read(bibleHighlightsProvider)[key], {
        5: 'amber',
        7: 'sky',
      });

      gate.complete();
      await expectLater(first, throwsStateError);
      await second;

      expect(container.read(bibleHighlightsProvider)[key], {7: 'sky'});
      expect(BibleHighlightStore(box).readAll()[key], {7: 'sky'});
      // No time for the color that was never stored.
      expect(times().keys, [7]);
    });

    test('undo puts back colors and times, also a missing time', () async {
      await BibleHighlightStore(
        settings,
      ).writeChapter(key, {5: 'amber', 6: 'rose'});
      final earlier = DateTime.utc(2026, 11, 1, 8);
      await BiblePersonalStore(
        personalBox,
      ).setHighlightTimes(key, {6: earlier});
      container.invalidate(bibleHighlightsProvider);
      container.invalidate(biblePersonalProvider);

      now = DateTime.utc(2026, 12, 5, 12);
      final before = await highlights().apply(key, [5, 6], 'leaf');
      expect(container.read(bibleHighlightsProvider)[key], {
        5: 'leaf',
        6: 'leaf',
      });
      expect(times(), {5: now, 6: now});

      await highlights().restore(before);
      expect(container.read(bibleHighlightsProvider)[key], {
        5: 'amber',
        6: 'rose',
      });
      expect(BibleHighlightStore(box).readAll()[key], {5: 'amber', 6: 'rose'});
      // Verse 5 is an old highlight without a time: none is invented.
      expect(times(), {6: earlier});
    });
  });
}
