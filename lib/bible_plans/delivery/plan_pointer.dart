import 'dart:typed_data';

import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

/// Limits of the delivery contract (BIBLE-01K, RELEASE.md §2).
const kBiblePlanPointerMaxBytes = 4096;
const kBiblePlanCatalogMaxBytes = 2097152;

/// The version of the contract this reader implements.
const kBiblePlanReaderVersion = 1;

const kBiblePlanPointerPath = 'current.json';

/// `bible-plans/v1/current.json`: names one immutable catalog.
final class BiblePlanPointer {
  const BiblePlanPointer._({
    required this.releaseSeq,
    required this.corpusSha256,
    required this.length,
    required this.sha256,
    required this.allowEmpty,
    required this.bytes,
  });

  final int releaseSeq;
  final String corpusSha256;
  final int length;
  final String sha256;
  final bool allowEmpty;

  /// The exact pointer: one releaseSeq never has two of them.
  final Uint8List bytes;

  String get objectPath => 'objects/$sha256.json';

  /// `incompatible` is a published catalog for a newer app, not a defect.
  static BiblePlanPointer parse(Uint8List bytes) {
    requireValid(
      bytes.length <= kBiblePlanPointerMaxBytes,
      'limit',
      'Invalid plan pointer bytes',
    );
    final value = parseCanonical(bytes);
    requireValid(value is Map, 'schema', 'Invalid plan pointer');
    final map = value as Map;
    for (final (key, supported) in [
      ('transportVersion', 1),
      ('schemaVersion', 2),
    ]) {
      if (isPositive(map[key]) && map[key] != supported) {
        throw ReleaseV1Error('incompatible', 'Unsupported plan $key');
      }
    }
    requireValid(
      hasKeys(map, const [
            'transportVersion',
            'schemaVersion',
            'releaseSeq',
            'minReader',
            'corpusSha256',
            'bytes',
            'sha256',
            'allowEmpty',
          ]) &&
          map['transportVersion'] == 1 &&
          map['schemaVersion'] == 2 &&
          isPositive(map['releaseSeq']) &&
          isPositive(map['minReader']) &&
          isPositive(map['bytes']) &&
          (map['bytes'] as num) <= kBiblePlanCatalogMaxBytes &&
          isSha(map['corpusSha256']) &&
          isSha(map['sha256']) &&
          map['allowEmpty'] is bool,
      'schema',
      'Invalid plan pointer',
    );
    if ((map['minReader'] as num) > kBiblePlanReaderVersion) {
      throw const ReleaseV1Error('incompatible', 'Plans need a newer app');
    }
    return BiblePlanPointer._(
      releaseSeq: (map['releaseSeq'] as num).toInt(),
      corpusSha256: map['corpusSha256'] as String,
      length: (map['bytes'] as num).toInt(),
      sha256: map['sha256'] as String,
      allowEmpty: map['allowEmpty'] as bool,
      bytes: bytes,
    );
  }
}
