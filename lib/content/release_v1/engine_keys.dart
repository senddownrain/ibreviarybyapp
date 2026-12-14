import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/utils/liturgical_day_resolution.dart';

final _canonicalPeriodId = RegExp(
  r'^(?:advent|christmas|lent|holyweek|easter|ordinary)-w(?:0|[1-9]\d?)-d[1-7]$',
);

final _periodNumber = RegExp(r'^(?:0|[1-9][0-9]*)$');

int? _selectorNumber(Object? value) => switch (value) {
  int() => value,
  String() when _periodNumber.hasMatch(value) => int.tryParse(value),
  _ => null,
};

/// Period slots claimed by the entire candidate generation.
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
/// A canonical ID claims its slot even without a period selector. It can
/// neither be retired nor point to a different slot because direct reads
/// take precedence over the period index.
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
    final canonical = _canonicalPeriodId.hasMatch(id);
    if (canonical && row['_obsolete'] == true) {
      conflicts.add('days/$id is a retired canonical period day');
    }
    if (row['_obsolete'] == true) continue;
    final period = row['_periodType'];
    final week = row['_periodWeekNumber'];
    final day = row['_dayOfWeek'];
    var selectorSlot = '';
    if (period != null && week != null && day != null) {
      final weekNumber = _selectorNumber(week);
      final dayNumber = _selectorNumber(day);
      if ((row['_feast']?.toString().trim() ?? '').isNotEmpty) {
        conflicts.add('days/$id has a feast and a period key (${tuple(row)})');
      } else if ((week is String) != (day is String)) {
        conflicts.add('days/$id mixes week and day types (${tuple(row)})');
      } else {
        if (period is String && weekNumber != null && dayNumber != null) {
          selectorSlot = periodDayDocumentId(period, weekNumber, dayNumber);
        }
        if (selectorSlot.isEmpty) {
          conflicts.add('days/$id has an invalid period key (${tuple(row)})');
        }
      }
    }
    if (canonical && selectorSlot.isNotEmpty && id != selectorSlot) {
      conflicts.add('days/$id is canonical but selects $selectorSlot');
    }
    final slot = canonical ? id : selectorSlot;
    if (slot.isNotEmpty) (byKey[slot] ??= []).add(id);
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
