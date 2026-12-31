import AVFoundation
import Darwin
import Flutter
import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers

/// Atomic single-fire wrapper preventing double invocation of a FlutterResult
/// when PhotoKit or AVFoundation fires multiple callbacks (e.g. degraded + final
/// or cancel + completion).
final class OnceCallback {
  private let lock = NSLock()
  private var fired = false
  private let block: ([String: Any]) -> Void

  init(_ block: @escaping ([String: Any]) -> Void) {
    self.block = block
  }

  var hasFired: Bool {
    lock.lock()
    defer { lock.unlock() }
    return fired
  }

  func fire(_ payload: [String: Any]) {
    lock.lock()
    if fired {
      lock.unlock()
      return
    }
    fired = true
    lock.unlock()
    block(payload)
  }
}

/// Thread-safe registry of cancellable in-flight native PhotoKit/AVFoundation
/// operations keyed by Dart `requestId`.
final class PhotoRequestRegistry {
  static let shared = PhotoRequestRegistry()
  private let lock = NSLock()
  private var cancellers: [String: () -> Void] = [:]
  private var cancelledIds: Set<String> = []

  func register(_ requestId: String?, cancel: @escaping () -> Void) -> Bool {
    guard let id = requestId, !id.isEmpty else { return true }
    lock.lock()
    if cancelledIds.contains(id) {
      lock.unlock()
      cancel()
      return false
    }
    cancellers[id] = cancel
    lock.unlock()
    return true
  }

  func finish(_ requestId: String?) {
    guard let id = requestId, !id.isEmpty else { return }
    lock.lock()
    cancellers.removeValue(forKey: id)
    cancelledIds.remove(id)
    lock.unlock()
  }

  func cancel(_ requestId: String) {
    guard !requestId.isEmpty else { return }
    lock.lock()
    cancelledIds.insert(requestId)
    let cancelFn = cancellers.removeValue(forKey: requestId)
    lock.unlock()
    cancelFn?()
  }

  func isCancelled(_ requestId: String?) -> Bool {
    guard let id = requestId, !id.isEmpty else { return false }
    lock.lock()
    defer { lock.unlock() }
    return cancelledIds.contains(id)
  }
}

enum PhotoAssetReference {
  static let schemePrefix = "phasset://"
  static let tempExportPrefix = "echo_ph_"
  static let minExportFreeBytes: Int64 = 200 * 1024 * 1024
  private static let probeQueue = DispatchQueue(
    label: "app.echospeak.photo_metadata_probe",
    qos: .utility
  )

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

  /// Removes orphaned `echo_ph_*.{mp4,mov}` regular files left in `tmp/` by
  /// prior crashes or OS kills on a background utility queue so cold startup
  /// never stalls the main thread (#334).
  static func cleanupOrphanedTempExports() {
    probeQueue.async {
      let fm = FileManager.default
      let tmp = fm.temporaryDirectory
      guard let items = try? fm.contentsOfDirectory(
        at: tmp, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles
      ) else { return }
      for url in items {
        let name = url.lastPathComponent
        guard name.hasPrefix(tempExportPrefix), name.hasSuffix(".mp4") || name.hasSuffix(".mov") else { continue }
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
        try? fm.removeItem(at: url)
      }
    }
  }

  /// Lightweight, bounded-memory metadata and downscaled cover-frame probe:
  /// - `phasset://`: reads O(1) `PHAsset.duration` + `PHImageManager.requestImage`
  ///   at `<= maxWidth` with `isNetworkAccessAllowed = false` (zero libmpv,
  ///   zero `AVAssetExportSession`, zero full-file copy, zero iCloud stall).
  /// - Local file path: reads `AVURLAsset` header + hardware `AVAssetImageGenerator`
  ///   at `<= maxWidth` (returns `unsupported` for non-Apple containers like MKV).
  static func probeMetadata(
    ref: String,
    maxWidth: Int,
    captureFrame: Bool,
    requestId: String?,
    completion: @escaping ([String: Any]) -> Void
  ) {
    let clampedWidth = max(120, min(maxWidth, 1024))
    let once = OnceCallback { payload in
      PhotoRequestRegistry.shared.finish(requestId)
      completion(payload)
    }
    if PhotoRequestRegistry.shared.isCancelled(requestId) {
      once.fire(["status": "cancelled"])
      return
    }
    if let assetId = extractAssetIdentifier(from: ref) {
      probePhotoAssetMetadata(
        assetIdentifier: assetId,
        maxWidth: clampedWidth,
        captureFrame: captureFrame,
        requestId: requestId,
        once: once
      )
      return
    }
    probeLocalFileMetadata(
      path: ref,
      maxWidth: clampedWidth,
      captureFrame: captureFrame,
      requestId: requestId,
      once: once
    )
  }

  private static func probePhotoAssetMetadata(
    assetIdentifier: String,
    maxWidth: Int,
    captureFrame: Bool,
    requestId: String?,
    once: OnceCallback
  ) {
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard status == .authorized || status == .limited else {
      once.fire(["status": "permissionDenied"])
      return
    }
    guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetIdentifier], options: nil).firstObject else {
      once.fire(["status": "fileMoved"])
      return
    }
    let durationMs = asset.duration.isFinite && asset.duration > 0
      ? Int((asset.duration * 1000.0).rounded())
      : 0
    if !captureFrame {
      once.fire(["status": "ok", "durationMs": durationMs])
      return
    }
    let opts = PHImageRequestOptions()
    opts.deliveryMode = .highQualityFormat
    opts.resizeMode = .fast
    opts.isSynchronous = false
    opts.isNetworkAccessAllowed = false
    let targetSize = CGSize(width: CGFloat(maxWidth), height: CGFloat(maxWidth))
    var phReqId: PHImageRequestID = PHInvalidImageRequestID
    phReqId = PHImageManager.default().requestImage(
      for: asset,
      targetSize: targetSize,
      contentMode: .aspectFit,
      options: opts
    ) { image, info in
      if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
        once.fire(["status": "cancelled"])
        return
      }
      if let degraded = info?[PHImageResultIsDegradedKey] as? Bool, degraded {
        return
      }
      var payload: [String: Any] = ["status": "ok", "durationMs": durationMs]
      autoreleasepool {
        if let img = image, let jpeg = img.jpegData(compressionQuality: 0.80), !jpeg.isEmpty {
          payload["thumbnailBytes"] = FlutterStandardTypedData(bytes: jpeg)
        }
      }
      once.fire(payload)
    }
    if phReqId != PHInvalidImageRequestID {
      let registered = PhotoRequestRegistry.shared.register(requestId) {
        PHImageManager.default().cancelImageRequest(phReqId)
        once.fire(["status": "cancelled"])
      }
      if registered && once.hasFired {
        PhotoRequestRegistry.shared.finish(requestId)
      }
    }
  }

  private static func probeLocalFileMetadata(
    path: String,
    maxWidth: Int,
    captureFrame: Bool,
    requestId: String?,
    once: OnceCallback
  ) {
    probeQueue.async {
      if PhotoRequestRegistry.shared.isCancelled(requestId) || once.hasFired {
        once.fire(["status": "cancelled"])
        return
      }
      guard FileManager.default.fileExists(atPath: path) else {
        once.fire(["status": "fileMoved"])
        return
      }
      let url = URL(fileURLWithPath: path)
      let asset = AVURLAsset(
        url: url,
        options: [AVURLAssetPreferPreciseDurationAndTimingKey: false]
      )
      let seconds = CMTimeGetSeconds(asset.duration)
      if !seconds.isFinite || seconds <= 0 || (!asset.isPlayable && asset.tracks.isEmpty) {
        once.fire(["status": "unsupported"])
        return
      }
      let durationMs = Int((seconds * 1000.0).rounded())
      if !captureFrame || asset.tracks(withMediaType: .video).isEmpty {
        once.fire(["status": "ok", "durationMs": durationMs])
        return
      }
      let generator = AVAssetImageGenerator(asset: asset)
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(width: CGFloat(maxWidth), height: CGFloat(maxWidth))
      generator.requestedTimeToleranceBefore = CMTime(seconds: 2.0, preferredTimescale: 600)
      generator.requestedTimeToleranceAfter = CMTime(seconds: 2.0, preferredTimescale: 600)
      let registered = PhotoRequestRegistry.shared.register(requestId) {
        generator.cancelAllCGImageGeneration()
        once.fire(["status": "cancelled"])
      }
      if !registered { return }
      let primarySec = seconds >= 6.0 ? 3.0 : (seconds >= 1.0 ? seconds / 3.0 : 0.0)
      let candidates: [Double] = primarySec > 0 ? [primarySec, 0.0] : [0.0]
      var jpegData: Data?
      for sec in candidates {
        if PhotoRequestRegistry.shared.isCancelled(requestId) || once.hasFired {
          once.fire(["status": "cancelled"])
          return
        }
        autoreleasepool {
          let target = CMTime(seconds: sec, preferredTimescale: 600)
          if let cgImage = try? generator.copyCGImage(at: target, actualTime: nil) {
            let uiImage = UIImage(cgImage: cgImage)
            if let encoded = uiImage.jpegData(compressionQuality: 0.80), !encoded.isEmpty {
              jpegData = encoded
            }
          }
        }
        if jpegData != nil { break }
      }
      if PhotoRequestRegistry.shared.isCancelled(requestId) || once.hasFired {
        once.fire(["status": "cancelled"])
        return
      }
      var payload: [String: Any] = ["status": "ok", "durationMs": durationMs]
      if let data = jpegData {
        payload["thumbnailBytes"] = FlutterStandardTypedData(bytes: data)
      }
      once.fire(payload)
    }
  }

  static func resolveCurrentVideo(
    assetIdentifier: String,
    checkOnly: Bool = false,
    requestId: String? = nil,
    completion: @escaping ([String: Any]) -> Void
  ) {
    let once = OnceCallback { payload in
      PhotoRequestRegistry.shared.finish(requestId)
      completion(payload)
    }
    if PhotoRequestRegistry.shared.isCancelled(requestId) {
      once.fire(["status": "cancelled"])
      return
    }
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard status == .authorized || status == .limited else {
      once.fire(["status": "permissionDenied"])
      return
    }
    guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetIdentifier], options: nil).firstObject else {
      once.fire(["status": "fileMoved"])
      return
    }
    if checkOnly {
      once.fire(["status": "resolved", "path": assetIdentifier])
      return
    }
    let options = PHVideoRequestOptions()
    options.isNetworkAccessAllowed = true
    options.deliveryMode = .highQualityFormat
    // Always resolve the current edited representation instead of stale cached bytes.
    options.version = .current
    var phReqId: PHImageRequestID = PHInvalidImageRequestID
    phReqId = PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, info in
      if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
        once.fire(["status": "cancelled"])
        return
      }
      if PhotoRequestRegistry.shared.isCancelled(requestId) || once.hasFired {
        once.fire(["status": "cancelled"])
        return
      }
      if let urlAsset = avAsset as? AVURLAsset {
        once.fire(["status": "resolved", "path": urlAsset.url.path])
        return
      }
      // Edited Photos videos (trim/filter/slow-mo) can return AVComposition
      // rather than AVURLAsset; stream-export on-demand to purgeable tmp/ only.
      guard let composition = avAsset else {
        once.fire(["status": "fileMoved"])
        return
      }
      exportCompositionToTemp(asset: composition, requestId: requestId, once: once)
    }
    if phReqId != PHInvalidImageRequestID {
      let registered = PhotoRequestRegistry.shared.register(requestId) {
        PHImageManager.default().cancelImageRequest(phReqId)
        once.fire(["status": "cancelled"])
      }
      if registered && once.hasFired {
        PhotoRequestRegistry.shared.finish(requestId)
      }
    }
  }

  private static func hasSufficientDiskSpace(minBytes: Int64) -> Bool {
    let tmpDir = FileManager.default.temporaryDirectory
    guard let values = try? tmpDir.resourceValues(
      forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
    ) else { return true }
    if let important = values.volumeAvailableCapacityForImportantUsage {
      return important >= minBytes
    }
    if let basic = values.volumeAvailableCapacity {
      return Int64(basic) >= minBytes
    }
    return true
  }

  private static func exportCompositionToTemp(
    asset: AVAsset,
    requestId: String?,
    once: OnceCallback
  ) {
    if PhotoRequestRegistry.shared.isCancelled(requestId) || once.hasFired {
      once.fire(["status": "cancelled"])
      return
    }
    guard hasSufficientDiskSpace(minBytes: minExportFreeBytes) else {
      once.fire(["status": "insufficientSpace"])
      return
    }
    let preset = AVAssetExportSession.exportPresets(compatibleWith: asset)
      .contains(AVAssetExportPresetPassthrough)
      ? AVAssetExportPresetPassthrough
      : AVAssetExportPresetHighestQuality
    guard let exporter = AVAssetExportSession(asset: asset, presetName: preset) else {
      once.fire(["status": "fileMoved"])
      return
    }
    let fileType: AVFileType
    let fileExt: String
    if exporter.supportedFileTypes.contains(.mp4) {
      fileType = .mp4; fileExt = "mp4"
    } else if exporter.supportedFileTypes.contains(.mov) {
      fileType = .mov; fileExt = "mov"
    } else {
      once.fire(["status": "fileMoved"])
      return
    }
    let outUrl = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(tempExportPrefix)\(UUID().uuidString).\(fileExt)")
    exporter.outputURL = outUrl
    exporter.outputFileType = fileType
    exporter.shouldOptimizeForNetworkUse = false
    let registered = PhotoRequestRegistry.shared.register(requestId) {
      exporter.cancelExport()
      try? FileManager.default.removeItem(at: outUrl)
      once.fire(["status": "cancelled"])
    }
    if !registered { return }
    exporter.exportAsynchronously {
      if exporter.status == .completed && !PhotoRequestRegistry.shared.isCancelled(requestId) {
        once.fire(["status": "resolved", "path": outUrl.path, "temporary": true])
        return
      }
      try? FileManager.default.removeItem(at: outUrl)
      if exporter.status == .cancelled || PhotoRequestRegistry.shared.isCancelled(requestId) {
        once.fire(["status": "cancelled"])
        return
      }
      once.fire(["status": "fileMoved"])
    }
  }

  /// Reports Mach `task_vm_info` physical footprint (the metric iOS Jetsam uses)
  /// and resident memory in bytes for real-runtime regression evidence.
  static func processMemoryStats() -> [String: Any] {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
    )
    let kr: kern_return_t = withUnsafeMutablePointer(to: &info) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
      }
    }
    guard kr == KERN_SUCCESS else {
      return ["physFootprintBytes": Int64(-1), "residentBytes": Int64(-1)]
    }
    return [
      "physFootprintBytes": Int64(info.phys_footprint),
      "residentBytes": Int64(info.resident_size),
    ]
  }

  #if DEBUG && targetEnvironment(simulator)
  static func handleDebugMethod(
    _ method: String,
    args: [String: Any],
    result: @escaping FlutterResult
  ) -> Bool {
    guard method == "synthesizeDebugTestVideo" else { return false }
    guard let path = args["path"] as? String, !path.isEmpty else {
      result(["status": "error", "message": "missing path"])
      return true
    }
    synthesizeDebugTestVideo(
      path: path,
      width: args["width"] as? Int ?? 640,
      height: args["height"] as? Int ?? 360,
      durationSec: args["durationSec"] as? Int ?? 6,
      bitrate: args["bitrate"] as? Int ?? 1_200_000
    ) { payload in DispatchQueue.main.async { result(payload) } }
    return true
  }

  /// Simulator-only debug helper synthesizing a legal valid H.264 MP4 video of
  /// arbitrary resolution/duration/bitrate via `AVAssetWriter` for automated
  /// multi-size regression tests. Compiled completely out of Release IPA builds.
  static func synthesizeDebugTestVideo(
    path: String,
    width: Int,
    height: Int,
    durationSec: Int,
    bitrate: Int,
    completion: @escaping ([String: Any]) -> Void
  ) {
    probeQueue.async {
      let outUrl = URL(fileURLWithPath: path)
      try? FileManager.default.removeItem(at: outUrl)
      let w = max(64, (width / 2) * 2)
      let h = max(64, (height / 2) * 2)
      let fps: Int32 = 10
      let totalFrames = max(1, durationSec) * Int(fps)
      do {
        let writer = try AVAssetWriter(outputURL: outUrl, fileType: .mp4)
        let settings: [String: Any] = [
          AVVideoCodecKey: AVVideoCodecType.h264,
          AVVideoWidthKey: w,
          AVVideoHeightKey: h,
          AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: max(128_000, bitrate),
            AVVideoMaxKeyFrameIntervalKey: Int(fps),
          ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let attrs: [String: Any] = [
          kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
          kCVPixelBufferWidthKey as String: w,
          kCVPixelBufferHeightKey as String: h,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
          assetWriterInput: input,
          sourcePixelBufferAttributes: attrs
        )
        guard writer.canAdd(input) else {
          completion(["status": "error", "message": "cannot add AVAssetWriterInput"])
          return
        }
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let templateRow = UnsafeMutableRawPointer.allocate(byteCount: w * 4, alignment: 4)
        defer { templateRow.deallocate() }
        for frameIdx in 0..<totalFrames {
          while !input.isReadyForMoreMediaData {
            Thread.sleep(forTimeInterval: 0.005)
          }
          var appendOk = false
          autoreleasepool {
            guard let pool = adaptor.pixelBufferPool else { return }
            var pbOpt: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOpt)
            guard status == kCVReturnSuccess, let pb = pbOpt else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            if let base = CVPixelBufferGetBaseAddress(pb) {
              let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
              let rowBytes = w * 4
              let phase = UInt32((frameIdx * 11) % 200 + 35)
              let colors: [UInt32] = [
                (255 << 24) | (phase << 16) | (80 << 8) | 120,
                (255 << 24) | (60 << 16) | (phase << 8) | 220,
                (255 << 24) | (210 << 16) | (190 << 8) | phase,
                (255 << 24) | (210 << 16) | (80 << 8) | 220,
              ]
              let stripe = max(1, h / 4)
              let tplU32 = templateRow.assumingMemoryBound(to: UInt32.self)
              var lastBand = -1
              for row in 0..<h {
                let band = (row / stripe) % 4
                if band != lastBand {
                  lastBand = band
                  let c = colors[band]
                  for x in 0..<w { tplU32[x] = c }
                }
                memcpy(base.advanced(by: row * bytesPerRow), templateRow, rowBytes)
              }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            let pts = CMTime(value: CMTimeValue(frameIdx), timescale: fps)
            appendOk = adaptor.append(pb, withPresentationTime: pts)
          }
          if !appendOk {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outUrl)
            completion(["status": "error", "message": "pixel append failed at frame \(frameIdx)"])
            return
          }
        }
        input.markAsFinished()
        let sema = DispatchSemaphore(value: 0)
        writer.finishWriting { sema.signal() }
        sema.wait()
        if writer.status == .completed {
          let size = (try? FileManager.default.attributesOfItem(atPath: outUrl.path)[.size] as? NSNumber)?.int64Value ?? 0
          completion(["status": "ok", "path": outUrl.path, "bytes": size])
        } else {
          try? FileManager.default.removeItem(at: outUrl)
          completion(["status": "error", "message": writer.error?.localizedDescription ?? "writer failed"])
        }
      } catch {
        try? FileManager.default.removeItem(at: outUrl)
        completion(["status": "error", "message": error.localizedDescription])
      }
    }
  }
  #endif
}
