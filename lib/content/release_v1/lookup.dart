import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

/// Lookup index of A1/C3 (`lookup.mjs`): `[selector, ids]` sorted by the
/// JCS text of the selector. The reader rebuilds it from the verified
/// records and requires the downloaded bytes to be identical, so a missing
/// selector, a dangling ID or an extra entry is rejected.
const kLookupCollections = ['days', 'liturgicalProperTexts', 'readings'];

/// JavaScript `typeof` of a JSON value.
String _typeOf(Object? value) => switch (value) {
  num() => 'number',
  String() => 'string',
  bool() => 'boolean',
  _ => 'object',
};

List<List<Object?>> selectorsFor(String collection, Map row) {
  final selectors = <List<Object?>>[];
  if (!kLookupCollections.contains(collection)) return selectors;
  // Retired days and Propers stay readable by ID only.
  if (row['_obsolete'] == true && collection != 'readings') return selectors;
  if (row['_date'] != null) selectors.add([collection, 'date', row['_date']]);
  if (collection == 'liturgicalProperTexts') return selectors;
  if (row['_feast'] != null) {
    selectors.add([collection, 'feast', row['_feast']]);
  }
  if (collection == 'readings') {
    // `new Set([row._dayId, ...(row._dayIds ?? [])])`, skipping undefined
    // (a missing field), keeping an explicit null.
    final ids = <Object?>{};
    if (row.containsKey('_dayId')) ids.add(row['_dayId']);
    final many = row['_dayIds'];
    if (many != null) {
      requireValid(many is List, 'lookup', 'Invalid _dayIds');
      ids.addAll(many as List);
    }
    for (final id in ids) {
      selectors.add([collection, 'dayId', id]);
    }
  }
  final hasWeek = row.containsKey('_periodWeekNumber');
  final week = row['_periodWeekNumber'];
  final day = row['_dayOfWeek'];
  if (row['_periodType'] != null &&
      day != null &&
      (collection == 'days'
          ? week != null && _typeOf(week) == _typeOf(day)
          : hasWeek && day is num)) {
    selectors.add([collection, 'period', row['_periodType'], week, day]);
  }
  return selectors;
}

/// JavaScript falsiness of a JSON value.
bool _falsy(Object? value) =>
    value == null || value == '' || value == 0 || value == false;

/// The lookup object for [records] (collection → id → row).
Map<String, dynamic> makeLookup(
  Map<String, Map<String, Map<String, dynamic>>> records,
) {
  final bySelector = <String, (List<Object?>, Set<String>)>{};
  for (final collection in kLookupCollections) {
    for (final MapEntry(key: id, value: row)
        in (records[collection] ?? const {}).entries) {
      final selectors = selectorsFor(collection, row);
      final obsolete = row['_obsolete'] == true;
      requireValid(
        collection != 'readings' || !obsolete,
        'lookup',
        'Obsolete readings have divergent client semantics: readings/$id',
      );
      if (obsolete) continue;
      final period = selectors.any((selector) => selector[1] == 'period');
      final completeDayPeriod =
          collection == 'days' &&
          row['_periodType'] != null &&
          row['_periodWeekNumber'] != null &&
          row['_dayOfWeek'] != null;
      requireValid(
        !completeDayPeriod || period,
        'lookup',
        'Mixed day period types have divergent client semantics: days/$id',
      );
      requireValid(
        !completeDayPeriod || _falsy(row['_feast']),
        'lookup',
        'Day has divergent feast and period selectors: days/$id',
      );
      requireValid(
        selectors.isNotEmpty ||
            (collection == 'days' && id == 'office-for-dead'),
        'lookup',
        'Record has no supported lookup selector',
      );
      final missingReadingWeek =
          collection == 'readings' && !row.containsKey('_periodWeekNumber');
      if (row['_periodType'] != null &&
          !missingReadingWeek &&
          (collection == 'readings' || row['_date'] == null)) {
        requireValid(period, 'lookup', 'Incomplete or invalid period selector');
      }
      for (final selector in selectors) {
        final key = jcsEncode(selector);
        bySelector.putIfAbsent(key, () => (selector, <String>{})).$2.add(id);
      }
    }
  }
  final keys = bySelector.keys.toList()..sort();
  return {
    'codecVersion': 1,
    'kind': 'lookup',
    'entries': [
      for (final key in keys)
        [bySelector[key]!.$1, bySelector[key]!.$2.toList()..sort()],
    ],
  };
}
