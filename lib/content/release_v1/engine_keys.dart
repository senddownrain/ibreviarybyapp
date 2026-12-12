import 'package:mybrev_flutter/content/release_v1/errors.dart';

/// Period selector forms the local indexes coerce (Wave 2 decision 5).
///
/// Proven equivalences, kept as they are (nothing is normalized):
///
/// * `days`: `'2'` ≡ `2`. The Web day service runs a string AND a numeric
///   query and takes their union; `DaysIndex` keys both forms alike.
/// * `readings`: week `null` ≡ `0`. Both engines ask for `[0, null]` in
///   week 0 and never for `null` elsewhere. An ABSENT week is not null: such
///   a record has no period key in either engine.
///
/// Anything else the Dart coercion would merge differs from the Web and the
/// release lookup, so the release is rejected with these diagnostics:
///
/// * `days` with a week and a day of different types (no Web query finds it);
/// * `days` with a feast AND a full period key (the Web finds it by period,
///   `DaysIndex` does not);
/// * two `days` under one coerced key (the engines would pick by their own
///   order, not by the data);
/// * `readings` with a string week or day (the Web asks for numbers only).
///
/// Retired (`_obsolete`) days are skipped: they have no selectors and no index
/// names them. A few days are read directly by a computed ID without looking at
/// `_obsolete`; V1 keeps that behaviour of the Firestore path unchanged.
List<String> periodKeyConflicts(
  Map<String, Map<String, Map<String, dynamic>>> records,
) {
  final conflicts = <String>[];
  String form(Object? value) => value is String ? "'$value'" : '$value';
  String tuple(Map row) =>
      '${row['_periodType']}|${form(row['_periodWeekNumber'])}'
      '|${form(row['_dayOfWeek'])}';

  final days = records['days'] ?? const {};
  final byKey = <String, List<String>>{};
  for (final id in days.keys.toList()..sort()) {
    final row = days[id]!;
    if (row['_obsolete'] == true) continue;
    final week = row['_periodWeekNumber'];
    final day = row['_dayOfWeek'];
    if (row['_periodType'] == null || week == null || day == null) continue;
    if ((row['_feast']?.toString().trim() ?? '').isNotEmpty) {
      conflicts.add('days/$id has a feast and a period key (${tuple(row)})');
      continue;
    }
    if ((week is String) != (day is String)) {
      conflicts.add('days/$id mixes week and day types (${tuple(row)})');
    }
    (byKey['${row['_periodType']}|$week|$day'] ??= []).add(id);
  }
  for (final MapEntry(:key, value: ids) in byKey.entries) {
    if (ids.length < 2) continue;
    conflicts.add(
      'days ${[for (final id in ids) '$id (${tuple(days[id]!)})'].join(', ')} '
      'share the period key $key',
    );
  }

  final readings = records['readings'] ?? const {};
  for (final id in readings.keys.toList()..sort()) {
    final row = readings[id]!;
    if (row['_periodType'] == null) continue;
    if (row['_periodWeekNumber'] is String || row['_dayOfWeek'] is String) {
      conflicts.add('readings/$id has a string period key (${tuple(row)})');
    }
  }
  return conflicts;
}

/// Fails closed before activation; the previous generation stays.
void requireUnambiguousPeriodKeys(
  Map<String, Map<String, Map<String, dynamic>>> records,
) {
  final conflicts = periodKeyConflicts(records);
  if (conflicts.isEmpty) return;
  throw ReleaseV1Error('selector', conflicts.join('; '));
}
