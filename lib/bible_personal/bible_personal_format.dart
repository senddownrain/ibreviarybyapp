/// Labels, excerpts, search, ordering and grouping for «Мая Біблія». Texts
/// of Scripture always come from [BibleRepository] for the saved translation.
library;

import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';

const _months = [
  'студзеня',
  'лютага',
  'сакавіка',
  'красавіка',
  'мая',
  'чэрвеня',
  'ліпеня',
  'жніўня',
  'верасня',
  'кастрычніка',
  'лістапада',
  'снежня',
];

/// «1 снежня», with the year when it is not the current one.
String personalDate(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final base = '${local.day} ${_months[local.month - 1]}';
  return local.year == today.year ? base : '$base ${local.year}';
}

/// «14:05».
String personalTime(DateTime time) {
  final local = time.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

/// «Сёння», «Учора» or a date, for a `yyyy-mm-dd` local day.
String historyDayLabel(String day, DateTime now) {
  final local = now.toLocal();
  if (day == localDayKey(local)) return 'Сёння';
  final yesterday = DateTime(local.year, local.month, local.day - 1);
  if (day == localDayKey(yesterday)) return 'Учора';
  return personalDate(dayFromKey(day), now: now);
}

String bibleVersionShort(String versionId) =>
    kBibleVersionMeta[versionId]?.shortLabel ?? versionId.toUpperCase();

BibleBookInfo? anchorBook(BibleAnchor anchor) =>
    BibleRepository.getBook(anchor.versionId, anchor.bookId);

/// The saved place exists in the loaded corpus: the translation, the book,
/// a chapter with text and every saved verse. A whole chapter needs only the
/// chapter. Nothing is moved to a neighbouring verse.
bool anchorAvailable(BibleAnchor anchor) {
  final book = anchorBook(anchor);
  if (book == null ||
      anchor.chapter < 1 ||
      anchor.chapter > book.chapterCount) {
    return false;
  }
  final verses = BibleRepository.getChapter(
    anchor.versionId,
    anchor.bookId,
    anchor.chapter,
  );
  if (verses.isEmpty) return false;
  if (anchor.isChapter) return true;
  final present = {for (final verse in verses) verse.id};
  return anchor.verses.every(present.contains);
}

/// One psalm is cited in the singular: «Псальм 23», not the book title
/// «Псальмаў 23». Other books keep the corpus name.
const _psalmSingular = {'bel': 'Псальм', 'ru': 'Псалом'};

String _referenceBookName(BibleAnchor anchor) {
  final name = anchorBook(anchor)?.name ?? 'Кніга «${anchor.bookId}»';
  if (anchor.bookId != 'ps') return name;
  return _psalmSingular[anchor.versionId] ?? name;
}

/// «Евангелле паводле Яна 15, 9–12» or «… 15» for a whole chapter. A book the
/// corpus no longer has keeps its stored id, so the save stays readable.
String anchorReference(BibleAnchor anchor) {
  final name = _referenceBookName(anchor);
  return anchor.isChapter
      ? '$name ${anchor.chapter}'
      : '$name ${placeReference(anchor.chapter, anchorVerseLabel(anchor))}';
}

/// «15, 9–10» that never wraps inside: a no-break space after the comma and
/// a word joiner after a dash keep chapter and verses on one line.
String placeReference(int chapter, String verseLabel) =>
    '$chapter,\u00A0${verseLabel.replaceAll('–', '–\u2060')}';

/// Verses of [anchor] present in the corpus, in Bible order.
List<BibleVerse> anchorVerses(BibleAnchor anchor) {
  final verses = BibleRepository.getChapter(
    anchor.versionId,
    anchor.bookId,
    anchor.chapter,
  );
  if (anchor.isChapter) return verses;
  final wanted = anchor.verses.toSet();
  return [
    for (final verse in verses)
      if (wanted.contains(verse.id)) verse,
  ];
}

/// Verse numbers of [anchor] as the edition prints them.
List<int> anchorPrintedVerses(BibleAnchor anchor) =>
    BibleRepository.printedVerses(
      anchor.versionId,
      anchor.bookId,
      anchor.chapter,
      anchor.verses,
    );

/// Verse part of a reference with the printed numbers: `9`, `9–12`.
String anchorVerseLabel(BibleAnchor anchor) =>
    compressVerses(anchorPrintedVerses(anchor));

/// The saved verse that comes first in the text; null for a whole chapter.
int? anchorFirstVerse(BibleAnchor anchor) => anchor.verses.length < 2
    ? anchor.firstVerse
    : anchorVerses(anchor).firstOrNull?.id ?? anchor.firstVerse;

/// A short excerpt (never the whole passage); empty when the text is missing.
String anchorExcerpt(BibleAnchor anchor, {int maxLength = 160}) {
  final verses = anchorVerses(anchor);
  if (verses.isEmpty) return '';
  final buffer = StringBuffer();
  int? previous;
  for (final verse in verses) {
    if (buffer.isNotEmpty) {
      buffer.write(
        previous != null && verse.verse != previous + 1 ? ' … ' : ' ',
      );
    }
    buffer.write(verse.text.trim());
    previous = verse.verse;
    if (buffer.length > maxLength) break;
  }
  return shorten(buffer.toString(), maxLength);
}

String shorten(String text, int maxLength) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= maxLength) return clean;
  final cut = clean.substring(0, maxLength);
  final space = cut.lastIndexOf(' ');
  return '${(space > maxLength * .6 ? cut.substring(0, space) : cut).trimRight()}…';
}

/// Text for copying or sharing: the reference, then the chosen verses in
/// Bible order with their numbers. Personal notes are never included.
/// [anchorReference] for text that leaves the app: plain spaces, no joiners.
String plainReference(BibleAnchor anchor) =>
    anchorReference(anchor).replaceAll('\u00A0', ' ').replaceAll('\u2060', '');

String anchorShareText(BibleAnchor anchor) {
  final verses = anchorVerses(anchor);
  final version = kBibleVersionMeta[anchor.versionId]?.name;
  final heading = version == null
      ? plainReference(anchor)
      : '${plainReference(anchor)} ($version)';
  final body = verses.length == 1
      ? verses.single.text.trim()
      : [
          for (final verse in verses) '${verse.verse} ${verse.text.trim()}',
        ].join('\n');
  return '$heading\n$body';
}

// Search --------------------------------------------------------------------

String normalizeSearch(String text) => text
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'[:,.;–—\-]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Every word of [query] occurs in one of [fields].
bool matchesSearch(String query, Iterable<String?> fields) {
  final words = normalizeSearch(query).split(' ').where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final haystack = normalizeSearch(fields.whereType<String>().join(' \u0000 '));
  return words.every(haystack.contains);
}

/// Search fields of a reference: full book name, both «15, 9» and «15:9».
List<String> anchorSearchFields(BibleAnchor anchor) => [
  anchorReference(anchor),
  ?anchorBook(anchor)?.name,
  if (!anchor.isChapter)
    '${anchor.chapter}:${anchorPrintedVerses(anchor).join(' ')}',
  bibleVersionShort(anchor.versionId),
];

// Ordering -------------------------------------------------------------------

final Map<String, Map<String, int>> _orderCache = {};

int _bookIndex(String versionId, String bookId) {
  final order = _orderCache.putIfAbsent(versionId, () => {});
  if (order.isEmpty) {
    final books = BibleRepository.getBooks(versionId);
    for (var i = 0; i < books.length; i++) {
      order[books[i].id] = i;
    }
  }
  return order[bookId] ?? 100000;
}

/// Forgets the book order (the corpus was reloaded).
void resetBibleOrderCache() => _orderCache.clear();

/// Bible order of the saved translation's corpus, then deterministic ties.
int compareBibleOrder(BibleAnchor a, BibleAnchor b) {
  final byBook = _bookIndex(
    a.versionId,
    a.bookId,
  ).compareTo(_bookIndex(b.versionId, b.bookId));
  if (byBook != 0) return byBook;
  final byChapter = a.chapter.compareTo(b.chapter);
  if (byChapter != 0) return byChapter;
  // A whole chapter comes before its verses.
  final byFirst = (anchorPrintedVerses(a).firstOrNull ?? 0).compareTo(
    anchorPrintedVerses(b).firstOrNull ?? 0,
  );
  if (byFirst != 0) return byFirst;
  final byLength = a.verses.length.compareTo(b.verses.length);
  if (byLength != 0) return byLength;
  final byVersion = _versionRank(
    a.versionId,
  ).compareTo(_versionRank(b.versionId));
  if (byVersion != 0) return byVersion;
  return a.key.compareTo(b.key);
}

int _versionRank(String versionId) {
  final index = kBibleVersionMeta.keys.toList().indexOf(versionId);
  return index < 0 ? 100 : index;
}

/// More than one translation among [anchors]: each row then names its own.
bool mixedTranslations(Iterable<BibleAnchor> anchors) =>
    anchors.map((anchor) => anchor.versionId).toSet().length > 1;

// Highlights -------------------------------------------------------------------

/// Consecutive verses of one color in one chapter of one translation, shown
/// as one row; storage stays verse by verse.
class HighlightGroup {
  const HighlightGroup({
    required this.anchor,
    required this.color,
    this.changedAt,
  });

  final BibleAnchor anchor;
  final String color;

  /// Newest known change; null for highlights older than the time record.
  final DateTime? changedAt;
}

List<HighlightGroup> groupHighlights(
  Map<String, Map<int, String>> highlights,
  Map<String, Map<int, DateTime>> times,
) {
  final groups = <HighlightGroup>[];
  for (final entry in highlights.entries) {
    final parts = entry.key.split(':');
    if (parts.length != 3) continue;
    final chapter = int.tryParse(parts[2]);
    if (chapter == null) continue;
    final printed = {
      for (final id in entry.value.keys)
        id: BibleRepository.printedVerses(parts[0], parts[1], chapter, [
          id,
        ]).single,
    };
    final verses = entry.value.keys.toList()
      ..sort((a, b) => printed[a]!.compareTo(printed[b]!));
    final chapterTimes = times[entry.key] ?? const {};
    var run = <int>[];
    String? color;
    void close() {
      if (run.isEmpty || color == null) return;
      DateTime? newest;
      for (final verse in run) {
        final time = chapterTimes[verse];
        if (time != null && (newest == null || time.isAfter(newest))) {
          newest = time;
        }
      }
      groups.add(
        HighlightGroup(
          anchor: BibleAnchor(
            versionId: parts[0],
            bookId: parts[1],
            chapter: chapter,
            verses: run,
          ),
          color: color,
          changedAt: newest,
        ),
      );
    }

    for (final verse in verses) {
      final value = entry.value[verse]!;
      if (run.isNotEmpty &&
          value == color &&
          printed[verse] == printed[run.last]! + 1) {
        run.add(verse);
      } else {
        close();
        run = [verse];
        color = value;
      }
    }
    close();
  }
  groups.sort((a, b) => compareBibleOrder(a.anchor, b.anchor));
  return groups;
}

// Words -----------------------------------------------------------------------

bool _one(int n) => n % 10 == 1 && n % 100 != 11;
bool _few(int n) =>
    n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14);

/// 1 верш, 2 вершы, 5 вершаў.
String versesWord(int n) => _one(n)
    ? '$n верш'
    : _few(n)
    ? '$n вершы'
    : '$n вершаў';

/// 1 нататка, 2 нататкі, 5 нататак.
String notesWord(int n) => _one(n)
    ? '$n нататка'
    : _few(n)
    ? '$n нататкі'
    : '$n нататак';
