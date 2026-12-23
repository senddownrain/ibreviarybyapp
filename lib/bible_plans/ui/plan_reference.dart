import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';

/// «Евангелле паводле Лукі 2, 16–21» with the book name of [version]. Before
/// that translation is loaded the name falls back to the book id.
String biblePlanAddressLabel(
  BiblePlanAddress address,
  BiblePlanVersion version,
) {
  final chapter = anchorReference(
    BibleAnchor.chapter(
      versionId: version.name,
      bookId: biblePlanBookId(address.book, version) ?? address.book,
      chapter: address.chapter,
    ),
  );
  final first = address.firstVerse;
  if (first == null) return chapter;
  final last = address.lastVerse;
  return '$chapter,\u00A0${first == last ? first : '$first–\u2060$last'}';
}

/// One original reading; parts of another numbering are joined.
String biblePlanReadingLabel(
  BiblePlanReading reading,
  BiblePlanVersion version,
) => [
  for (final address in reading.partsFor(version))
    biblePlanAddressLabel(address, version),
].join('; ');
