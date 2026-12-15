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

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DocuSmartStorage") {
      StorageChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DocuSmartSecurity") {
      SecurityChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DocuSmartDisk") {
      DiskChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DocuSmartExport") {
      ExportChannel.register(messenger: registrar.messenger())
    }
  }
}

/// Keeps DocuSmart's private folders out of iCloud and computer backups,
/// so documents never leave the device. Called from
/// lib/core/services/app_storage_service.dart.
enum StorageChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "docusmart/storage", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "excludeFromBackup" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any],
        let path = args["path"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "Missing path", details: nil))
        return
      }
      var url = URL(fileURLWithPath: path, isDirectory: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      do {
        try url.setResourceValues(values)
        result(true)
      } catch {
        // Never return the path or system message: it may contain user data.
        result(FlutterError(code: "exclude_failed", message: "Could not exclude", details: nil))
      }
    }
  }
}

/// Tells SceneDelegate whether to hide the app-switcher preview (while the
/// vault is open). Called from lib/core/security/secure_window.dart.
enum SecurityChannel {
  static var isProtected = false

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "docusmart/security", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "setProtected":
        let args = call.arguments as? [String: Any]
        isProtected = (args?["enabled"] as? Bool) ?? false
        result(true)
      case "sdkInt":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Free space for backup and restore checks. Called from
/// lib/core/services/disk_space.dart.
enum DiskChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "docusmart/disk", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let url = URL(fileURLWithPath: NSHomeDirectory())
      // Used by the storage details screen.
      if call.method == "totalBytes" {
        let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey])
        if let bytes = values?.volumeTotalCapacity {
          result(NSNumber(value: bytes))
        } else {
          result(nil)
        }
        return
      }
      guard call.method == "freeBytes" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      if let bytes = values?.volumeAvailableCapacityForImportantUsage {
        result(NSNumber(value: bytes))
      } else {
        result(nil)
      }
    }
  }
}

/// Lets the user choose where to save a file (the system "Save to Files"
/// dialog). The file is copied by the system, never loaded into memory.
/// Called from lib/features/backup/data/backup_destination.dart.
final class ExportChannel: NSObject, UIDocumentPickerDelegate {
  private static var active: ExportChannel?
  private let result: FlutterResult

  private init(result: @escaping FlutterResult) {
    self.result = result
  }

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "docusmart/export", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "exportFile" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard active == nil else {
        result(FlutterError(code: "busy", message: "A save dialog is already open", details: nil))
        return
      }
      guard let args = call.arguments as? [String: Any],
        let path = args["path"] as? String,
        let presenter = topViewController()
      else {
        result(FlutterError(code: "unavailable", message: "Cannot show the save dialog", details: nil))
        return
      }
      let picker = UIDocumentPickerViewController(
        forExporting: [URL(fileURLWithPath: path)], asCopy: true)
      let handler = ExportChannel(result: result)
      picker.delegate = handler
      active = handler
      // On iPad the picker is shown as a sheet; no anchor needed.
      picker.modalPresentationStyle = .formSheet
      presenter.present(picker, animated: true)
    }
  }

  private static func topViewController() -> UIViewController? {
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(false)
  }

  private func finish(_ saved: Bool) {
    result(saved)
    ExportChannel.active = nil
  }
}
