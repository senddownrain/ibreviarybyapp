import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mybrev_flutter/bible_plans/platform/bible_plan_private_storage.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // Use a disposable installation with the synthetic config. Update the same
  // installation for the reopen pass. Flutter's integration test runner
  // uninstalls the app when it finishes, flutter drive can keep it.
  const fixtures = bool.fromEnvironment('PRIEST_USE_EMULATORS');
  const reopen = bool.fromEnvironment('BIBLE_PLAN_SMOKE_REOPEN');
  const boxName = 'bible_02p_privacy_smoke';
  const marker = 'synthetic 02P marker';
  final root = Platform.isIOS ? '/Library/Application Support' : '/no_backup';

  testWidgets('plan storage uses a separate native path and persistent key', (
    _,
  ) async {
    const prayersChannel = MethodChannel('mybrev/protected-catalog');
    final prayers = await prayersChannel.invokeMethod<String>('directory');
    expect(prayers?.endsWith('$root/protected-prayers-v1'), isTrue);

    const legacyChannel = MethodChannel('mybrev/android-personal-v71');
    // The production-only reader is deliberately absent in the fixture APK.
    await expectLater(
      legacyChannel.invokeMethod<Object?>('prayers', 0),
      throwsA(isA<MissingPluginException>()),
    );

    const native = NativeBiblePlanPrivateStorage();
    final storage = await native.resolve() as BiblePlanStorageReady;
    expect(storage.path.endsWith('$root/bible-plans-private-v1'), isTrue);
    expect(await Directory(storage.path).exists(), isTrue);
    expect(storage.path != prayers, isTrue);

    const plansChannel = MethodChannel('mybrev/bible-plans-private');
    final dev = await plansChannel.invokeMapMethod<String, Object?>('resolve', {
      'environment': 'dev',
    });
    final devPath = dev?['path'] as String;
    final devKey = dev?['key'] as Uint8List;
    final again = await plansChannel.invokeMapMethod<String, Object?>(
      'resolve',
      {'environment': 'default'},
    );
    expect(again?['path'], storage.path);
    expect(
      HiveAesCipher(again?['key'] as Uint8List).calculateKeyCrc(),
      storage.encryptionCipher.calculateKeyCrc(),
    );
    expect(
      devPath.endsWith('$root/malitounik-dev-bible-plans-private-v1'),
      isTrue,
    );
    expect(devKey.length, 32);

    final probe = File('${storage.path}/$boxName.hive');
    expect(await probe.exists(), reopen);
    final box = await Hive.openBox<String>(
      boxName,
      path: storage.path,
      encryptionCipher: storage.encryptionCipher,
      crashRecovery: false,
    );
    try {
      if (reopen) {
        expect(box.get('marker') == marker, isTrue);
      } else {
        await box.put('marker', marker);
        await box.flush();
      }
    } finally {
      await box.close();
    }
    Future<Box<String>> openWithDevKey() => Hive.openBox<String>(
      boxName,
      path: storage.path,
      encryptionCipher: HiveAesCipher(devKey),
      crashRecovery: false,
    );
    // Observe both futures Hive reports when an encrypted open fails.
    await Future.wait([
      expectLater(openWithDevKey(), throwsA(isA<HiveError>())),
      expectLater(openWithDevKey(), throwsA(isA<HiveError>())),
    ]);
    if (Platform.isIOS) {
      // Data without its marker must be refused and left untouched.
      final id = File('$devPath/install-id');
      final kept = File('$devPath/kept.hive');
      await id.rename('$devPath/moved-id');
      await kept.writeAsString('synthetic');
      await expectLater(
        plansChannel.invokeMethod<Object?>('resolve', {'environment': 'dev'}),
        throwsA(isA<PlatformException>()),
      );
      expect(await kept.readAsString(), 'synthetic');
      await kept.delete();
      await File('$devPath/moved-id').rename(id.path);
      final restored = await plansChannel.invokeMapMethod<String, Object?>(
        'resolve',
        {'environment': 'dev'},
      );
      expect(restored?['key'], devKey);
    }
  }, skip: !fixtures);
}
