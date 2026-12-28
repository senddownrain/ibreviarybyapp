import 'package:mybrev_flutter/repositories/bible_repository.dart';

import 'diagnostic.dart';
import 'model.dart';

/// Open only the chosen translation and recheck the resolved verse numbers
/// and text in the exact version that was used to validate the catalog.
Future<List<BibleVerse>> openBiblePlanPart(BiblePlanPart part) async {
  final version = part.version.name;
  Never fail(String code, {int? verse}) => throw BiblePlanFormatException(
    BiblePlanIssue(
      code: code,
      path: '',
      version: part.version,
      bookId: part.bookId,
      chapter: part.chapter,
      readingIndex: part.sourceReadingIndex,
      partIndex: part.partIndex,
      firstVerse: verse,
      lastVerse: verse,
    ),
  );
  final bool available;
  try {
    available = await BibleRepository.ensureEdition(version, part.seedSha256);
  } on Exception {
    fail('CORPUS_UNAVAILABLE');
  }
  if (!available) fail('CORPUS_MISMATCH');
  if (part.numbers.isEmpty) fail('MISSING_BOUNDARY');
  final chapter = BibleRepository.getChapter(
    version,
    part.bookId,
    part.chapter,
    seedSha256: part.seedSha256,
  );
  final first = part.numbers.first;
  final last = part.numbers.last;
  final verses = chapter
      .where((verse) => verse.verse >= first && verse.verse <= last)
      .toList();
  if (verses.isEmpty ||
      verses.first.verse != first ||
      verses.last.verse != last) {
    fail('MISSING_BOUNDARY');
  }
  if (verses.length != part.numbers.length) fail('CORPUS_MISMATCH');
  for (final (index, verse) in verses.indexed) {
    if (verse.verse != part.numbers[index]) fail('CORPUS_MISMATCH');
    if (verse.text.trim().isEmpty) fail('EMPTY_VERSE', verse: verse.verse);
  }
  return List.unmodifiable(verses);
}
