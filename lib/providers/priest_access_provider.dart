import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/models/priest_access_content.dart';
import 'package:mybrev_flutter/services/access_sets_v2_code.dart';
import 'package:mybrev_flutter/services/access_sets_v2_gateway.dart';
import 'package:mybrev_flutter/services/firebase_priest_access.dart';
import 'package:mybrev_flutter/services/priest_access_gateway.dart';
import 'package:mybrev_flutter/services/priest_access_policy.dart';
import 'package:mybrev_flutter/services/priest_access_storage.dart';
import 'package:mybrev_flutter/services/priest_code.dart';
import 'package:mybrev_flutter/services/protected_catalog_storage.dart';
import 'package:mybrev_flutter/providers/cache_epoch_provider.dart';
import 'package:mybrev_flutter/providers/content_updates_provider.dart';
export 'package:mybrev_flutter/models/priest_access_content.dart';

class PriestAccessState {
  const PriestAccessState({
    this.registered = false,
    this.busy = false,
    this.content,
    this.publicContent,
    this.error,
    this.helpText = '',
    this.mode = AccessSetsMode.suspended,
    this.allowedSets = const {},
    this.profileRevision,
    this.pendingDisable = false,
    this.canAddCode = false,
    this.canLoadCatalog = false,
    this.catalogLoading = false,
    this.offlineReady = false,
    this.quotaBlocked = false,
    this.generation = 0,
  });
  final bool registered;
  final bool busy;

  /// Server-verified session or a device-bound, last-confirmed native snapshot.
  final PrayerAccessContent? content;
  final PrayerAccessContent? publicContent;
  final String? error;
  final String helpText;
  final AccessSetsMode mode;
  final Set<String> allowedSets;
  final int? profileRevision;
  final bool pendingDisable;
  final bool canAddCode;
  final bool canLoadCatalog;
  final bool catalogLoading;
  final bool offlineReady;
  final bool quotaBlocked;
  final int generation;
}

final priestAccessGatewayProvider = Provider<PriestAccessGateway>((ref) {
  final releaseV1 = ref.watch(contentReleaseV1UpdaterProvider);
  final gateway = FirebasePriestAccess(publicCatalog: releaseV1?.prayerCatalog);
  ref.onDispose(() => unawaited(gateway.close()));
  return gateway;
});
final priestAccessStorageProvider = Provider<PriestAccessStorage>(
  (ref) => SecurePriestAccessStorage(),
);
final protectedCatalogStorageProvider = Provider<ProtectedCatalogStorage?>(
  (ref) => SealedProtectedCatalogStorage.forPlatform(),
);

Future<PrayerAccessContent> _bundledPublicPrayers() async {
  final store = ContentStore.instance;
  await store.ensureLoaded(['prayers', 'prayerCategories']);
  Map<String, Map<String, dynamic>> rows(String name) {
    final collection = store.collection(name);
    return {
      for (final id in collection.keys)
        if (collection.get(id) case final Map data)
          id: Map<String, dynamic>.from(data),
    };
  }

  return PrayerAccessContent(
    rows('prayers'),
    rows('prayerCategories'),
  ).publicOnly;
}

/// Only physical PUBLIC snapshots enter the existing Hive content store.
/// Tombstones and compaction remove documents moved out of public storage.
Future<void> persistPublicPrayerContent(PrayerAccessContent content) async {
  final store = ContentStore.instance;
  await store.ensureLoaded(['prayers', 'prayerCategories']);
  final policy = PriestAccessPolicy(content.categories);
  if (content.prayers.entries.any(
        (entry) => policy.prayerRestricted(entry.value, id: entry.key),
      ) ||
      content.categories.keys.any(policy.categoryRestricted)) {
    throw const FormatException('Protected content in public snapshot');
  }
  // Content Release V1: the updater alone writes these collections, as one
  // generation. This catalogue was read from it; a late write of release N
  // after N+1 was activated would mix two generations.
  if (store.releaseV1Mode) return;
  final version = DateTime.now().millisecondsSinceEpoch;
  final ops = <String, Map<String, Map<String, dynamic>?>>{};
  var removedPrayers = false;
  for (final entry in {
    'prayers': content.prayers,
    'prayerCategories': content.categories,
  }.entries) {
    final collection = store.collection(entry.key);
    final documents = {
      for (final item in entry.value.entries)
        item.key: Map<String, dynamic>.from(item.value),
    };
    final hashes = {
      for (final item in documents.entries) item.key: documentHash(item.value),
    };
    final changes = <String, Map<String, dynamic>?>{
      for (final id in collection.keys)
        if (!documents.containsKey(id)) id: null,
      for (final item in documents.entries)
        if (collection.get(item.key) == null ||
            documentHash(collection.get(item.key) as Map) != hashes[item.key])
          item.key: item.value,
    };
    if (entry.key == 'prayers' && changes.values.any((doc) => doc == null)) {
      removedPrayers = true;
    }
    if (changes.isNotEmpty) {
      ops[entry.key] = collection.planUpdate(changes, hashes, version);
    }
  }
  if (ops.isNotEmpty) await store.commit(ops, version);
  if (removedPrayers) {
    await store.collection('prayers').compactOverlay();
    if (Hive.isBoxOpen(ContentStore.stagingBoxName)) {
      await Hive.box(ContentStore.stagingBoxName).compact();
    }
  }
}

final priestAccessProvider =
    StateNotifierProvider<PriestAccessController, PriestAccessState>((ref) {
      final controller = PriestAccessController(
        ref.watch(priestAccessGatewayProvider),
        ref.watch(priestAccessStorageProvider),
        persistPublic: persistPublicPrayerContent,
        offlineStorage: ref.watch(protectedCatalogStorageProvider),
        localPublic: _bundledPublicPrayers,
      );
      // The content update replaces public prayers without asking for rights.
      ref.listen(
        cacheEpochProvider,
        (_, _) => unawaited(controller.reloadPublic()),
      );
      unawaited(controller.initialize());
      return controller;
    });

typedef _AccessCheck = ({
  AccessSetsMode? mode,
  PriestDeviceGrant? legacy,
  AccessV2Grant? grant,
  AccessEntitlements? entitlements,
});

class PriestAccessController extends StateNotifier<PriestAccessState> {
  PriestAccessController(
    this.gateway,
    this.storage, {
    this.persistPublic,
    this.offlineStorage,
    this.localPublic,
    AccessSetsV2Gateway? accessSets,
    AccessSetsCatalog? catalog,
    DateTime Function()? now,
  }) : _accessSets =
           accessSets ??
           (gateway is FirebasePriestAccess ? gateway.accessSetsV2 : null),
       _catalog = catalog,
       _now = now ?? DateTime.now,
       super(const PriestAccessState());

  final DateTime Function() _now;
  final PriestAccessGateway gateway;
  final PriestAccessStorage storage;
  final Future<void> Function(PrayerAccessContent)? persistPublic;
  final ProtectedCatalogStorage? offlineStorage;
  final Future<PrayerAccessContent> Function()? localPublic;
  final AccessSetsV2Gateway? _accessSets;
  final AccessSetsCatalog? _catalog;
  late final AccessSetsCatalog? _canonical =
      _catalog ??
      (_accessSets == null ? null : IndexedAccessSetsCatalog(_accessSets));
  Map<String, dynamic> _record = {};
  String? _uid;
  _AccessCheck? _confirmed;
  int _generation = 0;
  int _visibilityEpoch = 0;
  bool _online = true, _foreground = true, _ready = false;
  bool _quotaBlocked = false;
  bool _helpLoaded = false;
  AccessSetsMode? _publicMode;
  int? _publicTagRevision;
  Map<String, int> _protectedTagRevisions = const {};
  AccessSetsCatalogSession? _catalogSession;
  Future<void>? _catalogRequest;
  Future<void>? _checking;
  Future<void>? _initializing;
  Future<void>? _activation;
  Future<void>? _revocation;
  Future<void> _writes = Future<void>.value();
  Future<void> _cacheWrites = Future<void>.value();
  Future<void> _clearing = Future<void>.value();
  final _watches = <StreamSubscription<dynamic>>[];
  StreamSubscription<String?>? _sessionWatch;
  ProtectedCatalogSnapshot? _offlineSnapshot;
  bool _cacheVisible = false;
  int _readerGeneration = 0;
  int _publicEpoch = 0;
  DateTime? _retryAt;
  static const _interval = Duration(hours: 24);
  Timer? _retry;
  int _retrySeconds = 5;

  String? get _pending => _record['pendingDisableUid'] as String?;
  ProtectedCatalogSnapshot? get _displayableCache {
    final snapshot = _offlineSnapshot;
    return _cacheVisible && _pending == null && snapshot?.uid == _uid
        ? snapshot
        : null;
  }

  bool _current(int generation) =>
      mounted && generation == _generation && _online && _foreground;

  // Only a matching, authenticated snapshot can defer a server check. The
  // secure record is scheduling metadata, never a substitute for Firebase UID.
  Map<String, dynamic>? get _checkpoint {
    final cache = _displayableCache;
    final value = _record['catalogCheck'];
    if (cache == null ||
        value is! Map<String, dynamic> ||
        value['uid'] != cache.uid ||
        value['scope'] != cache.scope ||
        !AccessSetsMode.values.any((mode) => mode.name == value['mode'])) {
      return null;
    }
    return value;
  }

  Duration get _remaining {
    final checked = _checkpoint?['checkedAt'];
    if (checked is! int) return Duration.zero;
    final age = _now().millisecondsSinceEpoch - checked;
    if (age < 0 || age >= _interval.inMilliseconds) return Duration.zero;
    return _interval - Duration(milliseconds: age);
  }

  void _wakeAfter(Duration delay) {
    _retry?.cancel();
    if (!mounted || !_online || !_foreground) return;
    _retry = Timer(delay, () => unawaited(_checkIfDue()));
  }

  Future<void> _checkIfDue() async {
    if (!mounted || !_ready || !_online || !_foreground) return;
    if (offlineStorage == null) return refresh();
    final backoff = _retryAt?.difference(_now());
    if (backoff != null && backoff > Duration.zero) {
      _wakeAfter(backoff);
      return;
    }
    _quotaBlocked = false;
    final remaining = _remaining;
    if (remaining > Duration.zero && _checkpoint?['pending'] != true) {
      _wakeAfter(remaining);
      return;
    }
    await _refresh(contentOnly: remaining > Duration.zero);
  }

  void _scheduleRetry() {
    if (!mounted ||
        !_online ||
        !_foreground ||
        (_quotaBlocked && offlineStorage == null) ||
        (_uid == null && _record['verifiedUid'] == null && _pending == null) ||
        _retry?.isActive == true) {
      return;
    }
    final delay = _quotaBlocked
        ? const Duration(hours: 1)
        : Duration(seconds: _retrySeconds);
    _retryAt = _now().add(delay);
    _wakeAfter(delay);
    _retrySeconds = (_retrySeconds * 2).clamp(5, 300);
  }

  Future<void> _save() {
    final snapshot = Map<String, dynamic>.from(_record);
    return _writes = _writes
        .catchError((Object _) {})
        .then((_) => storage.write(snapshot));
  }

  Future<void> _cacheWrite(Future<void> Function() action) => _cacheWrites =
      _cacheWrites.catchError((Object _) {}).then((_) => action());

  Future<void> _discardOffline() async {
    final store = offlineStorage;
    if (store == null) return;
    _cacheVisible = false;
    _offlineSnapshot = null;
    _record.remove('catalogCheck');
    _publicMode = null;
    _publicTagRevision = null;
    _protectedTagRevisions = const {};
    await _cacheWrite(() => store.delete());
  }

  void _watchSession() {
    final client = gateway;
    if (offlineStorage == null ||
        client is! PriestSessionChanges ||
        _sessionWatch != null) {
      return;
    }
    _sessionWatch = (client as PriestSessionChanges).watchSession().listen((
      uid,
    ) {
      if (!mounted ||
          uid == _uid ||
          _activation != null ||
          _revocation != null) {
        return;
      }
      _uid = uid;
      _record.remove('verifiedUid');
      _cacheVisible = false;
      _invalidate();
      _set(registered: false);
      unawaited(
        _discardOffline().catchError((Object _) {}).then((_) async {
          await _clearMemory();
          if (mounted) {
            await _checking;
            await refresh();
          }
        }),
      );
    }, onError: (Object _) {});
  }

  PrayerAccessContent? _mergedPrivate;

  void _set({
    bool? registered,
    bool busy = false,
    PrayerAccessContent? content,
    PrayerAccessContent? publicContent,
    String? error,
    String? helpText,
    bool catalogLoading = false,
  }) {
    if (!mounted) return;
    final access = _confirmed;
    final cache = _displayableCache;
    final public = publicContent ?? state.publicContent;
    if (offlineStorage != null &&
        state.content != null &&
        cache == null &&
        content == null) {
      _readerGeneration++;
    }
    final merged =
        content ??
        (cache == null
            ? null
            : state.offlineReady &&
                  identical(public, state.publicContent) &&
                  identical(cache.content, _mergedPrivate)
            ? state.content
            : public?.mergeProtected(cache.content));
    _mergedPrivate = cache?.content;
    state = PriestAccessState(
      registered: registered ?? state.registered,
      busy: busy,
      content: merged,
      publicContent: public,
      error: error,
      helpText: helpText ?? state.helpText,
      mode: access == null
          ? AccessSetsMode.suspended
          : access.mode ?? AccessSetsMode.legacy,
      allowedSets: access == null
          ? cache?.sets ?? const {}
          : _allowedSets(access),
      profileRevision: access?.entitlements?.revision,
      pendingDisable: _pending != null,
      catalogLoading: catalogLoading,
      offlineReady: cache != null && public != null,
      quotaBlocked: _quotaBlocked,
      generation: offlineStorage == null ? _generation : _readerGeneration,
      canLoadCatalog:
          access != null &&
          access.mode != AccessSetsMode.suspended &&
          (access.mode == AccessSetsMode.canonical
              ? _allowedSets(access).isNotEmpty
              : access.legacy?.active == true),
      canAddCode: access == null
          ? (_checkpoint?['canAddCode'] == true)
          : access.mode == AccessSetsMode.canonical &&
                (access.legacy == null || access.grant == null),
    );
  }

  Set<String> _allowedSets(_AccessCheck access) => Set.unmodifiable({
    if (access.legacy?.active == true) 'priest',
    ...?access.entitlements?.allowedSets,
  });

  Set<String> _readableSets(_AccessCheck? access) {
    if (access == null || access.mode == AccessSetsMode.suspended) {
      return const {};
    }
    return _allowedSets(access);
  }

  String _cacheScope(_AccessCheck access) => jsonEncode([
    (access.mode ?? AccessSetsMode.legacy).name,
    access.entitlements?.profileId,
    access.entitlements?.revision,
    access.legacy?.active == true,
  ]);

  Future<void> _restoreOffline() async {
    final store = offlineStorage!;
    // The secure record's UID is only a hint. Use Firebase Auth's session,
    // which can restore locally without looking up a grant over the network.
    final uid = _uid = await gateway.restoreSession();
    if (!mounted) return;
    _watchSession();
    if (uid == null || _pending != null) {
      _set(registered: false);
      await _discardOffline();
      return;
    }
    final snapshot = await store.read();
    if (snapshot != null && snapshot.uid != uid) {
      _set(registered: false);
      await _discardOffline();
      return;
    }
    if (snapshot == null || snapshot.sets.isEmpty || uid != _uid || !mounted) {
      return;
    }
    final public =
        await localPublic?.call() ?? const PrayerAccessContent({}, {});
    if (!mounted || uid != _uid || _pending != null) return;
    _offlineSnapshot = snapshot;
    // Older builds also used this flag for grant-change notifications.
    // Its origin cannot be inferred. Only a successful rights check clears it.
    _cacheVisible = _record['cacheRecheckUid'] != uid;
    final check = _checkpoint;
    if (check != null) {
      _publicMode = AccessSetsMode.values
          .where((m) => m.name == check['mode'])
          .firstOrNull;
      if (check['publicRevision'] case final int revision) {
        _publicTagRevision = revision;
      }
      if (check['protectedRevisions'] case final Map markers) {
        _protectedTagRevisions = {
          for (final entry in markers.entries)
            if (entry.key is String && entry.value is int)
              entry.key as String: entry.value as int,
        };
      }
    }
    _set(registered: true, publicContent: public);
  }

  Future<void>? get _running => _checking ?? _activation ?? _catalogRequest;

  /// Shows the public prayers of a content update that landed between the
  /// daily checks. Only the local public layer is read again: no request, no
  /// change of rights, of the protected snapshot or of the check schedule.
  Future<void> reloadPublic() async {
    final read = localPublic;
    if (offlineStorage == null || read == null) return;
    final epoch = ++_publicEpoch;
    bool stale() =>
        !mounted || epoch != _publicEpoch || state.publicContent == null;
    while (true) {
      // A running check publishes its own public catalogue when it ends.
      final running = _running;
      if (running != null) {
        await running.catchError((Object _) {});
        continue;
      }
      if (stale()) return;
      final PrayerAccessContent public;
      try {
        public = await read();
      } catch (_) {
        return; // The prayers already on screen stay.
      }
      if (stale()) return;
      if (_running != null) continue;
      final shown = state.publicContent!;
      if (_sameRows(shown.prayers, public.prayers) &&
          _sameRows(shown.categories, public.categories)) {
        return;
      }
      _set(publicContent: public, busy: state.busy, error: state.error);
      return;
    }
  }

  static bool _sameRows(
    Map<String, Map<String, dynamic>> left,
    Map<String, Map<String, dynamic>> right,
  ) =>
      left.length == right.length &&
      left.entries.every((row) {
        final other = right[row.key];
        return other != null && documentHash(row.value) == documentHash(other);
      });

  bool _retainedRow(Map<String, dynamic> row, Set<String> sets) {
    if (row['effectiveAccessSets'] case final List effective) {
      return effective.any(sets.contains);
    }
    return sets.contains('priest') &&
        (row['effectivePriestOnly'] == true || row['priestOnly'] == true);
  }

  Future<void> _reconcileOffline(
    String? uid,
    _AccessCheck? access,
    PrayerAccessContent public,
    int generation,
  ) async {
    final store = offlineStorage;
    if (store == null) return;
    final sets = _readableSets(access);
    final previous = _offlineSnapshot;
    if (uid == null ||
        sets.isEmpty ||
        (previous != null && previous.uid != uid)) {
      _cacheVisible = false;
      _set(
        busy: true,
        registered:
            access?.legacy?.active == true || access?.grant?.active == true,
      );
      if (previous != null) await _blockOldSnapshot(previous.uid);
      await _discardOffline();
      return;
    }
    if (previous == null) return;
    final scope = _cacheScope(access!);
    if (!setEquals(sets, previous.sets) || scope != previous.scope) {
      final categories = {
        for (final item in previous.content.categories.entries)
          if (_retainedRow(item.value, sets)) item.key: item.value,
      };
      final policy = PriestAccessPolicy({...public.categories, ...categories});
      final selected = PrayerAccessContent(
        {
          for (final item in previous.content.prayers.entries)
            if (_retainedRow(item.value, sets) &&
                [
                      item.value['categoryId'],
                      ...?item.value['categoryIds'] as List?,
                    ]
                    .whereType<String>()
                    .where((id) => id.isNotEmpty)
                    .every(policy.categoryValid))
              item.key: item.value,
        },
        {
          for (final item in categories.entries)
            if (policy.categoryValid(item.key)) item.key: item.value,
        },
      );
      final current = ProtectedCatalogSnapshot(uid, sets, scope, selected);
      final removed = !sets.containsAll(previous.sets);
      _offlineSnapshot = current;
      _cacheVisible = true;
      _set(busy: true);
      if (removed) await _blockOldSnapshot(uid);
      await _cacheWrite(() async {
        if (!mounted || generation != _generation || _pending != null) return;
        try {
          await store.write(current);
          await store.delete(stagingOnly: true);
        } catch (_) {
          if (removed) await store.delete();
          rethrow;
        }
      });
      if (!mounted || generation != _generation || _pending != null) return;
    }
    _cacheVisible = true;
    _record.remove('cacheRecheckUid');
    _set(busy: true);
  }

  // A crash between a confirmed reduction and the disk replacement must
  // never reopen the broader snapshot. Ordinary text sync never sets this.
  Future<void> _blockOldSnapshot(String uid) async {
    _record['cacheRecheckUid'] = uid;
    _record.remove('catalogCheck');
    try {
      await _save();
    } catch (_) {
      await _cacheWrite(() => offlineStorage!.delete());
    }
  }

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    try {
      _record = await storage.read();
      if (!mounted) return;
      _set(registered: _record['verifiedUid'] is String && _pending == null);
      if (offlineStorage != null) {
        try {
          await _restoreOffline();
        } catch (_) {
          _set(error: const PriestAccessException('STORAGE').message);
        }
      }
      if (!mounted) return;
      _ready = true;
      if (offlineStorage != null &&
          (_offlineSnapshot != null || _uid != null)) {
        unawaited(_checkIfDue());
      } else {
        await _checkIfDue();
      }
    } catch (_) {
      _set(error: const PriestAccessException('STORAGE').message);
      _initializing = null;
    }
  }

  Future<void> _flushRevocation() =>
      _revocation ??= _revoke().whenComplete(() => _revocation = null);

  Future<void> _revoke() async {
    final pending = _pending;
    if (pending == null) return;
    if (_record['confirmedDisableUid'] != pending) {
      if (_uid != pending) throw const PriestAccessException('REVOKED');
      await Future.wait([
        gateway.disable(pending),
        if (_accessSets != null) _revokeV2(pending),
      ]);
      _record['confirmedDisableUid'] = pending;
      // Keep the readback result across a crash between sign-out and cleanup.
      try {
        await _save();
      } catch (_) {
        // Both grants are already revoked on the server.
      }
    }
    if (_uid == pending) {
      await gateway.signOut();
      _uid = null;
    }
    _record.remove('pendingDisableUid');
    _record.remove('confirmedDisableUid');
    _record.remove('verifiedUid');
    _record.remove('v2RulesUid');
    await _save();
  }

  Future<void> _revokeV2(String uid) async {
    final mode = await _accessSets!.readMode(uid);
    if (mode != null) {
      if (_record['v2RulesUid'] != uid) {
        _record['v2RulesUid'] = uid;
        await _save();
      }
      await _accessSets.revokeOwn(uid);
    } else if (_record['v2RulesUid'] == uid) {
      // A rollback or partial outage may hide an already accessible registry.
      throw const PriestAccessException('GRANT_UNREADABLE');
    }
    // With two owner reads denied and no prior S1 observation for this UID,
    // only the legacy registry is present in the deployed contract.
  }

  Future<void> _stopWatching() async {
    final watches = _watches.toList();
    _watches.clear();
    await Future.wait(watches.map((watch) => watch.cancel()));
  }

  Future<void> _clearMemory() {
    final stopping = _stopWatching();
    final stoppingSession = _sessionWatch?.cancel();
    _sessionWatch = null;
    return _clearing = _clearing
        .catchError((Object _) {})
        .then((_) async {
          try {
            await stopping;
            await stoppingSession;
          } finally {
            await gateway.clearProtectedMemory();
          }
        })
        .catchError((Object _) {});
  }

  void _invalidate({String? error, bool busy = false}) {
    ++_generation;
    _confirmed = null;
    _catalogSession = null;
    _catalogRequest = null;
    _set(
      error: _displayableCache != null && !busy
          ? null
          : _quotaBlocked
          ? const PriestAccessException('QUOTA_EXHAUSTED').message
          : error,
      busy: busy,
    );
  }

  Future<_AccessCheck> _check(String uid) async {
    final legacy = await gateway.grant(uid);
    final mode = await _accessSets?.readMode(uid);
    if (offlineStorage != null &&
        mode == null &&
        _record['v2RulesUid'] == uid) {
      // An unavailable V2 registry is not a confirmed loss of V2 rights.
      throw const PriestAccessException('GRANT_UNREADABLE');
    }
    final grant = mode == null ? null : await _accessSets!.readGrant(uid);
    final entitlements =
        mode == AccessSetsMode.canonical && grant?.active == true
        ? await _accessSets!.readEntitlements(uid, grant!)
        : null;
    return (
      mode: mode,
      legacy: legacy,
      grant: grant,
      entitlements: entitlements,
    );
  }

  void _blockQuota(Object error) {
    if (error is PriestAccessException && error.quotaExhausted) {
      _quotaBlocked = true;
      _retry?.cancel();
    }
  }

  Future<void> _failRead(Object error) async {
    _blockQuota(error);
    final revoked =
        error is PriestAccessException &&
        (error.revoked || error.code == 'REVOKED');
    if (revoked) {
      _cacheVisible = false;
      _record.remove('verifiedUid');
      _set(registered: false);
    }
    if (offlineStorage != null && _checkpoint?['pending'] == true) {
      // The public generation may have been staged but never published.
      _publicMode = null;
    }
    _invalidate(
      error: error is PriestAccessException
          ? error.message
          : const PriestAccessException('SERVICE_UNAVAILABLE').message,
    );
    if (revoked && offlineStorage != null) {
      final uid = _uid;
      if (uid != null) await _blockOldSnapshot(uid).catchError((Object _) {});
      await _discardOffline().catchError((Object _) {});
    }
    if (_displayableCache == null) {
      await _clearMemory();
    } else {
      // Keep the local Firebase Auth observer alive while using saved content.
      await _stopWatching();
    }
    _scheduleRetry();
  }

  void _watchAccess(String uid, _AccessCheck access, int generation) {
    if (access.mode == null && access.legacy?.active != true) return;

    void changed({Object? error}) {
      if (!_current(generation)) return;
      if (error != null) _blockQuota(error);
      final requiresCheck =
          error == null || (error is PriestAccessException && error.revoked);
      final message = error is PriestAccessException ? error.message : null;
      _invalidate(error: message);
      unawaited(() async {
        await _clearMemory();
        if (!mounted) return;
        if (requiresCheck) {
          await _checking;
          await refresh();
          return;
        }
        _scheduleRetry();
      }());
    }

    // The legacy listener is safe for missing own grants too. It can detect
    // a second branch being added or removed by another tab on the same UID.
    _watches.add(
      gateway.watchGrant(uid).listen((grant) {
        if (grant?.active != access.legacy?.active) changed();
      }, onError: (Object error) => changed(error: error)),
    );
    if (access.mode case final mode?) {
      _watches.add(
        _accessSets!
            .watch(
              uid,
              mode: mode,
              grant: access.grant,
              entitlements: access.entitlements,
            )
            .listen(
              (_) => changed(),
              onError: (Object error) => changed(error: error),
            ),
      );
    }
  }

  /// Explicit checks bypass the daily interval and transient backoff.
  Future<void> refresh() {
    if (offlineStorage != null) _quotaBlocked = false;
    return _refresh();
  }

  Future<void> _refresh({String? activationError, bool contentOnly = false}) =>
      _checking ??= _confirmAccess(
        activationError: activationError,
        contentOnly: contentOnly,
      ).whenComplete(() => _checking = null);

  Future<void> _confirmAccess({
    String? activationError,
    required bool contentOnly,
  }) async {
    if (!mounted ||
        !_ready ||
        state.busy ||
        _activation != null ||
        _revocation != null ||
        !_online ||
        !_foreground ||
        _quotaBlocked) {
      return;
    }
    _retry?.cancel();
    _retryAt = null;
    final hadPrivateContent = state.content != null && offlineStorage == null;
    _invalidate(busy: true);
    final generation = _generation;
    try {
      if (hadPrivateContent) {
        await _clearMemory();
      } else {
        await _stopWatching();
      }
      await _clearing;
      if (!_current(generation)) return;
      final restoredUid = await gateway.restoreSession();
      if (!_current(generation)) return;
      if (offlineStorage != null && _uid != restoredUid) {
        _cacheVisible = false;
        _set(busy: true, registered: false);
        await _discardOffline();
        if (!_current(generation)) return;
      }
      _uid = restoredUid;
      _watchSession();
      await _flushRevocation();
      if (!_current(generation)) return;
      final uid = _uid;
      final retry = contentOnly && _remaining > Duration.zero
          ? _displayableCache
          : null;
      final access = uid == null || retry != null ? null : await _check(uid);
      if (!mounted || generation != _generation) return;
      final registered =
          retry != null ||
          access?.legacy?.active == true ||
          access?.grant?.active == true;
      final projectionDenied =
          access?.mode == AccessSetsMode.canonical &&
          access?.grant?.active == true &&
          access?.entitlements == null;
      final mode = retry != null
          ? AccessSetsMode.values.byName(_checkpoint!['mode'] as String)
          : access?.mode ?? AccessSetsMode.legacy;
      final readableSets = retry?.sets ?? _readableSets(access);
      final scope =
          retry?.scope ?? (access == null ? null : _cacheScope(access));
      if (retry == null) {
        if (registered) {
          _record['verifiedUid'] = uid;
        } else {
          _record.remove('verifiedUid');
        }
        if (access?.mode != null) _record['v2RulesUid'] = uid;
        await _reconcileOffline(
          uid,
          access,
          state.publicContent ?? const PrayerAccessContent({}, {}),
          generation,
        );
        if (!mounted || generation != _generation) return;
        if (offlineStorage != null &&
            readableSets.isNotEmpty &&
            !projectionDenied) {
          _record['catalogCheck'] = {
            'uid': uid,
            'scope': scope,
            'mode': mode.name,
            'checkedAt': _now().millisecondsSinceEpoch,
            'pending': true,
            'canAddCode':
                mode == AccessSetsMode.canonical &&
                (access?.legacy == null || access?.grant == null),
            'publicRevision': _publicTagRevision,
            'protectedRevisions': _protectedTagRevisions,
          };
        } else {
          _record.remove('catalogCheck');
        }
        try {
          await _save();
        } catch (_) {
          // A lost checkpoint costs an early check, never the active snapshot.
        }
      }
      if (!_current(generation)) {
        if (mounted && generation == _generation) _set(registered: registered);
        return;
      }
      if (offlineStorage != null && registered != state.registered) {
        _set(registered: registered, busy: true);
      }
      final public = await _preparePublicCatalog(
        mode,
        readableSets,
        generation,
      );
      if (public == null || !_current(generation)) return;
      _confirmed = access;
      // The native path observes local Auth continuously. Remote grants are
      // polled daily, without a second set of billable live subscriptions.
      if (offlineStorage == null && uid != null && access != null) {
        _watchAccess(uid, access, generation);
      }
      if (mode == AccessSetsMode.canonical) {
        _catalogSession = _canonical!.open(
          readableSets,
          () => _current(generation) && !_quotaBlocked,
        );
      }
      final revoked =
          access?.legacy?.active == false || access?.grant?.active == false;
      _set(
        registered: registered,
        publicContent: _displayableCache == null ? public : null,
        error:
            activationError ??
            (!registered && revoked
                ? const PriestAccessException('ACCESS_REQUIRED').message
                : projectionDenied ||
                      (registered && access?.mode == AccessSetsMode.suspended)
                ? const PriestAccessException('SERVICE_UNAVAILABLE').message
                : null),
      );
      if (offlineStorage != null && readableSets.isNotEmpty) {
        // A tag marker is not a text revision. Even when unchanged, perform
        // the bounded, hash-based walk once per due (or manual) check.
        await _startCatalog(public: public, scope: scope!, sets: readableSets);
        if (!_current(generation)) return;
      }
      if (projectionDenied) {
        _scheduleRetry();
      } else {
        _retrySeconds = 5;
        if (_checkpoint != null) _wakeAfter(_remaining);
      }
      final lastActive = access?.legacy?.lastActiveAt;
      if (uid != null &&
          access?.legacy?.active == true &&
          lastActive != null &&
          DateTime.now().difference(lastActive) >= const Duration(hours: 1)) {
        unawaited(
          gateway.recordActivity(uid).catchError((Object error) {
            if (_current(generation) &&
                error is PriestAccessException &&
                error.quotaExhausted) {
              return _failRead(error);
            }
          }),
        );
      }
      try {
        if (_helpLoaded || (offlineStorage != null && registered)) return;
        final help = await gateway.help();
        if (_current(generation)) {
          _helpLoaded = true;
          _set(
            content: state.content,
            helpText: help,
            error: state.error,
            catalogLoading: state.catalogLoading,
          );
        }
      } catch (error) {
        if (_current(generation) &&
            error is PriestAccessException &&
            error.quotaExhausted) {
          await _failRead(error);
        }
      }
    } catch (error) {
      if (!_current(generation)) return;
      await _failRead(error);
    }
  }

  Future<PrayerAccessContent?> _preparePublicCatalog(
    AccessSetsMode mode,
    Set<String> readableSets,
    int generation,
  ) async {
    var public = state.publicContent;
    final client = gateway;
    if (client is FirebasePriestAccess) client.beginCatalogCheck();
    final revisions = client is PrayerTagRevisions
        ? client as PrayerTagRevisions
        : null;
    final revision = await revisions?.publicPrayerTagRevision();
    if (!_current(generation)) return null;
    final setRevisions =
        await revisions?.protectedPrayerTagRevisions(
          readableSets,
          legacy: mode == AccessSetsMode.legacy,
        ) ??
        const <String, int>{};
    if (!_current(generation)) return null;
    final publicChanged = revision != null && revision != _publicTagRevision;
    if (public == null ||
        mode != _publicMode ||
        publicChanged ||
        (client is FirebasePriestAccess && client.usesPublicRelease)) {
      public = (await gateway.publicContent()).publicOnly;
      if (!_current(generation)) return null;
      if (revision != null &&
          await revisions!.publicPrayerTagRevision() != revision) {
        throw const PriestAccessException('SERVICE_UNAVAILABLE');
      }
      if (!_current(generation)) return null;
      await persistPublic?.call(public);
      if (!_current(generation)) return null;
      _publicMode = mode;
      _publicTagRevision = revision;
    }
    _protectedTagRevisions = setRevisions;

    return public;
  }

  /// A navigation edge or an explicit user action requests a full catalog.
  /// Concurrent routes reuse one result for the current authorization session.
  Future<void> loadCatalog() async {
    if (state.offlineReady) return;
    final visibilityEpoch = _visibilityEpoch;
    await initialize();
    await _checking;
    if (!mounted ||
        visibilityEpoch != _visibilityEpoch ||
        !_online ||
        !_foreground ||
        !state.canLoadCatalog ||
        _quotaBlocked ||
        state.content != null) {
      return;
    }
    await _startCatalog();
  }

  Future<void> _startCatalog({
    PrayerAccessContent? public,
    String? scope,
    Set<String>? sets,
  }) async {
    final request = _catalogRequest ??= _loadConfirmedCatalog(
      public ?? state.publicContent!,
      scope ?? _cacheScope(_confirmed!),
      sets ?? _readableSets(_confirmed),
    );
    try {
      await request;
    } finally {
      if (identical(_catalogRequest, request)) _catalogRequest = null;
    }
  }

  Future<void> _loadConfirmedCatalog(
    PrayerAccessContent public,
    String scope,
    Set<String> sets,
  ) async {
    final uid = _uid!;
    final generation = _generation;
    _set(error: state.error, catalogLoading: true);
    try {
      final store = offlineStorage;
      final session = _catalogSession;
      final committed = _offlineSnapshot;
      var staging = const PrayerAccessContent({}, {});
      if (store != null && session is IncrementalAccessCatalogSession) {
        final candidate = await store.read(staging: true);
        if (candidate?.uid == uid &&
            candidate?.scope == scope &&
            setEquals(candidate?.sets, sets)) {
          staging = candidate!.content;
        }
      }
      if (!_current(generation)) return;
      final previous = PrayerAccessContent(
        {...?committed?.content.prayers, ...staging.prayers},
        {...?committed?.content.categories, ...staging.categories},
      );
      Future<void> checkpoint(PrayerAccessContent rows) async {
        if (!_current(generation) || _pending != null) return;
        final changed =
            rows.prayers.entries.any(
              (row) => !identical(
                staging.prayers[row.key] ?? previous.prayers[row.key],
                row.value,
              ),
            ) ||
            rows.categories.entries.any(
              (row) => !identical(
                staging.categories[row.key] ?? previous.categories[row.key],
                row.value,
              ),
            );
        if (!changed) return;
        staging = PrayerAccessContent(
          {...staging.prayers, ...rows.prayers},
          {...staging.categories, ...rows.categories},
        );
        final snapshot = ProtectedCatalogSnapshot(uid, sets, scope, staging);
        try {
          await _cacheWrite(() async {
            if (_current(generation) && _pending == null) {
              await store!.write(snapshot, staging: true);
            }
          });
        } catch (_) {
          // A final atomic write can still succeed if a checkpoint fails.
        }
      }

      final private =
          store != null && session is IncrementalAccessCatalogSession
          ? await (session as IncrementalAccessCatalogSession).synchronize(
              public,
              previous,
              checkpoint,
            )
          : session == null
          ? await gateway.protectedContent(uid)
          : await session.load(public);
      if (!_current(generation)) return;
      final client = gateway;
      if (client is PrayerTagRevisions) {
        final revisions = client as PrayerTagRevisions;
        final markers = await revisions.protectedPrayerTagRevisions(
          sets,
          legacy: session == null,
        );
        if (!_current(generation)) return;
        if (!mapEquals(markers, _protectedTagRevisions) ||
            (_publicTagRevision != null &&
                await revisions.publicPrayerTagRevision() !=
                    _publicTagRevision)) {
          throw const PriestAccessException('SERVICE_UNAVAILABLE');
        }
      }
      if (!_current(generation)) return;
      final unchanged =
          committed != null &&
          committed.scope == scope &&
          setEquals(committed.sets, sets) &&
          mapEquals(committed.content.prayers, private.prayers) &&
          mapEquals(committed.content.categories, private.categories);
      final sameCatalog =
          unchanged &&
          state.offlineReady &&
          identical(public, state.publicContent);
      final merged = sameCatalog
          ? state.content!
          : public.mergeProtected(private);
      final safePublic = sameCatalog ? public : merged.publicOnly;
      final sanitized =
          safePublic.prayers.length != public.prayers.length ||
          safePublic.categories.length != public.categories.length;
      if (sanitized) {
        await persistPublic?.call(safePublic);
      }
      if (!_current(generation)) return;
      if (store != null) {
        final snapshot = unchanged
            ? committed
            : ProtectedCatalogSnapshot(uid, sets, scope, private);
        await _cacheWrite(() async {
          if (!_current(generation) || _pending != null) return;
          if (!unchanged) await store.write(snapshot);
          await store.delete(stagingOnly: true);
        });
        if (!_current(generation) || _pending != null) return;
        _offlineSnapshot = snapshot;
        _cacheVisible = true;
        _record.remove('cacheRecheckUid');
        if (_checkpoint case final check?) {
          _record['catalogCheck'] = {
            ...check,
            'pending': false,
            'publicRevision': _publicTagRevision,
            'protectedRevisions': _protectedTagRevisions,
          };
          try {
            await _save();
          } catch (_) {
            // The disk catalog is complete. A retry can verify it by hash.
          }
        }
      }
      if (!_current(generation)) return;
      _set(
        content: sanitized ? safePublic.mergeProtected(private) : merged,
        publicContent: safePublic,
        error: state.error,
      );
    } catch (error) {
      if (_current(generation)) await _failRead(error);
    }
  }

  Future<void> retryAfterQuota() async {
    if (!_quotaBlocked || !_online || !_foreground || !mounted) return;
    _quotaBlocked = false;
    await refresh();
  }

  /// False when the code was not sent to the server, so the form keeps it.
  Future<bool> activate(String input, String deviceName) async {
    await initialize();
    if (!mounted ||
        !_ready ||
        state.busy ||
        state.catalogLoading ||
        _pending != null ||
        _activation != null ||
        _quotaBlocked) {
      return false;
    }
    // Only Access Sets V2 codes activate. Grants issued for older codes stay
    // valid and are read above; they are never created here again.
    final code = parseAccessSetsV2Code(input);
    if (code == null || _accessSets == null) {
      _set(
        content: state.content,
        error: PriestAccessException(
          code == null && normalizePriestCode(input) != null
              ? 'LEGACY_CODE'
              : 'INVALID_CODE',
        ).message,
      );
      return true;
    }
    if (!_online || !_foreground) {
      _set(error: const PriestAccessException('OFFLINE').message);
      return false;
    }
    _invalidate(busy: true);
    final generation = _generation;
    String? error;
    final operation = () async {
      await _stopWatching();
      await _clearing;
      if (!_current(generation)) return;
      final uid = await gateway.ensureAnonymousSession();
      if (uid != _uid && _offlineSnapshot != null) {
        _cacheVisible = false;
        _set(registered: false, busy: true);
        await _discardOffline();
      }
      _uid = uid;
      if (!_current(generation)) return;
      final name = String.fromCharCodes(deviceName.trim().runes.take(120));
      if (await _accessSets.readMode(uid) != AccessSetsMode.canonical) {
        throw const PriestAccessException('INVALID_CODE');
      }
      if (!_current(generation)) return;
      _record['v2RulesUid'] = uid;
      await _save();
      if (!_current(generation)) return;
      await _accessSets.activate(uid, code, name);
    }();
    _activation = operation;
    try {
      await operation;
    } catch (failure) {
      _blockQuota(failure);
      error = failure is PriestAccessException
          ? failure.message
          : const PriestAccessException('SERVICE_UNAVAILABLE').message;
    } finally {
      // Activation may have recreated the named app during grant readback.
      // Rebind the local observer in the following refresh.
      if (offlineStorage != null) {
        await _sessionWatch?.cancel().catchError((Object _) {});
        _sessionWatch = null;
      }
      _activation = null;
    }
    if (mounted && generation == _generation && offlineStorage != null) {
      // A new code can add a set even while the old check is still fresh.
      _record.remove('catalogCheck');
    }
    if (_quotaBlocked) {
      await _failRead(const PriestAccessException('QUOTA_EXHAUSTED'));
      return true;
    }
    if (!_current(generation)) {
      if (mounted && _pending == null) _scheduleRetry();
      return true;
    }
    _set(error: error);
    await _refresh(activationError: error);
    return true;
  }

  Future<void> disable() async {
    if (!_ready) await initialize();
    if (!mounted || !_ready || _pending != null) return;
    _retry?.cancel();
    _retryAt = null;
    _record.remove('catalogCheck');
    _cacheVisible = false;
    _invalidate(busy: true);
    final generation = _generation;
    final activation = _activation;
    var durable = false;
    try {
      if (_uid == null && activation != null) {
        // An in-flight sign-in may be the only source of the pending UID.
        try {
          await activation;
        } catch (_) {}
      }
      if (!mounted) return;
      final uid = _uid ?? _record['verifiedUid'] as String?;
      _record.remove('verifiedUid');
      if (uid != null) _record['pendingDisableUid'] = uid;
      _set(registered: false, busy: true);
      try {
        await _save();
        durable = true;
      } catch (_) {
        // Try delivering the revoke even if writing the local intent fails.
      }
      try {
        await _discardOffline();
      } catch (_) {
        // Still attempt server revocation when local storage is unavailable.
      }
      if (activation != null) {
        try {
          await activation;
        } catch (_) {}
      }
      await _clearMemory();
      if (!_current(generation)) throw const PriestAccessException('OFFLINE');
      if (_quotaBlocked) throw const PriestAccessException('QUOTA_EXHAUSTED');
      await _flushRevocation();
      _set(registered: false);
    } catch (error) {
      _blockQuota(error);
      _set(
        registered: false,
        error: _quotaBlocked
            ? const PriestAccessException('QUOTA_EXHAUSTED').message
            : durable
            ? 'Доступ выключаны на гэтай прыладзе. Адкліканне будзе паўторана пры злучэнні.'
            : 'Не атрымалася захаваць адкліканне. Доступ выключаны; папрасіце адміністратара праверыць дазвол прылады.',
      );
      await _clearMemory();
      if (_pending != null) _scheduleRetry();
    }
  }

  void suspend({bool? online, bool? foreground}) {
    if ((online == null || online == _online) &&
        (foreground == null || foreground == _foreground)) {
      return;
    }
    ++_visibilityEpoch;
    _retry?.cancel();
    if (online != null) _online = online;
    if (foreground != null) _foreground = foreground;
    if (offlineStorage == null) {
      _invalidate();
      unawaited(_clearMemory());
    } else if (state.busy || state.catalogLoading) {
      // Keep native Auth observation and the last committed overlay. In-flight
      // grant reductions must still be consumed even if the app just paused.
      _set();
    }
  }

  Future<void> resume({bool? online, bool? foreground}) async {
    final changed =
        (online != null && online != _online) ||
        (foreground != null && foreground != _foreground);
    if (online != null) _online = online;
    if (foreground != null) _foreground = foreground;
    if (changed && _online && _foreground) {
      await _checking;
      if (offlineStorage != null) {
        await _checkIfDue();
      } else if (_confirmed == null) {
        await refresh();
      }
    }
  }

  Future<Map<String, dynamic>?> readPrayer(String id) async {
    final cached = state.content?.prayers[id];
    if (cached != null && _pending == null) return cached;
    if (state.offlineReady ||
        (offlineStorage != null && state.catalogLoading)) {
      return null;
    }
    final uid = _uid;
    final access = _confirmed;
    final generation = _generation;
    if (uid == null ||
        access == null ||
        _pending != null ||
        !_current(generation) ||
        !state.canLoadCatalog ||
        _quotaBlocked ||
        id.isEmpty ||
        id.contains('/')) {
      return null;
    }
    try {
      final prayer = access.mode == AccessSetsMode.canonical
          ? await _catalogSession!.readPrayer(id, state.publicContent!)
          : await gateway.readProtectedPrayer(uid, id);
      return _current(generation) ? prayer : null;
    } catch (error) {
      if (_current(generation)) {
        await _failRead(error);
      }
    }
    return null;
  }

  @override
  void dispose() {
    _retry?.cancel();
    ++_generation;
    unawaited(_stopWatching());
    unawaited(_sessionWatch?.cancel());
    super.dispose();
  }
}

final protectedPrayerProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, id) {
      ref.watch(
        priestAccessProvider.select(
          (state) => (
            state.generation,
            state.canLoadCatalog,
            state.content?.prayers[id],
          ),
        ),
      );
      return ref.read(priestAccessProvider.notifier).readPrayer(id);
    });
