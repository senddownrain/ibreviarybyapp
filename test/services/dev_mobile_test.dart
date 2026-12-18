import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/object_cache.dart';
import 'package:mybrev_flutter/providers/admin_songbook_access_provider.dart';
import 'package:mybrev_flutter/services/firebase_bootstrap.dart';
import 'package:mybrev_flutter/services/firebase_priest_access.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';

void main() {
  test('DEV rejects cross-project IDs, missing transport and wrong origin', () {
    void check({
      bool apple = false,
      String project = 'malitounik-dev',
      String root = devRoot,
      String mode = 'release-v1',
      String transport = 'release-v1',
      String? id,
      String bundle = 'by.mybrev.testflight2026',
    }) {
      checkDevMobile(
        apple ? TargetPlatform.iOS : TargetPlatform.android,
        FirebaseOptions(
          apiKey: 'fake',
          appId:
              id ??
              (apple
                  ? '1:1014733316034:ios:b7888019eeb8de6f2ec05b'
                  : '1:1014733316034:android:e3d82eafa4759b2a2ec05b'),
          messagingSenderId: '1014733316034',
          projectId: project,
          iosBundleId: bundle,
        ),
        mode: mode,
        transport: transport,
        root: root,
      );
    }

    check();
    check(apple: true);
    expect(() => check(id: 'wrong'), throwsStateError);
    expect(
      () => check(apple: true, bundle: 'com.prayerbook.app'),
      throwsStateError,
    );
    expect(() => check(project: 'ibreviaryby'), throwsStateError);
    expect(
      () => check(root: 'https://malitounik.by/content-release/v1/'),
      throwsStateError,
    );
    expect(() => check(transport: ''), throwsStateError);
    expect(() => check(mode: 'legacy'), throwsStateError);
  });
  test(
    'upgrading keeps personal data without old content, journal or grants',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      Hive.init(dir.path);
      for (final name in [
        'meta',
        'content_generation',
        'content_staging',
        'content_prayers',
        'content_release_v1_objects',
        'settings',
        'localPrayers',
      ]) {
        await (await Hive.openBox(name)).put('previous', true);
      }
      await Hive.close();
      await HiveService.init(path: dir.path, loadBundle: false);
      expect(HiveService.settingsBox.get('previous'), true);
      expect(HiveService.localPrayersBox.get('previous'), true);
      expect(HiveService.metaBox.get('previous'), isNull);
      expect(HiveService.prayersBox.get('previous'), isNull);
      for (final name in [
        ContentStore.generationBoxName,
        ContentStore.stagingBoxName,
        HiveReleaseV1ObjectCache.defaultBoxName,
        FirebasePriestAccess.appName,
      ]) {
        expect(name, startsWith('malitounik-dev-'));
      }
      expect(legacyAdminUids, isEmpty);
    },
    skip: !devMobile,
  );
}
