import 'dart:convert';

import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

/// Content Release V1 wire format (A1 contract, C3 `format.mjs`).
const kReleaseV1SchemaVersion = 1;

/// Version of the contract this reader implements (`requires.minReaderVersion`).
const kReleaseV1ReaderVersion = 1;
const kReleaseV1CodecVersions = {1};
const kReleaseV1LiturgyDataVersions = {1};

/// Acceptance limits of A1/C3, checked on streamed bytes and while decoding.
abstract final class ReleaseV1Limits {
  static const pointer = 4 * 1024;
  static const manifest = 256 * 1024;
  static const object = 2 * 1024 * 1024;
  static const decoded = 4 * 1024 * 1024;
  static const documents = 10000;
  static const total = 128 * 1024 * 1024;
}

/// The thirteen V1 collections: the complete allowlist of the ADR.
const kReleaseV1Collections = [
  'completoriums',
  'days',
  'invitatoriums',
  'liturgicalCalendarMeta',
  'liturgicalCelebrations',
  'liturgicalDioceseOverrides',
  'liturgicalOrdoNotes',
  'liturgicalProperTexts',
  'liturgicalTemplates',
  'liturgicalYearOverrides',
  'prayerCategories',
  'prayers',
  'readings',
];

/// Partition bits by profile. A is the preliminary choice of C3; B is
/// only a comparison. The reader is pinned to one profile: a manifest
/// partitioned otherwise is rejected (no implicit profile change).
const _baseBits = {
  'days': 6,
  'readings': 5,
  'liturgicalTemplates': 3,
  'liturgicalProperTexts': 4,
  'invitatoriums': 0,
  'completoriums': 0,
  'liturgicalCalendarMeta': 0,
  'liturgicalCelebrations': 0,
  'liturgicalDioceseOverrides': 0,
  'liturgicalYearOverrides': 0,
  'liturgicalOrdoNotes': 3,
  'prayers': 4,
  'prayerCategories': 0,
};
const kReleaseV1ProfileA = _baseBits;
final kReleaseV1Profiles = <String, Map<String, int>>{
  'A': _baseBits,
  'B': {..._baseBits, 'days': 5},
};
const kReleaseV1DefaultProfile = 'A';

final _sha = RegExp(r'^[a-f0-9]{64}$');
final _timestamp = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$');
final _control = RegExp(r'[\u0000-\u001f\u007f-\u009f]');
const _reservedIds = {'', '.', '..', '__proto__', 'constructor', 'prototype'};

void requireValid(bool condition, String code, String message) {
  if (!condition) throw ReleaseV1Error(code, message);
}

bool isSha(Object? value) => value is String && _sha.hasMatch(value);

/// Positive safe integer (an `int` on the VM, an integral number on Web).
bool isPositive(Object? value) =>
    value is num &&
    value == value.truncateToDouble() &&
    value > 0 &&
    value <= kMaxSafeInteger;

bool isNonNegative(Object? value) =>
    value is num &&
    value == value.truncateToDouble() &&
    value >= 0 &&
    value <= kMaxSafeInteger;

bool isId(Object? value) =>
    value is String &&
    isWellFormed(value) &&
    value.length <= 512 &&
    !value.contains('/') &&
    !value.contains(r'\') &&
    !_control.hasMatch(value) &&
    !_reservedIds.contains(value);

/// RFC 3339 UTC with milliseconds that round-trips exactly.
bool isTimestamp(Object? value) {
  if (value is! String || !_timestamp.hasMatch(value)) return false;
  final parsed = DateTime.tryParse(value);
  return parsed != null && parsed.toUtc().toIso8601String() == value;
}

/// Exactly [required] plus any of [optional].
bool hasKeys(
  Object? value,
  List<String> required, [
  List<String> optional = const [],
]) =>
    value is Map &&
    required.every(value.containsKey) &&
    value.keys.every((key) => required.contains(key) || optional.contains(key));

/// Shard of [id]: the top [bits] of the first SHA-256 byte of its UTF-8.
String partitionOf(String id, int bits) {
  requireValid(
    isId(id) && bits >= 0 && bits <= 8,
    'partition',
    'Invalid partition input',
  );
  final first = int.parse(
    sha256Hex(utf8.encode(id)).substring(0, 2),
    radix: 16,
  );
  return (first >> (8 - bits)).toRadixString(16).padLeft(2, '0');
}

String objectPath(String sha) => 'objects/$sha.json';
String releasePath(int seq, String sha) => 'releases/$seq-$sha.json';

/// Only these relative paths are ever requested below the trusted root.
final kReleaseV1PathPattern = RegExp(
  r'^(?:current\.json|releases/[1-9][0-9]{0,15}-[a-f0-9]{64}\.json|objects/[a-f0-9]{64}\.json)$',
);

/// `boundJson` of C3: an upper bound of the JSON size of an in-memory value,
/// computed before any recursion-heavy work. Returns the bytes used.
int boundJson(Object? value, int limit, {int depth = 32}) {
  var left = limit;
  void visit(Object? item, int nesting) {
    requireValid(nesting <= depth, 'depth', 'JSON exceeds the nesting budget');
    if (item is String) {
      requireValid(
        isWellFormed(item) && item.length <= left,
        'limit',
        'Invalid Unicode or JSON byte budget exceeded',
      );
      left -= jsonStringBytes(item);
    } else if (item is num) {
      left -= jsNumber(item).length;
    } else if (item is List) {
      requireValid(
        item.length <= left,
        'limit',
        'Invalid array or JSON byte budget exceeded',
      );
      left -= 2 + (item.isEmpty ? 0 : item.length - 1);
      for (final child in item) {
        visit(child, nesting + 1);
      }
    } else if (item is Map) {
      final names = item.keys.toList();
      left -= 2 + names.length + (names.isEmpty ? 0 : names.length - 1);
      for (final key in names) {
        requireValid(
          key is String && isWellFormed(key) && key.length <= left,
          'limit',
          'Invalid JSON key or byte budget exceeded',
        );
        left -= jsonStringBytes(key as String);
        visit(item[key], nesting + 1);
      }
    } else {
      requireValid(
        item == null || item is bool,
        'type',
        'Unsupported JSON value',
      );
      left -= item == false ? 5 : 4;
    }
    requireValid(left >= 0, 'limit', 'JSON byte budget exceeded');
  }

  visit(value, 0);
  return limit - left;
}

/// UTF-8 length of `JSON.stringify(value)`.
int jsonStringBytes(String value) {
  final buffer = StringBuffer();
  writeJsonString(buffer, value);
  return utf8.encode(buffer.toString()).length;
}
