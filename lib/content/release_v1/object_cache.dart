import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';
import 'package:mybrev_flutter/content/hive_batches.dart';

/// Verified immutable V1 artifacts (manifests and objects) by SHA-256, kept
/// for reuse by later releases (unchanged SHA: no download) and for the
/// public prayer catalogue of the active generation. Every read is checked
/// against its SHA again by the caller; a corrupt entry is just a miss.
abstract class ReleaseV1ObjectCache {
  Future<Uint8List?> get(String sha);

  /// Durable before it returns (flushed).
  Future<void> putAll(Map<String, Uint8List> objects);

  /// Removes everything not in [keep].
  Future<void> retain(Set<String> keep);
}

class MemoryReleaseV1ObjectCache implements ReleaseV1ObjectCache {
  final Map<String, Uint8List> objects = {};

  @override
  Future<Uint8List?> get(String sha) async => objects[sha];

  @override
  Future<void> putAll(Map<String, Uint8List> values) async =>
      objects.addAll(values);

  @override
  Future<void> retain(Set<String> keep) async =>
      objects.removeWhere((key, _) => !keep.contains(key));
}

/// A lazy Hive box: the corpus bytes are never all held in memory.
class HiveReleaseV1ObjectCache implements ReleaseV1ObjectCache {
  HiveReleaseV1ObjectCache({this.boxName = defaultBoxName});

  static const defaultBoxName = '${projectPrefix}content_release_v1_objects';
  final String boxName;
  LazyBox? _box;

  Future<LazyBox> _open() async => _box ??= Hive.isBoxOpen(boxName)
      ? Hive.lazyBox(boxName)
      : await Hive.openLazyBox(boxName);

  @override
  Future<Uint8List?> get(String sha) async {
    final value = await (await _open()).get(sha);
    if (value is Uint8List) return value;
    if (value is List<int>) return Uint8List.fromList(value);
    return null;
  }

  @override
  Future<void> putAll(Map<String, Uint8List> objects) async {
    if (objects.isEmpty) return;
    final box = await _open();
    await putContentBatches(box, objects);
    await box.flush();
  }

  @override
  Future<void> retain(Set<String> keep) async {
    final box = await _open();
    final drop = [
      for (final key in box.keys)
        if (!keep.contains(key)) key,
    ];
    if (drop.isEmpty) return;
    await box.deleteAll(drop);
    await box.compact();
    await box.flush();
  }
}

/// Objects shipped inside the app from one published, verified release
/// (`assets/content_release_v1/objects/<sha>.json`). Used only when the
/// manifest names the same SHA and the bytes hash to it: never inferred
/// from the legacy bundle. No seed ships until the owner approves one.
abstract class ReleaseV1Seed {
  Future<Uint8List?> get(String sha);
}

class AssetReleaseV1Seed implements ReleaseV1Seed {
  AssetReleaseV1Seed([AssetBundle? bundle]) : _bundle = bundle;
  final AssetBundle? _bundle;

  @override
  Future<Uint8List?> get(String sha) async {
    try {
      final data = await (_bundle ?? rootBundle).load(
        'assets/content_release_v1/objects/$sha.json',
      );
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {
      return null;
    }
  }
}
