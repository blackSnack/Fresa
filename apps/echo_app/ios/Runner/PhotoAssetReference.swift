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
///
/// Tracks `activeIds` synchronously on request entry (`begin`) so:
/// - A late `cancel(id)` arriving after `finish(id)` is a strict no-op and
///   never accumulates unbounded tombstones in `cancelledIds`.
/// - A late `register(id)` racing after `finish(id)` is rejected and never
///   leaks closures in `cancellers`.
/// - A stale lower-stage `register(id, stage: 1)` returning after a newer stage
///   `register(id, stage: 2)` already took ownership (e.g. `requestAVAsset`
///   callback entering `exportCompositionToTemp` before outer `requestAVAsset`
///   returns `phReqId`) NEVER overwrites or redundantly fires the canceller.
/// - `cancel(id)` arriving between `begin(id)` and `register(id)` immediately
///   invokes the canceller when `register(id)` runs.
final class PhotoRequestRegistry {
  static let shared = PhotoRequestRegistry()
  private let lock = NSLock()
  private var activeIds: Set<String> = []
  private var cancellers: [String: () -> Void] = [:]
  private var cancelledIds: Set<String> = []
  private var highestStage: [String: Int] = [:]

  func begin(_ requestId: String?) {
    guard let id = requestId, !id.isEmpty else { return }
    lock.lock()
    activeIds.insert(id)
    cancelledIds.remove(id)
    cancellers.removeValue(forKey: id)
    highestStage.removeValue(forKey: id)
    lock.unlock()
  }

  func register(
    _ requestId: String?,
    stage: Int = 0,
    cancel: @escaping () -> Void
  ) -> Bool {
    guard let id = requestId, !id.isEmpty else { return true }
    lock.lock()
    guard activeIds.contains(id) else {
      lock.unlock()
      return false
    }
    if let prevStage = highestStage[id], stage < prevStage {
      // Stale lower-stage registration arrived after a newer stage already took
      // ownership. Keep the newer stage canceller intact and do not fire.
      lock.unlock()
      return true
    }
    if cancelledIds.contains(id) {
      lock.unlock()
      cancel()
      return false
    }
    highestStage[id] = stage
    cancellers[id] = cancel
    lock.unlock()
    return true
  }

  func finish(_ requestId: String?) {
    guard let id = requestId, !id.isEmpty else { return }
    lock.lock()
    activeIds.remove(id)
    cancellers.removeValue(forKey: id)
    cancelledIds.remove(id)
    highestStage.removeValue(forKey: id)
    lock.unlock()
  }

  func cancel(_ requestId: String) {
    guard !requestId.isEmpty else { return }
    lock.lock()
    guard activeIds.contains(requestId) else {
      lock.unlock()
      return
    }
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

  #if targetEnvironment(simulator)
  func debugCounts() -> [String: Int] {
    lock.lock()
    defer { lock.unlock() }
    return [
      "active": activeIds.count,
      "cancellers": cancellers.count,
      "cancelled": cancelledIds.count,
      "stages": highestStage.count,
    ]
  }
  #endif
}

#if targetEnvironment(simulator)
final class PhotoDebugCounters {
  static let shared = PhotoDebugCounters()
  private let lock = NSLock()
  private var probePhotoCalls = 0
  private var probeLocalCalls = 0
  private var resolveAssetFullCalls = 0
  private var resolveAssetCheckOnlyCalls = 0
  private var compositionExportCalls = 0

  func recordProbePhoto() { lock.lock(); probePhotoCalls += 1; lock.unlock() }
  func recordProbeLocal() { lock.lock(); probeLocalCalls += 1; lock.unlock() }
  func recordResolveFull() { lock.lock(); resolveAssetFullCalls += 1; lock.unlock() }
  func recordResolveCheckOnly() { lock.lock(); resolveAssetCheckOnlyCalls += 1; lock.unlock() }
  func recordCompositionExport() { lock.lock(); compositionExportCalls += 1; lock.unlock() }

  func snapshot(reset: Bool = false) -> [String: Int] {
    lock.lock()
    defer { lock.unlock() }
    let out: [String: Int] = [
      "probePhotoCalls": probePhotoCalls,
      "probeLocalCalls": probeLocalCalls,
      "resolveAssetFullCalls": resolveAssetFullCalls,
      "resolveAssetCheckOnlyCalls": resolveAssetCheckOnlyCalls,
      "compositionExportCalls": compositionExportCalls,
    ]
    if reset {
      probePhotoCalls = 0
      probeLocalCalls = 0
      resolveAssetFullCalls = 0
      resolveAssetCheckOnlyCalls = 0
      compositionExportCalls = 0
    }
    return out
  }
}
#endif

enum PhotoAssetReference {
  static let schemePrefix = "phasset://"
  static let tempExportPrefix = "echo_ph_"
  static let tempSessionsRootName = "echo_ph_sessions"
  static let currentSessionId = UUID().uuidString
  static var currentSessionDirName: String { "gen_\(currentSessionId)" }
  static let minExportFreeBytes: Int64 = 200 * 1024 * 1024
  /// Monotonic cancellation stages for a single `requestId`:
  /// Stage 1 = PhotoKit `PHImageManager` fetch; Stage 2 = `AVAssetExportSession`.
  /// Prevents a late outer Stage 1 registration from overwriting Stage 2 when
  /// `requestAVAsset`'s callback enters `exportCompositionToTemp` first.
  static let stagePhotoKitFetch = 1
  static let stageExportSession = 2
  private static let probeQueue = DispatchQueue(
    label: "app.echospeak.photo_metadata_probe",
    qos: .utility
  )

  static var tempSessionsRootDir: URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent(tempSessionsRootName, isDirectory: true)
  }

  /// Process-generation-isolated directory for temporary `AVComposition` exports
  /// created by THIS process only (`tmp/echo_ph_sessions/gen_<currentSessionId>/`).
  /// Because async orphan cleanup exclusively sweeps sibling `gen_*` directories
  /// from previous processes and legacy flat `tmp/echo_ph_*.{mp4,mov}` files,
  /// cleanup can never race with or delete active exports from the live process.
  static var currentSessionTempDir: URL {
    tempSessionsRootDir.appendingPathComponent(currentSessionDirName, isDirectory: true)
  }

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

  /// Removes orphaned temporary exports left by PREVIOUS processes on a
  /// background utility queue so cold startup never blocks the main thread:
  /// 1. Deletes sibling `gen_*` directories under `tmp/echo_ph_sessions/` whose
  ///    generation ID != `currentSessionDirName` (never touches live exports).
  /// 2. Deletes legacy flat `tmp/echo_ph_*.{mp4,mov}` regular files from older
  ///    app versions (safe because the live process writes exclusively inside
  ///    `currentSessionTempDir`).
  static func cleanupOrphanedTempExports(completion: (() -> Void)? = nil) {
    probeQueue.async {
      let fm = FileManager.default
      let tmp = fm.temporaryDirectory
      let sessionsRoot = tempSessionsRootDir
      if let dirs = try? fm.contentsOfDirectory(
        at: sessionsRoot,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: .skipsHiddenFiles
      ) {
        for dirUrl in dirs {
          let name = dirUrl.lastPathComponent
          guard name.hasPrefix("gen_"), name != currentSessionDirName else { continue }
          try? fm.removeItem(at: dirUrl)
        }
      }
      if let items = try? fm.contentsOfDirectory(
        at: tmp,
        includingPropertiesForKeys: [.isRegularFileKey],
        options: .skipsHiddenFiles
      ) {
        for url in items {
          let name = url.lastPathComponent
          guard name.hasPrefix(tempExportPrefix),
            name.hasSuffix(".mp4") || name.hasSuffix(".mov")
          else { continue }
          guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
          try? fm.removeItem(at: url)
        }
      }
      completion?()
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
    PhotoRequestRegistry.shared.begin(requestId)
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
    #if targetEnvironment(simulator)
    PhotoDebugCounters.shared.recordProbePhoto()
    #endif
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
      _ = PhotoRequestRegistry.shared.register(requestId, stage: stagePhotoKitFetch) {
        PHImageManager.default().cancelImageRequest(phReqId)
        once.fire(["status": "cancelled"])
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
    #if targetEnvironment(simulator)
    PhotoDebugCounters.shared.recordProbeLocal()
    #endif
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
    #if targetEnvironment(simulator)
    if checkOnly {
      PhotoDebugCounters.shared.recordResolveCheckOnly()
    } else {
      PhotoDebugCounters.shared.recordResolveFull()
    }
    #endif
    PhotoRequestRegistry.shared.begin(requestId)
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
      // rather than AVURLAsset; stream-export on-demand to current-session tmp/ only.
      guard let composition = avAsset else {
        once.fire(["status": "fileMoved"])
        return
      }
      exportCompositionToTemp(asset: composition, requestId: requestId, once: once)
    }
    if phReqId != PHInvalidImageRequestID {
      _ = PhotoRequestRegistry.shared.register(requestId, stage: stagePhotoKitFetch) {
        PHImageManager.default().cancelImageRequest(phReqId)
        once.fire(["status": "cancelled"])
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
    #if targetEnvironment(simulator)
    PhotoDebugCounters.shared.recordCompositionExport()
    #endif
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
    let sessionDir = currentSessionTempDir
    do {
      try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
    } catch {
      once.fire(["status": "fileMoved"])
      return
    }
    let outUrl = sessionDir
      .appendingPathComponent("\(tempExportPrefix)\(UUID().uuidString).\(fileExt)")
    exporter.outputURL = outUrl
    exporter.outputFileType = fileType
    exporter.shouldOptimizeForNetworkUse = false
    let registered = PhotoRequestRegistry.shared.register(requestId, stage: stageExportSession) {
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

  #if targetEnvironment(simulator)
  /// Simulator-only test trigger invoked solely when launched with
  /// `-echo_ci_request_photos_auth` by the isolated CI XCUITest runner.
  /// Calls the real production `PHPhotoLibrary.requestAuthorization(for: .readWrite)`
  /// so iOS presents the real system consent dialog, and writes the observed
  /// pre/post authorization status to `tmp/echo_sim_photos_auth.json`.
  static func requestSimulatorPhotoAuthForTest() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
      let preStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
      PHPhotoLibrary.requestAuthorization(for: .readWrite) { postStatus in
        let record: [String: Any] = [
          "preStatus": preStatus.rawValue,
          "postStatus": postStatus.rawValue,
          "bundleId": Bundle.main.bundleIdentifier ?? "",
        ]
        NSLog(
          "[ECHO_SIM_AUTH] preStatus=%ld postStatus=%ld bundleId=%@",
          preStatus.rawValue,
          postStatus.rawValue,
          Bundle.main.bundleIdentifier ?? ""
        )
        if let data = try? JSONSerialization.data(withJSONObject: record) {
          let outUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("echo_sim_photos_auth.json")
          try? data.write(to: outUrl, options: .atomic)
        }
      }
    }
  }

  /// Enumerates video PHAssets currently in the isolated Simulator Photos
  /// library using the exact production `makeUri` / `preferredExtension` logic.
  private static func listSimulatorPhotoVideoAssets(
    completion: @escaping ([String: Any]) -> Void
  ) {
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard status == .authorized || status == .limited else {
      completion([
        "status": "permissionDenied",
        "authStatusRaw": status.rawValue,
      ])
      return
    }
    probeQueue.async {
      let fetchOpts = PHFetchOptions()
      fetchOpts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
      let result = PHAsset.fetchAssets(with: .video, options: fetchOpts)
      var items: [[String: Any]] = []
      result.enumerateObjects { asset, _, _ in
        let resources = PHAssetResource.assetResources(for: asset)
        let videoRes = resources.first(where: {
          $0.type == .video || $0.type == .fullSizeVideo
        }) ?? resources.first
        let origName = videoRes?.originalFilename ?? "video.mp4"
        let fileSize = (videoRes?.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0
        let ext = preferredExtension(for: asset, fallbackTypeId: UTType.mpeg4Movie.identifier)
        guard let uri = makeUri(
          assetIdentifier: asset.localIdentifier,
          suggestedName: origName,
          preferredExtension: ext
        ) else { return }
        let durMs = asset.duration.isFinite && asset.duration > 0
          ? Int((asset.duration * 1000.0).rounded())
          : 0
        items.append([
          "localIdentifier": asset.localIdentifier,
          "uri": uri,
          "originalFilename": origName,
          "durationMs": durMs,
          "pixelWidth": asset.pixelWidth,
          "pixelHeight": asset.pixelHeight,
          "fileSizeBytes": fileSize,
        ])
      }
      completion([
        "status": "ok",
        "authStatusRaw": status.rawValue,
        "tmpDir": FileManager.default.temporaryDirectory.path,
        "assets": items,
      ])
    }
  }

  /// Applies a real `PHContentEditingOutput` edit to an existing Simulator
  /// video `PHAsset` so E2E exercises a genuinely edited PhotoKit asset.
  private static func applySimulatorPhotoEdit(
    assetIdentifier: String,
    editedPath: String,
    completion: @escaping ([String: Any]) -> Void
  ) {
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard status == .authorized || status == .limited else {
      completion(["status": "permissionDenied", "authStatusRaw": status.rawValue])
      return
    }
    guard FileManager.default.fileExists(atPath: editedPath) else {
      completion(["status": "error", "message": "editedPath missing: \(editedPath)"])
      return
    }
    guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetIdentifier], options: nil).firstObject else {
      completion(["status": "fileMoved"])
      return
    }
    let editOpts = PHContentEditingInputRequestOptions()
    editOpts.isNetworkAccessAllowed = false
    asset.requestContentEditingInput(with: editOpts) { input, info in
      guard let contentInput = input else {
        let errDesc = (info[PHContentEditingInputErrorKey] as? NSError)?.localizedDescription
          ?? "requestContentEditingInput returned nil"
        completion(["status": "ok", "edited": false, "editError": errDesc])
        return
      }
      let output = PHContentEditingOutput(contentEditingInput: contentInput)
      output.adjustmentData = PHAdjustmentData(
        formatIdentifier: "app.echospeak.e2e.edit",
        formatVersion: "1.0",
        data: Data("e2e-edited-video".utf8)
      )
      do {
        try? FileManager.default.removeItem(at: output.renderedContentURL)
        try FileManager.default.copyItem(
          at: URL(fileURLWithPath: editedPath),
          to: output.renderedContentURL
        )
      } catch {
        completion(["status": "ok", "edited": false, "editError": "copy renderedContentURL failed: \(error.localizedDescription)"])
        return
      }
      PHPhotoLibrary.shared().performChanges({
        let changeReq = PHAssetChangeRequest(for: asset)
        changeReq.contentEditingOutput = output
      }) { editSuccess, editErr in
        let refreshed = PHAsset.fetchAssets(withLocalIdentifiers: [assetIdentifier], options: nil).firstObject ?? asset
        let durMs = refreshed.duration.isFinite && refreshed.duration > 0
          ? Int((refreshed.duration * 1000.0).rounded())
          : 0
        if editSuccess {
          completion(["status": "ok", "edited": true, "durationMs": durMs])
        } else {
          completion([
            "status": "ok",
            "edited": false,
            "durationMs": durMs,
            "editError": editErr?.localizedDescription ?? "commit edit failed",
          ])
        }
      }
    }
  }

  static func handleDebugMethod(
    _ method: String,
    args: [String: Any],
    result: @escaping FlutterResult
  ) -> Bool {
    switch method {
    case "synthesizeDebugTestVideo":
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

    case "seedSimulatorPhotoAsset":
      guard let path = args["path"] as? String, !path.isEmpty else {
        result(["status": "error", "message": "missing path"])
        return true
      }
      seedSimulatorPhotoAsset(
        path: path,
        editedPath: args["editedPath"] as? String,
        suggestedName: args["suggestedName"] as? String
      ) { payload in DispatchQueue.main.async { result(payload) } }
      return true

    case "getNativeDebugCounters":
      let reset = args["reset"] as? Bool ?? false
      var payload: [String: Any] = PhotoDebugCounters.shared.snapshot(reset: reset)
      payload["registry"] = PhotoRequestRegistry.shared.debugCounts()
      result(payload)
      return true

    case "verifyTempExportCleanupIsolation":
      verifyTempExportCleanupIsolation { payload in
        DispatchQueue.main.async { result(payload) }
      }
      return true

    case "verifyRequestRegistryRaces":
      verifyRequestRegistryRaces { payload in
        DispatchQueue.main.async { result(payload) }
      }
      return true

    case "verifyEditedCompositionExportLifecycle":
      guard let path = args["path"] as? String, !path.isEmpty else {
        result(["status": "error", "message": "missing path"])
        return true
      }
      verifyEditedCompositionExportLifecycle(sourcePath: path) { payload in
        DispatchQueue.main.async { result(payload) }
      }
      return true

    case "listSimulatorPhotoVideoAssets":
      listSimulatorPhotoVideoAssets { payload in
        DispatchQueue.main.async { result(payload) }
      }
      return true

    case "applySimulatorPhotoEdit":
      guard let ref = args["ref"] as? String,
        let assetId = extractAssetIdentifier(from: ref),
        let editedPath = args["editedPath"] as? String,
        !editedPath.isEmpty
      else {
        result(["status": "error", "message": "missing ref or editedPath"])
        return true
      }
      applySimulatorPhotoEdit(assetIdentifier: assetId, editedPath: editedPath) { payload in
        DispatchQueue.main.async { result(payload) }
      }
      return true

    default:
      return false
    }
  }

  /// Deterministic concurrency & orphan-cleanup verification on iOS Simulator:
  /// - Seeds a prior-process session dir (`gen_STALE-PRIOR-*`) AND a legacy flat
  ///   `tmp/echo_ph_legacy_*.mp4` file, PLUS an active current-process export
  ///   inside `currentSessionTempDir`.
  /// - Triggers overlapping async `cleanupOrphanedTempExports()` sweeps while
  ///   concurrently reading/writing the live current-process file.
  /// - Proves prior-process & legacy orphans are deleted while the live export
  ///   is 100% untouched.
  private static func verifyTempExportCleanupIsolation(
    completion: @escaping ([String: Any]) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let fm = FileManager.default
      let tmp = fm.temporaryDirectory
      let priorDir = tempSessionsRootDir.appendingPathComponent(
        "gen_STALE_PRIOR_\(UUID().uuidString)",
        isDirectory: true
      )
      let priorFile = priorDir.appendingPathComponent("\(tempExportPrefix)old_dead.mp4")
      let legacyFlat = tmp.appendingPathComponent("\(tempExportPrefix)legacy_stale_\(UUID().uuidString).mp4")
      let liveDir = currentSessionTempDir
      let liveFile = liveDir.appendingPathComponent("\(tempExportPrefix)active_live_\(UUID().uuidString).mp4")
      let expectedBytes = Data("LIVE_EXPORT_PAYLOAD_334".utf8)

      do {
        try fm.createDirectory(at: priorDir, withIntermediateDirectories: true)
        try Data("DEAD_PRIOR_SESSION".utf8).write(to: priorFile)
        try Data("DEAD_LEGACY_FLAT".utf8).write(to: legacyFlat)
        try fm.createDirectory(at: liveDir, withIntermediateDirectories: true)
        try expectedBytes.write(to: liveFile)
      } catch {
        completion(["status": "error", "message": "setup failed: \(error.localizedDescription)"])
        return
      }

      let group = DispatchGroup()
      for _ in 0..<5 {
        group.enter()
        cleanupOrphanedTempExports { group.leave() }
      }
      var liveSurvivedDuringSweep = true
      for _ in 0..<20 {
        if (try? Data(contentsOf: liveFile)) != expectedBytes {
          liveSurvivedDuringSweep = false
          break
        }
        Thread.sleep(forTimeInterval: 0.002)
      }
      group.wait()

      let priorDirDeleted = !fm.fileExists(atPath: priorDir.path)
      let legacyFlatDeleted = !fm.fileExists(atPath: legacyFlat.path)
      let liveBytesAfter = try? Data(contentsOf: liveFile)
      let liveIntactAfter = (liveBytesAfter == expectedBytes)
      try? fm.removeItem(at: liveFile)

      completion([
        "status": "ok",
        "priorDirDeleted": priorDirDeleted,
        "legacyFlatDeleted": legacyFlatDeleted,
        "liveSurvivedDuringSweep": liveSurvivedDuringSweep,
        "liveIntactAfter": liveIntactAfter,
      ])
    }
  }

  /// Deterministic concurrency verification of `PhotoRequestRegistry`:
  /// exercises 100 rounds of late-cancel after finish, cancel-before-register,
  /// late-register after finish, parallel cancel/finish races, AND exact
  /// Stage 2 -> late Stage 1 inversion (reproducing `requestAVAsset` callback
  /// registering Stage 2 `exportCompositionToTemp` before outer Stage 1
  /// returns `phReqId`), asserting zero overwrites and zero leaked entries.
  private static func verifyRequestRegistryRaces(
    completion: @escaping ([String: Any]) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let reg = PhotoRequestRegistry.shared
      var earlyCancelCallbackCount = 0
      var lateRegisterRejectedCount = 0
      var stage2ExportCancelCount = 0
      var stage1StaleOverwriteCount = 0
      var stage2CancelBeforeLateStage1Count = 0
      var stage1PostCancelFireCount = 0
      let iterations = 100
      let concurrentQueue = DispatchQueue(
        label: "app.echospeak.registry_race_test",
        attributes: .concurrent
      )

      for i in 0..<iterations {
        // 1. begin -> finish -> late cancel (must NOT accumulate in cancelledIds)
        let idLateCancel = "race_late_cancel_\(i)"
        reg.begin(idLateCancel)
        reg.finish(idLateCancel)
        reg.cancel(idLateCancel)

        // 2. begin -> cancel -> late register (canceller fires immediately; finish clears all)
        let idEarlyCancel = "race_early_cancel_\(i)"
        reg.begin(idEarlyCancel)
        reg.cancel(idEarlyCancel)
        let registered = reg.register(idEarlyCancel, stage: stagePhotoKitFetch) {
          earlyCancelCallbackCount += 1
        }
        if !registered {
          reg.finish(idEarlyCancel)
        }

        // 3. begin -> finish -> late register (must reject, zero leak)
        let idLateReg = "race_late_reg_\(i)"
        reg.begin(idLateReg)
        reg.finish(idLateReg)
        if !reg.register(idLateReg, stage: stagePhotoKitFetch, cancel: {}) {
          lateRegisterRejectedCount += 1
        }

        // 4. Parallel cancel + finish race
        let idParallel = "race_parallel_\(i)"
        reg.begin(idParallel)
        _ = reg.register(idParallel, stage: stagePhotoKitFetch, cancel: {})
        let g = DispatchGroup()
        g.enter()
        concurrentQueue.async {
          reg.cancel(idParallel)
          g.leave()
        }
        g.enter()
        concurrentQueue.async {
          reg.finish(idParallel)
          g.leave()
        }
        g.wait()
        reg.finish(idParallel)

        // 5. Exact stage-inversion race: callback enters exportCompositionToTemp
        //    (stageExportSession=2) BEFORE outer requestAVAsset returns phReqId
        //    and registers (stagePhotoKitFetch=1). Cancel MUST fire Stage 2,
        //    never Stage 1.
        let idStageInversion = "race_stage_inversion_\(i)"
        reg.begin(idStageInversion)
        _ = reg.register(idStageInversion, stage: stageExportSession) {
          stage2ExportCancelCount += 1
        }
        _ = reg.register(idStageInversion, stage: stagePhotoKitFetch) {
          stage1StaleOverwriteCount += 1
        }
        reg.cancel(idStageInversion)
        reg.finish(idStageInversion)

        // 6. Stage 2 cancelled while active, THEN late Stage 1 arrives before
        //    finish(). Stale Stage 1 must NOT fire redundantly and finish() must
        //    leave zero registry entries.
        let idCancelBeforeLateStage1 = "race_cancel_before_late_s1_\(i)"
        reg.begin(idCancelBeforeLateStage1)
        _ = reg.register(idCancelBeforeLateStage1, stage: stageExportSession) {
          stage2CancelBeforeLateStage1Count += 1
        }
        reg.cancel(idCancelBeforeLateStage1)
        _ = reg.register(idCancelBeforeLateStage1, stage: stagePhotoKitFetch) {
          stage1PostCancelFireCount += 1
        }
        reg.finish(idCancelBeforeLateStage1)
      }

      let counts = reg.debugCounts()
      completion([
        "status": "ok",
        "iterations": iterations,
        "earlyCancelCallbackCount": earlyCancelCallbackCount,
        "lateRegisterRejectedCount": lateRegisterRejectedCount,
        "stage2ExportCancelCount": stage2ExportCancelCount,
        "stage1StaleOverwriteCount": stage1StaleOverwriteCount,
        "stage2CancelBeforeLateStage1Count": stage2CancelBeforeLateStage1Count,
        "stage1PostCancelFireCount": stage1PostCancelFireCount,
        "active": counts["active"] ?? -1,
        "cancellers": counts["cancellers"] ?? -1,
        "cancelled": counts["cancelled"] ?? -1,
        "stages": counts["stages"] ?? -1,
      ])
    }
  }

  /// Exercises the real `exportCompositionToTemp` code path using a trimmed
  /// `AVMutableComposition` (the same AVFoundation type edited Photos videos
  /// produce), firing concurrent `cleanupOrphanedTempExports()` sweeps during
  /// and after export to prove session-dir isolation and deterministic cleanup.
  private static func verifyEditedCompositionExportLifecycle(
    sourcePath: String,
    completion: @escaping ([String: Any]) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let srcUrl = URL(fileURLWithPath: sourcePath)
      let srcAsset = AVURLAsset(url: srcUrl)
      guard let videoTrack = srcAsset.tracks(withMediaType: .video).first else {
        completion(["status": "error", "message": "no video track in \(sourcePath)"])
        return
      }
      let comp = AVMutableComposition()
      guard let compTrack = comp.addMutableTrack(
        withMediaType: .video,
        preferredTrackID: kCMPersistentTrackID_Invalid
      ) else {
        completion(["status": "error", "message": "failed to create composition track"])
        return
      }
      let fullDur = srcAsset.duration
      let trimSec = min(6.0, CMTimeGetSeconds(fullDur))
      let range = CMTimeRange(
        start: .zero,
        duration: CMTime(seconds: max(1.0, trimSec), preferredTimescale: 600)
      )
      do {
        try compTrack.insertTimeRange(range, of: videoTrack, at: .zero)
      } catch {
        completion(["status": "error", "message": "insertTimeRange failed: \(error.localizedDescription)"])
        return
      }

      let reqId = "e2e_comp_export_\(UUID().uuidString)"
      PhotoRequestRegistry.shared.begin(reqId)
      let exportSema = DispatchSemaphore(value: 0)
      var exportPayload: [String: Any] = [:]
      let once = OnceCallback { payload in
        PhotoRequestRegistry.shared.finish(reqId)
        exportPayload = payload
        exportSema.signal()
      }

      // Fire overlapping async orphan sweeps concurrently with live composition export.
      let sweepGroup = DispatchGroup()
      for _ in 0..<3 {
        sweepGroup.enter()
        cleanupOrphanedTempExports { sweepGroup.leave() }
      }
      exportCompositionToTemp(asset: comp, requestId: reqId, once: once)
      let waitRes = exportSema.wait(timeout: .now() + 30.0)
      sweepGroup.wait()

      guard waitRes == .success,
        exportPayload["status"] as? String == "resolved",
        let exportedPath = exportPayload["path"] as? String,
        exportPayload["temporary"] as? Bool == true
      else {
        completion([
          "status": "error",
          "message": "composition export failed or timed out: \(exportPayload)",
        ])
        return
      }

      let inCurrentSessionDir = exportedPath.hasPrefix(currentSessionTempDir.path)
      let existsAfterSweep = FileManager.default.fileExists(atPath: exportedPath)
      let exportedBytes = (try? FileManager.default.attributesOfItem(atPath: exportedPath)[.size] as? NSNumber)?.int64Value ?? 0
      try? FileManager.default.removeItem(atPath: exportedPath)

      // Negative control: start a second live export (Stage 2), inject a stale
      // Stage 1 registration on the same requestId, then cancel immediately.
      // Stale Stage 1 must NEVER fire and zero temp files or registry entries
      // may remain afterward.
      let cancelReqId = "e2e_comp_cancel_interleave_\(UUID().uuidString)"
      PhotoRequestRegistry.shared.begin(cancelReqId)
      let cancelSema = DispatchSemaphore(value: 0)
      var cancelPayload: [String: Any] = [:]
      let cancelOnce = OnceCallback { payload in
        PhotoRequestRegistry.shared.finish(cancelReqId)
        cancelPayload = payload
        cancelSema.signal()
      }
      var staleStage1Fired = false
      exportCompositionToTemp(asset: comp, requestId: cancelReqId, once: cancelOnce)
      _ = PhotoRequestRegistry.shared.register(cancelReqId, stage: stagePhotoKitFetch) {
        staleStage1Fired = true
      }
      PhotoRequestRegistry.shared.cancel(cancelReqId)
      _ = cancelSema.wait(timeout: .now() + 15.0)
      if let maybePath = cancelPayload["path"] as? String {
        try? FileManager.default.removeItem(atPath: maybePath)
      }
      let remainingInSession = (try? FileManager.default.contentsOfDirectory(
        at: currentSessionTempDir,
        includingPropertiesForKeys: nil,
        options: .skipsHiddenFiles
      ))?.count ?? 0
      let regCounts = PhotoRequestRegistry.shared.debugCounts()

      completion([
        "status": "ok",
        "inCurrentSessionDir": inCurrentSessionDir,
        "existsAfterSweep": existsAfterSweep,
        "exportedBytes": exportedBytes,
        "staleStage1Fired": staleStage1Fired,
        "cancelRaceOutcome": cancelPayload["status"] as? String ?? "unknown",
        "leakedTempFiles": remainingInSession,
        "registryActive": regCounts["active"] ?? -1,
        "registryCancellers": regCounts["cancellers"] ?? -1,
        "registryCancelled": regCounts["cancelled"] ?? -1,
        "registryStages": regCounts["stages"] ?? -1,
      ])
    }
  }

  /// Inserts a legal synthesized local video into the isolated iOS Simulator
  /// `PHPhotoLibrary` so automated E2E exercises the real `phasset://` PhotoKit
  /// pipeline (and optionally applies a real `PHContentEditingOutput` edit).
  /// Never triggers a blocking OS permission modal; returns `permissionDenied`
  /// if Photos access was not pre-granted via `simctl privacy grant photos`.
  private static func seedSimulatorPhotoAsset(
    path: String,
    editedPath: String?,
    suggestedName: String?,
    completion: @escaping ([String: Any]) -> Void
  ) {
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard status == .authorized || status == .limited else {
      completion([
        "status": "permissionDenied",
        "authStatusRaw": status.rawValue,
      ])
      return
    }
    let fileUrl = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path) else {
      completion(["status": "error", "message": "source file missing: \(path)"])
      return
    }
    var createdLocalId: String?
    PHPhotoLibrary.shared().performChanges({
      let req = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileUrl)
      createdLocalId = req?.placeholderForCreatedAsset?.localIdentifier
    }) { success, error in
      guard success, let localId = createdLocalId, !localId.isEmpty else {
        completion([
          "status": "error",
          "message": error?.localizedDescription ?? "PHAsset creation failed",
        ])
        return
      }
      guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil).firstObject else {
        completion(["status": "error", "message": "created PHAsset not fetchable"])
        return
      }
      let ext = preferredExtension(for: asset, fallbackTypeId: UTType.mpeg4Movie.identifier)
      let name = suggestedName ?? (path as NSString).lastPathComponent
      guard let uri = makeUri(assetIdentifier: localId, suggestedName: name, preferredExtension: ext) else {
        completion(["status": "error", "message": "makeUri failed"])
        return
      }
      let buildResult: (Bool, String?) -> [String: Any] = { edited, editError in
        let refreshed = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil).firstObject ?? asset
        let durMs = refreshed.duration.isFinite && refreshed.duration > 0
          ? Int((refreshed.duration * 1000.0).rounded())
          : 0
        var out: [String: Any] = [
          "status": "ok",
          "localIdentifier": localId,
          "uri": uri,
          "durationMs": durMs,
          "edited": edited,
        ]
        if let err = editError { out["editError"] = err }
        return out
      }
      guard let editSrcPath = editedPath, !editSrcPath.isEmpty,
        FileManager.default.fileExists(atPath: editSrcPath)
      else {
        completion(buildResult(false, nil))
        return
      }
      let editOpts = PHContentEditingInputRequestOptions()
      editOpts.isNetworkAccessAllowed = false
      asset.requestContentEditingInput(with: editOpts) { input, info in
        guard let contentInput = input else {
          let errDesc = (info[PHContentEditingInputErrorKey] as? NSError)?.localizedDescription
            ?? "requestContentEditingInput returned nil"
          completion(buildResult(false, errDesc))
          return
        }
        let output = PHContentEditingOutput(contentEditingInput: contentInput)
        output.adjustmentData = PHAdjustmentData(
          formatIdentifier: "app.echospeak.e2e.edit",
          formatVersion: "1.0",
          data: Data("e2e-edited-video".utf8)
        )
        do {
          try? FileManager.default.removeItem(at: output.renderedContentURL)
          try FileManager.default.copyItem(
            at: URL(fileURLWithPath: editSrcPath),
            to: output.renderedContentURL
          )
        } catch {
          completion(buildResult(false, "copy renderedContentURL failed: \(error.localizedDescription)"))
          return
        }
        PHPhotoLibrary.shared().performChanges({
          let changeReq = PHAssetChangeRequest(for: asset)
          changeReq.contentEditingOutput = output
        }) { editSuccess, editErr in
          if editSuccess {
            completion(buildResult(true, nil))
          } else {
            completion(buildResult(false, editErr?.localizedDescription ?? "commit edit failed"))
          }
        }
      }
    }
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
