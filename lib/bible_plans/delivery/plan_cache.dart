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
    final prefix = 'v2:${corpus.corpusSha256}:';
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
