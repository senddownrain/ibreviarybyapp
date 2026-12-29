import 'dart:async';
import 'dart:typed_data';

import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';

import 'plan_cache.dart';
import 'plan_pointer.dart';
import 'plan_transport.dart';

/// Published Bible plans on the device (BIBLE-04N): checked completely before
/// they replace anything. The plans packed with the app stay the fallback, and
/// started plans keep their own snapshots, so nothing here touches progress.
final class BiblePlanDelivery {
  BiblePlanDelivery({
    required this.transport,
    required this.cache,
    required this.corpus,
    required this.bundled,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const checkInterval = Duration(hours: 1);
  static const _firstRetry = Duration(minutes: 1);

  final BiblePlanTransport transport;
  final BiblePlanCache cache;

  /// Index of an edition this app has, or null.
  final Future<BiblePlanCorpusIndex?> Function(String corpusSha256) corpus;
  final Future<BiblePlanCatalog> Function() bundled;
  final DateTime Function() _now;

  Future<bool>? _running;
  DateTime? _nextCheck;
  Duration _retry = _firstRetry;
  bool _closed = false;

  /// The newest whole catalog on the device, or null for the packed one.
  Future<BiblePlanCatalog?> saved() async {
    try {
      final state = await cache.state();
      if (state == null) return null;
      return await _slot(state.slot, state.pointer) ??
          await _slot(1 - state.slot, state.previous);
    } catch (_) {
      return null; // Unreadable storage never hides the packed plans.
    }
  }

  /// One small request when a check is due. True when a new catalog is in use.
  /// A failure keeps the current catalog and only delays the next attempt.
  Future<bool> updateIfDue() async {
    final next = _nextCheck;
    if (_running == null && next != null && _now().isBefore(next)) return false;
    try {
      final changed = await update();
      _retry = _firstRetry;
      _nextCheck = _now().add(checkInterval);
      return changed;
    } catch (_) {
      _nextCheck = _now().add(_retry);
      final doubled = _retry * 2;
      _retry = doubled < checkInterval ? doubled : checkInterval;
      return false;
    }
  }

  /// Concurrent callers share one update. Throws [ReleaseV1Error].
  Future<bool> update() =>
      _running ??= _update().whenComplete(() => _running = null);

  /// Nothing that is still downloading is activated afterwards.
  void close() => _closed = true;

  Future<bool> _update() async {
    final pointer = BiblePlanPointer.parse(await transport.pointer());
    final state = await cache.state();
    final current = _pointer(state?.pointer);
    var repair = false;
    if (current != null) {
      if (pointer.releaseSeq < current.releaseSeq) return false;
      if (pointer.releaseSeq == current.releaseSeq) {
        requireValid(
          _same(pointer.bytes, current.bytes),
          'conflict',
          'One plan release has two pointers',
        );
        if (await _slot(state!.slot, state.pointer) != null) return false;
        repair = true;
      }
    }
    final index = await corpus(pointer.corpusSha256);
    if (index == null) {
      throw const ReleaseV1Error('incompatible', 'Unknown Bible edition');
    }
    final bytes = await transport.object(pointer.objectPath, pointer.length);
    final catalog = await _validate(bytes, pointer, index);
    await _checkRevisions(catalog, [await bundled(), ?await saved()]);
    _stop();

    final slot = state == null
        ? 0
        : repair
        ? state.slot
        : 1 - state.slot;
    await cache.write(slot, catalog.canonicalBytes);
    final written = await cache.catalog(slot);
    requireValid(
      written != null && _same(written, catalog.canonicalBytes),
      'bytes',
      'The plan catalog was not saved',
    );
    _stop();
    await cache.activate((
      slot: slot,
      pointer: pointer.bytes,
      previous: repair ? state!.previous : state?.pointer,
    ));
    return true;
  }

  void _stop() {
    if (_closed) throw const ReleaseV1Error('transport', 'Cancelled');
  }

  /// An unreadable record is an empty cache, not a failed update.
  static BiblePlanPointer? _pointer(Uint8List? bytes) {
    if (bytes == null) return null;
    try {
      return BiblePlanPointer.parse(bytes);
    } on ReleaseV1Error {
      return null;
    }
  }

  Future<BiblePlanCatalog?> _slot(int slot, Uint8List? pointerBytes) async {
    final pointer = _pointer(pointerBytes);
    if (pointer == null) return null;
    final bytes = await cache.catalog(slot);
    final index = await corpus(pointer.corpusSha256);
    if (bytes == null || index == null) return null;
    try {
      return await _validate(bytes, pointer, index);
    } on ReleaseV1Error {
      return null;
    }
  }

  static Future<BiblePlanCatalog> _validate(
    Uint8List bytes,
    BiblePlanPointer pointer,
    BiblePlanCorpusIndex index,
  ) async {
    requireValid(
      bytes.length == pointer.length,
      'bytes',
      'Unexpected plan catalog size',
    );
    requireValid(
      sha256Hex(bytes) == pointer.sha256,
      'sha',
      'The plan catalog does not match its hash',
    );
    final result = await loadBiblePlanCatalog(
      bytes,
      corpus: index,
      expectedCorpusSha256: pointer.corpusSha256,
      source: pointer.allowEmpty
          ? BiblePlanCatalogSource.approvedArchive
          : BiblePlanCatalogSource.published,
    );
    final catalog = result.catalog;
    if (catalog == null) {
      throw const ReleaseV1Error('schema', 'The plan catalog is not valid');
    }
    return catalog;
  }

  /// One revision of a plan never has two texts. A lower revision is allowed:
  /// that is how an approved earlier version is restored.
  static Future<void> _checkRevisions(
    BiblePlanCatalog next,
    List<BiblePlanCatalog> known,
  ) async {
    for (final catalog in known) {
      for (final plan in next.plans) {
        final before = catalog.plansById[plan.plan.id];
        requireValid(
          before == null ||
              before.plan.revision != plan.plan.revision ||
              before.planSha256 == plan.planSha256,
          'conflict',
          'A published plan changed without a new revision',
        );
      }
    }
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
