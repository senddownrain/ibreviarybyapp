import 'book_ids.dart';

enum BiblePlanKind { thematic, sequential }

enum BiblePlanGroupKind { oldTestament, wisdom, newTestament }

typedef BiblePlanVerseAddress = ({
  BiblePlanVersion version,
  String bookId,
  int chapter,
  int verse,
});

final class BiblePlanAddress {
  const BiblePlanAddress({
    required this.book,
    required this.chapter,
    this.firstVerse,
    this.lastVerse,
  });

  final String book;
  final int chapter;
  final int? firstVerse;
  final int? lastVerse;
}

final class BiblePlanReading {
  BiblePlanReading(
    this.address,
    Map<BiblePlanVersion, List<BiblePlanAddress>> overrides,
  ) : byVersion = Map.unmodifiable(
        overrides.map(
          (version, parts) =>
              MapEntry(version, List<BiblePlanAddress>.unmodifiable(parts)),
        ),
      );

  final BiblePlanAddress address;
  final Map<BiblePlanVersion, List<BiblePlanAddress>> byVersion;

  List<BiblePlanAddress> partsFor(BiblePlanVersion version) =>
      byVersion[version] ?? [address];
}

final class BiblePlanGroup {
  const BiblePlanGroup(this.kind, this.count);

  final BiblePlanGroupKind kind;
  final int count;
}

final class BiblePlanDay {
  BiblePlanDay({
    required this.id,
    required Iterable<BiblePlanReading> readings,
    required Iterable<BiblePlanGroup> groups,
    this.title,
    this.before,
    this.after,
    this.question,
    this.prayer,
  }) : readings = List.unmodifiable(readings),
       groups = List.unmodifiable(groups);

  final String id;
  final List<BiblePlanReading> readings;
  final List<BiblePlanGroup> groups;
  final String? title;
  final String? before;
  final String? after;
  final String? question;
  final String? prayer;
}

final class BiblePlan {
  BiblePlan({
    required this.id,
    required this.revision,
    required this.kind,
    required this.title,
    required this.description,
    required Iterable<BiblePlanDay> days,
  }) : days = List.unmodifiable(days),
       daysById = Map.unmodifiable({for (final day in days) day.id: day});

  final String id;
  final int revision;
  final BiblePlanKind kind;
  final String title;
  final String description;
  final List<BiblePlanDay> days;
  final Map<String, BiblePlanDay> daysById;
}

final class BiblePlanRecommendation {
  const BiblePlanRecommendation({
    required this.planId,
    required this.from,
    required this.through,
  });

  final String planId;
  final String from;
  final String through;

  bool includes(DateTime localDate) {
    final date = localDate.month * 100 + localDate.day;
    final start = _monthDay(from);
    final end = _monthDay(through);
    return start <= end
        ? date >= start && date <= end
        : date >= start || date <= end;
  }

  static int _monthDay(String value) =>
      int.parse(value.substring(0, 2)) * 100 + int.parse(value.substring(3));
}

final class BiblePlanPart {
  BiblePlanPart({
    required this.version,
    required this.seedSha256,
    required this.bookId,
    required this.chapter,
    required this.sourceReadingIndex,
    required this.partIndex,
    required Iterable<int> numbers,
  }) : numbers = List.unmodifiable(numbers);

  final BiblePlanVersion version;
  final String seedSha256;
  final String bookId;
  final int chapter;
  final int sourceReadingIndex;
  final int partIndex;
  final List<int> numbers;
}
