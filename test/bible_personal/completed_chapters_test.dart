import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/services/bible_seed_loader.dart';

BibleAnchor _anchor(String book, int chapter, List<int> verses) => BibleAnchor(
  versionId: 'bel',
  bookId: book,
  chapter: chapter,
  verses: verses,
);

/// Bookmarks, notes and highlights made before Ps 119 and Dn 3 were completed
/// keep their stored numbers and stay on the same text.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    BibleRepository.setData('bel', await BibleSeedLoader.load(lang: 'bel'));
  });

  test('every old number still names a verse, new verses never reuse one', () {
    for (final (book, chapter, before, after) in [
      ('ps', 119, 154, 176),
      ('dn', 3, 33, 100),
    ]) {
      final verses = BibleRepository.getChapter('bel', book, chapter);
      expect(verses.map((v) => v.verse), [for (var i = 1; i <= after; i++) i]);
      final ids = verses.map((v) => v.id).toSet();
      expect(ids, hasLength(after));
      expect(ids.where((id) => id <= before), hasLength(before));
      expect(ids.where((id) => id > before && id <= 1000), isEmpty);
      // Old verses keep their order among themselves.
      final old = [
        for (final v in verses)
          if (v.id <= before) v.id,
      ];
      expect(old, [for (var i = 1; i <= before; i++) i]);
    }
  });

  test('an old save opens its own verse and shows the printed number', () {
    // The first verse stored before 02C was the second printed one.
    final psalm = _anchor('ps', 119, [1, 2]);
    expect(anchorAvailable(psalm), isTrue);
    expect(anchorVerses(psalm).map((v) => v.verse), [2, 3]);
    expect(plainReference(psalm), 'Псальм 119, 2–3');
    expect(anchorShareText(psalm), contains('\n2 '));
    expect(psalm.key, _anchor('ps', 119, [2, 1]).key);

    final daniel = _anchor('dn', 3, [23, 24]);
    expect(anchorVerses(daniel).map((v) => v.verse), [23, 91]);
    expect(plainReference(daniel), endsWith(' 3, 23.91'));
    expect(anchorVerses(_anchor('dn', 3, [33])).single.verse, 100);
  });

  test('a new verse is saved apart from every old one', () {
    final verse = BibleRepository.getChapter('bel', 'dn', 3)[23];
    expect(verse.verse, 24);
    final anchor = _anchor('dn', 3, [verse.id]);
    expect(anchor.key, isNot(_anchor('dn', 3, [24]).key));
    expect(plainReference(anchor), endsWith(' 3, 24'));
    final mixed = _anchor('dn', 3, [23, verse.id]);
    expect(plainReference(mixed), endsWith(' 3, 23–24'));
    expect(anchorFirstVerse(_anchor('dn', 3, [24, verse.id])), verse.id);
    expect(compareBibleOrder(anchor, _anchor('dn', 3, [24])), lessThan(0));
  });

  test('highlights are grouped by the printed numbers', () {
    final groups = groupHighlights({
      'bel:dn:3': {23: 'yellow', 24: 'yellow', 1024: 'yellow'},
    }, const {});
    expect(groups.map((g) => plainReference(g.anchor).split(', ').last), [
      '23–24',
      '91',
    ]);
  });

  test('other chapters keep one number for text and saves', () {
    final books =
        (jsonDecode(
                  utf8.decode(
                    gzip.decode(
                      File('assets/bible_seed_bel.json.gz').readAsBytesSync(),
                    ),
                  ),
                )
                as Map)['books']
            as List;
    final own = <String>{};
    for (final book in books.cast<Map>()) {
      for (final (i, chapter) in (book['chapters'] as List).indexed) {
        for (final verse in chapter as List) {
          if (verse is Map && verse['id'] != null) {
            own.add('${book['id']} ${i + 1}');
          }
        }
      }
    }
    expect(own, {'ps 119', 'dn 3'});
  });
}
