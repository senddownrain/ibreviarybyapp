import 'book_ids.dart';
import 'corpus_index.dart';
import 'diagnostic.dart';
import 'model.dart';

/// Approved omissions in Catholic.by (2017), from BIBLE-05Y. The approval
/// applies only to the 01K and 02C corpora, tested against the exact gap set.
const _editionGaps = <String, Map<int, Set<int>>>{
  'mt': {
    17: {21},
    18: {11},
    23: {14},
  },
  'mk': {
    7: {16},
    9: {44, 46},
    11: {26},
    15: {28},
  },
  'lk': {
    17: {36},
    23: {17},
  },
  'jn': {
    5: {4},
  },
  'acts': {
    8: {37},
    15: {34},
    24: {7},
    28: {29},
  },
  'rom': {
    16: {24},
  },
};

typedef BiblePlanRangeIssue = ({
  String code,
  BiblePlanSeverity severity,
  int? firstVerse,
  int? lastVerse,
});

typedef BiblePlanRange = ({
  String? bookId,
  List<int> numbers,
  List<BiblePlanRangeIssue> issues,
});

BiblePlanRange inspectBiblePlanRange(
  BiblePlanCorpusIndex corpus,
  BiblePlanVersion version,
  BiblePlanAddress address, {
  bool checkEditorial = true,
}) {
  final bookId = biblePlanBookId(address.book, version);
  final issues = <BiblePlanRangeIssue>[];
  void report(String code, {int? first, int? last, bool warning = false}) {
    issues.add((
      code: code,
      severity: warning ? BiblePlanSeverity.warning : BiblePlanSeverity.blocker,
      firstVerse: first,
      lastVerse: last,
    ));
  }

  BiblePlanRange result([List<int> numbers = const []]) =>
      (bookId: bookId, numbers: numbers, issues: issues);

  if (bookId == null) {
    report('BOOK');
    return result();
  }
  final chapter = corpus.chapter(version, bookId, address.chapter);
  if (chapter == null) {
    report('CHAPTER');
    return result();
  }
  final first = address.firstVerse ?? chapter.numbers.first;
  final last = address.lastVerse ?? chapter.numbers.last;
  if (!chapter.numbers.contains(first) || !chapter.numbers.contains(last)) {
    report('MISSING_BOUNDARY', first: first, last: last);
    return result();
  }
  final numbers = chapter.numbers
      .where((number) => number >= first && number <= last)
      .toList();
  final original = corpus.corpusSha256 == biblePlanOriginalCorpusSha256;
  final approved =
      version == BiblePlanVersion.bel &&
          (original || corpus.corpusSha256 == biblePlanCorpusSha256)
      ? (_editionGaps[bookId]?[address.chapter])
      : null;
  var previous = first;
  for (final number in numbers) {
    if (number > previous + 1) {
      final gapStart = previous + 1;
      final gapEnd = number - 1;
      final approvedCount = approved
          ?.where((n) => n >= gapStart && n <= gapEnd)
          .length;
      report(
        'NUMBER_GAP',
        first: gapStart,
        last: gapEnd,
        warning: approvedCount == gapEnd - gapStart + 1,
      );
    }
    previous = number;
  }
  for (final number in chapter.empty) {
    if (number >= first && number <= last) {
      report('EMPTY_VERSE', first: number, last: number);
    }
  }
  if (checkEditorial &&
      original &&
      version == BiblePlanVersion.bel &&
      first == chapter.numbers.first &&
      last == chapter.numbers.last &&
      ((bookId == 'dn' && address.chapter == 3) ||
          (bookId == 'ps' && address.chapter == 119))) {
    report('EDITORIAL_HOLD');
  }
  return result(numbers);
}
