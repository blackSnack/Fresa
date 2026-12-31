import AVFoundation
import Foundation
import Photos
import UniformTypeIdentifiers

enum PhotoAssetReference {
  static let schemePrefix = "phasset://"

  static func makeUri(assetIdentifier: String, suggestedName: String?, preferredExtension: String?) -> String? {
    guard !assetIdentifier.isEmpty,
      let encodedId = assetIdentifier.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed)
    else { return nil }
    let stem = sanitizeStem(suggestedName) ?? "video"
    let ext = (preferredExtension?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()).flatMap {
      $0.isEmpty ? nil : $0
    } ?? "mov"
    return "\(schemePrefix)\(encodedId)/\(stem).\(ext)"
  }

  static func extractAssetIdentifier(from ref: String) -> String? {
    guard ref.hasPrefix(schemePrefix) else { return nil }
    let rest = ref.dropFirst(schemePrefix.count)
    let encodedId = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
    guard !encodedId.isEmpty else { return nil }
    return encodedId.removingPercentEncoding ?? encodedId
  }

  static func sanitizeStem(_ raw: String?) -> String? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    let base = (trimmed as NSString).deletingPathExtension
    let candidate = base.isEmpty ? trimmed : base
    let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|\0\r\n")
    let cleaned = candidate.components(separatedBy: invalid).joined(separator: "_")
      .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    return cleaned.isEmpty ? nil : cleaned
  }

  static func preferredExtension(for asset: PHAsset, fallbackTypeId: String) -> String {
    if let resource = PHAssetResource.assetResources(for: asset).first(where: {
      $0.type == .video || $0.type == .fullSizeVideo
    }) {
      let ext = (resource.originalFilename as NSString).pathExtension
      if !ext.isEmpty { return ext.lowercased() }
      if let utExt = UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension {
        return utExt.lowercased()
      }
    }
    return UTType(fallbackTypeId)?.preferredFilenameExtension?.lowercased() ?? "mov"
  }

  static func resolveCurrentVideo(
    assetIdentifier: String,
    checkOnly: Bool = false,
    completion: @escaping ([String: Any]) -> Void
  ) {
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard status == .authorized || status == .limited else {
      completion(["status": "permissionDenied"])
      return
    }
    guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetIdentifier], options: nil).firstObject else {
      completion(["status": "fileMoved"])
      return
    }
    if checkOnly {
      completion(["status": "resolved", "path": assetIdentifier])
      return
    }
    let options = PHVideoRequestOptions()
    options.isNetworkAccessAllowed = true
    options.deliveryMode = .highQualityFormat
    // Always resolve the current edited representation instead of stale cached bytes.
    options.version = .current
    PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, info in
      if let urlAsset = avAsset as? AVURLAsset {
        completion(["status": "resolved", "path": urlAsset.url.path])
        return
      }
      if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
        completion(["status": "fileMoved"])
        return
      }
      // Edited Photos videos (trim/filter/slow-mo) can return AVComposition
      // rather than AVURLAsset; export on-demand to purgeable tmp/ only.
      guard let composition = avAsset else {
        completion(["status": "fileMoved"])
        return
      }
      exportCompositionToTemp(asset: composition, completion: completion)
    }
  }

  static func cleanupOrphanedTempExports() {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory
    guard let items = try? fm.contentsOfDirectory(
      at: tmp, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles
    ) else { return }
    for url in items {
      let name = url.lastPathComponent
      guard name.hasPrefix("echo_ph_"), name.hasSuffix(".mp4") || name.hasSuffix(".mov") else { continue }
      guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
      try? fm.removeItem(at: url)
    }
  }

  private static func exportCompositionToTemp(
    asset: AVAsset,
    completion: @escaping ([String: Any]) -> Void
  ) {
    let preset = AVAssetExportSession.exportPresets(compatibleWith: asset)
      .contains(AVAssetExportPresetPassthrough)
      ? AVAssetExportPresetPassthrough
      : AVAssetExportPresetHighestQuality
    guard let exporter = AVAssetExportSession(asset: asset, presetName: preset) else {
      completion(["status": "fileMoved"])
      return
    }
    let fileType: AVFileType
    let fileExt: String
    if exporter.supportedFileTypes.contains(.mp4) {
      fileType = .mp4; fileExt = "mp4"
    } else if exporter.supportedFileTypes.contains(.mov) {
      fileType = .mov; fileExt = "mov"
    } else {
      completion(["status": "fileMoved"])
      return
    }
    let outUrl = FileManager.default.temporaryDirectory
      .appendingPathComponent("echo_ph_\(UUID().uuidString).\(fileExt)")
    exporter.outputURL = outUrl
    exporter.outputFileType = fileType
    exporter.exportAsynchronously {
      if exporter.status == .completed {
        completion(["status": "resolved", "path": outUrl.path, "temporary": true])
        return
      }
      try? FileManager.default.removeItem(at: outUrl)
      completion(["status": "fileMoved"])
    }
  }
}
