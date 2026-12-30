import DeviceCheck
import Flutter
import Security
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = ReadingNotifications.shared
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
    ReadingNotifications.shared.register(messenger)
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
        let probe = call.method == "hasRecords"
        guard probe || call.method == "resolve" else { result(FlutterMethodNotImplemented); return }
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
            if probe {
              let manager = FileManager.default
              let root = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                         appropriateFor: nil, create: false)
              let file = root.appendingPathComponent(name).appendingPathComponent("bibleplanrecordsv1.hive")
              reply = manager.fileExists(atPath: file.path)
            } else {
              let access = try resolve(name)
              reply = ["path": access.path, "key": FlutterStandardTypedData(bytes: access.key)]
            }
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
class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    if let response = connectionOptions.notificationResponse {
      ReadingNotifications.shared.consume(response)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }
}

/// One local calendar trigger per run once it is due. When reading ahead,
/// schedule a bounded window beginning on the first unfinished date instead.
private final class ReadingNotifications: NSObject, UNUserNotificationCenterDelegate {
  static let shared = ReadingNotifications()
  private let center = UNUserNotificationCenter.current()
  private let prefix = "mybrev.reading."
  private var channel: FlutterMethodChannel?
  private var initial: String?
  private var lastTap: (String, Date)?
  private var ready = false

  func register(_ messenger: FlutterBinaryMessenger) {
    ready = false
    channel = FlutterMethodChannel(name: "mybrev/reading-reminders", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [self] call, result in
      switch call.method {
      case "ready":
        ready = true
        result(initial)
        initial = nil
      case "allowed":
        if call.arguments as? Bool == true {
          center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { result(granted) }
          }
        } else {
          center.getNotificationSettings { settings in
            DispatchQueue.main.async {
              result(settings.authorizationStatus == .authorized && settings.alertSetting == .enabled)
            }
          }
        }
      case "replace":
        replace(call.arguments as? [[String: Any]] ?? [], result)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  func consume(_ response: UNNotificationResponse) {
    let note = response.notification
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
          note.request.identifier.hasPrefix(prefix),
          let token = note.request.content.userInfo["reading"] as? String else { return }
    if let previous = lastTap, previous == (token, note.date) { return }
    lastTap = (token, note.date)
    if ready { channel?.invokeMethod("tap", arguments: token) }
    else { initial = token }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completion: @escaping () -> Void) {
    DispatchQueue.main.async {
      self.consume(response)
      completion()
    }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
    if #available(iOS 14.0, *) { completion([.banner, .sound]) }
    else { completion([.alert, .sound]) }
  }

  private func replace(_ rows: [[String: Any]], _ result: @escaping FlutterResult) {
    let calendar = Calendar(identifier: .gregorian)
    let today = calendar.startOfDay(for: Date())
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = calendar
    formatter.dateFormat = "yyyy-MM-dd"
    let limit = 48
    guard rows.count <= limit else {
      result(FlutterError(code: "LIMIT", message: nil, details: nil))
      return
    }
    var requests = [UNNotificationRequest]()
    var due = Set<String>()
    for row in rows {
      guard let token = row["token"] as? String, let minute = row["minute"] as? Int,
            let iso = row["from"] as? String, let first = formatter.date(from: iso) else { continue }
      let content = UNMutableNotificationContent()
      content.title = "Планы чытання"
      content.body = "Час для чытання Бібліі"
      content.sound = .default
      content.userInfo = ["reading": token]
      let daily = first <= today
      if daily { due.insert(token) }
      for offset in 0..<(daily ? 1 : limit / rows.count) {
        var parts = DateComponents()
        if !daily {
          guard let date = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
          parts = calendar.dateComponents([.year, .month, .day], from: date)
        }
        parts.hour = minute / 60
        parts.minute = minute % 60
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: daily)
        requests.append(UNNotificationRequest(identifier: prefix + token + ".\(offset)",
                                               content: content, trigger: trigger))
      }
    }
    let ids = Set(requests.map { $0.identifier })
    center.getDeliveredNotifications { [self] notes in
      center.removeDeliveredNotifications(withIdentifiers: notes.compactMap {
        let request = $0.request
        guard request.identifier.hasPrefix(prefix),
              let token = request.content.userInfo["reading"] as? String,
              !due.contains(token) else { return nil }
        return request.identifier
      })
    }
    center.getPendingNotificationRequests { [self] pending in
      center.removePendingNotificationRequests(withIdentifiers: pending.map { $0.identifier }.filter {
        $0.hasPrefix(prefix) && !ids.contains($0)
      })
      let group = DispatchGroup()
      var failed = false
      for request in requests {
        group.enter()
        center.add(request) { error in
          DispatchQueue.main.async {
            if error != nil { failed = true }
            group.leave()
          }
        }
      }
      group.notify(queue: .main) {
        result(failed ? FlutterError(code: "SCHEDULE", message: nil, details: nil) : nil)
      }
    }
  }
}
