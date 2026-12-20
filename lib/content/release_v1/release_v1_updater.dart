import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/content/release_v1/object_cache.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';
import 'package:mybrev_flutter/content/release_v1/verifier.dart';
import 'package:mybrev_flutter/services/priest_access_policy.dart';

/// What one V1 update run found.
enum ReleaseV1Status {
  /// The active generation is the published one.
  current,

  /// A newer generation was verified and activated.
  installed,

  /// The pointer names an older release than the active one: ignored.
  stale,

  /// The release needs a newer reader: it comes with the next app release.
  appReleaseRequired,
}

class ReleaseV1Result {
  const ReleaseV1Result(this.status, {this.releaseSeq, this.downloaded = 0});
  final ReleaseV1Status status;
  final int? releaseSeq;

  /// Objects requested from the network in this run (reuse diagnostics).
  final int downloaded;
}

/// The public prayer catalogue of one verified generation: IDs, categories,
/// texts and tag assignments together, and its tag revision.
class ReleaseV1PrayerCatalog {
  const ReleaseV1PrayerCatalog({
    required this.releaseSeq,
    required this.manifestSha,
    required this.prayers,
    required this.categories,
    required this.tagRevision,
  });

  final int releaseSeq;
  final String manifestSha;
  final Map<String, Map<String, dynamic>> prayers;
  final Map<String, Map<String, dynamic>> categories;

  /// `catalogTagRevision` of the manifest (0 when the release has none).
  final int tagRevision;
}

/// Content Release V1 for the thirteen public collections.
///
/// ```text
/// current.json (no-cache)          seq < active → stale, same seq/SHA → current,
///                                  same seq/other SHA → conflict (rejected)
/// releases/<seq>-<sha>.json        bytes + SHA, schema, requires → else app release
/// objects/<sha>.json               cache / seed / network, bytes + SHA, Codec 1,
///                                  partitions, counts, digests, lookup, contentVersion
/// public prayers                   no protected record may enter the public cache
/// ContentStore.commit              B9 staging → READY (+ generation marker) →
///                                  overlays → one synchronous switch
/// ```
///
/// Any failure keeps the previous complete generation (or the bundle); there
/// is no Firestore fallback in this path.
class ContentReleaseV1Updater {
  ContentReleaseV1Updater({
    required ReleaseV1Transport transport,
    ContentStore? store,
    ReleaseV1ObjectCache? cache,
    ReleaseV1Seed? seed,
    this.collections = kReleaseV1Collections,
    Map<String, int>? bits,
  }) : _transport = transport,
       _store = store ?? ContentStore.instance,
       _cache = cache ?? HiveReleaseV1ObjectCache(),
       _seed = seed,
       bits = bits ?? kReleaseV1ProfileA;

  final ReleaseV1Transport _transport;
  final ContentStore _store;
  final ReleaseV1ObjectCache _cache;
  final ReleaseV1Seed? _seed;

  /// The collection inventory every manifest must have (the full V1 list;
  /// tests with the reduced A1 fixture pass theirs).
  final List<String> collections;
  final Map<String, int> bits;

  Future<ReleaseV1Result>? _running;

  /// One run at a time; concurrent callers share it.
  Future<ReleaseV1Result> update() =>
      _running ??= _update().whenComplete(() => _running = null);

  Future<ReleaseV1Result> _update() async {
    final current = await _transport.fetch(
      'current.json',
      maxBytes: ReleaseV1Limits.pointer,
      revalidate: true,
    );
    final ReleasePointer pointer;
    try {
      pointer = readPointer(current);
    } on ReleaseV1Incompatible {
      // A future pointer: nothing else of it is read or requested.
      return const ReleaseV1Result(ReleaseV1Status.appReleaseRequired);
    }
    final active = _store.activeGeneration;
    if (active != null) {
      final seq = (active['releaseSeq'] as num?)?.toInt() ?? 0;
      if (pointer.releaseSeq < seq) {
        return ReleaseV1Result(ReleaseV1Status.stale, releaseSeq: seq);
      }
      if (pointer.releaseSeq == seq) {
        if (active['manifestSha'] != pointer.manifest.sha256) {
          throw ReleaseV1Error(
            'conflict',
            'Release $seq was published again with different bytes',
          );
        }
        if (active['bundleContentVersion'] == _store.bundleContentVersion) {
          return ReleaseV1Result(ReleaseV1Status.current, releaseSeq: seq);
        }
        // A new app bundle since the install: bring the effective content
        // back to the same verified generation (objects come from cache).
      }
    }
    final ReleaseManifest manifest;
    try {
      manifest = await _manifest(
        await _load(pointer.manifest, pointer.manifestPath, true),
        pointer,
      );
    } on ReleaseV1Incompatible {
      return ReleaseV1Result(
        ReleaseV1Status.appReleaseRequired,
        releaseSeq: pointer.releaseSeq,
      );
    }
    // The verified manifest bounds total bytes. Only wire data crosses
    // isolates. Transport, cache and Hive stay on their owning isolate.
    final objects = <String, Uint8List>{};
    var downloaded = 0;
    for (final ref in manifest.objects) {
      if (objects.containsKey(ref.sha256)) continue;
      final local = await _local(ref);
      if (local == null) downloaded++;
      final bytes =
          local ??
          await _transport.fetch(objectPath(ref.sha256), maxBytes: ref.bytes);
      if (bytes.length != ref.bytes) {
        throw const ReleaseV1Error('bytes', 'Artifact byte length mismatch');
      }
      objects[ref.sha256] = bytes;
    }
    final generation = await compute(_verify, (
      pointer,
      manifest,
      objects,
      bits,
    ), debugLabel: 'V1 verify');
    await _activate(generation);
    return ReleaseV1Result(
      ReleaseV1Status.installed,
      releaseSeq: pointer.releaseSeq,
      downloaded: downloaded,
    );
  }

  Future<ReleaseManifest> _manifest(Uint8List raw, ReleasePointer pointer) =>
      compute(_parseManifest, (
        raw,
        pointer,
        collections,
        bits,
      ), debugLabel: 'V1 manifest');

  static ReleaseManifest _parseManifest(
    (Uint8List, ReleasePointer, List<String>, Map<String, int>) input,
  ) => readManifest(
    input.$1,
    input.$2,
    expectedCollections: input.$3,
    bits: input.$4,
  );

  static Future<VerifiedGeneration> _verify(
    (ReleasePointer, ReleaseManifest, Map<String, Uint8List>, Map<String, int>)
    input,
  ) async {
    final (pointer, manifest, objects, bits) = input;
    final generation = await verifyGeneration(
      pointer,
      manifest,
      (ref) async => objects[ref.sha256]!,
      bits: bits,
    );
    _requirePublic(generation.records);
    return generation;
  }

  /// Cache, then seed, verified by length and SHA; null when neither has
  /// the exact bytes.
  Future<Uint8List?> _local(ArtifactRef ref) async {
    for (final source in [_cache.get, ?_seed?.get]) {
      final bytes = await source(ref.sha256);
      if (bytes != null &&
          bytes.length == ref.bytes &&
          await compute(sha256Hex, bytes, debugLabel: 'V1 cache SHA') ==
              ref.sha256) {
        return bytes;
      }
    }
    return null;
  }

  Future<Uint8List> _load(ArtifactRef ref, String path, bool manifest) async =>
      await _local(ref) ??
      await _transport.fetch(
        path,
        maxBytes: manifest ? ReleaseV1Limits.manifest : ReleaseV1Limits.object,
      );

  /// Defence in depth: the CDN projection excludes protected content; a
  /// release that still carries some is rejected as a whole.
  static void _requirePublic(
    Map<String, Map<String, Map<String, dynamic>>> records,
  ) {
    final categories = records['prayerCategories'] ?? const {};
    final policy = PriestAccessPolicy(categories);
    if (categories.keys.any(policy.categoryRestricted) ||
        (records['prayers'] ?? const {}).entries.any(
          (entry) => policy.prayerRestricted(entry.value, id: entry.key),
        )) {
      throw const ReleaseV1Error(
        'protected',
        'Protected content cannot enter the public cache',
      );
    }
  }

  Future<void> _activate(VerifiedGeneration generation) async {
    final manifest = generation.manifest;
    final names = generation.records.keys.toList();
    // Baselines first; the prayer guard (B9 sanitizer) runs and must pass.
    await _store.ensureLoaded(names);
    final published = DateTime.parse(
      manifest.publishedAt,
    ).millisecondsSinceEpoch;
    // Newer than the bundle the device has: the verified generation wins
    // over it until an app release ships a newer bundle (then re-checked).
    final version = published > _store.bundleContentVersion
        ? published
        : _store.bundleContentVersion + 1;
    final revision = _store.revision.value;
    final ops = <String, Map<String, Map<String, dynamic>?>>{};
    for (final name in names) {
      final planned = await _store
          .collection(name)
          .planReplacementInBackground(generation.records[name]!, version);
      if (planned.isNotEmpty) ops[name] = planned;
    }
    final previous = _store.activeGeneration;
    final keep = <String>{generation.manifestSha, ...generation.objects.keys};
    // The objects must be durable before the marker can name them.
    await _cache.putAll({
      generation.manifestSha: manifest.bytes,
      ...generation.objects,
    });
    await _store.commit(
      ops,
      version,
      expectedRevision: revision,
      generation: {
        'schema': 1,
        'releaseSeq': generation.releaseSeq,
        'manifestSha': generation.manifestSha,
        'contentVersion': manifest.contentVersion,
        'publishedAt': manifest.publishedAt,
        'catalogTagRevision': manifest.catalogTagRevision,
        'bundleContentVersion': _store.bundleContentVersion,
        'objects': keep.toList()..sort(),
      },
    );
    if (ops['prayers']?.values.any((entry) => entry?['x'] == true) ?? false) {
      await _store.collection('prayers').compactOverlay();
    }
    // Keep this and the previous generation; drop older objects.
    await _cache.retain({
      ...keep,
      ...((previous?['objects'] as List?)?.cast<String>() ?? const []),
    });
    debugPrint(
      '[ContentReleaseV1] activated ${generation.releaseSeq} '
      '(${ops.values.fold(0, (n, e) => n + e.length)} overlay ops)',
    );
  }

  /// The public prayer catalogue of the published generation: runs
  /// [update] (one small pointer request when nothing changed), then reads
  /// prayers and categories of the active generation from its verified
  /// objects. Throws when the pointer cannot be confirmed (offline).
  Future<ReleaseV1PrayerCatalog> prayerCatalog() async {
    final result = await update();
    if (result.status == ReleaseV1Status.appReleaseRequired) {
      throw const ReleaseV1Incompatible('Release requires a newer reader');
    }
    final active = _store.activeGeneration;
    if (active == null) {
      throw const ReleaseV1Error('schema', 'No active V1 generation');
    }
    final seq = (active['releaseSeq'] as num).toInt();
    final sha = active['manifestSha'] as String;
    final raw = await _cache.get(sha);
    if (raw == null) {
      throw const ReleaseV1Error('schema', 'Active manifest is not cached');
    }
    final pointer = ReleasePointer(
      seq,
      ArtifactRef(sha, raw.length),
      Uint8List(0),
    );
    final manifest = await _manifest(raw, pointer);
    final records = await verifyCollections(
      manifest,
      const ['prayers', 'prayerCategories'],
      (ref) async =>
          await _local(ref) ??
          (throw const ReleaseV1Error('schema', 'Active object missing')),
      bits: bits,
    );
    _requirePublic(records);
    return ReleaseV1PrayerCatalog(
      releaseSeq: seq,
      manifestSha: sha,
      prayers: records['prayers'] ?? const {},
      categories: records['prayerCategories'] ?? const {},
      tagRevision: manifest.catalogTagRevision ?? 0,
    );
  }
}
