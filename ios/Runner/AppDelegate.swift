import DeviceCheck
import Flutter
import Security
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

    BiblePlanPrivateStorage.register(messenger)
  }
}

/// Private directory and Hive key of the reading plans. Any doubt about the
/// stored data is reported as STORAGE. Existing files are never reset.
private enum BiblePlanPrivateStorage {
  private struct Failure: Error {}

  private static let installFile = "install-id"
  private static let keyBytes = 32
  private static let queue = DispatchQueue(label: "mybrev.bible-plans-private")

  static func register(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "mybrev/bible-plans-private", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "resolve" else { result(FlutterMethodNotImplemented); return }
        let name: String
        switch (call.arguments as? [String: Any])?["environment"] as? String {
        case "default": name = "bible-plans-private-v1"
        case "dev": name = "malitounik-dev-bible-plans-private-v1"
        default:
          result(FlutterError(code: "STORAGE", message: nil, details: nil))
          return
        }
        // The serial queue keeps two first opens from creating two keys.
        queue.async {
          let reply: Any
          do {
            let access = try resolve(name)
            reply = ["path": access.path, "key": FlutterStandardTypedData(bytes: access.key)]
          } catch {
            reply = FlutterError(code: "STORAGE", message: nil, details: nil)
          }
          DispatchQueue.main.async { result(reply) }
        }
      }
  }

  private static func resolve(_ name: String) throws -> (path: String, key: Data) {
    let manager = FileManager.default
    let support = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                  appropriateFor: nil, create: true)
    let directory = support.appendingPathComponent(name, isDirectory: true)
    try manager.createDirectory(at: directory, withIntermediateDirectories: true)
    try excludeFromBackup(directory)

    // Keychain items outlive the app, so the key is bound to a random id kept
    // inside the directory. A reinstall starts with a new id and a new key.
    let marker = directory.appendingPathComponent(installFile)
    let service = "mybrev/\(name)"
    if manager.fileExists(atPath: marker.path) {
      guard let id = UUID(uuidString: try String(contentsOf: marker, encoding: .utf8)) else {
        throw Failure()
      }
      return (directory.path, try readKey(service, id.uuidString))
    }
    // Files without the marker belong to an unknown key and must be preserved.
    guard try manager.contentsOfDirectory(atPath: directory.path).isEmpty else { throw Failure() }
    let id = UUID().uuidString
    let key = try createKey(service, id)
    try Data(id.utf8).write(to: marker, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    guard try String(contentsOf: marker, encoding: .utf8) == id else { throw Failure() }
    return (directory.path, key)
  }

  private static func excludeFromBackup(_ directory: URL) throws {
    let keys: Set<URLResourceKey> = [.isExcludedFromBackupKey, .isDirectoryKey, .isSymbolicLinkKey]
    var target = directory
    var attributes = URLResourceValues()
    attributes.isExcludedFromBackup = true
    try target.setResourceValues(attributes)
    // A new URL has no cached values, so this reads the attribute from disk.
    let stored = try URL(fileURLWithPath: directory.path, isDirectory: true).resourceValues(forKeys: keys)
    guard stored.isExcludedFromBackup == true, stored.isDirectory == true,
          stored.isSymbolicLink != true else { throw Failure() }
  }

  private static func item(_ service: String) -> [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service,
     kSecAttrSynchronizable: false]
  }

  private static func readKey(_ service: String, _ id: String) throws -> Data {
    var query = item(service)
    query[kSecAttrAccount] = id
    query[kSecReturnData] = true
    var value: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
          let key = value as? Data, key.count == keyBytes else { throw Failure() }
    return key
  }

  private static func createKey(_ service: String, _ id: String) throws -> Data {
    // Only reached with an empty directory: older keys have no data left.
    let removed = SecItemDelete(item(service) as CFDictionary)
    guard removed == errSecSuccess || removed == errSecItemNotFound else { throw Failure() }
    var key = Data(count: keyBytes)
    let random = key.withUnsafeMutableBytes {
      SecRandomCopyBytes(kSecRandomDefault, keyBytes, $0.baseAddress!)
    }
    guard random == errSecSuccess else { throw Failure() }
    var attributes = item(service)
    attributes[kSecAttrAccount] = id
    attributes[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    attributes[kSecValueData] = key
    guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess,
          try readKey(service, id) == key else { throw Failure() }
    return key
  }
}

// Scene delegate named in Info.plist (UIApplicationSceneManifest). It must keep the
// "Default Configuration" name there: installs made before the migration have a stored
// scene session with that name and would otherwise stay on the launch screen after an update.
class SceneDelegate: FlutterSceneDelegate {}
