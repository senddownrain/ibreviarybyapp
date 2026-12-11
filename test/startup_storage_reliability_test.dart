// B9 (FL-05, FL-01): a damaged or unavailable Hive box never blocks the
// launch nor erases the reader's data, and the prayer texts are decoded on
// first use instead of before the first screen.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
// Only to write one well-formed frame of a type this app never registered:
// the exact damage Hive refuses to read (not repaired by crash recovery).
// ignore: implementation_imports
import 'package:hive/src/binary/binary_writer_impl.dart';
// ignore: implementation_imports
import 'package:hive/src/binary/frame.dart';
// ignore: implementation_imports
import 'package:hive/src/registry/type_registry_impl.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/services/hive_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('b9-startup-');
  });
  tearDown(() async {
    await HiveService.content.idle();
    await Hive.close();
    await temp.delete(recursive: true);
  });

  /// One launch on [temp] with the real bundle.
  Future<void> launch({AssetBundle? bundle}) => HiveService.init(
    path: temp.path,
    bundle: bundle,
    loadBundle: true,
    detectFirstLaunch: true,
  );

  Future<void> relaunch({AssetBundle? bundle}) async {
    await HiveService.content.idle();
    await Hive.close();
    await launch(bundle: bundle);
  }

  /// The reader's own data, written through the app's boxes.
  Future<void> seedUserData() async {
    await HiveService.settingsBox.put('favoriteIds', ['a', 'b']);
    await HiveService.settingsBox.put('fontScale', 1.3);
    await HiveService.localPrayersBox.put('mine', {'text': 'PERSONAL'});
    await HiveService.metaBox.put('contentUpdateVersion', 42);
  }

  Map<String, List<int>> userFiles() => {
    for (final name in ['settings.hive', 'localprayers.hive'])
      name: File('${temp.path}/$name').readAsBytesSync(),
  };

  void expectUserData() {
    expect(HiveService.settingsBox.get('favoriteIds'), ['a', 'b']);
    expect(HiveService.settingsBox.get('fontScale'), 1.3);
    expect(HiveService.localPrayersBox.get('mine'), {'text': 'PERSONAL'});
  }

  test('first and repeat launch: prayers are not decoded before the first '
      'screen; first use decodes once for concurrent readers', () async {
    final bundle = _CountingBundle();
    await launch(bundle: bundle);
    expect(HiveService.storageIssues, isEmpty);
    expect(HiveService.storageNotice, isNull);
    expect(HiveService.needsOnboarding, isTrue);
    // The manifest is read; the prayer texts are not.
    expect(HiveService.content.bundleManifest, isNotNull);
    expect(bundle.loads('prayers'), 0);
    expect(HiveService.content.isLoaded('prayers'), isFalse);

    await Future.wait([
      HiveService.content.ensureLoaded(['prayers', 'prayerCategories']),
      HiveService.content.ensureLoaded(['prayers']),
      HiveService.content.ensureLoaded(['prayerCategories']),
    ]);
    expect(bundle.loads('prayers'), 1);
    expect(bundle.loads('prayerCategories'), 1);
    // Offline: the bundled public catalog, with no network at all.
    expect(HiveService.prayersBox.length, greaterThan(100));
    expect(HiveService.prayerCategoriesBox.isNotEmpty, isTrue);
    await seedUserData();

    await relaunch();
    expect(HiveService.storageIssues, isEmpty);
    expect(HiveService.needsOnboarding, isTrue);
    expectUserData();
    expect(HiveService.metaBox.get('contentUpdateVersion'), 42);
  });

  test('a failed decode is not an empty catalog and can be retried', () async {
    final bundle = _CountingBundle(failFirst: 'prayers');
    await launch(bundle: bundle);
    await expectLater(
      HiveService.content.ensureLoaded(['prayers', 'prayerCategories']),
      throwsA(isA<StateError>()),
    );
    expect(HiveService.content.isLoaded('prayers'), isFalse);

    await HiveService.content.ensureLoaded(['prayers', 'prayerCategories']);
    expect(HiveService.content.isLoaded('prayers'), isTrue);
    expect(HiveService.prayersBox.length, greaterThan(100));
  });

  test('every reader of the prayer group waits for the protected-text '
      'cleanup, also when only the categories are asked for', () async {
    final manifest =
        jsonDecode(File('assets/content/manifest.json').readAsStringSync())
            as Map<String, dynamic>;
    final protectedId = PriestCacheCleanup.fromManifest(manifest).prayers.first;
    await launch();
    await HiveService.content.ensureLoaded(['prayers', 'prayerCategories']);
    // A former public sync left a protected text in the overlay.
    await HiveService.prayersBox.put(protectedId, {
      'text': 'PRIVATE-SENTINEL',
      'priestOnly': false,
    }, version: DateTime.now().millisecondsSinceEpoch + 86400000);
    await HiveService.metaBox.deleteAll(
      HiveService.metaBox.keys
          .where((key) => '$key'.startsWith('priestPublicCacheSanitized'))
          .toList(),
    );

    await relaunch();
    await HiveService.content.ensureLoaded(['prayerCategories']);
    expect(HiveService.prayersBox.get(protectedId), isNull);
  });

  test('a damaged meta.hive is set aside and rebuilt; the launch completes '
      'and nothing else changes', () async {
    await launch();
    await seedUserData();
    await relaunch();
    await HiveService.content.idle();
    await Hive.close();
    final before = userFiles();
    final meta = File('${temp.path}/meta.hive');
    meta.writeAsBytesSync(_unreadableFrame());

    await launch();
    expect(HiveService.storageIssues, {StorageIssue.metaRecreated});
    expect(HiveService.storageLimited, isFalse);
    expect(HiveService.storageNotice, contains('не закранутыя'));
    expect(File('${meta.path}.corrupt').readAsBytesSync(), _unreadableFrame());
    expect(HiveService.metaBox.get('contentUpdateVersion'), isNull);
    expectUserData();
    // The bundle still reads: the public catalog after the rebuild.
    await HiveService.content.ensureLoaded(['prayers', 'prayerCategories']);
    expect(HiveService.prayersBox.length, greaterThan(100));
    await HiveService.content.idle();
    await Hive.close();
    expect(userFiles(), before);

    // The rebuilt box is healthy: no second recovery, one diagnostic copy.
    await launch();
    expect(HiveService.storageIssues, isEmpty);
    expect(temp.listSync().where((f) => f.path.endsWith('.corrupt')).length, 1);
  });

  test('settings that cannot be opened are neither erased nor written; the '
      'session works in memory and says so', () async {
    await launch();
    await seedUserData();
    await HiveService.content.idle();
    await Hive.close();
    // An I/O failure (not corruption): the path is not a readable file.
    final settings = File('${temp.path}/settings.hive');
    final saved = settings.readAsBytesSync();
    settings.deleteSync();
    Directory(settings.path).createSync();

    await launch();
    expect(HiveService.storageIssues, {StorageIssue.settingsVolatile});
    expect(HiveService.storageNotice, contains('налад і абранага'));
    expect(HiveService.storageNotice, isNot(contains('малітваў')));
    expect(HiveService.localPrayersBox.get('mine'), {'text': 'PERSONAL'});
    expect(HiveService.metaBox.get('contentUpdateVersion'), 42);
    await HiveService.settingsBox.put('favoriteIds', ['session-only']);
    await HiveService.content.ensureLoaded(['prayers', 'prayerCategories']);
    expect(HiveService.prayersBox.length, greaterThan(100));
    await HiveService.content.idle();
    await Hive.close();
    expect(Directory(settings.path).existsSync(), isTrue);
    expect(temp.listSync().where((f) => f.path.endsWith('.corrupt')), isEmpty);

    // Storage repaired outside the app: the original data is all there.
    Directory(settings.path).deleteSync();
    settings.writeAsBytesSync(saved);
    await launch();
    expect(HiveService.storageIssues, isEmpty);
    expectUserData();
  });

  test('unavailable own prayers: the notice names only them, and settings '
      'are still saved', () async {
    await launch();
    await seedUserData();
    await HiveService.content.idle();
    await Hive.close();
    final prayers = File('${temp.path}/localprayers.hive');
    final saved = prayers.readAsBytesSync();
    prayers.deleteSync();
    Directory(prayers.path).createSync();

    await launch();
    expect(HiveService.storageIssues, {StorageIssue.localPrayersVolatile});
    expect(HiveService.storageNotice, contains('ўласных малітваў'));
    expect(HiveService.storageNotice, isNot(contains('налад')));
    await HiveService.settingsBox.put('fontScale', 1.5);
    await HiveService.content.idle();
    await Hive.close();

    Directory(prayers.path).deleteSync();
    prayers.writeAsBytesSync(saved);
    await launch();
    expect(HiveService.settingsBox.get('fontScale'), 1.5);
    expect(HiveService.localPrayersBox.get('mine'), {'text': 'PERSONAL'});
  });

  test('meta that cannot be opened (not damaged) is never reset: memory only, '
      'no update bookkeeping, protected texts still removed', () async {
    final manifest =
        jsonDecode(File('assets/content/manifest.json').readAsStringSync())
            as Map<String, dynamic>;
    final protectedId = PriestCacheCleanup.fromManifest(manifest).prayers.first;
    await launch();
    await seedUserData();
    await HiveService.content.ensureLoaded(['prayers', 'prayerCategories']);
    await HiveService.prayersBox.put(protectedId, {
      'text': 'PRIVATE-SENTINEL',
      'priestOnly': false,
    }, version: DateTime.now().millisecondsSinceEpoch + 86400000);
    await HiveService.prayersBox.put(
      'b9-public-overlay',
      {'text': 'PUBLIC-SENTINEL'},
      version: DateTime.now().millisecondsSinceEpoch + 86400000,
    );
    await HiveService.content.idle();
    await Hive.close();
    final meta = File('${temp.path}/meta.hive');
    meta.deleteSync();
    Directory(meta.path).createSync();

    await launch();
    expect(HiveService.storageIssues, {StorageIssue.metaVolatile});
    expect(HiveService.storageLimited, isTrue);
    expect(HiveService.storageNotice, contains('службовыя даныя'));
    expect(HiveService.storageNotice, contains('Абнаўленні тэкстаў'));
    expect(HiveService.storageNotice, isNot(contains('ўбудаваныя тэксты')));
    expect(HiveService.storageNotice, isNot(contains('не закранутыя')));
    expectUserData();
    var clears = 0;
    await HiveService.sanitizeLegacyFirestoreCache(() async => clears++);
    expect(clears, 0);
    // Not sanitized according to the (unreadable) marker: cleaned again.
    await HiveService.content.ensureLoaded(['prayers', 'prayerCategories']);
    expect(HiveService.prayersBox.get(protectedId), isNull);
    expect(HiveService.prayersBox.get('b9-public-overlay'), {
      'text': 'PUBLIC-SENTINEL',
    });
    await HiveService.content.idle();
    await Hive.close();
    expect(Directory(meta.path).existsSync(), isTrue);
    expect(File('${meta.path}.corrupt').existsSync(), isFalse);
  });
  test('an interrupted update is never half applied nor dropped when one of '
      'its overlays cannot be opened', () async {
    final newer = DateTime.now().millisecondsSinceEpoch + 86400000;
    final ops = <String, Map<String, Map<String, dynamic>?>>{
      for (final name in ['days', 'songs'])
        name: {
          'b9-probe': {
            'd': {'text': 'NEW-$name'},
            'h': null,
            'v': newer,
          },
        },
    };
    await launch();
    // The app dies after the READY marker, before the overlays are written.
    await HiveService.content.commit(
      ops,
      newer,
      stopAfter: ContentCommitPhase.ready,
    );
    await HiveService.content.idle();
    await Hive.close();
    final days = File('${temp.path}/content_days.hive');
    final saved = days.readAsBytesSync();
    days.deleteSync();
    Directory(days.path).createSync();

    await launch();
    expect(HiveService.storageIssues, {StorageIssue.contentVolatile});
    await HiveService.content.ensureLoaded(['days', 'songs']);
    // Neither collection of the generation is shown: the bundle for both.
    expect(HiveService.daysBox.get('b9-probe'), isNull);
    expect(HiveService.songsBox.get('b9-probe'), isNull);
    // Another commit must not overwrite the pending generation.
    await expectLater(
      HiveService.content.commit(ops, newer),
      throwsA(isA<StateError>()),
    );
    await HiveService.content.idle();
    await Hive.close();

    // Storage repaired: the whole generation is finished.
    Directory(days.path).deleteSync();
    days.writeAsBytesSync(saved);
    await launch();
    await HiveService.content.ensureLoaded(['days', 'songs']);
    expect(HiveService.daysBox.get('b9-probe'), {'text': 'NEW-days'});
    expect(HiveService.songsBox.get('b9-probe'), {'text': 'NEW-songs'});
  });

  test(
    'a write failure of a box opened here still reaches its caller',
    () async {
      await launch();
      // Hive cannot serialise an unregistered type: the error must come back
      // through the future, not vanish in the opening's error zone.
      await expectLater(
        HiveService.settingsBox.put('b9-probe', Object()),
        throwsA(isA<HiveError>()),
      );
    },
  );
}

/// A well-formed Hive frame (valid length and checksum) whose value has a
/// type id the app never registers: Hive refuses to open such a box.
List<int> _unreadableFrame() {
  final registry = TypeRegistryImpl()..registerAdapter(_ForeignAdapter());
  final writer = BinaryWriterImpl(registry)
    ..writeFrame(Frame('contentUpdateVersion', const _Foreign()));
  return writer.toBytes();
}

class _Foreign {
  const _Foreign();
}

class _ForeignAdapter extends TypeAdapter<_Foreign> {
  @override
  final int typeId = 200;

  @override
  _Foreign read(BinaryReader reader) => const _Foreign();

  @override
  void write(BinaryWriter writer, _Foreign obj) => writer.writeByte(1);
}

/// The real bundle, counting collection reads; [failFirst] fails once.
class _CountingBundle extends CachingAssetBundle {
  _CountingBundle({this.failFirst});

  final String? failFirst;
  final Map<String, int> _loads = {};

  int loads(String collection) => _loads['$collection.json.gz'] ?? 0;

  @override
  Future<ByteData> load(String key) async {
    final name = key.split('/').last;
    final count = _loads[name] = (_loads[name] ?? 0) + 1;
    if (failFirst != null && name == '$failFirst.json.gz' && count == 1) {
      throw StateError('Simulated asset read failure');
    }
    return rootBundle.load(key);
  }
}
