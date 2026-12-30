import 'package:mybrev_flutter/services/mobile_environment.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/hive_batches.dart';
import 'package:mybrev_flutter/services/storage_recovery.dart';

/// The app's canonical content: the bundle shipped inside the package plus
/// a small Hive layer of documents updated after that bundle.
///
/// ```text
/// bundled baseline (assets/content, read-only)
///   + update overlay (Hive `content_<collection>`: newer documents, deletions)
///   = effective collection
/// ```
///
/// Reads are synchronous once a collection is loaded. Hive never holds the
/// whole corpus: only what changed since the app was built.
///
/// An update of several collections becomes active all at once (see
/// [commit]): readers see either the previous or the new content, never a
/// mix, also after a crash at any point.
class ContentStore {
  ContentStore._();

  static final ContentStore instance = ContentStore._();

  final Map<String, ContentCollection> _collections = {
    for (final name in kContentCollections) name: ContentCollection._(name),
  };
  final Map<String, Future<void>> _loading = {};
  final Map<String, _LoadGuard> _guards = {};
  AssetBundle? _bundle;
  bool _bundleEnabled = true;
  void Function(Object error)? _onVolatile;
  final Set<String> _volatileBoxes = {};

  /// A READY generation that cannot be finished is waiting in staging.
  bool _deferred = false;

  /// Bundle manifest (`assets/content/manifest.json`), once read.
  Map<String, dynamic>? bundleManifest;

  /// Bumped after any change of the effective content (update applied,
  /// overlay written). UI providers rebuild on it.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Staged generation: every overlay write of one update, then [_readyKey].
  static const stagingBoxName = '${projectPrefix}content_staging';
  static const _readyKey = '__ready__';

  /// Staged metadata of a Content Release V1 generation (see [commit]).
  static const _generationKey = '__generation__';

  /// The active V1 generation marker: written by the replay of the same
  /// READY generation as its overlays, switched on in the same step.
  static const generationBoxName = '${projectPrefix}content_generation';
  static const _activeGenerationKey = 'contentReleaseV1';
  Box? _generationBox;
  Map<String, dynamic>? _activeGeneration;

  /// The Content Release V1 generation the effective content was last
  /// brought to (null: none installed, or unknown in this session).
  Map<String, dynamic>? get activeGeneration => _activeGeneration;

  /// The app runs the explicit Content Release V1 delivery mode (default
  /// off: legacy). Set once at start from the migration flag.
  bool releaseV1Mode = false;
  static const _publicPrayerCollections = ['prayers', 'prayerCategories'];

  ContentCollection collection(String name) =>
      _collections[name] ?? (throw ArgumentError('Unknown collection $name'));

  /// Time of the bundled content (ms), 0 before the manifest is read.
  int get bundleContentVersion =>
      (bundleManifest?['contentVersion'] as num?)?.toInt() ?? 0;

  /// Opens the overlay boxes. [bundle] false: collections start empty and
  /// ready (tests seed them through the overlay API). An overlay box that
  /// cannot be opened is left on disk untouched and replaced by an empty
  /// in-memory one for this session (the bundled text is shown);
  /// [onVolatile] reports it.
  Future<void> open({
    AssetBundle? bundle,
    bool loadBundle = true,
    void Function(Object error)? onVolatile,
  }) async {
    _bundle = bundle;
    bundleManifest = null;
    _bundleEnabled = loadBundle;
    _onVolatile = onVolatile;
    _loading.clear();
    _guards.clear();
    _volatileBoxes.clear();
    _deferred = false;
    final staging = await _stagingBox();
    final journalAvailable = !_volatileBoxes.contains(stagingBoxName);
    _generationBox = await _openBox(generationBoxName);
    _activeGeneration =
        journalAvailable && !_volatileBoxes.contains(generationBoxName)
        ? _readGeneration(_generationBox!.get(_activeGenerationKey))
        : null;
    for (final item in _collections.values) {
      await item._open(_openBox, useOverlay: journalAvailable);
    }
    if (journalAvailable) await _recover(staging);
    if (!loadBundle) {
      for (final item in _collections.values) {
        item._setBaseline(const {}, const {}, 0);
      }
    }
  }

  static Map<String, dynamic>? _readGeneration(Object? raw) =>
      raw is Map ? Map<String, dynamic>.from(raw) : null;

  bool isLoaded(String name) => collection(name).isLoaded;

  bool areLoaded(Iterable<String> names) => names.every(isLoaded);

  /// Both overlays and the journal are needed to rule out an unseen removal
  /// or access change. A deferred prayer update also leaves that uncertain.
  bool get publicPrayerCacheAvailable =>
      !_volatileBoxes.contains(stagingBoxName) &&
      _publicPrayerCollections.every((name) {
        final item = collection(name);
        return !_volatileBoxes.contains(item.overlayBoxName) &&
            item._pending.isEmpty;
      });

  Future<Box> _openBox(String name) => openBoxOrVolatile(
    name,
    onVolatile: (error) {
      _volatileBoxes.add(name);
      _onVolatile?.call(error);
    },
  );

  /// Loads the bundled baseline of [names] (each once; decoding runs in an
  /// isolate). Completes immediately for loaded collections. A guarded
  /// collection (see [guardCollections]) completes only after its guard.
  Future<void> ensureLoaded(Iterable<String> names) {
    final prayerCacheAvailable = publicPrayerCacheAvailable;
    return Future.wait([
      for (final name in names)
        if (!prayerCacheAvailable && _publicPrayerCollections.contains(name))
          Future<void>.error(StateError('Public prayer cache is unavailable'))
        else if (_guards[name] case final guard?)
          guard.run(this)
        else
          _ensure(name),
    ]);
  }

  /// Reads the bundle manifest alone (a few KB), without any collection.
  Future<void> ensureManifest() async {
    if (!_bundleEnabled || bundleManifest != null) return;
    await _readManifest(_bundle ?? rootBundle);
  }

  Future<void> _readManifest(AssetBundle bundle) async {
    bundleManifest ??=
        jsonDecode(await bundle.loadString('$kContentAssetDir/manifest.json'))
            as Map<String, dynamic>;
  }

  /// [names] are loaded together and [prepare] runs once after their
  /// baselines, before any [ensureLoaded] of one of them completes: readers
  /// never see them unprepared. Concurrent requests share one run; a failed
  /// run is retried by the next request. Cleared by [open].
  void guardCollections(
    Iterable<String> names,
    Future<void> Function() prepare,
  ) {
    final guard = _LoadGuard(names.toList(growable: false), prepare);
    for (final name in guard.names) {
      _guards[name] = guard;
    }
  }

  Future<void> _ensure(String name) {
    // The baseline can be in memory while its stale overlay is still being
    // removed. Consumers must wait for both before reading the collection.
    if (_loading[name] case final pending?) return pending;
    final item = collection(name);
    if (item.isLoaded) return Future.value();
    late final Future<void> request;
    request = _load(item).whenComplete(() {
      if (identical(_loading[name], request)) _loading.remove(name);
    });
    return _loading[name] = request;
  }

  Future<void> _load(ContentCollection item) async {
    if (!_bundleEnabled) return;
    final bundle = _bundle ?? rootBundle;
    await _readManifest(bundle);
    final watch = Stopwatch()..start();
    final data = await bundle.load('$kContentAssetDir/${item.name}.json.gz');
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final decoded = await compute(decodeContentCollection, bytes);
    item._setBaseline(decoded.docs, decoded.hashes, decoded.contentVersion);
    await item._reconcileWithBaseline();
    if (kDebugMode) {
      debugPrint(
        '[ContentStore] ${item.name}: ${decoded.docs.length} docs '
        'in ${watch.elapsedMilliseconds} ms',
      );
    }
    revision.value++;
  }

  /// An old cache may have a later download timestamp but an older calendar
  /// revision. Select the bundled calendar as one unit, never mix its layers.
  bool get calendarUsesBaseline {
    final meta = collection('liturgicalCalendarMeta');
    final baseline = meta.baselineDocument('current');
    if (baseline == null || !areLoaded(kOrdoCalendarCollections)) return false;
    // An active V1 generation replaced the calendar as one unit (its order
    // is the releaseSeq, a compensation may restore an older revision).
    if (releaseV1Mode && _activeGeneration != null) return false;
    final effective = meta.get('current');
    if (effective is! Map || effective['schemaVersion'] != 1) return true;
    final baseRevision = (baseline['revision'] as num?)?.toInt() ?? 0;
    final revision = (effective['revision'] as num?)?.toInt() ?? 0;
    if (revision < baseRevision) return true;
    // One revision identifies one set of definitions. A different set under
    // the same revision is an unfinished/stale publication, not an update.
    return revision == baseRevision &&
        kOrdoCalendarCollections.skip(1).any((name) {
          final item = collection(name);
          return item.digest() != contentDigest(item._baselineHashes);
        });
  }

  int get calendarRevision {
    final meta = collection('liturgicalCalendarMeta');
    final raw = calendarUsesBaseline
        ? meta.baselineDocument('current')
        : meta.get('current');
    return raw is Map ? (raw['revision'] as num?)?.toInt() ?? 0 : 0;
  }

  /// Older legacy downloads cannot replace bundled Ordo notes. Release V1
  /// selects the whole generation by release sequence, including rollbacks.
  bool get ordoNotesUseBaseline {
    if (releaseV1Mode && _activeGeneration != null) return false;
    final meta = collection('liturgicalCalendarMeta');
    final bundled = meta.baselineDocument('current');
    if (bundled == null) return false;
    final current = meta.get('current');
    if (calendarUsesBaseline ||
        current is! Map ||
        current['schemaVersion'] != 1) {
      return true;
    }
    return ((current['notesRevision'] as num?)?.toInt() ?? 0) <=
        ((bundled['notesRevision'] as num?)?.toInt() ?? 0);
  }

  void _validateCalendarGeneration(
    Map<String, Map<String, Map<String, dynamic>?>> ops, {
    bool ordered = true,
  }) {
    if (!ops.keys.any(kOrdoCalendarCollections.contains)) return;
    final meta = collection('liturgicalCalendarMeta');
    if (meta.baselineDocument('current') == null) return;
    final current = calendarUsesBaseline
        ? meta.baselineDocument('current')
        : meta.get('current');
    final writesMeta =
        ops['liturgicalCalendarMeta']?.containsKey('current') ?? false;
    final metaOps = ops['liturgicalCalendarMeta'];
    final metaWrite = metaOps == null ? null : metaOps['current'];
    final next = writesMeta
        ? (metaWrite == null ? null : metaWrite['d'])
        : current;
    final changesDefinitions = kOrdoCalendarCollections
        .skip(1)
        .any((name) => ops[name]?.isNotEmpty ?? false);
    final nextRevision = next is Map
        ? (next['revision'] as num?)?.toInt() ?? 0
        : 0;
    if (next is! Map ||
        next['schemaVersion'] != 1 ||
        (ordered &&
            (nextRevision < calendarRevision ||
                (changesDefinitions && nextRevision <= calendarRevision)))) {
      throw StateError(
        'Calendar update requires schema 1 and a larger revision for changed definitions',
      );
    }
  }

  /// Starts loading everything in the background, liturgy first. The rest
  /// starts after [beforeRest], so it does not compete with the screen that
  /// has been waiting for the liturgy.
  void preloadAll({Future<void> Function()? beforeRest}) {
    _preload = ensureLoaded(kLiturgicalCollections)
        .then((_) => beforeRest?.call())
        .then((_) => ensureLoaded(kContentCollections))
        .catchError((Object error) {
          debugPrint('[ContentStore] preload failed: $error');
        });
  }

  Future<void>? _preload;

  /// Completes when the background preload and every load already started
  /// have finished. Whoever closes Hive (tests, a storage reset) awaits it
  /// first: a late load reconciles its overlay box and must not meet a
  /// closed one.
  Future<void> idle() async {
    await _preload;
    await Future.wait(_loading.values.map((f) => f.catchError((Object _) {})));
    await Future.wait({
      for (final guard in _guards.values)
        if (guard.pending case final pending?)
          pending.catchError((Object _) {}),
    });
  }

  /// Makes one update active, all collections at once.
  ///
  /// ```text
  /// 1. stage    every overlay write into `content_staging`   crash → old content
  /// 2. ready    one write of the READY marker                 crash → replayed at start
  /// 3. write    the overlay boxes                             crash → replayed at start
  /// 4. switch   every collection's view in one synchronous step → new content
  /// 5. clean    the staging box
  /// ```
  ///
  /// [stopAfter] (tests only) ends the run after a phase, as a crash would.
  ///
  /// Commits run one after another (never two generations in staging at
  /// once), and each first finishes a READY generation an earlier commit
  /// left behind (an I/O failure without a restart): staging is never
  /// cleared while it still holds an unfinished READY update.
  ///
  /// [generation] (Content Release V1 only): its marker is staged with the
  /// entries, written by the same replay and switched on in the same step,
  /// so the marker never names content that is not active. A commit
  /// without it that touches a collection keeps the previous marker; the V1
  /// updater re-checks the effective content against its generation.
  Future<void> commit(
    Map<String, Map<String, Map<String, dynamic>?>> ops,
    int version, {
    Map<String, dynamic>? generation,
    int? expectedRevision,
    @visibleForTesting ContentCommitPhase? stopAfter,
  }) {
    final run = (_commitTail ?? Future<void>.value()).then(
      (_) => _commit(
        ops,
        version,
        generation: generation,
        expectedRevision: expectedRevision,
        stopAfter: stopAfter,
      ),
    );
    _commitTail = run.catchError((Object _) {});
    return run;
  }

  Future<void>? _commitTail;

  Future<void> _commit(
    Map<String, Map<String, Map<String, dynamic>?>> ops,
    int version, {
    Map<String, dynamic>? generation,
    int? expectedRevision,
    ContentCommitPhase? stopAfter,
  }) async {
    final staging = await _stagingBox();
    _requireWritable(staging, const []);
    await _recover(staging);
    // Staging still holds an unfinished update: it is never overwritten.
    if (_deferred) throw StateError('An earlier content update is pending');
    _requireWritable(staging, ops.keys, generation: generation != null);
    if (_bundleEnabled && ops.keys.any(kOrdoCalendarCollections.contains)) {
      await ensureLoaded(kOrdoCalendarCollections);
      // A V1 generation is ordered by its releaseSeq (a compensation may
      // restore an older calendar revision); the schema stays required.
      _validateCalendarGeneration(ops, ordered: generation == null);
    }
    if (expectedRevision != null && revision.value != expectedRevision) {
      throw StateError("Content changed during preparation");
    }
    await staging.clear();
    final staged = <String, dynamic>{
      for (final MapEntry(key: name, value: entries) in ops.entries)
        for (final MapEntry(key: id, value: entry) in entries.entries)
          '$name\u0000$id': entry ?? const {'drop': true},
      _generationKey: ?generation,
    };
    if (generation == null) {
      await staging.putAll(staged);
    } else {
      await putContentBatches(staging, staged);
    }
    await staging.flush();
    if (stopAfter == ContentCommitPhase.staged) return;
    await staging.put(_readyKey, {'v': version, 'n': staging.length});
    await _replay(
      staging,
      _stagedEntries(staging),
      generation: generation,
      stopAfter: stopAfter,
    );
  }

  Future<Box> _stagingBox() => _openBox(stagingBoxName);

  void _requireWritable(
    Box staging,
    Iterable<String> names, {
    bool generation = false,
  }) {
    if (!staging.isOpen || _volatileBoxes.contains(stagingBoxName)) {
      throw StateError('Persistent content staging is unavailable');
    }
    if (generation &&
        (_generationBox?.isOpen != true ||
            _volatileBoxes.contains(generationBoxName))) {
      throw StateError('Persistent generation marker is unavailable');
    }
    for (final name in names) {
      final item = collection(name);
      if (item._overlay?.isOpen != true ||
          _volatileBoxes.contains(item.overlayBoxName)) {
        throw StateError('Persistent overlay is unavailable for $name');
      }
    }
  }

  /// At start and before every commit: a READY generation is finished
  /// (replaying is idempotent), an unfinished preparation is dropped.
  Future<void> _recover(Box staging) async {
    if (staging.isEmpty) return;
    if (staging.containsKey(_readyKey)) {
      final pending = _stagedEntries(staging);
      debugPrint('[ContentStore] finishing an interrupted update');
      try {
        await _replay(
          staging,
          pending,
          generation: _readGeneration(staging.get(_generationKey)),
        );
      } catch (error) {
        debugPrint('[ContentStore] update deferred: ${error.runtimeType}');
      }
    } else {
      debugPrint('[ContentStore] dropping an unfinished update');
      await staging.clear();
    }
  }

  /// The staged generation, by collection (value null: drop the entry).
  Map<String, Map<String, Map<String, dynamic>?>> _stagedEntries(Box staging) {
    final byCollection = <String, Map<String, Map<String, dynamic>?>>{};
    for (final key in staging.keys) {
      if (key == _readyKey) continue;
      final parts = key.toString().split('\u0000');
      if (parts.length != 2 || !_collections.containsKey(parts[0])) continue;
      final raw = staging.get(key);
      final entry = raw is Map ? Map<String, dynamic>.from(raw) : null;
      (byCollection[parts[0]] ??= {})[parts[1]] =
          entry == null || entry['drop'] == true ? null : entry;
    }
    return byCollection;
  }

  /// The generation cannot be written (an overlay is unavailable, the disk
  /// refuses): it stays in staging for a later launch, and none of it is
  /// shown — except its removals, so access never widens.
  void _defer(Map<String, Map<String, Map<String, dynamic>?>> pending) {
    _deferred = true;
    for (final MapEntry(key: name, value: entries) in pending.entries) {
      collection(name)
        .._pending = entries
        .._reloadView();
    }
    revision.value++;
  }

  Future<void> _replay(
    Box staging,
    Map<String, Map<String, Map<String, dynamic>?>> byCollection, {
    Map<String, dynamic>? generation,
    ContentCommitPhase? stopAfter,
  }) async {
    try {
      _requireWritable(
        staging,
        byCollection.keys,
        generation: generation != null,
      );
      await staging.flush();
      if (stopAfter == ContentCommitPhase.ready) return;
      for (final MapEntry(key: name, value: entries) in byCollection.entries) {
        final item = collection(name);
        await item._writeOverlay(entries, batched: generation != null);
        await item._overlay!.flush();
      }
      if (generation != null) {
        await _generationBox!.put(_activeGenerationKey, generation);
        await _generationBox!.flush();
      }
      if (stopAfter == ContentCommitPhase.written) return;
      await staging.clear();
    } catch (error) {
      _defer(byCollection);
      _onVolatile?.call(error);
      rethrow;
    }
    // One synchronous step: no reader can see some collections new and
    // others old.
    for (final name in byCollection.keys) {
      collection(name)
        .._pending = const {}
        .._reloadView();
    }
    if (generation != null) _activeGeneration = generation;
    _deferred = false;
    revision.value++;
  }

  /// Bytes kept by the update overlay (documents newer than the bundle).
  int overlayBytes() =>
      _collections.values.fold(0, (sum, item) => sum + item.overlayBytes());
}

/// One effective collection. Mirrors the read API of a Hive box so the
/// lookup code is unchanged: `get`, `keys`, `values`, `length`.
class ContentCollection {
  ContentCollection._(this.name);

  final String name;

  Map<String, Map<String, dynamic>> _baseline = const {};
  Map<String, String> _baselineHashes = const {};
  int _baselineVersion = 0;
  bool _loaded = false;
  Box? _overlay;
  bool _useOverlay = true;

  /// What readers see of the overlay. Replaced as a whole when an update is
  /// switched on, so a read never meets half of an update.
  Map<String, Map> _view = const {};
  List<String>? _keys;

  /// Entries of a deferred update (see [ContentStore._defer]).
  Map<String, Map<String, dynamic>?> _pending = const {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  String get overlayBoxName => '${projectPrefix}content_$name';
  bool get isLoaded => _loaded;
  int get baselineVersion => _baselineVersion;

  Future<void> _open(
    Future<Box> Function(String name) openBox, {
    required bool useOverlay,
  }) async {
    _overlay = await openBox(overlayBoxName);
    // Without the journal even readable overlays may contain half an update.
    _useOverlay = useOverlay;
    _pending = const {};
    _reloadView(notify: false);
    _loaded = false;
    _baseline = const {};
    _baselineHashes = const {};
    _changed();
  }

  void _setBaseline(
    Map<String, Map<String, dynamic>> docs,
    Map<String, String> hashes,
    int version,
  ) {
    _baseline = docs;
    _baselineHashes = hashes;
    _baselineVersion = version;
    _loaded = true;
    _changed();
  }

  /// After an app update: an overlay document the new bundle already has
  /// (same hash, or a bundle at least as new) is dropped — the bundle wins.
  Future<void> _reconcileWithBaseline() async {
    final overlay = _overlay;
    if (!_useOverlay || overlay == null || !overlay.isOpen || overlay.isEmpty) {
      return;
    }
    final stale = <dynamic>[];
    for (final key in overlay.keys) {
      final entry = overlay.get(key);
      if (entry is! Map) {
        stale.add(key);
        continue;
      }
      final hash = entry['h'] as String?;
      final version = (entry['v'] as num?)?.toInt() ?? 0;
      if (version <= _baselineVersion ||
          (hash != null && hash == _baselineHashes[key])) {
        stale.add(key);
      }
    }
    if (stale.isEmpty) return;
    try {
      await overlay.deleteAll(stale);
    } on HiveError {
      // Storage was closed under a late load: nothing left to reconcile.
      if (overlay.isOpen) rethrow;
      return;
    }
    _reloadView();
  }

  void _reloadView({bool notify = true}) {
    final overlay = _overlay;
    _view = !_useOverlay || overlay == null || !overlay.isOpen
        ? {}
        : {
            for (final key in overlay.keys)
              if (overlay.get(key) case final Map entry) key.toString(): entry,
          };
    for (final MapEntry(:key, :value) in _pending.entries) {
      if (value != null && value['x'] == true) {
        _view[key] = value;
      } else if (_view[key]?['x'] != true) {
        _view.remove(key);
      }
    }
    if (notify) _changed();
  }

  /// Writes overlay entries ([ops] value null = remove the entry) without
  /// touching what readers see; [_reloadView] switches them on.
  Future<void> _writeOverlay(
    Map<String, Map<String, dynamic>?> ops, {
    bool batched = false,
  }) async {
    final overlay = _overlay!;
    final puts = <String, Map<String, dynamic>>{
      for (final MapEntry(:key, :value) in ops.entries) key: ?value,
    };
    final drops = [
      for (final MapEntry(:key, :value) in ops.entries)
        if (value == null) key,
    ];
    if (batched) {
      await putContentBatches(overlay, puts);
    } else if (puts.isNotEmpty) {
      await overlay.putAll(puts);
    }
    if (drops.isNotEmpty) await overlay.deleteAll(drops);
  }

  void _changed() {
    _keys = null;
    changeCount++;
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Incremented synchronously by every change: an index compares it to the
  /// value it was built at.
  int changeCount = 0;

  /// Fires after any change.
  Stream<void> get changes => _changes.stream;

  Map<String, dynamic>? _overlayEntry(Object? key) {
    final raw = _view[key];
    return raw == null ? null : Map<String, dynamic>.from(raw);
  }

  /// The effective document, or null.
  dynamic get(Object? key) {
    final raw = _view[key];
    if (raw != null) {
      if (raw['x'] == true) return null;
      return raw['d'];
    }
    return _baseline[key];
  }

  bool containsKey(Object? key) => get(key) != null;

  Iterable<String> get keys => _keys ??= _effectiveKeys();

  List<String> _effectiveKeys() {
    final keys = <String>{..._baseline.keys};
    for (final MapEntry(:key, value: raw) in _view.entries) {
      if (raw['x'] == true) {
        keys.remove(key);
      } else {
        keys.add(key);
      }
    }
    return keys.toList(growable: false);
  }

  Iterable<dynamic> get values => keys.map(get);

  int get length => keys.length;
  bool get isEmpty => keys.isEmpty;
  bool get isNotEmpty => keys.isNotEmpty;

  /// Hash of the effective version of every document (null: unknown — a
  /// document carried over from the former cache, verified at the next
  /// update check).
  Map<String, String?> effectiveHashes() {
    final hashes = <String, String?>{
      for (final key in _baseline.keys) key: _baselineHashes[key],
    };
    for (final MapEntry(:key, value: raw) in _view.entries) {
      if (raw['x'] == true) {
        hashes.remove(key);
      } else {
        hashes[key] = raw['h'] as String?;
      }
    }
    return hashes;
  }

  String digest() => contentDigest(effectiveHashes());

  /// Overlay operations that bring this collection to the published
  /// documents ([docs] value null = deletion): id → new overlay entry, or
  /// null = remove the overlay entry (back to the bundle, or nothing).
  /// Every document carries the hash it was published with and the content
  /// version it belongs to.
  Map<String, Map<String, dynamic>?> planUpdate(
    Map<String, Map<String, dynamic>?> docs,
    Map<String, String> hashes,
    int version,
  ) {
    final ops = <String, Map<String, dynamic>?>{};
    for (final MapEntry(:key, :value) in docs.entries) {
      final hash = hashes[key];
      if (value == null) {
        // Deleting a document the bundle never had leaves nothing behind.
        ops[key] = _baseline.containsKey(key)
            ? {'x': true, 'h': hash, 'v': version}
            : null;
      } else if (hash != null && hash == _baselineHashes[key]) {
        // The update returns to the bundled text: no overlay needed.
        ops[key] = null;
      } else {
        ops[key] = {'d': value, 'h': hash, 'v': version};
      }
    }
    return ops;
  }

  /// Overlay operations that make the effective collection exactly [docs]
  /// (Content Release V1: one complete verified collection), whatever the
  /// overlay held before. A bundled document with the same content
  /// (canonical JSON without bookkeeping fields) needs no overlay entry;
  /// every other document is written with its legacy [documentHash], so a
  /// later legacy update can still compare it.
  Map<String, Map<String, dynamic>?> planReplaceAll(
    Map<String, Map<String, dynamic>> docs,
    int version,
  ) {
    return _planReplacement((docs, version, _baseline, _storedEntries()));
  }

  Map<String, Map?> _storedEntries() {
    final overlay = _overlay;
    if (overlay == null || !overlay.isOpen) return {};
    return {
      for (final key in overlay.keys)
        key.toString(): switch (overlay.get(key)) {
          final Map row => row,
          _ => null,
        },
    };
  }

  // Pass only the collection snapshot. Hive boxes and their streams stay on
  // the owning isolate. Process one collection at a time to bound copying.
  Future<Map<String, Map<String, dynamic>?>> planReplacementInBackground(
    Map<String, Map<String, dynamic>> docs,
    int version,
  ) => compute(_planReplacement, (
    docs,
    version,
    _baseline,
    _storedEntries(),
  ), debugLabel: 'V1 plan $name');

  static Map<String, Map<String, dynamic>?> _planReplacement(
    (
      Map<String, Map<String, dynamic>>,
      int,
      Map<String, Map<String, dynamic>>,
      Map<String, Map?>,
    )
    input,
  ) {
    final (docs, version, baseline, overlay) = input;
    final ops = <String, Map<String, dynamic>?>{};
    for (final MapEntry(key: id, value: row) in docs.entries) {
      final entry = overlay[id];
      final base = baseline[id];
      if (base != null && sameDocumentContent(base, row)) {
        if (entry != null) ops[id] = null;
        continue;
      }
      if (entry != null &&
          entry['x'] != true &&
          entry['d'] is Map &&
          sameDocumentContent(entry['d'] as Map, row)) {
        continue;
      }
      ops[id] = {'d': row, 'h': documentHash(row), 'v': version};
    }
    final present = <String>{...baseline.keys, ...overlay.keys};
    for (final id in present) {
      if (docs.containsKey(id)) continue;
      if (baseline.containsKey(id)) {
        if (overlay[id]?['x'] != true) {
          ops[id] = {'x': true, 'h': null, 'v': version};
        }
      } else {
        ops[id] = null;
      }
    }
    return ops;
  }

  /// [planUpdate] written and switched on for this collection alone (tests,
  /// single-collection callers). Several collections: [ContentStore.commit].
  Future<void> applyUpdate(
    Map<String, Map<String, dynamic>?> docs,
    Map<String, String> hashes,
    int version,
  ) async {
    await _writeOverlay(planUpdate(docs, hashes, version));
    _reloadView();
  }

  /// A document written outside an update (former cache, tests): version
  /// now, hash unknown unless given.
  Future<void> put(String key, Map data, {String? hash, int? version}) async {
    await _overlay!.put(key, {
      'd': data,
      'h': hash,
      'v': version ?? DateTime.now().millisecondsSinceEpoch,
    });
    _reloadView();
  }

  Future<void> putAll(Map<String, Map> docs) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _overlay!.putAll({
      for (final entry in docs.entries)
        entry.key: {'d': entry.value, 'h': null, 'v': now},
    });
    _reloadView();
  }

  /// Drops every update (the bundle is read again).
  Future<void> clearOverlay() async {
    await _overlay!.clear();
    _reloadView();
  }

  /// Hive is append-only: removing a formerly protected document must also
  /// discard the old serialized frames from the live overlay file.
  Future<void> compactOverlay() async {
    final overlay = _overlay!;
    await overlay.compact();
    await overlay.flush();
  }

  /// An app release with another bundle, without rebuilding the app (tests):
  /// the new baseline, then the same reconciliation as at a real start.
  @visibleForTesting
  Future<void> debugReplaceBaseline(
    Map<String, Map<String, dynamic>> docs,
    Map<String, String> hashes,
    int version,
  ) async {
    _setBaseline(docs, hashes, version);
    await _reconcileWithBaseline();
  }

  /// The overlay entry of [key] (diagnostics, migration and tests).
  Map<String, dynamic>? overlayEntry(String key) => _overlayEntry(key);

  /// Bundled document of [key], ignoring the overlay.
  Map<String, dynamic>? baselineDocument(String key) => _baseline[key];

  Iterable<String> get baselineKeys => _baseline.keys;

  int get overlayLength => _view.length;

  int overlayBytes() {
    final overlay = _overlay;
    if (overlay == null) return 0;
    var bytes = 0;
    for (final value in overlay.values) {
      bytes += utf8.encode(jsonEncode(value)).length;
    }
    return bytes;
  }
}

/// Same text: canonical JSON of both documents without bookkeeping fields.
bool sameDocumentContent(Map a, Map b) {
  String content(Map document) => canonicalJson({
    for (final entry in document.entries)
      if (!kBookkeepingFields.contains(entry.key)) entry.key: entry.value,
  });
  return content(a) == content(b);
}

/// Runs a preparation once after the baselines of a group of collections.
class _LoadGuard {
  _LoadGuard(this.names, this._prepare);

  final List<String> names;
  final Future<void> Function() _prepare;
  bool done = false;
  Future<void>? pending;

  Future<void> run(ContentStore store) {
    if (done) return Future.value();
    return pending ??= _execute(store);
  }

  Future<void> _execute(ContentStore store) async {
    try {
      await Future.wait([for (final name in names) store._ensure(name)]);
      await _prepare();
      done = true;
    } finally {
      pending = null;
    }
  }
}

/// Points of [ContentStore.commit] a test can stop at, as a crash would
/// (`stopAfter`).
enum ContentCommitPhase {
  /// Entries staged, no READY marker.
  staged,

  /// READY marker written, overlays not yet.
  ready,

  /// Overlays written, views not switched.
  written,
}
