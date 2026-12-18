import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';

/// Read the packaged native configuration, without any test options fallback.
Future<void> ensureProductionFirebaseInitialized({
  Future<FirebaseApp> Function()? initialize,
}) async {
  const transport = String.fromEnvironment('MYBREV_MOBILE_TRANSPORT');
  const contentMode = String.fromEnvironment(
    'CONTENT_DELIVERY_MODE',
    defaultValue: 'legacy',
  );
  const contentRoot = String.fromEnvironment('CONTENT_RELEASE_V1_ROOT');
  final legacy =
      transport == 'legacy' && contentMode == 'legacy' && contentRoot.isEmpty;
  final mobileV1 =
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      transport == 'release-v1' &&
      contentMode == 'release-v1' &&
      contentRoot == kReleaseV1DefaultRoot;
  if (kIsWeb || !kReleaseMode || !(legacy || mobileV1)) {
    throw StateError(
      'Production Firebase requires an approved native release configuration.',
    );
  }
  final appId = switch (defaultTargetPlatform) {
    TargetPlatform.android => '1:344097781816:android:0abc7ca8ffe10c33fd8ecd',
    TargetPlatform.iOS => '1:344097781816:ios:f87b56afc388c0e2fd8ecd',
    _ => throw UnsupportedError('Production Firebase requires Android or iOS.'),
  };
  final app = await (initialize ?? Firebase.initializeApp)();
  final options = app.options;
  if (options.appId != appId ||
      options.projectId != 'ibreviaryby' ||
      options.messagingSenderId != '344097781816' ||
      (defaultTargetPlatform == TargetPlatform.iOS &&
          options.iosBundleId != 'com.prayerbook.app')) {
    throw StateError('The packaged Firebase app is not the production app.');
  }
}

/// Initializes the default Firebase app, tolerating one created natively.
///
/// On iOS the native layer may create `[DEFAULT]` from
/// `GoogleService-Info.plist` before Dart runs. Passing different options
/// (the debug-only emulator options) then fails with `core/duplicate-app`.
/// The native app is already registered by that point, so it is reused.
Future<void> ensureFirebaseInitialized({
  required FirebaseOptions options,
  Future<void> Function(FirebaseOptions options)? initialize,
  FirebaseApp Function()? defaultApp,
}) async {
  try {
    await (initialize ?? (o) => Firebase.initializeApp(options: o))(options);
  } on FirebaseException catch (e) {
    if (e.code != 'duplicate-app') rethrow;
    (defaultApp ?? Firebase.app)();
  }
}

FirebaseApp get clientApp =>
    devMobile ? Firebase.app('malitounik-dev') : Firebase.app();
FirebaseAuth get clientAuth => devMobile
    ? FirebaseAuth.instanceFor(app: clientApp)
    : FirebaseAuth.instance;
FirebaseFirestore get clientDb => devMobile
    ? FirebaseFirestore.instanceFor(app: clientApp)
    : FirebaseFirestore.instance;

void checkDevMobile(
  TargetPlatform platform,
  FirebaseOptions options, {
  required String mode,
  required String transport,
  required String root,
}) {
  final expected = switch (platform) {
    TargetPlatform.android => '1:1014733316034:android:e3d82eafa4759b2a2ec05b',
    TargetPlatform.iOS => '1:1014733316034:ios:b7888019eeb8de6f2ec05b',
    _ => throw UnsupportedError('DEV mobile requires Android or iOS'),
  };
  if (mode != 'release-v1' ||
      transport != mode ||
      root != devRoot ||
      options.projectId != 'malitounik-dev' ||
      options.messagingSenderId != '1014733316034' ||
      options.appId != expected ||
      (platform == TargetPlatform.iOS &&
          options.iosBundleId != 'by.mybrev.testflight2026')) {
    throw StateError('Invalid DEV mobile configuration');
  }
}

Future<void> initializeDevMobile() async {
  // Native build guards validate SDK inputs before packaging. A separate app
  // name also partitions persistent Auth (including the iOS Keychain).
  final packaged = await Firebase.initializeApp();
  checkDevMobile(
    defaultTargetPlatform,
    packaged.options,
    mode: const String.fromEnvironment('CONTENT_DELIVERY_MODE'),
    transport: const String.fromEnvironment('MYBREV_MOBILE_TRANSPORT'),
    root: const String.fromEnvironment('CONTENT_RELEASE_V1_ROOT'),
  );
  await Firebase.initializeApp(
    name: 'malitounik-dev',
    options: packaged.options,
  );
}
