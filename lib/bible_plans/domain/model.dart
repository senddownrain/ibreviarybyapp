import 'book_ids.dart';

enum BiblePlanKind { thematic, sequential, cyclic }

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
  bool get isRest => readings.isEmpty;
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

  bool get cyclic => kind == BiblePlanKind.cyclic;
  late final _tracks = [
    for (var i = 1; i <= 8; i++)
      days.where((day) => day.id.startsWith('g$i-')).toList(growable: false),
  ];

  int indexFor(String id) =>
      cyclic ? int.parse(id.substring(6)) - 1 : days.indexOf(daysById[id]!);

  BiblePlanDay? dayFor(String id) {
    if (!cyclic) return daysById[id];
    if (!RegExp(r'^cycle-[1-9][0-9]*$').hasMatch(id)) return null;
    final number = int.tryParse(id.substring(6));
    if (number == null) return null;
    return dayAt(number - 1);
  }

  /// Each track wraps independently. The stored day ID and the pinned
  /// schedule reproduce the exact same eight positions after a restart.
  BiblePlanDay dayAt(int index) {
    if (!cyclic) return days[index];
    final positions = [
      for (final track in _tracks) track[index % track.length],
    ];
    // Shift the first group each round. A fixed eight-day rotation would
    // permanently hide half of the reflections on a track of even length.
    final count = positions.length;
    final start = (index + index ~/ count) % count;
    var focus = positions[start];
    for (var i = 1; i < count && focus.title == null; i++) {
      focus = positions[(start + i) % count];
    }
    return BiblePlanDay(
      id: 'cycle-${index + 1}',
      readings: positions.map((entry) => entry.readings.single),
      groups: const [],
      title: focus.title,
      before: focus.before,
      after: focus.after,
      question: focus.question,
      prayer: focus.prayer,
    );
  }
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
