import 'dart:convert';

import 'package:mybrev_flutter/content/release_v1/jcs.dart';

import 'book_ids.dart';
import 'diagnostic.dart';
import 'model.dart';
import 'strict_json.dart';

typedef JsonObject = Map<String, Object?>;

JsonObject planObject(Object? value, String path) {
  if (value is! JsonObject) rejectBiblePlan('TYPE', path);
  return value;
}

void planFields(
  JsonObject value,
  String path,
  Set<String> required, [
  Set<String> optional = const {},
]) {
  for (final field in required) {
    if (!value.containsKey(field)) rejectBiblePlan('FIELD', '$path/$field');
  }
  for (final field in value.keys) {
    if (!required.contains(field) && !optional.contains(field)) {
      rejectBiblePlan('FIELD', biblePlanPointer(path, field));
    }
    if (value[field] == null) rejectBiblePlan('FIELD', '$path/$field');
  }
}

List<Object?> planList(
  Object? value,
  String path,
  int max,
  String emptyCode, {
  bool allowEmpty = false,
}) {
  if (value is! List) rejectBiblePlan(emptyCode, path);
  if (value.isEmpty && !allowEmpty) rejectBiblePlan(emptyCode, path);
  if (value.length > max) rejectBiblePlan('LIMIT', path);
  return value;
}

final _idPattern = RegExp(r'^[a-z][a-z0-9-]{0,63}$');
final _controls = RegExp(r'[\x00-\x09\x0b-\x1f\x7f-\x9f]');
final _html = RegExp(r'<\s*(?:/?[A-Za-z][A-Za-z0-9:-]*(?=[\s/>])|[!?])[^>]*>');

String planId(Object? value, String path) {
  if (value is! String ||
      _idPattern.stringMatch(value) != value ||
      value == 'constructor' ||
      value == 'prototype') {
    rejectBiblePlan('ID', path);
  }
  return value;
}

String _text(Object? value, String path, int max, {bool multiline = true}) {
  if (value is! String) rejectBiblePlan('TEXT', path);
  if (utf8.encode(value).length > max) rejectBiblePlan('LIMIT', path);
  if (value.trim().isEmpty ||
      _controls.hasMatch(value) ||
      (!multiline && value.contains('\n')) ||
      _html.hasMatch(value)) {
    rejectBiblePlan('TEXT', path);
  }
  return value;
}

int _number(Object? value, String path, String code) {
  if (value is! num ||
      !value.isFinite ||
      value < 1 ||
      value > kMaxSafeInteger ||
      value != value.truncateToDouble()) {
    rejectBiblePlan(code, path);
  }
  return value.toInt();
}

void checkBiblePlanMap(Object? value, String path) {
  if (value is! Map || value.length != 1 || value['ru'] is! Map) {
    rejectBiblePlan('MAP', path);
  }
  final ru = value['ru'] as Map;
  if (ru.length != biblePlanRussianBookIds.length ||
      biblePlanRussianBookIds.entries.any(
        (entry) => ru[entry.key] != entry.value,
      )) {
    rejectBiblePlan('MAP', path);
  }
}

BiblePlanAddress _address(JsonObject raw, String path, {required bool source}) {
  planFields(
    raw,
    path,
    {'book', 'chapter'},
    {'firstVerse', 'lastVerse', if (source) 'byVersion'},
  );
  final book = raw['book'];
  if (book is! String || !biblePlanBookIds.contains(book)) {
    rejectBiblePlan('BOOK', '$path/book');
  }
  final chapter = _number(raw['chapter'], '$path/chapter', 'CHAPTER');
  final hasFirst = raw.containsKey('firstVerse');
  if (hasFirst != raw.containsKey('lastVerse')) {
    rejectBiblePlan('VERSE_PAIR', path);
  }
  if (!hasFirst) return BiblePlanAddress(book: book, chapter: chapter);
  final first = _number(raw['firstVerse'], '$path/firstVerse', 'VERSE_NUMBER');
  final last = _number(raw['lastVerse'], '$path/lastVerse', 'VERSE_NUMBER');
  if (first > last) rejectBiblePlan('VERSE_ORDER', path);
  return BiblePlanAddress(
    book: book,
    chapter: chapter,
    firstVerse: first,
    lastVerse: last,
  );
}

BiblePlanReading readBiblePlanReading(Object? value, String path) {
  final raw = planObject(value, path);
  final address = _address(raw, path, source: true);
  final overrides = <BiblePlanVersion, List<BiblePlanAddress>>{};
  if (raw.containsKey('byVersion')) {
    final versions = planObject(raw['byVersion'], '$path/byVersion');
    planFields(versions, '$path/byVersion', {}, {'bel', 'ru'});
    if (versions.isEmpty) rejectBiblePlan('PARTS', '$path/byVersion');
    for (final version in BiblePlanVersion.values) {
      final key = version.name;
      if (!versions.containsKey(key)) continue;
      final partsPath = '$path/byVersion.$key';
      final parts = planList(versions[key], partsPath, 8, 'PARTS');
      for (var i = 0; i < parts.length; i++) {
        final partPath = '$partsPath/$i';
        try {
          (overrides[version] ??= []).add(
            _address(planObject(parts[i], partPath), partPath, source: false),
          );
        } on BiblePlanFormatException catch (error) {
          throw BiblePlanFormatException(
            BiblePlanIssue(
              code: error.issue.code,
              path: error.issue.path,
              version: version,
              partIndex: i,
            ),
          );
        }
      }
    }
  }
  return BiblePlanReading(address, overrides);
}

BiblePlanDay readBiblePlanDay(
  JsonObject raw,
  String path,
  String id,
  List<BiblePlanReading> readings,
) {
  planFields(
    raw,
    path,
    {'id', 'readings'},
    {'groups', 'rest', 'title', 'before', 'after', 'question', 'prayer'},
  );
  if (raw.containsKey('rest') &&
      (raw['rest'] != true ||
          readings.isNotEmpty ||
          raw.containsKey('groups'))) {
    rejectBiblePlan('READINGS', path);
  }
  final groups = <BiblePlanGroup>[];
  if (raw.containsKey('groups')) {
    final rawGroups = planList(
      raw['groups'],
      '$path/groups',
      32,
      'GROUP_COUNT',
    );
    for (var i = 0; i < rawGroups.length; i++) {
      final groupPath = '$path/groups/$i';
      final group = planObject(rawGroups[i], groupPath);
      planFields(group, groupPath, {'kind', 'count'});
      final kind = BiblePlanGroupKind.values
          .where((kind) => kind.name == group['kind'])
          .firstOrNull;
      if (kind == null) rejectBiblePlan('GROUP_KIND', '$groupPath/kind');
      final count = _number(group['count'], '$groupPath/count', 'GROUP_COUNT');
      if (count > 32) rejectBiblePlan('GROUP_COUNT', '$groupPath/count');
      groups.add(BiblePlanGroup(kind, count));
    }
    if (groups.fold(0, (total, group) => total + group.count) !=
        (raw['readings'] as List).length) {
      rejectBiblePlan('GROUP_COUNT', '$path/groups');
    }
  }
  String? text(String field, int max, {bool multiline = true}) =>
      raw.containsKey(field)
      ? _text(raw[field], '$path/$field', max, multiline: multiline)
      : null;

  return BiblePlanDay(
    id: id,
    readings: readings,
    groups: groups,
    title: text('title', 256, multiline: false),
    before: text('before', 8192),
    after: text('after', 8192),
    question: text('question', 2048),
    prayer: text('prayer', 8192),
  );
}

BiblePlan readBiblePlan(
  JsonObject raw,
  String path,
  String id,
  List<BiblePlanDay> days,
) {
  planFields(raw, path, {
    'id',
    'revision',
    'kind',
    'title',
    'description',
    'days',
  });
  final kind = BiblePlanKind.values
      .where((kind) => kind.name == raw['kind'])
      .firstOrNull;
  if (kind == null) rejectBiblePlan('KIND', '$path/kind');
  if (days.isNotEmpty && days.every((day) => day.isRest)) {
    rejectBiblePlan('READINGS', path);
  }
  if (kind == BiblePlanKind.cyclic && days.isNotEmpty) {
    final counts = List.filled(8, 0);
    for (final day in days) {
      final match = RegExp(r'^g([1-8])-p([0-9]{4})$').firstMatch(day.id);
      if (match == null ||
          ++counts[int.parse(match[1]!) - 1] != int.parse(match[2]!) ||
          day.readings.length != 1 ||
          day.groups.isNotEmpty) {
        rejectBiblePlan('READINGS', path);
      }
    }
    if (counts.contains(0)) rejectBiblePlan('READINGS', path);
  }
  return BiblePlan(
    id: id,
    revision: _number(raw['revision'], '$path/revision', 'REVISION'),
    kind: kind,
    title: _text(raw['title'], '$path/title', 256, multiline: false),
    description: _text(raw['description'], '$path/description', 4096),
    days: days,
  );
}

final _monthDay = RegExp(r'^[0-9]{2}-[0-9]{2}$');
const _monthLength = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

String _date(Object? value, String path) {
  if (value is! String || _monthDay.stringMatch(value) != value) {
    rejectBiblePlan('DATE', path);
  }
  final month = int.parse(value.substring(0, 2));
  final day = int.parse(value.substring(3));
  if (month < 1 || month > 12 || day < 1 || day > _monthLength[month - 1]) {
    rejectBiblePlan('DATE', path);
  }
  return value;
}

BiblePlanRecommendation readBiblePlanRecommendation(Object? raw, String path) {
  final value = planObject(raw, path);
  planFields(value, path, {'planId', 'from', 'through'});
  return BiblePlanRecommendation(
    planId: planId(value['planId'], '$path/planId'),
    from: _date(value['from'], '$path/from'),
    through: _date(value['through'], '$path/through'),
  );
}
