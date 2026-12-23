import 'book_ids.dart';

enum BiblePlanSeverity { warning, blocker }

final class BiblePlanIssue {
  const BiblePlanIssue({
    required this.code,
    required this.path,
    this.severity = BiblePlanSeverity.blocker,
    this.planId,
    this.dayId,
    this.readingIndex,
    this.version,
    this.partIndex,
    this.bookId,
    this.chapter,
    this.firstVerse,
    this.lastVerse,
  });

  final String code;
  final String path;
  final BiblePlanSeverity severity;
  final String? planId;
  final String? dayId;
  final int? readingIndex;
  final BiblePlanVersion? version;
  final int? partIndex;
  final String? bookId;
  final int? chapter;
  final int? firstVerse;
  final int? lastVerse;

  Map<String, Object> toJson() => {
    'code': code,
    'path': path,
    'severity': severity.name,
    'planId': ?planId,
    'dayId': ?dayId,
    'readingIndex': ?readingIndex,
    'version': ?version?.name,
    'partIndex': ?partIndex,
    'bookId': ?bookId,
    'chapter': ?chapter,
    'firstVerse': ?firstVerse,
    'lastVerse': ?lastVerse,
  };
}

final class BiblePlanFormatException implements Exception {
  const BiblePlanFormatException(this.issue);

  final BiblePlanIssue issue;

  @override
  String toString() => '${issue.code} at ${issue.path}';
}

Never rejectBiblePlan(String code, String path) =>
    throw BiblePlanFormatException(BiblePlanIssue(code: code, path: path));
