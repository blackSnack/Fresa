import Flutter
import Foundation
import Photos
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
    PhotoAssetReference.cleanupOrphanedTempExports()
    registrar.addMethodCallDelegate(PhotoPickerPlugin(), channel: channel)
    #if targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("-echo_ci_request_photos_auth") {
      PhotoAssetReference.requestSimulatorPhotoAuthForTest()
    }
    #endif
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "pickVideos":
      presentPicker(allowMultiple: args["allowMultiple"] as? Bool ?? true, result: result)
    case "probeAssetMetadata":
      guard let ref = args["ref"] as? String, !ref.isEmpty else {
        result(["status": "fileMoved"])
        return
      }
      PhotoAssetReference.probeMetadata(
        ref: ref,
        maxWidth: args["maxWidth"] as? Int ?? 720,
        captureFrame: args["captureFrame"] as? Bool ?? true,
        requestId: args["requestId"] as? String
      ) { payload in DispatchQueue.main.async { result(payload) } }
    case "resolveAsset":
      guard let ref = args["ref"] as? String,
        let assetId = PhotoAssetReference.extractAssetIdentifier(from: ref)
      else {
        result(["status": "fileMoved"])
        return
      }
      PhotoAssetReference.resolveCurrentVideo(
        assetIdentifier: assetId,
        checkOnly: args["checkOnly"] as? Bool ?? false,
        requestId: args["requestId"] as? String
      ) { payload in DispatchQueue.main.async { result(payload) } }
    case "cancelRequest":
      if let requestId = args["requestId"] as? String, !requestId.isEmpty {
        PhotoRequestRegistry.shared.cancel(requestId)
      }
      result(nil)
    case "getProcessMemoryStats":
      result(PhotoAssetReference.processMemoryStats())
    default:
      #if targetEnvironment(simulator)
      if PhotoAssetReference.handleDebugMethod(call.method, args: args, result: result) { return }
      #endif
      result(FlutterMethodNotImplemented)
    }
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
    ensurePhotoReadAccess { [weak self] granted in
      self?.buildAssetReferences(results: results, readAccessGranted: granted)
    }
  }

  private func ensurePhotoReadAccess(completion: @escaping (Bool) -> Void) {
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    if status == .authorized || status == .limited {
      completion(true)
      return
    }
    if status == .notDetermined {
      PHPhotoLibrary.requestAuthorization(for: .readWrite) { updated in
        DispatchQueue.main.async { completion(updated == .authorized || updated == .limited) }
      }
      return
    }
    completion(false)
  }

  private func buildAssetReferences(results: [PHPickerResult], readAccessGranted: Bool) {
    var refs: [String] = []
    var failedCount = 0
    var firstError: String?
    func recordFailure(_ message: String) {
      failedCount += 1
      if firstError == nil { firstError = message }
    }
    for item in results {
      guard let assetId = item.assetIdentifier, !assetId.isEmpty else {
        recordFailure("无法获取所选相册视频的引用标识")
        continue
      }
      guard readAccessGranted,
        let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil).firstObject
      else {
        recordFailure("需要照片访问权限以引用方式导入相册视频，请在系统设置中授权")
        continue
      }
      let typeId = item.itemProvider.registeredTypeIdentifiers.first(where: {
        UTType($0)?.conforms(to: .movie) == true
      }) ?? UTType.movie.identifier
      let ext = PhotoAssetReference.preferredExtension(for: asset, fallbackTypeId: typeId)
      guard let uri = PhotoAssetReference.makeUri(
        assetIdentifier: assetId, suggestedName: item.itemProvider.suggestedName, preferredExtension: ext)
      else {
        recordFailure("无法生成相册视频引用地址")
        continue
      }
      refs.append(uri)
    }
    if refs.isEmpty, failedCount > 0 {
      finishWithResult(
        FlutterError(code: "PHOTO_PICK_FAILED", message: firstError ?? "无法引用所选相册视频", details: nil))
      return
    }
    var payload: [String: Any] = ["paths": refs, "failedCount": failedCount]
    if let err = firstError { payload["error"] = err }
    finishWithResult(payload)
  }

  private func finishWithResult(_ value: Any?) {
    guard let result = pendingResult else { return }
    pendingResult = nil
    isProcessingSelection = false
    result(value)
  }

  private func topViewController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
