import Flutter
import Foundation
import UIKit
import UniformTypeIdentifiers

public final class SecurityBookmarkPlugin: NSObject, FlutterPlugin, UIDocumentPickerDelegate {
  private var activeUrls: [String: URL] = [:]
  private var pendingResult: FlutterResult?
  private var pendingDirectory = false

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "app.echospeak/security_bookmark",
      binaryMessenger: registrar.messenger())
    let instance = SecurityBookmarkPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "createBookmark":
      guard let path = args["path"] as? String, !path.isEmpty else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing path", details: nil))
        return
      }
      result(createBookmark(path: path))
    case "resolveBookmark":
      guard let encoded = args["bookmarkBase64"] as? String, !encoded.isEmpty else {
        result(["status": "fileMoved"])
        return
      }
      result(resolveBookmark(base64Token: encoded))
    case "stopAccessing":
      if let path = args["path"] as? String, let url = activeUrls.removeValue(forKey: path) {
        url.stopAccessingSecurityScopedResource()
      }
      result(nil)
    case "pickDirectory":
      presentPicker(
        contentTypes: [UTType.folder], allowMultiple: false, isDirectory: true, result: result)
    case "pickFiles":
      let requested = (args["utis"] as? [String] ?? []).compactMap { UTType($0) }
      presentPicker(
        contentTypes: requested.isEmpty ? [UTType.data] : requested,
        allowMultiple: args["allowMultiple"] as? Bool ?? false,
        isDirectory: false,
        result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func presentPicker(
    contentTypes: [UTType], allowMultiple: Bool, isDirectory: Bool, result: @escaping FlutterResult
  ) {
    guard pendingResult == nil else {
      result(FlutterError(code: "BUSY", message: "Picker already active", details: nil))
      return
    }
    guard let presenter = topViewController() else {
      result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "No view controller", details: nil))
      return
    }
    pendingResult = result
    pendingDirectory = isDirectory
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: false)
    picker.allowsMultipleSelection = allowMultiple
    picker.delegate = self
    presenter.present(picker, animated: true, completion: nil)
  }

  public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = pendingResult else { return }
    pendingResult = nil
    if pendingDirectory {
      guard let url = urls.first else { result(nil); return }
      activate(url)
      result(url.path)
      return
    }
    for url in urls { activate(url) }
    result(urls.map { $0.path })
  }

  public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let result = pendingResult
    pendingResult = nil
    if pendingDirectory { result?(nil) } else { result?([String]()) }
  }

  private func activate(_ url: URL) {
    _ = url.startAccessingSecurityScopedResource()
    activeUrls[url.path] = url
  }

  private func topViewController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }

  private func bookmarkBase64(_ url: URL) -> String? {
    guard let data = try? url.bookmarkData(
      options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil
    ) else { return nil }
    return data.base64EncodedString()
  }

  private func createBookmark(path: String) -> String? {
    let url = URL(fileURLWithPath: path)
    let needsStop = activeUrls[path] == nil && url.startAccessingSecurityScopedResource()
    defer { if needsStop { url.stopAccessingSecurityScopedResource() } }
    return bookmarkBase64(url)
  }

  private func resolveBookmark(base64Token: String) -> [String: Any] {
    guard let data = Data(base64Encoded: base64Token) else { return ["status": "fileMoved"] }
    var isStale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
      let started = activeUrls[url.path] == nil && url.startAccessingSecurityScopedResource()
      guard FileManager.default.fileExists(atPath: url.path) else {
        if started { url.stopAccessingSecurityScopedResource() }
        return ["status": "fileMoved"]
      }
      if started { activeUrls[url.path] = url }
      if isStale {
        return [
          "status": "staleRefreshed",
          "path": url.path,
          "refreshedBookmark": bookmarkBase64(url) ?? base64Token,
        ]
      }
      return ["status": "resolved", "path": url.path]
    } catch {
      return ["status": "fileMoved"]
    }
  }
}
