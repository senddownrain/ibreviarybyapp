import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

import 'book_ids.dart';
import 'catalog_schema.dart';
import 'corpus_index.dart';
import 'coverage.dart';
import 'diagnostic.dart';
import 'model.dart';
import 'range.dart';
import 'strict_json.dart';

part 'packages.dart';

enum BiblePlanCatalogSource { draft, published, approvedArchive }

final class BiblePlanCatalog {
  BiblePlanCatalog._(
    List<ValidatedBiblePlan> plans,
    List<BiblePlanRecommendation> recommendations,
    this.corpusSha256,
    Uint8List bytes,
  ) : plans = List.unmodifiable(plans),
      plansById = Map.unmodifiable({
        for (final entry in plans) entry.plan.id: entry,
      }),
      recommendations = List.unmodifiable(recommendations),
      canonicalBytes = bytes.asUnmodifiableView(),
      sha256 = sha256Hex(bytes);

  final List<ValidatedBiblePlan> plans;
  final Map<String, ValidatedBiblePlan> plansById;
  final List<BiblePlanRecommendation> recommendations;
  final String corpusSha256;
  final Uint8List canonicalBytes;
  final String sha256;

  BiblePlanCatalog withPackages(List<ValidatedBiblePlan> additions) {
    final ids = <String>{};
    for (final item in additions) {
      _require(
        ids.add(item.plan.id) &&
            item.corpusSha256 == corpusSha256 &&
            (plansById[item.plan.id]?.plan.revision ?? 0) < item.plan.revision,
      );
    }
    // Preserve the v1 envelope used by the legacy transport.
    return additions.isEmpty
        ? this
        : BiblePlanCatalog._(
            [...plans.where((p) => !ids.contains(p.plan.id)), ...additions],
            recommendations,
            corpusSha256,
            canonicalBytes,
          );
  }

  List<ValidatedBiblePlan> recommendedFirst(DateTime localDate) {
    final active = {
      for (final item in recommendations)
        if (item.includes(localDate)) item.planId,
    };
    return [
      ...plans.where((plan) => active.contains(plan.plan.id)),
      ...plans.where((plan) => !active.contains(plan.plan.id)),
    ];
  }
}

/// Data for a local plan snapshot. The 01K schema, locale and book map
/// apply to every result of this loader.
final class ValidatedBiblePlan {
  final Uint8List scheduleBytes;
  final Map<String, Uint8List> objects;
  ValidatedBiblePlan._(
    this.plan,
    Uint8List bytes,
    this._corpus, {
    Uint8List? schedule,
    Map<String, Uint8List> objects = const {},
  }) : scheduleBytes = (schedule ?? bytes).asUnmodifiableView(),
       objects = Map.unmodifiable(
         objects.map((k, v) => MapEntry(k, v.asUnmodifiableView())),
       ),
       canonicalBytes = bytes.asUnmodifiableView(),
       planSha256 = sha256Hex(bytes);

  final BiblePlan plan;
  final Uint8List canonicalBytes;
  final String planSha256;
  final BiblePlanCorpusIndex _corpus;

  int get schemaVersion => 2;
  String get locale => 'be';
  String get bookIdScheme => 'bel';
  Map<String, Map<String, String>> get bookIdsByVersion =>
      biblePlanBookIdsByVersion;
  String get corpusSha256 => _corpus.corpusSha256;

  /// Resolves one original reading. Progress still uses readingIndex even
  /// when this returns multiple parts.
  List<BiblePlanPart> partsFor(
    String dayId,
    int readingIndex,
    BiblePlanVersion version,
  ) {
    final day = plan.daysById[dayId] ?? plan.dayFor(dayId);
    if (day == null) rejectBiblePlan('DAY', '');
    if (readingIndex < 0 || readingIndex >= day.readings.length) {
      rejectBiblePlan('READING', '');
    }
    final addresses = day.readings[readingIndex].partsFor(version);
    return List.unmodifiable([
      for (final (partIndex, address) in addresses.indexed)
        _part(dayId, readingIndex, version, partIndex, address),
    ]);
  }

  BiblePlanPart _part(
    String dayId,
    int readingIndex,
    BiblePlanVersion version,
    int partIndex,
    BiblePlanAddress address,
  ) {
    final range = inspectBiblePlanRange(_corpus, version, address);
    final blocker = range.issues
        .where((issue) => issue.severity == BiblePlanSeverity.blocker)
        .firstOrNull;
    if (blocker != null) {
      throw BiblePlanFormatException(
        BiblePlanIssue(
          code: blocker.code,
          path: '',
          planId: plan.id,
          dayId: dayId,
          readingIndex: readingIndex,
          version: version,
          partIndex: partIndex,
          bookId: range.bookId,
          chapter: address.chapter,
          firstVerse: blocker.firstVerse,
          lastVerse: blocker.lastVerse,
        ),
      );
    }
    return BiblePlanPart(
      version: version,
      seedSha256: _corpus.versions[version]!.seedSha256,
      bookId: range.bookId!,
      chapter: address.chapter,
      sourceReadingIndex: readingIndex,
      partIndex: partIndex,
      numbers: range.numbers,
    );
  }
}

final class BiblePlanCatalogResult {
  BiblePlanCatalogResult._({
    required List<BiblePlanIssue> issues,
    required this.catalog,
    required this.planCount,
    required this.dayCount,
    required this.readingCount,
    required Map<BiblePlanVersion, int> partCounts,
  }) : issues = List.unmodifiable(issues),
       partCounts = Map.unmodifiable(partCounts);

  final List<BiblePlanIssue> issues;

  /// Available when the entire input passed. A draft can pass structural
  /// validation without acquiring editorial or distribution approval.
  final BiblePlanCatalog? catalog;
  final int planCount;
  final int dayCount;
  final int readingCount;
  final Map<BiblePlanVersion, int> partCounts;
}

/// Local bytes only. The caller supplies the pinned corpus digest and decides
/// when to invoke this loader. Native parsing and hashing run in compute.
Future<BiblePlanCatalogResult> loadBiblePlanCatalog(
  Uint8List bytes, {
  required BiblePlanCorpusIndex corpus,
  required String expectedCorpusSha256,
  BiblePlanCatalogSource source = BiblePlanCatalogSource.published,
  List<BiblePlanCoverageReview> reviews = const [],
}) {
  if (bytes.length > biblePlanMaxBytes ||
      corpus.corpusSha256 != expectedCorpusSha256) {
    return Future.value(
      _CatalogValidator(
        corpus,
        source,
        reviews,
      ).check(bytes, expectedCorpusSha256),
    );
  }
  final input = (
    bytes: Uint8List.fromList(bytes),
    corpus: corpus,
    expected: expectedCorpusSha256,
    source: source,
    reviews: List<BiblePlanCoverageReview>.of(reviews),
  );
  return compute(_validateCatalog, input, debugLabel: 'bible-plan-catalog');
}

typedef _CatalogInput = ({
  Uint8List bytes,
  BiblePlanCorpusIndex corpus,
  String expected,
  BiblePlanCatalogSource source,
  List<BiblePlanCoverageReview> reviews,
});

BiblePlanCatalogResult _validateCatalog(_CatalogInput input) =>
    _CatalogValidator(
      input.corpus,
      input.source,
      input.reviews,
    ).check(input.bytes, input.expected);

final class _CatalogValidator {
  _CatalogValidator(this.corpus, this.source, this.reviews);

  final BiblePlanCorpusIndex corpus;
  final BiblePlanCatalogSource source;
  final List<BiblePlanCoverageReview> reviews;
  final _issues = <BiblePlanIssue>[];
  final _parts = {for (final version in BiblePlanVersion.values) version: 0};
  var _planCount = 0;
  var _dayCount = 0;
  var _readingCount = 0;

  BiblePlanCatalogResult check(Uint8List bytes, String expected) {
    BiblePlanCatalog? catalog;
    try {
      if (corpus.corpusSha256 != expected) {
        rejectBiblePlan('CORPUS_MISMATCH', '');
      }
      final raw = planObject(decodeBiblePlanJson(bytes), '');
      planFields(
        raw,
        '',
        {
          'schemaVersion',
          'locale',
          'bookIdScheme',
          'bookIdsByVersion',
          'plans',
        },
        {'recommendations'},
      );
      if (raw['schemaVersion'] != 2) {
        rejectBiblePlan('SCHEMA_VERSION', '/schemaVersion');
      }
      if (raw['locale'] != 'be') rejectBiblePlan('LOCALE', '/locale');
      if (raw['bookIdScheme'] != 'bel') {
        rejectBiblePlan('BOOK_ID_SCHEME', '/bookIdScheme');
      }
      checkBiblePlanMap(raw['bookIdsByVersion'], '/bookIdsByVersion');
      final archive = source == BiblePlanCatalogSource.approvedArchive;
      final plans = planList(
        raw['plans'],
        '/plans',
        64,
        'EMPTY_CATALOG',
        allowEmpty: archive,
      );
      if (archive && plans.isNotEmpty) {
        rejectBiblePlan('EMPTY_CATALOG', '/plans');
      }
      _planCount = plans.length;
      final ids = <String>{};
      final validated = <ValidatedBiblePlan>[];
      for (final (index, item) in plans.indexed) {
        final path = '/plans/$index';
        String? id;
        try {
          final plan = planObject(item, path);
          id = planId(plan['id'], '$path/id');
          if (!ids.add(id)) rejectBiblePlan('DUPLICATE_ID', '$path/id');
          final result = _readPlan(plan, path, id);
          if (result != null) validated.add(result);
        } on BiblePlanFormatException catch (error) {
          _issue(error.issue, planId: id);
        }
      }
      final recommendations = _recommendations(raw, ids);
      if (!_issues.any(
        (issue) => issue.severity == BiblePlanSeverity.blocker,
      )) {
        final canonical = jcsBytes(raw);
        if (canonical.length > biblePlanMaxBytes) {
          rejectBiblePlan('LIMIT', '');
        }
        if (source != BiblePlanCatalogSource.draft &&
            !biblePlanBytesEqual(canonical, bytes)) {
          rejectBiblePlan('JCS', '');
        }
        catalog = BiblePlanCatalog._(
          validated,
          recommendations,
          corpus.corpusSha256,
          canonical,
        );
      }
    } on BiblePlanFormatException catch (error) {
      _issues.add(error.issue);
    }
    return BiblePlanCatalogResult._(
      issues: _issues,
      catalog: catalog,
      planCount: _planCount,
      dayCount: _dayCount,
      readingCount: _readingCount,
      partCounts: _parts,
    );
  }

  ValidatedBiblePlan? _readPlan(JsonObject raw, String path, String id) {
    final days = planList(raw['days'], '$path/days', 1500, 'DAYS');
    readBiblePlan(raw, path, id, []);
    final dayIds = <String>{};
    final models = <BiblePlanDay>[];
    final planStart = _issues.length;
    final review = reviews.where((review) => review.planId == id).toList();
    for (final (index, item) in days.indexed) {
      final dayPath = '$path/days/$index';
      final dayStart = _issues.length;
      _dayCount++;
      String? dayId;
      try {
        final day = planObject(item, dayPath);
        dayId = planId(day['id'], '$dayPath/id');
        if (!dayIds.add(dayId)) rejectBiblePlan('DUPLICATE_ID', '$dayPath/id');
        final values = planList(
          day['readings'],
          '$dayPath/readings',
          32,
          'READINGS',
          allowEmpty: day['rest'] == true,
        );
        final readings = <BiblePlanReading>[];
        for (final (readingIndex, value) in values.indexed) {
          final readingPath = '$dayPath/readings/$readingIndex';
          try {
            _readingCount++;
            if (_readingCount > 25000) rejectBiblePlan('LIMIT', readingPath);
            final reading = readBiblePlanReading(value, readingPath);
            readings.add(reading);
            _checkReading(reading, readingPath, id, dayId, readingIndex);
          } on BiblePlanFormatException catch (error) {
            _issue(
              error.issue,
              planId: id,
              dayId: dayId,
              readingIndex: readingIndex,
            );
          }
        }
        models.add(readBiblePlanDay(day, dayPath, dayId, readings));
        if (!_blockingSince(dayStart) && jcsBytes(day).length > 32768) {
          rejectBiblePlan('LIMIT', dayPath);
        }
      } on BiblePlanFormatException catch (error) {
        _issue(error.issue, planId: id, dayId: dayId);
      }
    }
    if (_blockingSince(planStart)) return null;
    final bytes = jcsBytes(raw);
    if (bytes.length > 524288) rejectBiblePlan('LIMIT', path);
    final plan = readBiblePlan(raw, path, id, models);
    final result = ValidatedBiblePlan._(plan, bytes, corpus);
    if (review.isNotEmpty) {
      if (review.length != 1 ||
          review.first.revision != plan.revision ||
          review.first.planSha256 != result.planSha256 ||
          review.first.corpusSha256 != result.corpusSha256) {
        rejectBiblePlan('REVIEW_MISMATCH', path);
      }
      _issues.addAll(
        reviewBiblePlanCoverage(review.first, _coveredVerses(result), path),
      );
    }
    return result;
  }

  bool _blockingSince(int index) => _issues
      .skip(index)
      .any((issue) => issue.severity == BiblePlanSeverity.blocker);

  void _checkReading(
    BiblePlanReading reading,
    String path,
    String id,
    String dayId,
    int readingIndex,
  ) {
    for (final version in BiblePlanVersion.values) {
      final substituted = reading.byVersion.containsKey(version);
      if (version == BiblePlanVersion.bel && substituted) {
        _checkPart(
          reading.address,
          path,
          id,
          dayId,
          readingIndex,
          version,
          null,
        );
      }
      final versionName = version.name;
      for (final (partIndex, part) in reading.partsFor(version).indexed) {
        final nextCount = _parts[version]! + 1;
        _parts[version] = nextCount;
        if (nextCount > 50000) rejectBiblePlan('LIMIT', path);
        final partPath = substituted
            ? '$path/byVersion.$versionName/$partIndex'
            : path;
        _checkPart(part, partPath, id, dayId, readingIndex, version, partIndex);
      }
    }
  }

  void _checkPart(
    BiblePlanAddress address,
    String path,
    String id,
    String dayId,
    int readingIndex,
    BiblePlanVersion version,
    int? partIndex,
  ) {
    final range = inspectBiblePlanRange(
      corpus,
      version,
      address,
      checkEditorial: partIndex != null,
    );
    for (final issue in range.issues) {
      final issuePath = switch (issue.code) {
        'BOOK' => '$path/book',
        'CHAPTER' => '$path/chapter',
        'MISSING_BOUNDARY' =>
          corpus
                  .chapter(version, range.bookId!, address.chapter)!
                  .numbers
                  .contains(address.firstVerse)
              ? '$path/lastVerse'
              : '$path/firstVerse',
        _ => path,
      };
      _issues.add(
        BiblePlanIssue(
          code: issue.code,
          severity: issue.severity,
          path: issuePath,
          planId: id,
          dayId: dayId,
          readingIndex: readingIndex,
          version: version,
          partIndex: partIndex,
          bookId: range.bookId,
          chapter: address.chapter,
          firstVerse: issue.firstVerse,
          lastVerse: issue.lastVerse,
        ),
      );
    }
  }

  Iterable<BiblePlanVerseAddress> _coveredVerses(
    ValidatedBiblePlan plan,
  ) sync* {
    for (final day in plan.plan.days) {
      for (var index = 0; index < day.readings.length; index++) {
        for (final version in BiblePlanVersion.values) {
          for (final part in plan.partsFor(day.id, index, version)) {
            for (final verse in part.numbers) {
              yield (
                version: version,
                bookId: part.bookId,
                chapter: part.chapter,
                verse: verse,
              );
            }
          }
        }
      }
    }
  }

  List<BiblePlanRecommendation> _recommendations(
    JsonObject raw,
    Set<String> ids,
  ) {
    if (!raw.containsKey('recommendations')) return [];
    final values = planList(
      raw['recommendations'],
      '/recommendations',
      64,
      'RECOMMENDATIONS',
    );
    final seen = <String>{};
    final result = <BiblePlanRecommendation>[];
    for (final (index, item) in values.indexed) {
      final path = '/recommendations/$index';
      try {
        final recommendation = readBiblePlanRecommendation(item, path);
        if (!ids.contains(recommendation.planId)) {
          rejectBiblePlan('RECOMMENDATION_PLAN', '$path/planId');
        }
        if (!seen.add(recommendation.planId)) {
          rejectBiblePlan('DUPLICATE_ID', '$path/planId');
        }
        result.add(recommendation);
      } on BiblePlanFormatException catch (error) {
        _issues.add(error.issue);
      }
    }
    return result;
  }

  void _issue(
    BiblePlanIssue issue, {
    String? planId,
    String? dayId,
    int? readingIndex,
  }) {
    _issues.add(
      BiblePlanIssue(
        code: issue.code,
        path: issue.path,
        planId: planId,
        dayId: dayId,
        readingIndex: readingIndex,
        version: issue.version,
        partIndex: issue.partIndex,
      ),
    );
  }
}

Future<BiblePlanCorpusIndex> loadBiblePlanCorpusIndex(
  Uint8List canonicalBytes, {
  required String expectedCorpusSha256,
}) => compute(_decodeCorpusIndex, (
  bytes: Uint8List.fromList(canonicalBytes),
  expected: expectedCorpusSha256,
), debugLabel: 'bible-plan-index');

BiblePlanCorpusIndex _decodeCorpusIndex(
  ({Uint8List bytes, String expected}) input,
) => BiblePlanCorpusIndex.fromBytes(
  input.bytes,
  expectedCorpusSha256: input.expected,
);

/// Revalidate the canonical plan bytes stored by 02S with its pinned corpus
/// and plan digests. The caller retains the original snapshot on failure.
Future<BiblePlanCatalogResult> restoreBiblePlanSnapshot(
  Uint8List planBytes, {
  required String expectedPlanSha256,
  required BiblePlanCorpusIndex corpus,
  required String expectedCorpusSha256,
}) => compute(_restoreSnapshot, (
  bytes: planBytes.length > 524288 ? null : Uint8List.fromList(planBytes),
  planSha256: expectedPlanSha256,
  corpus: corpus,
  corpusSha256: expectedCorpusSha256,
), debugLabel: 'bible-plan-snapshot');

BiblePlanCatalogResult _restoreSnapshot(
  ({
    Uint8List? bytes,
    String planSha256,
    BiblePlanCorpusIndex corpus,
    String corpusSha256,
  })
  input,
) {
  final validator = _CatalogValidator(
    input.corpus,
    BiblePlanCatalogSource.published,
    [],
  );
  final bytes = input.bytes;
  if (bytes == null || sha256Hex(bytes) != input.planSha256) {
    return BiblePlanCatalogResult._(
      issues: [
        BiblePlanIssue(
          code: bytes == null ? 'LIMIT' : 'PLAN_MISMATCH',
          path: '',
        ),
      ],
      catalog: null,
      planCount: 0,
      dayCount: 0,
      readingCount: 0,
      partCounts: {},
    );
  }
  // Wrap the original bytes so the same duplicate-key and canonical checks
  // apply to snapshots. Assert the envelope contains exactly the pinned plan.
  final envelope = jcsEncode({
    'schemaVersion': 2,
    'locale': 'be',
    'bookIdScheme': 'bel',
    'bookIdsByVersion': biblePlanBookIdsByVersion,
    'plans': [],
  }).split('"plans":[]');
  final wrapped = BytesBuilder(copy: false)
    ..add(utf8.encode('${envelope.first}"plans":['))
    ..add(bytes)
    ..add(utf8.encode(']${envelope.last}'));
  final result = validator.check(wrapped.takeBytes(), input.corpusSha256);
  final plans = result.catalog?.plans;
  if (plans != null &&
      (plans.length != 1 || plans.single.planSha256 != input.planSha256)) {
    return BiblePlanCatalogResult._(
      issues: const [BiblePlanIssue(code: 'PLAN_MISMATCH', path: '')],
      catalog: null,
      planCount: 0,
      dayCount: 0,
      readingCount: 0,
      partCounts: {},
    );
  }
  return result;
}
