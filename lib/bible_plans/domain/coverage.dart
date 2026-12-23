import 'package:flutter/foundation.dart';

import 'book_ids.dart';
import 'diagnostic.dart';
import 'model.dart';

enum BiblePlanCoverageMode { thematic, selected, full }

/// Private validation input. Its digests bind the review to the exact plan
/// and corpus. It is not part of the public catalog.
final class BiblePlanCoverageReview {
  BiblePlanCoverageReview({
    required this.planId,
    required this.revision,
    required this.planSha256,
    required this.corpusSha256,
    required this.mode,
    Iterable<BiblePlanVerseAddress> expected = const [],
    Map<BiblePlanVerseAddress, int> confirmedRepeats = const {},
  }) : expected = List.unmodifiable(expected),
       confirmedRepeats = Map.unmodifiable(confirmedRepeats);

  final String planId;
  final int revision;
  final String planSha256;
  final String corpusSha256;
  final BiblePlanCoverageMode mode;

  /// Full: exact domain as a set. Selected: authored coverage, in order
  /// within each translation, including repeats.
  final List<BiblePlanVerseAddress> expected;
  final Map<BiblePlanVerseAddress, int> confirmedRepeats;
}

/// Evaluate only an explicitly supplied review for this plan and corpus.
Iterable<BiblePlanIssue> reviewBiblePlanCoverage(
  BiblePlanCoverageReview review,
  Iterable<BiblePlanVerseAddress> coverage,
  String path,
) sync* {
  final counts = <BiblePlanVerseAddress, int>{};
  for (final address in coverage) {
    counts.update(address, (count) => count + 1, ifAbsent: () => 1);
  }
  BiblePlanIssue issue(
    String code, {
    BiblePlanVerseAddress? address,
    bool warning = false,
  }) => BiblePlanIssue(
    code: code,
    path: path,
    planId: review.planId,
    version: address?.version,
    bookId: address?.bookId,
    chapter: address?.chapter,
    firstVerse: address?.verse,
    lastVerse: address?.verse,
    severity: warning ? BiblePlanSeverity.warning : BiblePlanSeverity.blocker,
  );

  for (final entry in counts.entries.where((entry) => entry.value > 1)) {
    switch (review.mode) {
      case BiblePlanCoverageMode.thematic:
        yield issue('COVERAGE_REPEAT', address: entry.key, warning: true);
      case BiblePlanCoverageMode.selected:
        if (review.confirmedRepeats[entry.key] != entry.value) {
          yield issue('COVERAGE_REPEAT', address: entry.key);
        }
      case BiblePlanCoverageMode.full:
        yield issue('COVERAGE_REPEAT', address: entry.key);
    }
  }
  if (review.mode == BiblePlanCoverageMode.full) {
    final expected = review.expected.toSet();
    if (expected.isEmpty ||
        counts.keys.any((address) => !expected.contains(address)) ||
        expected.any((address) => !counts.containsKey(address))) {
      yield issue('COVERAGE_DOMAIN');
    }
  }
  if (review.mode == BiblePlanCoverageMode.selected) {
    for (final version in BiblePlanVersion.values) {
      final actual = coverage
          .where((address) => address.version == version)
          .toList();
      final expected = review.expected
          .where((address) => address.version == version)
          .toList();
      if (!listEquals(actual, expected)) yield issue('COVERAGE_SCHEDULE');
    }
  }
}
