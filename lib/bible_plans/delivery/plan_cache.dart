import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';

/// Which slot is in use. [previous] is the pointer of the other slot.
typedef BiblePlanCacheState = ({
  int slot,
  Uint8List pointer,
  Uint8List? previous,
});

/// Two catalog slots and one state record. Only [activate] changes what
/// readers get, so an interrupted write leaves the old catalog in use.
abstract interface class BiblePlanCache {
  Future<BiblePlanCacheState?> state();
  Future<Uint8List?> catalog(int slot);

  /// Durable before it returns.
  Future<void> write(int slot, Uint8List catalog);
  Future<void> activate(BiblePlanCacheState state);
}

/// A lazy box: every read comes from the disk, which is what the check after
/// a write relies on. It holds public catalogs only, no personal records.
final class HiveBiblePlanCache implements BiblePlanCache {
  static const boxName = '${projectPrefix}bible_plans_delivery_v1';

  BiblePackageStore? _packages;
  BiblePackageStore packages(BiblePlanCorpusIndex corpus) {
    final existing = _packages;
    if (existing != null &&
        existing.corpus.corpusSha256 == corpus.corpusSha256) {
      return existing;
    }
    final prefix = 'v2:remote:${corpus.corpusSha256}:';
    return _packages = BiblePackageStore(
      (key, limit) async {
        final value = await (await _box).get('v2:blob:$key');
        if (value is! List<int> || value.length > limit) return null;
        return Uint8List.fromList(value);
      },
      (key, bytes) async {
        final box = await _box;
        await box.put('v2:blob:$key', bytes);
        await box.flush();
      },
      (id) async {
        final state = await (await _box).get('$prefix$id');
        return state is List ? state.whereType<String>().take(2).toList() : [];
      },
      (id, roots) async {
        final box = await _box;
        await box.put('$prefix$id', roots);
        await box.flush();
      },
      corpus,
    );
  }

  Future<void> acceptIndex(int seq, String root) async {
    final box = await _box;
    final state = await box.get('v2-index');
    if (state != null &&
        (state is! Map ||
            state['seq'] is! int ||
            seq < state['seq'] ||
            (seq == state['seq'] && root != state['root']))) {
      throw const FormatException('Stale plan index');
    }
    await box.put('v2-index', {'seq': seq, 'root': root});
    await box.flush();
  }

  Future<BiblePlanCatalog> installed(
    BiblePlanCatalog base,
    BiblePlanCorpusIndex corpus,
  ) async {
    final box = await _box;
    final store = packages(corpus);
    final prefix = 'v2:remote:${corpus.corpusSha256}:';
    final additions = <ValidatedBiblePlan>[];
    for (final key
        in box.keys
            .whereType<String>()
            .where((s) => s.startsWith(prefix))
            .toList()) {
      final id = key.substring(prefix.length);
      final plan = await store.saved(id);
      if (plan != null &&
          (base.plansById[id]?.plan.revision ?? 0) < plan.plan.revision) {
        additions.add(plan);
      }
    }
    return base.withPackages(additions);
  }

  // This public cache contains no run snapshots, notes or reminders.
  // Keep both generations and abandon cleanup if any manifest is unreadable.
  Future<void> clean(BiblePlanCorpusIndex corpus) {
    final store = packages(corpus);
    return store.maintenance(() async {
      final box = await _box;
      final keys = box.keys.whereType<String>().toList();
      final keep = <String>{};
      for (final key in keys.where(
        (s) => s.startsWith('v2:') && !s.startsWith('v2:blob:'),
      )) {
        if (!key.startsWith('v2:remote:${corpus.corpusSha256}:')) return;
        final roots = await box.get(key);
        if (roots is! List || roots.isEmpty || roots.length > 2) return;
        for (final root in roots.cast<String>()) {
          final manifest = await readPlanPackage(root, store.read, corpus);
          keep.add(root);
          keep.addAll(manifest.objects.keys);
        }
      }
      await box.deleteAll(
        keys
            .where(
              (s) => s.startsWith('v2:blob:') && !keep.contains(s.substring(8)),
            )
            .toList(),
      );
      await box.flush();
    });
  }

  Future<LazyBox>? _opening;
  Future<LazyBox> get _box async {
    try {
      return await (_opening ??= Hive.openLazyBox(boxName));
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  static Uint8List? _bytes(Object? value) =>
      value is List<int> ? Uint8List.fromList(value) : null;

  @override
  Future<BiblePlanCacheState?> state() async {
    final value = await (await _box).get('state');
    if (value is! Map) return null;
    final slot = value['slot'];
    final pointer = _bytes(value['pointer']);
    if ((slot != 0 && slot != 1) || pointer == null) return null;
    return (
      slot: slot as int,
      pointer: pointer,
      previous: _bytes(value['previous']),
    );
  }

  @override
  Future<Uint8List?> catalog(int slot) async =>
      _bytes(await (await _box).get('slot-$slot'));

  @override
  Future<void> write(int slot, Uint8List catalog) async {
    final box = await _box;
    await box.put('slot-$slot', catalog);
    await box.flush();
  }

  @override
  Future<void> activate(BiblePlanCacheState state) async {
    final box = await _box;
    await box.put('state', {
      'slot': state.slot,
      'pointer': state.pointer,
      'previous': state.previous,
    });
    await box.flush();
  }
}
