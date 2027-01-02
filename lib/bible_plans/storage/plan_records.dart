import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/ordo/dates.dart';

enum BiblePlanStoreError {
  /// Storage or its key cannot be opened. Nothing was deleted.
  unavailable,

  /// The write was not confirmed. Repeat with the same action id.
  write,

  /// The record changed since it was shown. Read it again.
  conflict,
  missing,

  /// A stored record or snapshot is damaged and was left in place.
  corrupt,

  /// The Bible edition of this passage is not in the app.
  corpusUnavailable,
  invalid,

  /// Another run of the same plan is active, see [BiblePlanStoreException.runId].
  activeExists,
  restartNeedsConfirmation,

  /// The run is archived. Restore it before changing progress.
  archived,
}

/// Carries no plan names, texts or paths, so it is safe to print.
final class BiblePlanStoreException implements Exception {
  const BiblePlanStoreException(this.code, {this.runId});

  final BiblePlanStoreError code;
  final String? runId;

  @override
  String toString() => 'BiblePlanStoreException(${code.name})';
}

typedef Json = Map<String, Object?>;

DateTime? _time(Object? value) =>
    value == null ? null : DateTime.parse(value as String);

Json _checked(Json json) {
  if (json['v'] != 1) throw const FormatException('Unknown record version');
  return json;
}

/// One reading of a plan from start to end. [rev] is the id of the action that
/// wrote the record; pass it back as the expected revision of the next change.
final class BiblePlanRun {
  const BiblePlanRun({
    required this.id,
    required this.rev,
    required this.planId,
    required this.revision,
    required this.planSha256,
    required this.corpusSha256,
    required this.title,
    required this.dayCount,
    this.hasRest = false,
    required this.startedAt,
    this.startedOn,
    this.replaces,
    this.archivedAt,
  });

  final String id;
  final String rev;
  final String planId;
  final int revision;
  final String planSha256;
  final String corpusSha256;
  final String title;
  // Zero denotes a run without a terminal day.
  final int dayCount;
  final bool hasRest;
  bool get cyclic => dayCount == 0;
  final DateTime startedAt;
  // Older runs only stored the instant. New runs keep day one across travel.
  final String? startedOn;
  String get startDate => startedOn ?? isoOf(startedAt.toLocal());
  // Sunday is available for catching up. It never creates another due set.
  int calendarDay(String today) {
    final days = 1 + diffDays(today, startDate);
    if (!cyclic || days <= 0) return days;
    return days - (days + isoWeekday(startDate) - 1) ~/ 7;
  }

  String dueOn(int index) {
    if (!cyclic) return addDays(startDate, index);
    final first = isSundayIso(startDate) ? addDays(startDate, 1) : startDate;
    return addDays(first, index + (index + isoWeekday(first) - 1) ~/ 6);
  }

  /// The active run this one took over from. One record starts the new run and
  /// retires the old one, so an interruption cannot leave two active runs.
  final String? replaces;
  final DateTime? archivedAt;

  BiblePlanRun archive(String rev, DateTime? at) => BiblePlanRun(
    id: id,
    rev: rev,
    planId: planId,
    revision: revision,
    planSha256: planSha256,
    corpusSha256: corpusSha256,
    title: title,
    dayCount: dayCount,
    hasRest: hasRest,
    startedAt: startedAt,
    startedOn: startedOn,
    replaces: replaces,
    archivedAt: at,
  );

  Json toJson() => {
    'v': 1,
    'id': id,
    'rev': rev,
    'planId': planId,
    'revision': revision,
    'planSha256': planSha256,
    'corpusSha256': corpusSha256,
    'title': title,
    'dayCount': dayCount,
    if (hasRest) 'hasRest': true,
    'startedAt': startedAt.toIso8601String(),
    'startedOn': ?startedOn,
    'replaces': ?replaces,
    'archivedAt': ?archivedAt?.toIso8601String(),
  };

  factory BiblePlanRun.fromJson(Json json) {
    _checked(json);
    final date = json['startedOn'] as String?;
    if (date != null && isoOf(DateTime.parse('${date}T00:00:00Z')) != date) {
      throw const FormatException('Invalid start date');
    }
    return BiblePlanRun(
      id: json['id'] as String,
      rev: json['rev'] as String,
      planId: json['planId'] as String,
      revision: json['revision'] as int,
      planSha256: json['planSha256'] as String,
      corpusSha256: json['corpusSha256'] as String,
      title: json['title'] as String,
      dayCount: json['dayCount'] as int,
      hasRest: json['hasRest'] == true,
      startedAt: _time(json['startedAt'])!,
      startedOn: date,
      replaces: json['replaces'] as String?,
      archivedAt: _time(json['archivedAt']),
    );
  }
}

enum BiblePlanRunStatus { active, completed, archived }

typedef BiblePlanRunSummary = ({
  BiblePlanRun run,
  BiblePlanRunStatus status,
  int closedDays,
});

/// Explicit marks of one day. [read] counts original readings; [parts] keeps
/// the confirmed parts of each translation apart.
final class BiblePlanDayState {
  const BiblePlanDayState({
    this.rev,
    this.read = const {},
    this.parts = const {},
    this.closedAt,
    this.closedOn,
  });

  /// Null while nothing was stored for the day.
  final String? rev;
  final Set<int> read;
  final Map<BiblePlanVersion, Map<int, Set<int>>> parts;
  final DateTime? closedAt;

  /// The reader's local calendar date, for cancelling today's reminder.
  final String? closedOn;

  bool get closed => closedAt != null;

  Set<int> partsOf(BiblePlanVersion version, int reading) =>
      parts[version]?[reading] ?? const {};

  Json toJson() => {
    'v': 1,
    'rev': rev,
    'read': read.toList()..sort(),
    'parts': {
      for (final entry in parts.entries)
        if (entry.value.isNotEmpty)
          entry.key.name: {
            for (final item in entry.value.entries)
              '${item.key}': item.value.toList()..sort(),
          },
    },
    'closedAt': ?closedAt?.toIso8601String(),
    'closedOn': ?closedOn,
  };

  factory BiblePlanDayState.fromJson(Json json) {
    _checked(json);
    return BiblePlanDayState(
      rev: json['rev'] as String,
      read: Set.unmodifiable((json['read'] as List).cast<int>()),
      parts: {
        for (final entry in (json['parts'] as Map).entries)
          BiblePlanVersion.values.byName(entry.key as String): {
            for (final item in (entry.value as Map).entries)
              int.parse(item.key as String): Set.unmodifiable(
                (item.value as List).cast<int>(),
              ),
          },
      },
      closedAt: _time(json['closedAt']),
      closedOn: json['closedOn'] as String?,
    );
  }
}

/// Where the reader stopped inside a run. [verse] is an actual verse number.
final class BiblePlanPosition {
  const BiblePlanPosition({
    required this.dayId,
    required this.reading,
    required this.version,
    this.part = 0,
    this.verse,
  });

  final String dayId;
  final int reading;
  final BiblePlanVersion version;
  final int part;
  final int? verse;

  Json toJson() => {
    'v': 1,
    'dayId': dayId,
    'reading': reading,
    'version': version.name,
    'part': part,
    'verse': ?verse,
  };

  factory BiblePlanPosition.fromJson(Json json) {
    _checked(json);
    return BiblePlanPosition(
      dayId: json['dayId'] as String,
      reading: json['reading'] as int,
      version: BiblePlanVersion.values.byName(json['version'] as String),
      part: json['part'] as int,
      verse: json['verse'] as int?,
    );
  }
}

/// Where «Працягнуць» leads. A null [position] opens the conclusion of the day.
typedef BiblePlanResume = ({String dayId, BiblePlanPosition? position});

/// The one private note of a day. It keeps enough of the day to be shown in
/// «Нататкі» without opening the plan.
final class BiblePlanNote {
  const BiblePlanNote({
    required this.runId,
    required this.dayId,
    required this.rev,
    required this.text,
    required this.createdAt,
    required this.updatedAt,
    required this.planTitle,
    required this.dayNumber,
    required this.dayTitle,
    required this.readings,
  });

  final String runId;
  final String dayId;
  final String rev;
  final String text;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String planTitle;
  final int dayNumber;
  final String? dayTitle;

  /// Original readings, books in the bel scheme.
  final List<BiblePlanAddress> readings;

  Json toJson() => {
    'v': 1,
    'runId': runId,
    'dayId': dayId,
    'rev': rev,
    'text': text,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'planTitle': planTitle,
    'dayNumber': dayNumber,
    'dayTitle': ?dayTitle,
    'readings': [
      for (final item in readings)
        [item.book, item.chapter, ?item.firstVerse, ?item.lastVerse],
    ],
  };

  factory BiblePlanNote.fromJson(Json json) {
    _checked(json);
    return BiblePlanNote(
      runId: json['runId'] as String,
      dayId: json['dayId'] as String,
      rev: json['rev'] as String,
      text: json['text'] as String,
      createdAt: _time(json['createdAt'])!,
      updatedAt: _time(json['updatedAt'])!,
      planTitle: json['planTitle'] as String,
      dayNumber: json['dayNumber'] as int,
      dayTitle: json['dayTitle'] as String?,
      readings: [
        for (final item in (json['readings'] as List).cast<List>())
          BiblePlanAddress(
            book: item[0] as String,
            chapter: item[1] as int,
            firstVerse: item.length > 2 ? item[2] as int : null,
            lastVerse: item.length > 3 ? item[3] as int : null,
          ),
      ],
    );
  }
}

/// Unsaved text. [baseRev] is the note it was started from, null for none.
final class BiblePlanDraft {
  const BiblePlanDraft({
    required this.text,
    required this.baseRev,
    required this.updatedAt,
  });

  final String text;
  final String? baseRev;
  final DateTime updatedAt;

  Json toJson() => {
    'v': 1,
    'text': text,
    'baseRev': ?baseRev,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory BiblePlanDraft.fromJson(Json json) {
    _checked(json);
    return BiblePlanDraft(
      text: json['text'] as String,
      baseRev: json['baseRev'] as String?,
      updatedAt: _time(json['updatedAt'])!,
    );
  }
}

/// [draftOutdated]: the note changed after the draft was started. Show both.
typedef BiblePlanJournal = ({
  BiblePlanNote? note,
  BiblePlanDraft? draft,
  bool draftOutdated,
});

/// A run together with its pinned, revalidated plan.
final class BiblePlanSession {
  const BiblePlanSession(this.run, this.plan) : _editorial = null;
  const BiblePlanSession.withEditorial(this.run, this.plan, this._editorial);
  final BiblePlan? _editorial;

  BiblePlanDay displayDay(String id) {
    final original = plan.plan.dayFor(id)!;
    final texts = _editorial?.dayFor(id);
    if (texts == null) return original;
    return BiblePlanDay(
      id: id,
      readings: original.readings,
      groups: original.groups,
      title: texts.title,
      before: texts.before,
      after: texts.after,
      question: texts.question,
      prayer: texts.prayer,
    );
  }

  final BiblePlanRun run;
  final ValidatedBiblePlan plan;
}

enum BiblePlanChangeKind {
  started,
  progress,
  dayClosed,
  dayReopened,
  completed,
  archived,
  restored,
  note,
}

/// Local event after a confirmed write. Never carries texts or plan names.
typedef BiblePlanChange = ({
  BiblePlanChangeKind kind,
  String runId,
  String? dayId,
});
