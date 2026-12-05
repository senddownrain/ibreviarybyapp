/// A structural reference to a place in one Bible translation.
///
/// Stored by ids, never by a localized label, list index or text hash:
/// `versionId` is the corpus id (`bel`, `ru`), `bookId` the id that corpus
/// uses for the book, `chapter` is 1-based and `verses` are the exact verse
/// numbers of the corpus (sorted, unique). Empty [verses] means the whole
/// chapter, which is its own kind of reference and not «verse 1».
library;

import 'package:flutter/foundation.dart';

enum BibleAnchorKind { chapter, verses }

@immutable
class BibleAnchor {
  BibleAnchor({
    required this.versionId,
    required this.bookId,
    required this.chapter,
    Iterable<int> verses = const [],
  }) : verses = List.unmodifiable(
         ({for (final verse in verses) verse}.toList()..sort()),
       );

  const BibleAnchor._raw({
    required this.versionId,
    required this.bookId,
    required this.chapter,
    required this.verses,
  });

  factory BibleAnchor.chapter({
    required String versionId,
    required String bookId,
    required int chapter,
  }) => BibleAnchor._raw(
    versionId: versionId,
    bookId: bookId,
    chapter: chapter,
    verses: const [],
  );

  final String versionId;
  final String bookId;
  final int chapter;
  final List<int> verses;

  BibleAnchorKind get kind =>
      verses.isEmpty ? BibleAnchorKind.chapter : BibleAnchorKind.verses;
  bool get isChapter => verses.isEmpty;
  int? get firstVerse => verses.isEmpty ? null : verses.first;

  /// The same chapter (translation, book and number).
  String get chapterKey => '$versionId:$bookId:$chapter';

  /// Normalized identity: one bookmark per key.
  String get key => '$chapterKey:${isChapter ? 'chapter' : verses.join(',')}';

  bool containsVerse(int verse) => verses.contains(verse);

  bool sameChapter(BibleAnchor other) => chapterKey == other.chapterKey;

  /// Verse part of a reference: `9`, `9–12`, `9, 12–13`.
  String get verseLabel => compressVerses(verses);

  Map<String, Object> toMap() => {
    'version': versionId,
    'book': bookId,
    'chapter': chapter,
    'verses': verses,
  };

  /// Null for a record that cannot name a place (never guessed).
  static BibleAnchor? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final version = raw['version'];
    final book = raw['book'];
    final chapter = raw['chapter'];
    final verses = raw['verses'] ?? const [];
    if (version is! String || version.isEmpty) return null;
    if (book is! String || book.isEmpty) return null;
    if (chapter is! num || chapter < 1) return null;
    if (verses is! List) return null;
    final numbers = <int>[];
    for (final verse in verses) {
      if (verse is! num || verse < 1) return null;
      numbers.add(verse.toInt());
    }
    return BibleAnchor(
      versionId: version,
      bookId: book,
      chapter: chapter.toInt(),
      verses: numbers,
    );
  }

  @override
  bool operator ==(Object other) => other is BibleAnchor && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => 'BibleAnchor($key)';
}

/// `[9, 10, 11, 12]` → `9–12`; `[9, 12, 13]` → `9, 12–13`. Only numerically
/// consecutive verses become a range, so a non-adjacent choice stays exact.
String compressVerses(List<int> verses) {
  if (verses.isEmpty) return '';
  final parts = <String>[];
  var start = verses.first;
  var previous = start;
  void close() => parts.add(start == previous ? '$start' : '$start–$previous');
  for (final verse in verses.skip(1)) {
    if (verse == previous + 1) {
      previous = verse;
      continue;
    }
    close();
    start = previous = verse;
  }
  close();
  // Catholic notation: «9.12–13» (a dot between separate verses), so that
  // «Мц 5, 3.5.9» cannot be read as three chapters.
  return parts.join('.');
}
