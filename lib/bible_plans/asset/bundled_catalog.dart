import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';

/// Digest of the exact catalog bytes approved for this build. Changing the
/// asset without updating it (or the reverse) disables the bundled catalog.
const bundledBiblePlanCatalogSha256 =
    'e3a4bbeeaf9496ebc3e695b1207bf90fa24e2ebb02f4d680f144b51a701701dd';

/// Edition the catalog was validated on.
const bundledBiblePlanCorpusSha256 = biblePlanOriginalCorpusSha256;

/// Every edition a started plan may be pinned to. When 02C adds a revised
/// corpus, its index is added here and the previous one stays.
const _corpusAssets = {
  biblePlanOriginalCorpusSha256: 'assets/bible_plans/corpus-a78e56f9.json.gz',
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

  Future<Uint8List> _read(String asset) async {
    final data = await _bundle.load(asset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

Uint8List _gunzip(Uint8List bytes) =>
    Uint8List.fromList(GZipDecoder().decodeBytes(bytes, verify: true));
