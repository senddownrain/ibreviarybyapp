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

/// The readings of a whole day in one line for lists: «Роду 1–2 · Псальм 19».
/// Whole chapters that follow each other are joined.
String biblePlanDaySummary(BiblePlanDay day, BiblePlanVersion version) {
  if (day.isRest) return 'Дзень адпачынку';
  final result = <String>[];
  BiblePlanAddress? first;
  BiblePlanAddress? last;
  void close() {
    final from = first;
    final to = last;
    if (from == null || to == null) return;
    var label = biblePlanAddressLabel(from, version);
    if (!identical(from, to)) {
      label = '$label–\u2060${to.chapter}'
          .replaceFirst('Псальм ', 'Псальмы ')
          .replaceFirst('Псалом ', 'Псалмы ');
    }
    // «Яна 1», «Матфея 2»: the evangelist is enough in a compact line.
    result.add(
      label
          .replaceFirst('Евангелле паводле ', '')
          .replaceFirst('Евангелие от ', ''),
    );
  }

  for (final reading in day.readings) {
    for (final address in reading.partsFor(version)) {
      final previous = last;
      final follows =
          previous != null &&
          previous.book == address.book &&
          previous.firstVerse == null &&
          address.firstVerse == null &&
          previous.chapter + 1 == address.chapter;
      if (!follows) {
        close();
        first = address;
      }
      last = address;
    }
  }
  close();
  return result.join(' · ');
}
