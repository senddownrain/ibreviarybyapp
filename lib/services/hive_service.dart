import 'package:mybrev_flutter/services/mobile_environment.dart';
import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/widgets.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/content_migration.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/services/priest_access_policy.dart';
import 'package:mybrev_flutter/services/storage_recovery.dart';
import 'package:mybrev_flutter/models/psalmody_preferences.dart';
import 'package:mybrev_flutter/content/release_v1/mode.dart';

const kTemplatesBoxName = 'liturgicalTemplates';

/// What went wrong with local storage at launch (empty: nothing).
enum StorageIssue {
  /// `meta` was damaged and created again; nothing else was touched.
  metaRecreated,

  /// `meta` could not be opened: this session keeps it in memory only.
  metaVolatile,

  /// `settings` (preferences, favourites) could not be opened: its file is
  /// left untouched and this session's changes to it are not saved.
  settingsVolatile,

  /// `localPrayers` could not be opened: the same, for the own prayers only.
  localPrayersVolatile,

  /// An update overlay or the content journal could not be used.
  contentVolatile,
}

/// Local storage.
///
/// * Canonical content (Liturgy of the Hours, readings, prayers, songs, …)
///   ships with the app and is read through [ContentStore]; Hive keeps only
///   documents updated after the app was built (`content_<collection>`).
/// * Hive boxes of the reader's own data: `settings` (preferences,
///   highlights, favourites), `localPrayers`, `meta` (update bookkeeping).
class HiveService {
  static const metaBoxName = '${projectPrefix}meta';
  static const _localPrayersBoxName = 'localPrayers';
  static const _settingsBoxName = 'settings';

  /// `settings` key of the first-launch choice: [onboardingPending] on a new
  /// installation, [onboardingDone] after it. Installations older than the
  /// welcome screen have no key and never see it.
  static const onboardingKey = 'onboarding';
  static const onboardingPending = 'pending';
  static const onboardingDone = 'done';

  static late Box _meta;
  static late Box _localPrayers;
  static Box? _settings;

  /// Storage problems met by the last [init] (empty: none).
  static final Set<StorageIssue> storageIssues = {};

  /// Bookkeeping or content updates live in memory this session: nothing
  /// that depends on them (update checks, one-time migrations) may run.
  static bool get storageLimited =>
      storageIssues.contains(StorageIssue.metaVolatile) ||
      storageIssues.contains(StorageIssue.contentVolatile);

  /// What actually happened, in Belarusian, or null.
  static String? get storageNotice {
    final settings = storageIssues.contains(StorageIssue.settingsVolatile);
    final prayers = storageIssues.contains(StorageIssue.localPrayersVolatile);
    // Only what is really not saved is named.
    final unopened = switch ((settings, prayers)) {
      (true, true) => ('налады і ўласныя малітвы', 'налад і ўласных малітваў'),
      (true, false) => ('налады і абранае', 'налад і абранага'),
      (false, true) => ('уласныя малітвы', 'ўласных малітваў'),
      (false, false) => null,
    };
    final parts = [
      if (unopened != null)
        'Не ўдалося адкрыць ${unopened.$1}. Тэксты даступныя, але ў гэтым '
            'сеансе змены ${unopened.$2} не захаваюцца.'
      else if (storageIssues.contains(StorageIssue.metaRecreated))
        'Службовыя даныя праграмы былі пашкоджаныя і створаныя нанова. '
            'Налады і ўласныя малітвы не закранутыя.',
      if (storageIssues.contains(StorageIssue.metaVolatile))
        'Не ўдалося адкрыць службовыя даныя праграмы.',
      if (storageLimited) 'Абнаўленні тэкстаў часова недаступныя.',
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  static ContentStore get content => ContentStore.instance;

  /// The liturgical collections are decoded and readable.
  static bool get isCacheReady =>
      Hive.isBoxOpen(metaBoxName) && content.areLoaded(kLiturgicalCollections);

  static ContentCollection get prayersBox => content.collection('prayers');
  static ContentCollection get daysBox => content.collection('days');
  static ContentCollection get readingsBox => content.collection('readings');
  static ContentCollection get invitatoriumsBox =>
      content.collection('invitatoriums');
  static ContentCollection get completoriumsBox =>
      content.collection('completoriums');
  static ContentCollection get templatesBox =>
      content.collection(kTemplatesBoxName);
  static ContentCollection get prayerCategoriesBox =>
      content.collection('prayerCategories');
  static ContentCollection get songsBox => content.collection('songs');

  static Box get metaBox => _meta;
  static Box get localPrayersBox => _localPrayers;
  static bool get isSettingsReady =>
      (_settings?.isOpen ?? false) || Hive.isBoxOpen(_settingsBoxName);
  static Box get settingsBox => _settings ?? Hive.box(_settingsBoxName);

  /// The welcome screen still has to be answered.
  static bool get needsOnboarding =>
      isSettingsReady && settingsBox.get(onboardingKey) == onboardingPending;

  /// `liturgicalTemplates` by id (a handful of documents).
  static Map<String, Map<String, dynamic>> templates() => {
    for (final key in templatesBox.keys)
      if (templatesBox.get(key) case final Map raw)
        key: Map<String, dynamic>.from(raw),
  };

  /// Writes one entry of a plain Hive box (the Compendium copy).
  static Future<void> putCached(String box, dynamic key, Object data) =>
      Hive.box(box).put(key, data);

  static Future<void> removeCached(String box, dynamic key) =>
      Hive.box(box).delete(key);

  /// Opens storage. [loadBundle] false (tests): the content starts empty
  /// and is seeded through the collections' `put`. [detectFirstLaunch] is on
  /// in the app and off for tests with their own [path], unless asked for.
  static Future<void> init({
    String? path,
    AssetBundle? bundle,
    bool? loadBundle,
    bool? detectFirstLaunch,
  }) async {
    if (path == null) {
      await Hive.initFlutter();
    } else {
      Hive.init(path);
    }
    storageIssues.clear();
    if (detectFirstLaunch ?? path == null) {
      try {
        await _markFirstLaunch();
      } catch (_) {
        // `settings` is opened (or isolated) just below.
      }
    }
    // A box that cannot be opened never blocks the launch and is never
    // cleared: the reader's own data stays on disk as it is, this session
    // works in memory. Only `meta` (bookkeeping that is produced again) may
    // be rebuilt, and only when its own file is confirmed damaged.
    _settings = await openBoxOrVolatile(
      _settingsBoxName,
      onVolatile: (_) => storageIssues.add(StorageIssue.settingsVolatile),
    );
    _localPrayers = await openBoxOrVolatile(
      _localPrayersBoxName,
      onVolatile: (_) => storageIssues.add(StorageIssue.localPrayersVolatile),
    );
    final (meta, metaState) = await openRecoverableBox(
      metaBoxName,
      directory: path ?? _diskDirectory(),
    );
    _meta = meta;
    switch (metaState) {
      case RecoverableBoxState.opened:
        break;
      case RecoverableBoxState.recreated:
        storageIssues.add(StorageIssue.metaRecreated);
      case RecoverableBoxState.volatile:
        storageIssues.add(StorageIssue.metaVolatile);
    }
    // main awaits init before constructing ProviderScope. Complete the one-key
    // migration here, where write/flush failures propagate to the initializer;
    // synchronous settings reads must never start unobserved disk writes.
    final settings = _settings!;
    final psalmodyMode = resolvePsalmodyMode(
      storedMode: settings.get('psalmodyMode'),
      legacyLayout: settings.get('psalmVerseLayout'),
      legacyBreakMode: settings.get('psalmMarkerBreakMode'),
    );
    if (settings.get('psalmodyMode') != psalmodyMode.name) {
      try {
        await settings.put('psalmodyMode', psalmodyMode.name);
        await settings.flush();
      } catch (error) {
        // A full or read-only disk must not block the launch; the mode is
        // resolved again from the same keys next time.
        debugPrint('[Storage] psalmody migration deferred: $error');
      }
    }
    final withBundle = loadBundle ?? path == null;
    content.releaseV1Mode =
        kContentDeliveryMode == ContentDeliveryMode.releaseV1;
    await content.open(
      bundle: bundle,
      loadBundle: withBundle,
      onVolatile: (_) => storageIssues.add(StorageIssue.contentVolatile),
    );
    if (withBundle) {
      // The manifest (a few KB) is needed synchronously; the prayer texts
      // are decoded only when first read, and every reader of `prayers` or
      // `prayerCategories` waits for the cleanup below first.
      await content.ensureManifest();
      content.guardCollections(const [
        'prayers',
        'prayerCategories',
      ], _sanitizePublicPrayerCache);
    }
    if (withBundle) {
      // In the app (no test path) the open screen draws its text first.
      content.preloadAll(
        beforeRest: path == null
            ? () => WidgetsBinding.instance.endOfFrame
            : null,
      );
    }
    if (!withBundle) {
      // Tests start on the current model.
      await _meta.put(kContentModelKey, kContentModel);
    }
  }

  /// Directory of the Hive files (the reader's boxes opened from disk).
  static String? _diskDirectory() {
    for (final box in [_settings, _localPrayers]) {
      final path = box?.path;
      if (path != null && path.isNotEmpty) return File(path).parent.path;
    }
    return null;
  }

  /// Removes protected texts that a former public sync may have left behind.
  /// User prayers, settings and favourite IDs are never touched. Runs once
  /// per launch, after the prayer baselines are decoded and before anyone
  /// reads them.
  static Future<void> _sanitizePublicPrayerCache() async {
    if (!content.publicPrayerCacheAvailable) {
      throw StateError('Public prayer cache is unavailable');
    }
    final cleanup = PriestCacheCleanup.fromManifest(content.bundleManifest);
    // Older builds could mark an in-memory cleanup as complete.
    final sanitizedKey = 'priestPublicCacheSanitizedDurable${cleanup.digest}';
    final migrationNeeded = _meta.get(sanitizedKey) != true;
    final policy = PriestAccessPolicy({
      for (final id in prayerCategoriesBox.keys)
        id: {
          ...Map<String, dynamic>.from(prayerCategoriesBox.get(id) as Map),
          if (migrationNeeded && cleanup.categories.contains(id))
            'priestOnly': true,
        },
    });
    final restricted = {
      for (final id in prayersBox.keys)
        if (policy.prayerRestricted(prayersBox.get(id) as Map, id: id) ||
            (migrationNeeded && cleanup.prayers.contains(id)))
          id: null,
    };
    final restrictedCategories = {
      for (final id in prayerCategoriesBox.keys)
        if (policy.categoryRestricted(id)) id: null,
    };
    if (restricted.isNotEmpty) {
      await prayersBox.applyUpdate(
        restricted,
        {},
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    if (restrictedCategories.isNotEmpty) {
      await prayerCategoriesBox.applyUpdate(
        restrictedCategories,
        {},
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    // Also discard old, already-deleted frames on the first upgrade to this
    // access model; Hive's visible keys alone cannot find those frames.
    if (restricted.isNotEmpty ||
        restrictedCategories.isNotEmpty ||
        migrationNeeded) {
      await prayersBox.compactOverlay();
      await prayerCategoriesBox.compactOverlay();
      final staging = Hive.box(ContentStore.stagingBoxName);
      await staging.compact();
      await staging.flush();
      if (content.publicPrayerCacheAvailable &&
          !storageIssues.contains(StorageIssue.metaVolatile)) {
        await _meta.put(sanitizedKey, true);
        await _meta.flush();
      }
    }
  }

  /// Every version so far opened the `meta` box on each launch, so its absence
  /// means a new installation, even when no setting was ever changed. Must run
  /// before `meta` is opened: the durable marker then survives a launch that is
  /// interrupted before the person answers.
  static Future<void> _markFirstLaunch() async {
    if (await Hive.boxExists(metaBoxName) ||
        (devMobile && await Hive.boxExists('meta'))) {
      return;
    }
    final settings = await Hive.openBox(_settingsBoxName);
    if (settings.isNotEmpty) return;
    await settings.put(onboardingKey, onboardingPending);
    await settings.flush();
  }

  /// The former download cache is read once and removed — after the first
  /// frame and after the liturgical texts are decoded, so it never delays
  /// the first screen (a full old database is large).
  static Future<void> migrateFormerCache() async {
    if (devMobile) return;
    await WidgetsBinding.instance.endOfFrame;
    // The former boxes are deleted after the move: never into memory.
    if (storageLimited) return;
    await content.ensureLoaded(kLiturgicalCollections);
    await ContentMigration(_meta).run();
  }

  /// Former Firestore prayer reads also populated the SDK's disk cache.
  /// Canonical offline content lives in ContentStore; this duplicate cache
  /// can be cleared once without removing user data or the public corpus.
  static Future<void> sanitizeLegacyFirestoreCache(
    Future<void> Function() clearPersistence,
  ) async {
    // A marker kept in memory would clear the SDK cache at every launch.
    if (storageIssues.contains(StorageIssue.metaVolatile)) return;
    final cleanup = PriestCacheCleanup.fromManifest(content.bundleManifest);
    final key = 'priestFirestoreCacheSanitized${cleanup.digest}';
    if (_meta.get(key) == true) return;
    await clearPersistence();
    await _meta.put(key, true);
  }

  static bool? getMetaFlag(String key) => _meta.get(key) as bool?;

  static Future<void> setMetaFlag(String key, bool value) async {
    await _meta.put(key, value);
  }

  static DateTime? getMetaTime(String key) =>
      DateTime.tryParse(_meta.get(key)?.toString() ?? '');

  static Future<void> setMetaTime(String key, DateTime time) =>
      _meta.put(key, time.toIso8601String());
}
