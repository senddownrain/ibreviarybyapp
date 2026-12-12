import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Read the packaged native configuration, without any test options fallback.
Future<void> ensureProductionFirebaseInitialized({
  Future<FirebaseApp> Function()? initialize,
}) async {
  const iosAppId = String.fromEnvironment('MYBREV_IOS_FIREBASE_APP_ID');
  const transport = String.fromEnvironment('MYBREV_MOBILE_TRANSPORT');
  if (kIsWeb || !kReleaseMode || transport != 'legacy') {
    throw StateError('Production Firebase requires a native Legacy release.');
  }
  final appId = switch (defaultTargetPlatform) {
    TargetPlatform.android => '1:344097781816:android:0abc7ca8ffe10c33fd8ecd',
    TargetPlatform.iOS => iosAppId,
    _ => throw UnsupportedError('Production Firebase requires Android or iOS.'),
  };
  if (appId.isEmpty) throw StateError('Missing production Firebase App ID.');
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
