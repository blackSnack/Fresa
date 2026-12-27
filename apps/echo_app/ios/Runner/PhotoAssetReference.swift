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
      completion(["status": "fileMoved"])
    }
  }
}
