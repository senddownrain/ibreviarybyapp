import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_plans/platform/bible_plan_private_storage.dart';
import 'package:mybrev_flutter/bible_plans/platform/fake_bible_plan_private_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('mybrev/bible-plans-private');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const native = NativeBiblePlanPrivateStorage();
  const dev = bool.fromEnvironment('MYBREV_DEV_MOBILE');
  const path = dev
      ? '/synthetic/malitounik-dev-bible-plans-private-v1'
      : '/synthetic/bible-plans-private-v1';

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('web and desktop do not request native plan storage', () async {
    debugDefaultTargetPlatformOverride = kIsWeb
        ? TargetPlatform.android
        : TargetPlatform.windows;
    var nativeCalls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async => nativeCalls++);

    final access = await native.resolve();
    expect(access, isA<BiblePlanStorageUnavailable>());
    expect(
      (access as BiblePlanStorageUnavailable).reason,
      BiblePlanStorageFailure.unsupportedPlatform,
    );
    expect(nativeCalls, 0);
  });

  test('an explicitly injected fake uses only fixture access', () async {
    const unavailable = BiblePlanStorageUnavailable(
      BiblePlanStorageFailure.protectionUnavailable,
    );
    expect(
      await const FakeBiblePlanPrivateStorage(unavailable).resolve(),
      same(unavailable),
    );
  });

  if (kIsWeb) return;

  test(
    'returns a directory with a Hive cipher for the selected project',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final key = Uint8List.fromList(List.generate(32, (index) => index));
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'resolve');
        expect(call.arguments, {'environment': dev ? 'dev' : 'default'});
        return {'path': path, 'key': key};
      });

      final access = await native.resolve() as BiblePlanStorageReady;
      expect(access.path, path);
      expect(
        access.encryptionCipher.calculateKeyCrc(),
        HiveAesCipher(key).calculateKeyCrc(),
      );
    },
  );

  test('invalid or incomplete native responses never grant storage', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final key = Uint8List(32);
    for (final reply in <Object?>[
      null,
      1,
      {'path': 'relative/bible-plans-private-v1', 'key': key},
      {'path': '/synthetic/Documents', 'key': key},
      {'path': '/synthetic/protected-prayers-v1', 'key': key},
      {
        'path': dev
            ? '/synthetic/bible-plans-private-v1'
            : '/synthetic/malitounik-dev-bible-plans-private-v1',
        'key': key,
      },
      {'path': path},
      {'path': path, 'key': Uint8List(31)},
      {'path': path, 'key': List<int>.filled(32, 0)},
    ]) {
      messenger.setMockMethodCallHandler(channel, (_) async => reply);
      final access = await native.resolve() as BiblePlanStorageUnavailable;
      expect(access.reason, BiblePlanStorageFailure.protectionUnavailable);
    }
  });

  test('missing channel and native protection failure fail closed', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final missing = await native.resolve() as BiblePlanStorageUnavailable;
    expect(missing.reason, BiblePlanStorageFailure.protectionUnavailable);

    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'STORAGE');
    });
    final broken = await native.resolve() as BiblePlanStorageUnavailable;
    expect(broken.reason, BiblePlanStorageFailure.protectionUnavailable);
  });
}
