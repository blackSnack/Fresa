import Flutter
import Foundation

public final class SecurityBookmarkPlugin: NSObject, FlutterPlugin {
  private var activeUrls: [String: URL] = [:]

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "app.echospeak/security_bookmark",
      binaryMessenger: registrar.messenger()
    )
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

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func createBookmark(path: String) -> String? {
    let url = URL(fileURLWithPath: path)
    let needsStop = activeUrls[path] == nil && url.startAccessingSecurityScopedResource()
    defer {
      if needsStop {
        url.stopAccessingSecurityScopedResource()
      }
    }
    do {
      let data = try url.bookmarkData(
        options: .minimalBookmark,
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      )
      return data.base64EncodedString()
    } catch {
      return nil
    }
  }

  private func resolveBookmark(base64Token: String) -> [String: Any] {
    guard let data = Data(base64Encoded: base64Token) else {
      return ["status": "fileMoved"]
    }
    var isStale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data,
        options: [],
        relativeTo: nil,
        bookmarkDataIsStale: &isStale
      )
      _ = url.startAccessingSecurityScopedResource()
      activeUrls[url.path] = url

      guard FileManager.default.fileExists(atPath: url.path) else {
        return ["status": "fileMoved"]
      }

      if isStale {
        let freshData = try? url.bookmarkData(
          options: .minimalBookmark,
          includingResourceValuesForKeys: nil,
          relativeTo: nil
        )
        return [
          "status": "staleRefreshed",
          "path": url.path,
          "refreshedBookmark": freshData?.base64EncodedString() ?? base64Token,
        ]
      }

      return [
        "status": "resolved",
        "path": url.path,
      ]
    } catch {
      return ["status": "fileMoved"]
    }
  }
}
