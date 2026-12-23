import DeviceCheck
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // With the UIScene life cycle the window and its FlutterViewController do not exist yet in
  // application(_:didFinishLaunchingWithOptions:), so plugins and method channels are set up
  // here, on the engine the scene is going to use.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    FlutterMethodChannel(name: "by.mybrev/app_attest", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "isSupported" else {
          result(FlutterMethodNotImplemented)
          return
        }
        if #available(iOS 14.0, *) {
          result(DCAppAttestService.shared.isSupported)
        } else {
          result(false)
        }
      }

    FlutterMethodChannel(name: "mybrev/protected-catalog", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "directory" else { result(FlutterMethodNotImplemented); return }
        do {
          let manager = FileManager.default
          let support = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                        appropriateFor: nil, create: true)
          var directory = support.appendingPathComponent("protected-prayers-v1", isDirectory: true)
          try manager.createDirectory(at: directory, withIntermediateDirectories: true)
          var attributes = URLResourceValues()
          attributes.isExcludedFromBackup = true
          try directory.setResourceValues(attributes)
          result(directory.path)
        } catch {
          result(FlutterError(code: "STORAGE", message: nil, details: nil))
        }
      }
  }
}

// Scene delegate named in Info.plist (UIApplicationSceneManifest). It must keep the
// "Default Configuration" name there: installs made before the migration have a stored
// scene session with that name and would otherwise stay on the launch screen after an update.
class SceneDelegate: FlutterSceneDelegate {}
