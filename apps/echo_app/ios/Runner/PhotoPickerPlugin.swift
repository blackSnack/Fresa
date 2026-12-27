import CryptoKit
import Flutter
import Foundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

public final class PhotoPickerPlugin: NSObject, FlutterPlugin,
  PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate
{
  private var pendingResult: FlutterResult?
  private var isProcessingSelection = false

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "app.echospeak/photo_picker",
      binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(PhotoPickerPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "pickVideos" else { result(FlutterMethodNotImplemented); return }
    presentPicker(allowMultiple: (call.arguments as? [String: Any])?["allowMultiple"] as? Bool ?? true, result: result)
  }

  private func presentPicker(allowMultiple: Bool, result: @escaping FlutterResult) {
    guard pendingResult == nil else {
      result(FlutterError(code: "BUSY", message: "Photo picker already active", details: nil))
      return
    }
    guard let presenter = topViewController() else {
      result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "No view controller", details: nil))
      return
    }
    let config = { () -> PHPickerConfiguration in
      var c = PHPickerConfiguration(photoLibrary: .shared())
      c.filter = .videos; c.selectionLimit = allowMultiple ? 0 : 1
      c.preferredAssetRepresentationMode = .current; return c
    }()

    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    picker.presentationController?.delegate = self
    isProcessingSelection = false
    pendingResult = result
    presenter.present(picker, animated: true, completion: nil)
  }

  public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard !isProcessingSelection else { return }
    finishWithResult(["paths": [String](), "failedCount": 0])
  }

  public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    isProcessingSelection = true
    picker.dismiss(animated: true, completion: nil)
    guard !results.isEmpty else {
      finishWithResult(["paths": [String](), "failedCount": 0])
      return
    }
    let group = DispatchGroup()
    let lock = NSLock()
    var savedPaths = Array<String?>(repeating: nil, count: results.count)
    var failedCount = 0
    var firstError: String?
    func recordError(_ message: String) {
      lock.lock()
      failedCount += 1
      if firstError == nil { firstError = message }
      lock.unlock()
    }
    for (index, item) in results.enumerated() {
      let provider = item.itemProvider
      let typeId = provider.registeredTypeIdentifiers.first(where: {
        UTType($0)?.conforms(to: .movie) == true
      }) ?? UTType.movie.identifier
      guard provider.hasItemConformingToTypeIdentifier(typeId) else { recordError("所选相册项目不包含受支持的视频文件"); continue }
      group.enter()
      provider.loadFileRepresentation(forTypeIdentifier: typeId) { [weak self] url, error in
        defer { group.leave() }
        if let error = error { recordError(error.localizedDescription); return }
        guard let sourceUrl = url, let self = self else { recordError("无法读取所选相册视频"); return }
        do {
          let destUrl = try self.copyToPickedPhotos(
            from: sourceUrl, assetIdentifier: item.assetIdentifier,
            suggestedName: provider.suggestedName, typeId: typeId)
          lock.lock(); savedPaths[index] = destUrl.path; lock.unlock()
        } catch {
          recordError(error.localizedDescription)
        }
      }
    }
    group.notify(queue: .main) { [weak self] in
      let paths = savedPaths.compactMap { $0 }
      if paths.isEmpty, failedCount > 0 {
        self?.finishWithResult(FlutterError(code: "PHOTO_PICK_FAILED", message: firstError ?? "无法读取所选相册视频", details: nil))
        return
      }
      var payload: [String: Any] = ["paths": paths, "failedCount": failedCount]
      if let err = firstError { payload["error"] = err }
      self?.finishWithResult(payload)
    }
  }

  private func finishWithResult(_ value: Any?) {
    guard let result = pendingResult else { return }
    pendingResult = nil
    isProcessingSelection = false
    result(value)
  }

  private func copyToPickedPhotos(
    from sourceUrl: URL, assetIdentifier: String?, suggestedName: String?, typeId: String
  ) throws -> URL {
    let fm = FileManager.default
    let baseDir = try fm.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let folderKey = try stableFolderKey(assetIdentifier: assetIdentifier, sourceUrl: sourceUrl)
    let targetDir = baseDir.appendingPathComponent("PickedPhotos/\(folderKey)", isDirectory: true)
    if !fm.fileExists(atPath: targetDir.path) { try fm.createDirectory(at: targetDir, withIntermediateDirectories: true) }
    let ext = sourceUrl.pathExtension.isEmpty ? (UTType(typeId)?.preferredFilenameExtension ?? "mov") : sourceUrl.pathExtension
    let stem = sanitizeStem(suggestedName) ?? sanitizeStem(sourceUrl.deletingPathExtension().lastPathComponent) ?? "video"
    let destUrl = targetDir.appendingPathComponent("\(stem).\(ext)")
    if !fm.fileExists(atPath: destUrl.path) { try fm.copyItem(at: sourceUrl, to: destUrl) }
    return destUrl
  }

  private func stableFolderKey(assetIdentifier: String?, sourceUrl: URL) throws -> String {
    if let id = assetIdentifier, !id.isEmpty { return shortSha256(Data(id.utf8)) }
    let attrs = try FileManager.default.attributesOfItem(atPath: sourceUrl.path)
    let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
    let handle = try FileHandle(forReadingFrom: sourceUrl)
    defer { try? handle.close() }
    var data = withUnsafeBytes(of: size.bigEndian) { Data($0) }
    data.append((try? handle.read(upToCount: 65536)) ?? Data())
    return shortSha256(data)
  }

  private func shortSha256(_ data: Data) -> String {
    SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
  }

  private func sanitizeStem(_ raw: String?) -> String? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    let cleaned = trimmed.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\0\r\n")).joined(separator: "_")
      .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    return cleaned.isEmpty ? nil : cleaned
  }

  private func topViewController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
