import Flutter
import Foundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

public final class PhotoPickerPlugin: NSObject, FlutterPlugin,
  PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate
{
  private var pendingResult: FlutterResult?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "app.echospeak/photo_picker",
      binaryMessenger: registrar.messenger())
    let instance = PhotoPickerPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "pickVideos" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
    let allowMultiple = args["allowMultiple"] as? Bool ?? true
    presentPicker(allowMultiple: allowMultiple, result: result)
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
    var config = PHPickerConfiguration(photoLibrary: .shared())
    config.filter = .videos
    config.selectionLimit = allowMultiple ? 0 : 1
    config.preferredAssetRepresentationMode = .current

    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    picker.presentationController?.delegate = self
    pendingResult = result
    presenter.present(picker, animated: true, completion: nil)
  }

  public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finishWithResult([String]())
  }

  public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true, completion: nil)
    guard !results.isEmpty else {
      finishWithResult([String]())
      return
    }

    let group = DispatchGroup()
    let lock = NSLock()
    var savedPaths = Array<String?>(repeating: nil, count: results.count)
    var firstError: String?

    for (index, item) in results.enumerated() {
      let provider = item.itemProvider
      let typeId =
        provider.registeredTypeIdentifiers.first(where: {
          UTType($0)?.conforms(to: .movie) == true
        }) ?? UTType.movie.identifier

      guard provider.hasItemConformingToTypeIdentifier(typeId) else {
        lock.lock()
        if firstError == nil { firstError = "所选相册项目不包含受支持的视频文件" }
        lock.unlock()
        continue
      }

      group.enter()
      provider.loadFileRepresentation(forTypeIdentifier: typeId) { url, error in
        defer { group.leave() }
        if let error = error {
          lock.lock()
          if firstError == nil { firstError = error.localizedDescription }
          lock.unlock()
          return
        }
        guard let sourceUrl = url else {
          lock.lock()
          if firstError == nil { firstError = "无法读取所选相册视频" }
          lock.unlock()
          return
        }
        do {
          let destUrl = try self.copyToPickedPhotos(from: sourceUrl)
          lock.lock()
          savedPaths[index] = destUrl.path
          lock.unlock()
        } catch {
          lock.lock()
          if firstError == nil { firstError = error.localizedDescription }
          lock.unlock()
        }
      }
    }

    group.notify(queue: .main) { [weak self] in
      let paths = savedPaths.compactMap { $0 }
      if paths.isEmpty, let message = firstError {
        self?.finishWithResult(
          FlutterError(code: "PHOTO_PICK_FAILED", message: message, details: nil))
        return
      }
      self?.finishWithResult(paths)
    }
  }

  private func finishWithResult(_ value: Any?) {
    guard let result = pendingResult else { return }
    pendingResult = nil
    result(value)
  }

  private func copyToPickedPhotos(from sourceUrl: URL) throws -> URL {
    let fm = FileManager.default
    let baseDir = try fm.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let targetDir = baseDir.appendingPathComponent("PickedPhotos", isDirectory: true)
    if !fm.fileExists(atPath: targetDir.path) {
      try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
    }
    let ext = sourceUrl.pathExtension.isEmpty ? "mov" : sourceUrl.pathExtension
    let rawStem = sourceUrl.deletingPathExtension().lastPathComponent
    let stem = rawStem.isEmpty ? "video" : rawStem
    let shortId = String(UUID().uuidString.prefix(8))
    let destUrl = targetDir.appendingPathComponent("\(stem)_\(shortId).\(ext)")
    if fm.fileExists(atPath: destUrl.path) {
      try fm.removeItem(at: destUrl)
    }
    try fm.copyItem(at: sourceUrl, to: destUrl)
    return destUrl
  }

  private func topViewController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
