import 'dart:typed_data';

import 'package:mybrev_flutter/content/release_v1/codec.dart';
import 'package:mybrev_flutter/content/release_v1/engine_keys.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/content/release_v1/lookup.dart';
import 'package:mybrev_flutter/content/release_v1/public_fields.g.dart';

/// The published release needs a newer reader (schema, reader, codec or
/// liturgy data version): it comes with the next app release. The current
/// generation stays; this is not a corruption.
class ReleaseV1Incompatible extends ReleaseV1Error {
  const ReleaseV1Incompatible(String message) : super('incompatible', message);
}

/// `{sha256, bytes}` of an immutable artifact.
class ArtifactRef {
  const ArtifactRef(this.sha256, this.bytes);
  final String sha256;
  final int bytes;

  static ArtifactRef parse(
    Object? value,
    int max, [
    List<String> extra = const [],
  ]) {
    requireValid(
      hasKeys(value, ['sha256', 'bytes', ...extra]) &&
          isSha((value as Map)['sha256']) &&
          isPositive(value['bytes']) &&
          (value['bytes'] as num) <= max,
      'schema',
      'Invalid artifact descriptor',
    );
    final map = value as Map;
    return ArtifactRef(map['sha256'] as String, (map['bytes'] as num).toInt());
  }
}

/// `current.json`.
class ReleasePointer {
  const ReleasePointer(this.releaseSeq, this.manifest, this.bytes);
  final int releaseSeq;
  final ArtifactRef manifest;
  final Uint8List bytes;

  String get manifestPath => releasePath(releaseSeq, manifest.sha256);
}

ReleasePointer readPointer(Uint8List bytes) {
  requireValid(
    bytes.length <= ReleaseV1Limits.pointer,
    'limit',
    'Invalid pointer bytes',
  );
  final pointer = parseCanonical(bytes);
  requireValid(pointer is Map, 'schema', 'Invalid pointer');
  final map = pointer as Map;
  final schema = map['schemaVersion'];
  if (isPositive(schema) && schema != kReleaseV1SchemaVersion) {
    throw ReleaseV1Incompatible('Unsupported pointer schema $schema');
  }
  requireValid(
    hasKeys(map, const ['schemaVersion', 'releaseSeq', 'manifest']) &&
        schema == kReleaseV1SchemaVersion &&
        isPositive(map['releaseSeq']),
    'schema',
    'Invalid pointer schema or sequence',
  );
  return ReleasePointer(
    (map['releaseSeq'] as num).toInt(),
    ArtifactRef.parse(map['manifest'], ReleaseV1Limits.manifest),
    bytes,
  );
}

/// Exact decompressed length, then SHA-256, then (by the caller) parsing.
void verifyArtifact(Uint8List raw, ArtifactRef ref) {
  requireValid(
    raw.length == ref.bytes,
    'bytes',
    'Artifact byte length mismatch',
  );
  requireValid(
    sha256Hex(raw) == ref.sha256,
    'sha',
    'Artifact SHA-256 mismatch',
  );
}

class ObjectRef extends ArtifactRef {
  const ObjectRef(super.sha256, super.bytes, this.partition, this.count);
  final String partition;
  final int count;
}

class CollectionSpec {
  const CollectionSpec(this.count, this.digest, this.objects);
  final int count;
  final String digest;
  final List<ObjectRef> objects;
}

/// A manifest whose bytes, schema and compatibility have been checked.
class ReleaseManifest {
  ReleaseManifest._(this.value, this.bytes, this.collections, this.lookup);

  final Map<String, dynamic> value;
  final Uint8List bytes;
  final Map<String, CollectionSpec> collections;
  final ArtifactRef lookup;

  int get releaseSeq => (value['releaseSeq'] as num).toInt();
  String get contentVersion => value['contentVersion'] as String;
  String get publishedAt => value['publishedAt'] as String;
  int? get catalogTagRevision => (value['catalogTagRevision'] as num?)?.toInt();
  int? get restoresReleaseSeq => (value['restoresReleaseSeq'] as num?)?.toInt();
  Map? get parent => value['parent'] as Map?;

  /// Every immutable object of this release (shards and the lookup).
  Iterable<ArtifactRef> get objects sync* {
    for (final spec in collections.values) {
      yield* spec.objects;
    }
    yield lookup;
  }
}

const _manifestRequired = [
  'schemaVersion',
  'releaseSeq',
  'parent',
  'publishedAt',
  'requires',
  'collections',
  'lookup',
  'contentVersion',
];

/// Checks the manifest bytes against the pointer, then its schema and
/// compatibility before any object is requested, then the rest of its shape
/// (G1 `CLIENT_CONTRACT.md`, shared with Web C4):
///
/// * an unknown TOP-LEVEL key is compatible metadata: ignored, its value is
///   never used. A publisher that changes a required field or its meaning
///   raises `requires` or `schemaVersion` instead. Everything nested
///   (`requires`, `parent`, descriptors) has exactly its known keys;
/// * `requires` has exactly its three fields; support is explicit
///   membership — reader version ≥ `minReaderVersion`, every codec in
///   [kReleaseV1CodecVersions], `liturgyDataVersion` in
///   [kReleaseV1LiturgyDataVersions] — otherwise [ReleaseV1Incompatible]
///   (the previous generation stays, nothing is downloaded).
ReleaseManifest readManifest(
  Uint8List raw,
  ReleasePointer pointer, {
  List<String> expectedCollections = kReleaseV1Collections,
  Map<String, int> bits = kReleaseV1ProfileA,
}) {
  verifyArtifact(raw, pointer.manifest);
  final value = parseCanonical(raw);
  requireValid(
    value is Map && value.keys.every((key) => key is String),
    'schema',
    'Invalid manifest',
  );
  final manifest = Map<String, dynamic>.from(value as Map);
  final schema = manifest['schemaVersion'];
  if (isPositive(schema) && schema != kReleaseV1SchemaVersion) {
    throw ReleaseV1Incompatible('Unsupported manifest schema $schema');
  }
  requireValid(
    schema == kReleaseV1SchemaVersion,
    'schema',
    'Invalid manifest schema',
  );
  _checkRequires(manifest['requires']);
  requireValid(
    _manifestRequired.every(manifest.containsKey) &&
        manifest['releaseSeq'] == pointer.releaseSeq,
    'schema',
    'Invalid manifest shape or sequence',
  );
  requireValid(
    isSha(manifest['contentVersion']),
    'schema',
    'Invalid manifest content version',
  );
  _checkReleaseFields(manifest);
  final collections = manifest['collections'];
  requireValid(
    hasKeys(collections, expectedCollections),
    'schema',
    'Invalid manifest collection inventory',
  );
  final specs = <String, CollectionSpec>{};
  var documents = 0;
  var total = raw.length;
  for (final name
      in (collections as Map).keys.cast<String>().toList()..sort()) {
    final spec = collections[name];
    final maxShards = 1 << (bits[name] ?? -1).clamp(0, 8);
    requireValid(
      bits.containsKey(name) &&
          hasKeys(spec, const ['count', 'digest', 'objects']) &&
          isNonNegative((spec as Map)['count']) &&
          isSha(spec['digest']) &&
          spec['objects'] is List &&
          (spec['objects'] as List).length <= maxShards,
      'schema',
      'Invalid collection descriptor',
    );
    final count = (spec['count'] as num).toInt();
    var previous = '';
    final refs = <ObjectRef>[];
    for (final item in spec['objects'] as List) {
      final ref = ArtifactRef.parse(item, ReleaseV1Limits.object, const [
        'partition',
        'count',
      ]);
      final partition = (item as Map)['partition'];
      requireValid(
        partition is String &&
            RegExp(r'^[a-f0-9]{2}$').hasMatch(partition) &&
            partition.compareTo(previous) > 0 &&
            isPositive(item['count']) &&
            (item['count'] as num) <= count,
        'schema',
        'Unsorted or invalid partition descriptor',
      );
      previous = partition as String;
      final objectCount = (item['count'] as num).toInt();
      documents += objectCount;
      total += ref.bytes;
      requireValid(
        documents <= ReleaseV1Limits.documents,
        'limit',
        'Release document budget exceeded',
      );
      requireValid(
        total <= ReleaseV1Limits.total,
        'limit',
        'Release byte budget exceeded',
      );
      refs.add(ObjectRef(ref.sha256, ref.bytes, partition, objectCount));
    }
    specs[name] = CollectionSpec(count, spec['digest'] as String, refs);
  }
  final lookup = ArtifactRef.parse(manifest['lookup'], ReleaseV1Limits.object);
  requireValid(
    total + lookup.bytes <= ReleaseV1Limits.total,
    'limit',
    'Release byte budget exceeded',
  );
  return ReleaseManifest._(manifest, raw, specs, lookup);
}

void _checkRequires(Object? requires) {
  requireValid(
    hasKeys(requires, const [
          'minReaderVersion',
          'codecVersions',
          'liturgyDataVersion',
        ]) &&
        isPositive((requires as Map)['minReaderVersion']) &&
        isPositive(requires['liturgyDataVersion']) &&
        requires['codecVersions'] is List &&
        (requires['codecVersions'] as List).isNotEmpty,
    'schema',
    'Invalid manifest compatibility',
  );
  final map = requires as Map;
  final codecs = map['codecVersions'] as List;
  for (var i = 0; i < codecs.length; i++) {
    requireValid(
      isPositive(codecs[i]) &&
          (i == 0 || (codecs[i] as num) > (codecs[i - 1] as num)),
      'schema',
      'Invalid manifest compatibility',
    );
  }
  if ((map['minReaderVersion'] as num) > kReleaseV1ReaderVersion ||
      !codecs.every(kReleaseV1CodecVersions.contains) ||
      !kReleaseV1LiturgyDataVersions.contains(map['liturgyDataVersion'])) {
    throw const ReleaseV1Incompatible('Release requires a newer reader');
  }
}

/// `releaseFields` of C3.
void _checkReleaseFields(Map<String, dynamic> manifest) {
  final seq = manifest['releaseSeq'];
  final parent = manifest['parent'];
  final restores = manifest['restoresReleaseSeq'];
  final tags = manifest['catalogTagRevision'];
  requireValid(
    isPositive(seq) && isTimestamp(manifest['publishedAt']),
    'schema',
    'Invalid release sequence or publishedAt',
  );
  requireValid(
    parent == null ||
        (hasKeys(parent, const ['releaseSeq', 'sha256']) &&
            isPositive((parent as Map)['releaseSeq']) &&
            (parent['releaseSeq'] as num) < (seq as num) &&
            isSha(parent['sha256'])),
    'schema',
    'Invalid release parent',
  );
  requireValid(
    !manifest.containsKey('restoresReleaseSeq') ||
        (parent != null &&
            isPositive(restores) &&
            (restores as num) < ((parent as Map)['releaseSeq'] as num)),
    'schema',
    'Invalid restoresReleaseSeq',
  );
  requireValid(
    !manifest.containsKey('catalogTagRevision') || isPositive(tags),
    'schema',
    'Invalid catalogTagRevision',
  );
}

/// Loads the exact bytes of an immutable object; the verifier checks length
/// and SHA-256 again.
typedef ObjectLoader = Future<Uint8List> Function(ArtifactRef ref);

/// One complete, verified V1 generation.
class VerifiedGeneration {
  VerifiedGeneration(this.pointer, this.manifest, this.records, this.objects);

  final ReleasePointer pointer;
  final ReleaseManifest manifest;

  /// collection → id → decoded public row.
  final Map<String, Map<String, Map<String, dynamic>>> records;

  /// sha → verified bytes of every object of the release.
  final Map<String, Uint8List> objects;

  int get releaseSeq => pointer.releaseSeq;
  String get manifestSha => pointer.manifest.sha256;
}

String recordHash(Map row) => jcsDigest(row);

/// `digest = SHA256(JCS([[id, recordHash], ...]))`, IDs in UTF-16 order.
String collectionDigest(Map<String, Map<String, dynamic>> rows) {
  final ids = rows.keys.toList()..sort();
  return jcsDigest([
    for (final id in ids) [id, recordHash(rows[id]!)],
  ]);
}

/// `contentVersion = SHA256(JCS({collections: {name: digest}, catalogTagRevision}))`.
String contentVersionOf(Map<String, String> digests, int? catalogTagRevision) =>
    jcsDigest({
      'collections': digests,
      'catalogTagRevision': catalogTagRevision,
    });

/// Verifies every object of [manifest]: bytes and SHA, codec, partition,
/// unique IDs, counts, collection digests, the lookup (rebuilt and compared
/// byte for byte) and the content version.
Future<VerifiedGeneration> verifyGeneration(
  ReleasePointer pointer,
  ReleaseManifest manifest,
  ObjectLoader load, {
  Map<String, int> bits = kReleaseV1ProfileA,
}) async {
  final objects = <String, Uint8List>{};
  Future<Uint8List> fetch(ArtifactRef ref) async {
    final cached = objects[ref.sha256];
    if (cached != null) {
      requireValid(
        cached.length == ref.bytes,
        'bytes',
        'Artifact byte length mismatch',
      );
      return cached;
    }
    final raw = await load(ref);
    verifyArtifact(raw, ref);
    return objects[ref.sha256] = raw;
  }

  final records = <String, Map<String, Map<String, dynamic>>>{};
  final digests = <String, String>{};
  for (final MapEntry(key: collection, value: spec)
      in manifest.collections.entries) {
    final rows = <String, Map<String, dynamic>>{};
    for (final ref in spec.objects) {
      final packet = parseCanonical(await fetch(ref));
      requireValid(
        packet is Map &&
            packet['collection'] == collection &&
            packet['partition'] == ref.partition,
        'schema',
        'Shard identity mismatch',
      );
      final decoded = decodeShard(packet);
      boundJson(decoded, ReleaseV1Limits.decoded);
      requireValid(
        decoded.length == ref.count,
        'schema',
        'Shard record count mismatch',
      );
      for (final MapEntry(key: id, value: row) in decoded.entries) {
        requireValid(
          !rows.containsKey(id) &&
              partitionOf(id, bits[collection]!) == ref.partition,
          'partition',
          'Duplicate ID or incorrect record partition',
        );
        requirePublicFields(collection, id, row);
        rows[id] = row;
      }
    }
    final digest = collectionDigest(rows);
    requireValid(
      rows.length == spec.count && digest == spec.digest,
      'digest',
      'Collection digest or count mismatch',
    );
    records[collection] = rows;
    digests[collection] = digest;
  }
  final lookup = await fetch(manifest.lookup);
  requireValid(
    _equal(lookup, jcsBytes(makeLookup(records))),
    'lookup',
    'Lookup selector coverage or ID mismatch',
  );
  requireValid(
    contentVersionOf(digests, manifest.catalogTagRevision) ==
        manifest.contentVersion,
    'digest',
    'Content version mismatch',
  );
  requireUnambiguousPeriodKeys(records);
  return VerifiedGeneration(pointer, manifest, records, objects);
}

bool _equal(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Partial read of [names] from a verified manifest: every object by its
/// manifest SHA, plus Codec 1, partitions, counts and collection digests
/// (A1: per-object integrity for partial loading). No lookup/contentVersion.
Future<Map<String, Map<String, Map<String, dynamic>>>> verifyCollections(
  ReleaseManifest manifest,
  List<String> names,
  ObjectLoader load, {
  Map<String, int> bits = kReleaseV1ProfileA,
}) async {
  final records = <String, Map<String, Map<String, dynamic>>>{};
  for (final name in names) {
    final spec = manifest.collections[name];
    if (spec == null) continue;
    final rows = <String, Map<String, dynamic>>{};
    for (final ref in spec.objects) {
      final raw = await load(ref);
      verifyArtifact(raw, ref);
      final packet = parseCanonical(raw);
      requireValid(
        packet is Map &&
            packet['collection'] == name &&
            packet['partition'] == ref.partition,
        'schema',
        'Shard identity mismatch',
      );
      final decoded = decodeShard(packet);
      requireValid(
        decoded.length == ref.count,
        'schema',
        'Shard record count mismatch',
      );
      for (final MapEntry(key: id, value: row) in decoded.entries) {
        requireValid(
          !rows.containsKey(id) &&
              partitionOf(id, bits[name]!) == ref.partition,
          'partition',
          'Duplicate ID or incorrect record partition',
        );
        requirePublicFields(name, id, row);
        rows[id] = row;
      }
    }
    requireValid(
      rows.length == spec.count && collectionDigest(rows) == spec.digest,
      'digest',
      'Collection digest or count mismatch',
    );
    records[name] = rows;
  }
  return records;
}

const _calendarDefinitions = {
  'liturgicalCelebrations',
  'liturgicalDioceseOverrides',
  'liturgicalYearOverrides',
};

/// Top-level public field allowlist of C3 (generated from the pinned
/// schema): no unregistered field and no missing required field. Nested
/// shapes are covered by the digest/SHA chain of the trusted publisher.
void requirePublicFields(String collection, String id, Map row) {
  final allowed = kReleaseV1PublicFields[collection];
  final required = kReleaseV1RequiredFields[collection] ?? const <String>{};
  requireValid(allowed != null, 'schema', 'Unregistered collection');
  final unknown = row.keys.where((key) => !allowed!.contains(key)).toList();
  final missing = required.where((key) => !row.containsKey(key)).toList();
  requireValid(
    unknown.isEmpty && missing.isEmpty,
    'field',
    'Unregistered or missing public fields at $collection/$id: '
        'unknown $unknown, missing $missing',
  );
  // C3 `isDisabledCalendarDefinition`: left out of the projection.
  requireValid(
    row['enabled'] != false || !_calendarDefinitions.contains(collection),
    'field',
    'Disabled definition in a public shard at $collection/$id',
  );
}
