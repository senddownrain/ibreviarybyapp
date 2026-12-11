import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

/// Codec 1 (A1 contract §3, C3 `codec.mjs`): the Flutter string table.
///
/// Records in ID order, object values in JCS key order, arrays by index;
/// every string of at least 32 UTF-16 code units takes the next free slot
/// of `strings` at its first use and is replaced by U+0001 + decimal index.
const kSharedStringMin = 32;
const kStringRefPrefix = '\u0001';
final _ref = RegExp(r'^(?:0|[1-9][0-9]*)$');

Object? _mapValues(Object? value, String Function(String) string) {
  if (value is String) return string(value);
  if (value is List) {
    return [for (final item in value) _mapValues(item, string)];
  }
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return <String, dynamic>{
      for (final key in keys) key: _mapValues(value[key], string),
    };
  }
  return value;
}

/// The encoded packet of one shard (used by the decoder's round trip and
/// by tests that build synthetic releases).
Map<String, dynamic> encodeShard(
  String collection,
  String partition,
  Map<String, Map<String, dynamic>> records,
) {
  final ids = records.keys.toList()..sort();
  for (final id in ids) {
    requireValid(
      isId(id) && records[id]!['id'] == id,
      'schema',
      'Invalid or duplicate shard record ID',
    );
  }
  final decoded = <String, dynamic>{for (final id in ids) id: records[id]};
  boundJson(decoded, ReleaseV1Limits.decoded);
  final strings = <String>[];
  final indices = <String, int>{};
  final docs = _mapValues(decoded, (value) {
    requireValid(
      !value.startsWith(kStringRefPrefix),
      'codec',
      'Literal string-table prefix',
    );
    if (value.length < kSharedStringMin) return value;
    final index = indices.putIfAbsent(value, () {
      strings.add(value);
      return strings.length - 1;
    });
    return '$kStringRefPrefix$index';
  });
  return {
    'codecVersion': 1,
    'collection': collection,
    'partition': partition,
    'strings': strings,
    'docs': docs,
  };
}

/// Decodes a verified-by-hash shard packet. Rejects an unknown codec, a
/// malformed or unused/out-of-order string table, short strings in the
/// table, long literals in docs, bad references, the expansion budget, and
/// any packet that is not exactly what [encodeShard] would produce.
Map<String, Map<String, dynamic>> decodeShard(Object? packet) {
  requireValid(
    hasKeys(packet, const [
          'codecVersion',
          'collection',
          'partition',
          'strings',
          'docs',
        ]) &&
        (packet as Map)['codecVersion'] == 1 &&
        packet['strings'] is List &&
        packet['docs'] is Map &&
        packet['collection'] is String &&
        packet['partition'] is String,
    'codec',
    'Invalid shard schema/codec',
  );
  final map = packet as Map;
  final strings = map['strings'] as List;
  final costs = <int>[];
  final known = <String>{};
  for (final value in strings) {
    requireValid(
      value is String &&
          isWellFormed(value) &&
          value.length >= kSharedStringMin &&
          !value.startsWith(kStringRefPrefix) &&
          !known.contains(value),
      'codec',
      'Invalid string table',
    );
    known.add(value as String);
    costs.add(jsonStringBytes(value));
  }
  var expansion = 0;
  final rows =
      _mapValues(map['docs'], (value) {
            if (!value.startsWith(kStringRefPrefix)) {
              requireValid(
                value.length < kSharedStringMin,
                'codec',
                'Long literal in encoded shard',
              );
              return value;
            }
            final ref = value.substring(1);
            requireValid(
              _ref.hasMatch(ref) &&
                  ref.length <= 8 &&
                  int.parse(ref) < strings.length,
              'codec',
              'Invalid string-table reference',
            );
            final index = int.parse(ref);
            expansion += costs[index];
            requireValid(
              expansion <= ReleaseV1Limits.decoded,
              'limit',
              'Shard expansion budget exceeded',
            );
            return strings[index] as String;
          })!
          as Map<String, dynamic>;
  final records = <String, Map<String, dynamic>>{};
  for (final MapEntry(:key, :value) in rows.entries) {
    requireValid(
      value is Map<String, dynamic>,
      'schema',
      'Invalid or duplicate shard record ID',
    );
    records[key] = value as Map<String, dynamic>;
  }
  // The round trip checks ID/key equality, first-use order, unused entries,
  // short literals and the combined expansion budget including structure.
  requireValid(
    jcsEncode(
          encodeShard(
            map['collection'] as String,
            map['partition'] as String,
            records,
          ),
        ) ==
        jcsEncode(packet),
    'codec',
    'Noncanonical string table or shard',
  );
  return records;
}
