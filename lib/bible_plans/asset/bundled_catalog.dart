import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';

import 'legacy_dev.dart';

/// Digest of the exact catalog bytes approved for this build. Changing the
/// asset without updating it (or the reverse) disables the bundled catalog.
const bundledBiblePlanCatalogSha256 =
    '936a71efa56776902071a99be0a5225d4299388cb4ac7988fd761072f4167297';

/// Edition the catalog was validated on.
const bundledBiblePlanCorpusSha256 = biblePlanCorpusSha256;

/// Every edition a started plan may be pinned to. Once plans are released, a
/// later edition is added here and this one stays.
const _corpusAssets = {
  biblePlanCorpusSha256: 'assets/bible_plans/corpus-bedd0b35.json.gz',
};

/// The plans packed with the app: no network and no Bible texts are opened.
/// Load it from the plans screens, not at app start.
class BundledBiblePlans {
  BundledBiblePlans({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  final _indexes = <String, Future<BiblePlanCorpusIndex>>{};
  Future<BiblePlanCatalog>? _catalog;

  /// Index of a known edition, or null. Matches the resolver of the store.
  Future<BiblePlanCorpusIndex?> corpus(String corpusSha256) async {
    final asset = _corpusAssets[corpusSha256];
    if (asset == null) return null;
    return _retryable(
      () => _indexes[corpusSha256] ??= _loadIndex(asset, corpusSha256),
      () => _indexes.remove(corpusSha256),
    );
  }

  Future<BiblePlanCatalog> catalog() =>
      _retryable(() => _catalog ??= _loadCatalog(), () => _catalog = null);

  static Future<T> _retryable<T>(
    Future<T> Function() load,
    void Function() forget,
  ) async {
    try {
      return await load();
    } catch (_) {
      forget();
      rethrow;
    }
  }

  Future<BiblePlanCorpusIndex> _loadIndex(String asset, String digest) async {
    final bytes = await compute(
      _gunzip,
      await _read(asset),
      debugLabel: 'bible-plan-index-gzip',
    );
    return loadBiblePlanCorpusIndex(bytes, expectedCorpusSha256: digest);
  }

  Future<BiblePlanCatalog> _loadCatalog() async {
    final index = await corpus(bundledBiblePlanCorpusSha256);
    final result = await loadBiblePlanCatalog(
      await _read('assets/bible_plans/catalog.json'),
      corpus: index!,
      expectedCorpusSha256: bundledBiblePlanCorpusSha256,
    );
    final catalog = result.catalog;
    if (catalog == null || catalog.sha256 != bundledBiblePlanCatalogSha256) {
      throw const FormatException('Bundled Bible plans failed validation');
    }
    return catalog;
  }

  /// DEV previews are local. Published revisions keep priority by ID.
  Future<BiblePlanCatalog> withLegacyDrafts(
    BiblePlanCatalog current, {
    BiblePackageStore Function(BiblePlanCorpusIndex)? cache,
  }) async {
    final edition = await corpus(current.corpusSha256);
    if (edition == null) return current;
    Future<Uint8List?> read(String sha, int limit) async =>
        utf8.encode(legacyObjects[sha]!);
    final index = await BiblePackageIndex.open(legacyRoot, read, edition);
    final store = cache?.call(edition);
    final additions = <ValidatedBiblePlan>[];
    for (final id in index.entries.keys) {
      if (!current.plansById.containsKey(id)) {
        try {
          additions.add(
            await (store?.install(index, id, read) ?? index.load(id, read)),
          );
        } catch (_) {
          final prior = await store?.saved(id);
          if (prior != null) {
            additions.add(prior);
          } else {
            additions.add(await index.load(id, read));
          }
        }
      }
    }
    return current.withPackages(additions);
  }

  Future<Uint8List> _read(String asset) async {
    final data = await _bundle.load(asset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

Uint8List _gunzip(Uint8List bytes) =>
    Uint8List.fromList(GZipDecoder().decodeBytes(bytes, verify: true));
