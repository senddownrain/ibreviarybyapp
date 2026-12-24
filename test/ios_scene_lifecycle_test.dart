import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// iOS built with the iOS 27 SDK refuses to launch without the UIScene life
/// cycle. The configuration name must stay "Default Configuration": an app that
/// is updated over an older install keeps its stored scene session under that
/// name and would otherwise never create its window.
void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();

  test('Info.plist declares the scene manifest the update path relies on', () {
    expect(plist, contains('<key>UIApplicationSceneManifest</key>'));
    expect(plist, contains('<key>UIWindowSceneSessionRoleApplication</key>'));
    expect(
      plist,
      contains(
        '<key>UISceneConfigurationName</key>\n\t\t\t\t\t<string>Default Configuration</string>',
      ),
    );
    expect(
      plist,
      contains(r'<string>$(PRODUCT_MODULE_NAME).SceneDelegate</string>'),
    );
    expect(plist, contains('<key>UISceneStoryboardFile</key>'));
  });

  test('plugins and channels are created on the implicit engine', () {
    expect(delegate, contains('FlutterImplicitEngineDelegate'));
    expect(delegate, contains('didInitializeImplicitFlutterEngine'));
    expect(delegate, contains('class SceneDelegate: FlutterSceneDelegate'));
    expect(delegate, isNot(contains('window?.rootViewController')));
  });
}
