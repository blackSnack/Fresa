import AVFoundation
import CoreMedia
import Darwin
import Flutter
import Foundation
import UIKit

private final class LibmpvBridge {
  typealias MpvCreateFn = @convention(c) () -> OpaquePointer?
  typealias MpvSetOptionStringFn =
    @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Int32
  typealias MpvSetOptionFn =
    @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, Int32, UnsafeMutableRawPointer?) -> Int32
  typealias MpvInitializeFn = @convention(c) (OpaquePointer?) -> Int32
  typealias MpvCommandFn =
    @convention(c) (OpaquePointer?, UnsafePointer<UnsafePointer<CChar>?>?) -> Int32
  typealias MpvWaitEventFn =
    @convention(c) (OpaquePointer?, Double) -> UnsafePointer<echo_mpv_event>?
  typealias MpvTerminateDestroyFn = @convention(c) (OpaquePointer?) -> Void
  typealias MpvGetPropertyFn =
    @convention(c) (OpaquePointer?, UnsafePointer<CChar>?, Int32, UnsafeMutableRawPointer?) -> Int32
  typealias MpvGetPropertyStringFn =
    @convention(c) (OpaquePointer?, UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?
  typealias MpvObservePropertyFn =
    @convention(c) (OpaquePointer?, UInt64, UnsafePointer<CChar>?, Int32) -> Int32
  typealias MpvFreeFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
  typealias MpvWakeupFn = @convention(c) (OpaquePointer?) -> Void

  static let shared: LibmpvBridge? = LibmpvBridge()

  private let dlHandle: UnsafeMutableRawPointer?
  let create: MpvCreateFn
  let setOptionString: MpvSetOptionStringFn
  let setOption: MpvSetOptionFn
  let initialize: MpvInitializeFn
  let command: MpvCommandFn
  let waitEvent: MpvWaitEventFn
  let terminateDestroy: MpvTerminateDestroyFn
  let getProperty: MpvGetPropertyFn?
  let getPropertyString: MpvGetPropertyStringFn?
  let observeProperty: MpvObservePropertyFn?
  let mpvFree: MpvFreeFn?
  let wakeup: MpvWakeupFn?

  private static func resolveSymbols(
    from handle: UnsafeMutableRawPointer?
  ) -> (
    MpvCreateFn,
    MpvSetOptionStringFn,
    MpvSetOptionFn,
    MpvInitializeFn,
    MpvCommandFn,
    MpvWaitEventFn,
    MpvTerminateDestroyFn,
    MpvGetPropertyFn?,
    MpvGetPropertyStringFn?,
    MpvObservePropertyFn?,
    MpvFreeFn?,
    MpvWakeupFn?
  )? {
    guard let sCreate = dlsym(handle, "mpv_create"),
          let sSetOptStr = dlsym(handle, "mpv_set_option_string"),
          let sSetOpt = dlsym(handle, "mpv_set_option"),
          let sInit = dlsym(handle, "mpv_initialize"),
          let sCmd = dlsym(handle, "mpv_command"),
          let sWait = dlsym(handle, "mpv_wait_event"),
          let sDestroy = dlsym(handle, "mpv_terminate_destroy") else {
      return nil
    }
    let sGetProp = dlsym(handle, "mpv_get_property")
    let sGetPropStr = dlsym(handle, "mpv_get_property_string")
    let sObserve = dlsym(handle, "mpv_observe_property")
    let sFree = dlsym(handle, "mpv_free")
    let sWakeup = dlsym(handle, "mpv_wakeup")
    return (
      unsafeBitCast(sCreate, to: MpvCreateFn.self),
      unsafeBitCast(sSetOptStr, to: MpvSetOptionStringFn.self),
      unsafeBitCast(sSetOpt, to: MpvSetOptionFn.self),
      unsafeBitCast(sInit, to: MpvInitializeFn.self),
      unsafeBitCast(sCmd, to: MpvCommandFn.self),
      unsafeBitCast(sWait, to: MpvWaitEventFn.self),
      unsafeBitCast(sDestroy, to: MpvTerminateDestroyFn.self),
      sGetProp.map { unsafeBitCast($0, to: MpvGetPropertyFn.self) },
      sGetPropStr.map { unsafeBitCast($0, to: MpvGetPropertyStringFn.self) },
      sObserve.map { unsafeBitCast($0, to: MpvObservePropertyFn.self) },
      sFree.map { unsafeBitCast($0, to: MpvFreeFn.self) },
      sWakeup.map { unsafeBitCast($0, to: MpvWakeupFn.self) }
    )
  }

  private init?() {
    let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    if let resolved = Self.resolveSymbols(from: rtldDefault) {
      self.dlHandle = nil
      self.create = resolved.0
      self.setOptionString = resolved.1
      self.setOption = resolved.2
      self.initialize = resolved.3
      self.command = resolved.4
      self.waitEvent = resolved.5
      self.terminateDestroy = resolved.6
      self.getProperty = resolved.7
      self.getPropertyString = resolved.8
      self.observeProperty = resolved.9
      self.mpvFree = resolved.10
      self.wakeup = resolved.11
      return
    }

    var candidates: [String] = []
    if let frameworksDir = Bundle.main.privateFrameworksPath {
      candidates.append("\(frameworksDir)/Mpv.framework/Mpv")
    }
    candidates.append("Mpv.framework/Mpv")
    candidates.append("@rpath/Mpv.framework/Mpv")

    for path in candidates {
      guard let handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else { continue }
      if let resolved = Self.resolveSymbols(from: handle) {
        self.dlHandle = handle
        self.create = resolved.0
        self.setOptionString = resolved.1
        self.setOption = resolved.2
        self.initialize = resolved.3
        self.command = resolved.4
        self.waitEvent = resolved.5
        self.terminateDestroy = resolved.6
        self.getProperty = resolved.7
        self.getPropertyString = resolved.8
        self.observeProperty = resolved.9
        self.mpvFree = resolved.10
        self.wakeup = resolved.11
        return
      }
      dlclose(handle)
    }
    return nil
  }

  func setOption(_ handle: OpaquePointer, _ name: String, _ value: String) -> Int32 {
    return name.withCString { cName in
      value.withCString { cVal in
        setOptionString(handle, cName, cVal)
      }
    }
  }

  func sendCommand(_ handle: OpaquePointer, _ arguments: [String]) -> Int32 {
    let cArguments = arguments.compactMap { strdup($0) }
    defer { cArguments.forEach { free($0) } }
    guard cArguments.count == arguments.count else { return -1 }
    var argv: [UnsafePointer<CChar>?] = cArguments.map { UnsafePointer<CChar>($0) }
    argv.append(nil)
    return argv.withUnsafeBufferPointer { buffer in
      command(handle, buffer.baseAddress)
    }
  }

  func getPropertyStringValue(_ handle: OpaquePointer, _ name: String) -> String? {
    guard let getter = getPropertyString, let freeFn = mpvFree else { return nil }
    guard let raw = name.withCString({ getter(handle, $0) }) else { return nil }
    defer { freeFn(raw) }
    return String(cString: raw)
  }

  func applyHttpHeaders(_ handle: OpaquePointer, headers: [String: String]) {
    if headers.isEmpty { return }
    var dupStrings: [UnsafeMutablePointer<CChar>] = []
    defer {
      for ptr in dupStrings { free(ptr) }
    }
    for (k, v) in headers {
      let field = "\(k): \(v)"
      if let cstr = strdup(field) {
        dupStrings.append(cstr)
      }
    }
    if dupStrings.isEmpty { return }
    var nodes: [echo_mpv_node] = dupStrings.map { cstr in
      var n = echo_mpv_node()
      n.format = ECHO_MPV_FORMAT_STRING
      n.u.string = cstr
      return n
    }
    nodes.withUnsafeMutableBufferPointer { buf in
      var list = echo_mpv_node_list(
        num: Int32(buf.count),
        values: buf.baseAddress,
        keys: nil
      )
      withUnsafeMutablePointer(to: &list) { listPtr in
        var root = echo_mpv_node()
        root.format = ECHO_MPV_FORMAT_NODE_ARRAY
        root.u.list = listPtr
        withUnsafeMutablePointer(to: &root) { rootPtr in
          _ = "http-header-fields".withCString { opt in
            setOption(handle, opt, Int32(ECHO_MPV_FORMAT_NODE.rawValue), rootPtr)
          }
        }
      }
    }
  }
}

private struct LibmpvDecodeOutcome {
  let ok: Bool
  let byteLength: Int64
  let errorCode: String
  let errorMessage: String
  let libmpvUnavailable: Bool
  let actualStartMs: Int64
  let firstTimePosMs: Int64
  let audioTrackCount: Int64
  let openMs: Int64
  let seekMs: Int64
  let decodeMs: Int64

  init(
    ok: Bool,
    byteLength: Int64,
    errorCode: String,
    errorMessage: String,
    libmpvUnavailable: Bool,
    actualStartMs: Int64 = 0,
    firstTimePosMs: Int64 = -1,
    audioTrackCount: Int64 = 0,
    openMs: Int64 = 0,
    seekMs: Int64 = 0,
    decodeMs: Int64 = 0
  ) {
    self.ok = ok
    self.byteLength = byteLength
    self.errorCode = errorCode
    self.errorMessage = errorMessage
    self.libmpvUnavailable = libmpvUnavailable
    self.actualStartMs = actualStartMs
    self.firstTimePosMs = firstTimePosMs
    self.audioTrackCount = audioTrackCount
    self.openMs = openMs
    self.seekMs = seekMs
    self.decodeMs = decodeMs
  }
}

public final class MediaExtractorPlugin: NSObject, FlutterPlugin {
  private static let minDelayMs: Int64 = -10000
  private static let maxDelayMs: Int64 = 10000
  private static let minGainDb: Int64 = -20
  private static let maxGainDb: Int64 = 20
  private static let softKneeThreshold: Double = 0.80
  private static let limiterCeiling: Double = 0.95
  private static let limiterHeadroom: Double = 0.15

  private struct ActiveHandles {
    var reader: AVAssetReader?
    var writer: AVAssetWriter?
    var mpvHandle: OpaquePointer?
    var mpvWakeup: LibmpvBridge.MpvWakeupFn?
  }

  private let extractionLock = NSLock()
  private var cancelledExtractionIds = Set<String>()
  private var expiredExtractionIds = Set<String>()
  private var activeExtractions: [String: ActiveHandles] = [:]

  private func registerExtraction(_ id: String?) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    cancelledExtractionIds.remove(id)
    expiredExtractionIds.remove(id)
    activeExtractions[id] = ActiveHandles()
    extractionLock.unlock()
  }

  private func attachExtractionHandles(
    _ id: String?,
    reader: AVAssetReader?,
    writer: AVAssetWriter?
  ) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    let alreadyCancelled = cancelledExtractionIds.contains(id)
    if !alreadyCancelled {
      var handles = activeExtractions[id] ?? ActiveHandles()
      handles.reader = reader
      handles.writer = writer
      activeExtractions[id] = handles
    }
    extractionLock.unlock()
    if alreadyCancelled {
      reader?.cancelReading()
      writer?.cancelWriting()
    }
  }

  private func attachMpvHandle(
    _ id: String?,
    handle: OpaquePointer,
    wakeup: LibmpvBridge.MpvWakeupFn?
  ) -> Bool {
    guard let id = id, !id.isEmpty else { return true }
    extractionLock.lock()
    let alreadyCancelled = cancelledExtractionIds.contains(id)
    if !alreadyCancelled {
      var handles = activeExtractions[id] ?? ActiveHandles()
      handles.mpvHandle = handle
      handles.mpvWakeup = wakeup
      activeExtractions[id] = handles
    }
    extractionLock.unlock()
    return !alreadyCancelled
  }

  private func detachMpvHandle(_ id: String?) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    if var handles = activeExtractions[id] {
      handles.mpvHandle = nil
      handles.mpvWakeup = nil
      activeExtractions[id] = handles
    }
    extractionLock.unlock()
  }

  private func finishExtraction(_ id: String?) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    activeExtractions.removeValue(forKey: id)
    cancelledExtractionIds.remove(id)
    expiredExtractionIds.remove(id)
    extractionLock.unlock()
  }

  private func cancelExtraction(_ id: String?) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    if cancelledExtractionIds.count > 256 {
      cancelledExtractionIds = cancelledExtractionIds.filter { activeExtractions[$0] != nil }
    }
    cancelledExtractionIds.insert(id)
    let handles = activeExtractions[id]
    if let mpvHandle = handles?.mpvHandle {
      handles?.mpvWakeup?(mpvHandle)
    }
    extractionLock.unlock()
    handles?.reader?.cancelReading()
    handles?.writer?.cancelWriting()
  }

  private func expireExtractionInBackground(_ id: String?) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    expiredExtractionIds.insert(id)
    cancelledExtractionIds.insert(id)
    let handles = activeExtractions[id]
    if let mpvHandle = handles?.mpvHandle {
      handles?.mpvWakeup?(mpvHandle)
    }
    extractionLock.unlock()
    handles?.reader?.cancelReading()
    handles?.writer?.cancelWriting()
  }

  private func isExtractionBackgroundExpired(_ id: String?) -> Bool {
    guard let id = id, !id.isEmpty else { return false }
    extractionLock.lock()
    let expired = expiredExtractionIds.contains(id)
    extractionLock.unlock()
    return expired
  }

  private func isExtractionCancelled(_ id: String?) -> Bool {
    guard let id = id, !id.isEmpty else { return false }
    extractionLock.lock()
    let cancelled = cancelledExtractionIds.contains(id)
    extractionLock.unlock()
    return cancelled
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "app.echospeak/media_extractor",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(MediaExtractorPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let srcPath = args["sourcePath"] as? String ?? ""
    let headers = Self.parseHeaders(args["httpHeaders"])
    let audioTrackId = args["audioTrackId"] as? String
    let delayMs = Self.clamp(
      (args["delayMs"] as? NSNumber)?.int64Value ?? 0,
      min: Self.minDelayMs,
      max: Self.maxDelayMs
    )
    let gainDb = Self.clamp(
      (args["gainDb"] as? NSNumber)?.int64Value ?? 0,
      min: Self.minGainDb,
      max: Self.maxGainDb
    )
    let preventClipping = (args["preventClipping"] as? Bool) ?? true

    if call.method == "extractPcm16ToFile" {
      let outPath = args["outputPath"] as? String ?? ""
      guard !srcPath.isEmpty, !outPath.isEmpty else {
        result(FlutterError(code: "INVALID_ARGS", message: "PCM 提取参数无效", details: nil))
        return
      }
      let sampleRate = Self.clampDouble(
        (args["sampleRate"] as? NSNumber)?.doubleValue ?? 16000,
        min: 8000,
        max: 48000
      )
      let startMs = max(0, (args["startMs"] as? NSNumber)?.int64Value ?? 0)
      let maxMs = max(0, (args["maxDurationMs"] as? NSNumber)?.int64Value ?? 0)
      let coarseSeek = (args["coarseSeek"] as? Bool) ?? false
      let extractionId = args["extractionId"] as? String
      extractPcm16(
        extractionId: extractionId,
        sourcePath: srcPath,
        outputPath: outPath,
        sampleRate: sampleRate,
        startMs: startMs,
        maxMs: maxMs,
        coarseSeek: coarseSeek,
        headers: headers,
        audioTrackId: audioTrackId,
        delayMs: delayMs,
        gainDb: gainDb,
        preventClipping: preventClipping,
        result: result
      )
      return
    }

    if call.method == "extractAudioEnvelope" {
      guard !srcPath.isEmpty else {
        result(FlutterError(code: "INVALID_ARGS", message: "音频包络参数无效", details: nil))
        return
      }
      let frameMs = max(20, Int((args["frameMs"] as? NSNumber)?.int64Value ?? 100))
      let maxMs = max(1000, Int((args["maxDurationMs"] as? NSNumber)?.int64Value ?? 600000))
      extractEnvelope(
        sourcePath: srcPath,
        frameMs: frameMs,
        maxMs: maxMs,
        headers: headers,
        result: result
      )
      return
    }

    if call.method == "cancelExtraction" {
      let extractionId = args["extractionId"] as? String
      cancelExtraction(extractionId)
      result(nil)
      return
    }

    guard call.method == "extractClipToM4a" else {
      result(FlutterMethodNotImplemented)
      return
    }

    guard !srcPath.isEmpty,
          let outPath = args["outputPath"] as? String,
          !outPath.isEmpty,
          let startMs = (args["startMs"] as? NSNumber)?.int64Value,
          let endMs = (args["endMs"] as? NSNumber)?.int64Value,
          endMs > startMs else {
      result(FlutterError(code: "INVALID_ARGS", message: "音频剥离参数无效", details: nil))
      return
    }

    let sampleRate = Self.clampDouble(
      (args["sampleRateHz"] as? NSNumber)?.doubleValue ?? 44100,
      min: 8000,
      max: 48000
    )
    let channels = Int(
      Self.clamp(
        (args["channels"] as? NSNumber)?.int64Value ?? 1,
        min: 1,
        max: 2
      )
    )
    let bitrateBps = Int(
      Self.clamp(
        (args["targetBitrateBps"] as? NSNumber)?.int64Value ?? 64000,
        min: 32000,
        max: 192000
      )
    )

    let extractionId = args["extractionId"] as? String
    extractToM4a(
      extractionId: extractionId,
      sourcePath: srcPath,
      outputPath: outPath,
      startMs: startMs,
      endMs: endMs,
      sampleRate: sampleRate,
      channels: channels,
      bitrateBps: bitrateBps,
      headers: headers,
      audioTrackId: audioTrackId,
      delayMs: delayMs,
      gainDb: gainDb,
      preventClipping: preventClipping,
      result: result
    )
  }

  private static func clamp(_ value: Int64, min lower: Int64, max upper: Int64) -> Int64 {
    return Swift.max(lower, Swift.min(upper, value))
  }

  private static func clampDouble(_ value: Double, min lower: Double, max upper: Double) -> Double {
    return Swift.max(lower, Swift.min(upper, value))
  }

  private static func isHttpSource(_ sourcePath: String) -> Bool {
    return sourcePath.hasPrefix("http://") || sourcePath.hasPrefix("https://")
  }

  private static func sanitizeTrackId(_ raw: String?) -> String? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
          !trimmed.isEmpty,
          trimmed != "auto",
          trimmed != "no" else {
      return nil
    }
    for scalar in trimmed.unicodeScalars {
      let ok = (scalar.value >= 65 && scalar.value <= 90) ||
        (scalar.value >= 97 && scalar.value <= 122) ||
        (scalar.value >= 48 && scalar.value <= 57) ||
        scalar == "." || scalar == "_" || scalar == "-"
      if !ok { return nil }
    }
    return trimmed
  }

  private static func formatSecondsPosix(_ ms: Int64) -> String {
    return String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), Double(ms) / 1000.0)
  }

  private static func parseHeaders(_ raw: Any?) -> [String: String] {
    guard let map = raw as? [String: Any] else { return [:] }
    var out: [String: String] = [:]
    let stripChars = CharacterSet.newlines.union(.controlCharacters)
    for (k, v) in map {
      let cleanKey = k
        .components(separatedBy: stripChars)
        .joined()
        .trimmingCharacters(in: .whitespaces)
      if cleanKey.isEmpty || cleanKey.contains(":") { continue }
      let cleanVal = String(describing: v)
        .components(separatedBy: stripChars)
        .joined()
        .trimmingCharacters(in: .whitespaces)
      out[cleanKey] = cleanVal
    }
    return out
  }

  private static func makeAsset(sourcePath: String, headers: [String: String]) -> AVURLAsset? {
    let url = Self.isHttpSource(sourcePath)
      ? URL(string: sourcePath)
      : URL(fileURLWithPath: sourcePath)
    guard let srcUrl = url else { return nil }
    if !headers.isEmpty && Self.isHttpSource(sourcePath) {
      return AVURLAsset(url: srcUrl, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    }
    return AVURLAsset(url: srcUrl)
  }

  private static func selectAudioTrack(in asset: AVURLAsset, trackId: String?) -> AVAssetTrack? {
    let tracks = asset.tracks(withMediaType: .audio)
    guard !tracks.isEmpty else { return nil }
    guard let raw = trackId?.trimmingCharacters(in: .whitespacesAndNewlines),
          !raw.isEmpty,
          raw != "auto",
          raw != "no" else {
      return tracks.first
    }
    // `media_kit` emits 1-based libmpv `aid` identifiers; fall back to
    // AVAssetTrack `trackID` only when outside the 1..count stream index range.
    if let numericId = Int(raw) {
      if numericId >= 1 && numericId <= tracks.count {
        return tracks[numericId - 1]
      }
      if let exact = tracks.first(where: { Int($0.trackID) == numericId }) {
        return exact
      }
      return nil
    }
    return nil
  }

  private func decodeRangeToRawPcmWithLibmpv(
    extractionId: String?,
    sourcePath: String,
    pcmOutputPath: String,
    sampleRate: Double,
    channels: Int,
    startMs: Int64,
    endMs: Int64?,
    coarseSeek: Bool = false,
    probeAudioStartPts: Bool = false,
    lavcDownmixToMono: Bool = false,
    headers: [String: String],
    audioTrackId: String?
  ) -> LibmpvDecodeOutcome {
    guard let bridge = LibmpvBridge.shared else {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "MPV_NOT_FOUND",
        errorMessage: "Mpv.framework is unavailable",
        libmpvUnavailable: true
      )
    }

    if isExtractionCancelled(extractionId) {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "CANCELLED",
        errorMessage: "音频提取已取消",
        libmpvUnavailable: false
      )
    }

    guard let handle = bridge.create() else {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "MPV_CREATE_FAILED",
        errorMessage: "Failed to create libmpv decoder handle",
        libmpvUnavailable: false
      )
    }

    let srStr = String(Int64(sampleRate.rounded()))
    let chStr = channels == 2 ? "stereo" : "mono"
    _ = bridge.setOption(handle, "config", "no")
    _ = bridge.setOption(handle, "load-scripts", "no")
    _ = bridge.setOption(handle, "ytdl", "no")
    _ = bridge.setOption(handle, "terminal", "no")
    _ = bridge.setOption(handle, "pause", "yes")
    _ = bridge.setOption(handle, "idle", "once")
    _ = bridge.setOption(handle, "keep-open", "no")
    _ = bridge.setOption(handle, "network-timeout", "15")
    _ = bridge.setOption(handle, "vid", "auto")
    _ = bridge.setOption(handle, "vd", "no")
    _ = bridge.setOption(handle, "vo", "null")
    _ = bridge.setOption(handle, "sub", "no")
    _ = bridge.setOption(handle, "ao", "pcm")
    _ = bridge.setOption(handle, "audio-fallback-to-null", "no")
    _ = bridge.setOption(handle, "ao-pcm-file", pcmOutputPath)
    _ = bridge.setOption(handle, "ao-pcm-waveheader", "no")
    _ = bridge.setOption(handle, "ao-pcm-append", "no")
    _ = bridge.setOption(handle, "untimed", "yes")
    _ = bridge.setOption(handle, "cache", "no")
    _ = bridge.setOption(handle, "cache-on-disk", "no")
    if let endMs = endMs, endMs > 0 {
      // Bound demuxer packet readahead on windowed/clip decodes so libmpv does
      // not over-fetch 150+ MiB past endMs over SMB/HTTP loopback (#263/#131).
      _ = bridge.setOption(handle, "demuxer-max-bytes", "4MiB")
      _ = bridge.setOption(handle, "demuxer-readahead-secs", "2")
    }
    _ = bridge.setOption(handle, "hr-seek", coarseSeek ? "no" : "yes")
    _ = bridge.setOption(handle, "audio-samplerate", srStr)
    _ = bridge.setOption(handle, "audio-channels", chStr)
    _ = bridge.setOption(handle, "audio-format", "s16")
    _ = bridge.setOption(handle, "audio-normalize-downmix", "yes")
    if lavcDownmixToMono && channels == 1 {
      _ = bridge.setOption(handle, "ad-lavc-downmix", "yes")
    }

    let safeAid = Self.sanitizeTrackId(audioTrackId)
    if let aid = safeAid {
      _ = bridge.setOption(handle, "aid", aid)
    }

    if startMs > 0 {
      _ = bridge.setOption(handle, "start", Self.formatSecondsPosix(startMs))
    }

    if let endMs = endMs, endMs > 0 {
      _ = bridge.setOption(handle, "end", Self.formatSecondsPosix(endMs))
    }

    bridge.applyHttpHeaders(handle, headers: headers)

    if bridge.initialize(handle) < 0 {
      bridge.terminateDestroy(handle)
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "MPV_INIT_FAILED",
        errorMessage: "Failed to initialize libmpv decoder",
        libmpvUnavailable: false
      )
    }

    if !attachMpvHandle(extractionId, handle: handle, wakeup: bridge.wakeup) {
      bridge.terminateDestroy(handle)
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "CANCELLED",
        errorMessage: "音频提取已取消",
        libmpvUnavailable: false
      )
    }

    if let obs = bridge.observeProperty {
      _ = "track-list".withCString { prop in
        obs(handle, 1, prop, Int32(ECHO_MPV_FORMAT_NODE.rawValue))
      }
      _ = "time-pos".withCString { prop in
        obs(handle, 2, prop, Int32(ECHO_MPV_FORMAT_DOUBLE.rawValue))
      }
    }

    let loadStatus: Int32 = "loadfile".withCString { cmd0 in
      sourcePath.withCString { cmd1 in
        var argv: [UnsafePointer<CChar>?] = [cmd0, cmd1, nil]
        return argv.withUnsafeBufferPointer { buf in
          bridge.command(handle, buf.baseAddress)
        }
      }
    }
    if loadStatus < 0 {
      detachMpvHandle(extractionId)
      bridge.terminateDestroy(handle)
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "MPV_LOAD_FAILED",
        errorMessage: "libmpv failed to open media source",
        libmpvUnavailable: false
      )
    }

    var fileLoaded = false
    var sawNonEmptyTrackList = false
    var audioTrackCount: Int64 = 0
    var requestedTrackFound = (safeAid == nil)
    var endFileError = false
    var mpvErr: Int32 = 0
    var timedOutOpen = false
    var timedOutStall = false
    let isRemote = Self.isHttpSource(sourcePath)
    let openTimeoutSec: Double = isRemote ? 20.0 : 15.0
    let stallTimeoutSec: Double = 25.0
    // Use monotonic non-sleeping systemUptime so screen-lock/suspension never
    // triggers a false wall-clock stall timeout (#263).
    let decodeStartTime = ProcessInfo.processInfo.systemUptime
    var fileLoadedTime = decodeStartTime
    var lastProgressTime = decodeStartTime
    var lastProgressCheckTime = decodeStartTime
    var firstTimePos: Double = -1.0
    var lastTimePos: Double = -1.0
    var verifiedAudioStartPts: Double = -1.0
    var hasVerifiedAudioStartPts = false
    var waitingForAudioRestart = false
    var vidDropTime = decodeStartTime
    var lastObservedBytes: Int64 = 0
    var postLoadCommandFailed = false

    let isVideoDisabled: () -> Bool = {
      guard let getProp = bridge.getProperty else { return true }
      var curVid: Int64 = 0
      let ok = "vid".withCString { prop in
        getProp(handle, prop, Int32(ECHO_MPV_FORMAT_INT64.rawValue), &curVid) == 0
      }
      return !ok || curVid <= 0
    }

    let tryReadVerifiedPausedAudioPts: () -> Bool = {
      guard let getProp = bridge.getProperty else { return false }
      var pts: Double = -1.0
      let aptsOk = "audio-pts".withCString { prop in
        getProp(handle, prop, Int32(ECHO_MPV_FORMAT_DOUBLE.rawValue), &pts) == 0
      }
      if aptsOk && pts.isFinite {
        verifiedAudioStartPts = max(0.0, pts)
        hasVerifiedAudioStartPts = true
        return true
      }
      return false
    }

    while !isExtractionCancelled(extractionId) {
      let evPtr = bridge.waitEvent(handle, 0.25)
      if let evPtr = evPtr {
        let eventId = evPtr.pointee.event_id
        if eventId == Int32(ECHO_MPV_EVENT_PROPERTY_CHANGE.rawValue),
           evPtr.pointee.reply_userdata == 2,
           let rawProp = evPtr.pointee.data {
          let prop = rawProp.assumingMemoryBound(to: echo_mpv_event_property.self).pointee
          if prop.format == ECHO_MPV_FORMAT_DOUBLE, let rawDouble = prop.data {
            let curPos = rawDouble.assumingMemoryBound(to: Double.self).pointee
            if curPos.isFinite && curPos >= 0.0 {
              if firstTimePos < 0.0 {
                firstTimePos = curPos
              }
              if curPos > lastTimePos + 0.001 {
                lastTimePos = curPos
                lastProgressTime = ProcessInfo.processInfo.systemUptime
              }
            }
          }
        } else if eventId == Int32(ECHO_MPV_EVENT_PROPERTY_CHANGE.rawValue),
           evPtr.pointee.reply_userdata == 1,
           let rawProp = evPtr.pointee.data {
          let prop = rawProp.assumingMemoryBound(to: echo_mpv_event_property.self).pointee
          if prop.format == ECHO_MPV_FORMAT_NODE, let rawNode = prop.data {
            let node = rawNode.assumingMemoryBound(to: echo_mpv_node.self).pointee
            if node.format == ECHO_MPV_FORMAT_NODE_ARRAY,
               let listPtr = node.u.list,
               listPtr.pointee.num > 0,
               let values = listPtr.pointee.values {
              sawNonEmptyTrackList = true
              var countInSnapshot: Int64 = 0
              for i in 0..<Int(listPtr.pointee.num) {
                let item = values[i]
                guard item.format == ECHO_MPV_FORMAT_NODE_MAP,
                      let mapPtr = item.u.list,
                      let mapKeys = mapPtr.pointee.keys,
                      let mapVals = mapPtr.pointee.values else { continue }
                var isAudio = false
                var idStr: String?
                for j in 0..<Int(mapPtr.pointee.num) {
                  guard let kPtr = mapKeys[j] else { continue }
                  let key = String(cString: kPtr)
                  let val = mapVals[j]
                  if key == "type" && val.format == ECHO_MPV_FORMAT_STRING,
                     let sPtr = val.u.string {
                    if String(cString: sPtr) == "audio" {
                      isAudio = true
                    }
                  } else if key == "id" {
                    if val.format == ECHO_MPV_FORMAT_INT64 {
                      idStr = String(val.u.int64)
                    } else if val.format == ECHO_MPV_FORMAT_STRING,
                              let sPtr = val.u.string {
                      idStr = String(cString: sPtr)
                    }
                  }
                }
                if isAudio {
                  countInSnapshot += 1
                  if let wantAid = safeAid, idStr == wantAid {
                    requestedTrackFound = true
                  }
                }
              }
              if countInSnapshot > audioTrackCount {
                audioTrackCount = countInSnapshot
              }
            }
          }
        } else if eventId == Int32(ECHO_MPV_EVENT_FILE_LOADED.rawValue) {
          fileLoaded = true
          fileLoadedTime = ProcessInfo.processInfo.systemUptime
          lastProgressTime = fileLoadedTime
          // --start positions the demuxer via video Cues during open (vd=no),
          // avoiding the post-load seek/vid=no race that caused Matroska to
          // fall back to full-file linear scans from byte 0 (#131/#263).
          var hasActiveVideo = false
          var hasActiveAudio = true
          if probeAudioStartPts, let getProp = bridge.getProperty {
            var vidId: Int64 = 0
            let vidOk = "vid".withCString { prop in
              getProp(handle, prop, Int32(ECHO_MPV_FORMAT_INT64.rawValue), &vidId) == 0
            }
            if vidOk && vidId > 0 {
              hasActiveVideo = true
            }
            var aidId: Int64 = 0
            let aidOk = "aid".withCString { prop in
              getProp(handle, prop, Int32(ECHO_MPV_FORMAT_INT64.rawValue), &aidId) == 0
            }
            if !aidOk || aidId <= 0 {
              hasActiveAudio = false
            }
          }
          let videoStatus = bridge.sendCommand(handle, ["set", "vid", "no"])
          if videoStatus < 0 {
            postLoadCommandFailed = true
          } else if probeAudioStartPts && hasActiveVideo && hasActiveAudio && bridge.getProperty != nil {
            // Wait briefly while paused for libmpv's post-vid=no audio-only
            // PLAYBACK_RESTART so we read the exact first decoded audio frame's
            // `audio-pts` (preserving MP4 elst edit lists & MKV audio-to-video
            // stream offsets, #263). Clip extraction keeps `probeAudioStartPts
            // = false` so #131/#356 unpause behavior stays untouched.
            waitingForAudioRestart = true
            vidDropTime = fileLoadedTime
          } else {
            if probeAudioStartPts && isVideoDisabled() {
              _ = tryReadVerifiedPausedAudioPts()
            }
            let pauseStatus = bridge.sendCommand(handle, ["set", "pause", "no"])
            postLoadCommandFailed = pauseStatus < 0
          }
        } else if eventId == Int32(ECHO_MPV_EVENT_PLAYBACK_RESTART.rawValue),
                  waitingForAudioRestart {
          // Ignore any stale pre-vid=no PLAYBACK_RESTART queued before `set vid
          // no` disabled the video track.
          if !isVideoDisabled() {
            continue
          }
          waitingForAudioRestart = false
          // Only mark verified if libmpv actually reports finite `audio-pts`
          // while paused; never promote a `time-pos` fallback as verified.
          _ = tryReadVerifiedPausedAudioPts()
          let pauseStatus = bridge.sendCommand(handle, ["set", "pause", "no"])
          postLoadCommandFailed = pauseStatus < 0
        } else if eventId == Int32(ECHO_MPV_EVENT_END_FILE.rawValue) {
          if let rawData = evPtr.pointee.data {
            let ef = rawData.assumingMemoryBound(to: echo_mpv_event_end_file.self).pointee
            if ef.reason == Int32(ECHO_MPV_END_FILE_REASON_ERROR.rawValue) {
              endFileError = true
              mpvErr = ef.error
            }
          }
          break
        } else if eventId == Int32(ECHO_MPV_EVENT_SHUTDOWN.rawValue) {
          break
        }
      }

      if postLoadCommandFailed {
        break
      }

      let now = ProcessInfo.processInfo.systemUptime
      if waitingForAudioRestart && (now - vidDropTime) >= 1.5 {
        waitingForAudioRestart = false
        // Timeout fallback: deliberately do NOT set hasVerifiedAudioStartPts
        // so actualStartMs falls back explicitly as unverified to startMs.
        let pauseStatus = bridge.sendCommand(handle, ["set", "pause", "no"])
        if pauseStatus < 0 {
          postLoadCommandFailed = true
          break
        }
      }
      if !fileLoaded {
        if (now - decodeStartTime) >= openTimeoutSec {
          timedOutOpen = true
          break
        }
      } else if (now - lastProgressCheckTime) >= 1.0 {
        lastProgressCheckTime = now
        let attrs = try? FileManager.default.attributesOfItem(atPath: pcmOutputPath)
        let curBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        if curBytes > lastObservedBytes {
          lastObservedBytes = curBytes
          lastProgressTime = now
        } else if (now - lastProgressTime) >= stallTimeoutSec {
          timedOutStall = true
          break
        }
      }
    }

    let decodeEndTime = ProcessInfo.processInfo.systemUptime
    let openMs = fileLoaded ? max(0, Int64(((fileLoadedTime - decodeStartTime) * 1000.0).rounded())) : max(0, Int64(((decodeEndTime - decodeStartTime) * 1000.0).rounded()))
    let seekMs: Int64 = 0
    let decodeMs = fileLoaded ? max(0, Int64(((decodeEndTime - fileLoadedTime) * 1000.0).rounded())) : 0

    detachMpvHandle(extractionId)
    bridge.terminateDestroy(handle)

    if isExtractionBackgroundExpired(extractionId) {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "BACKGROUND_EXPIRED",
        errorMessage: "锁屏或后台时间过长，自动对齐已暂停，返回后可点击重试",
        libmpvUnavailable: false
      )
    }

    if isExtractionCancelled(extractionId) {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "CANCELLED",
        errorMessage: "音频提取已取消",
        libmpvUnavailable: false
      )
    }

    if timedOutOpen {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "OPEN_TIMEOUT",
        errorMessage: "连接媒体源超时，无法提取音轨",
        libmpvUnavailable: false
      )
    }

    if postLoadCommandFailed {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "MPV_SEEK_FAILED",
        errorMessage: "无法定位到指定的音频切片位置",
        libmpvUnavailable: false
      )
    }

    if timedOutStall {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "READ_TIMEOUT",
        errorMessage: "读取或解码音轨超时无进展，请检查网络后重试",
        libmpvUnavailable: false
      )
    }

    if endFileError {
      if mpvErr == Int32(ECHO_MPV_ERROR_AO_INIT_FAILED) {
        return LibmpvDecodeOutcome(
          ok: false,
          byteLength: 0,
          errorCode: "AUDIO_OUTPUT_UNAVAILABLE",
          errorMessage: "系统音频解码输出组件不可用",
          libmpvUnavailable: false
        )
      }
      let nothingToPlay = (mpvErr == Int32(ECHO_MPV_ERROR_NOTHING_TO_PLAY))
      if (sawNonEmptyTrackList || nothingToPlay) && audioTrackCount == 0 {
        return LibmpvDecodeOutcome(
          ok: false,
          byteLength: 0,
          errorCode: "NO_AUDIO_STREAM",
          errorMessage: "原视频文件中未检测到可用音轨",
          libmpvUnavailable: false
        )
      }
      if (sawNonEmptyTrackList || nothingToPlay) && safeAid != nil && !requestedTrackFound {
        return LibmpvDecodeOutcome(
          ok: false,
          byteLength: 0,
          errorCode: "NO_AUDIO_STREAM",
          errorMessage: "未找到指定的音轨（ID: \(safeAid!)）",
          libmpvUnavailable: false
        )
      }
      if nothingToPlay && audioTrackCount > 0 {
        return LibmpvDecodeOutcome(
          ok: false,
          byteLength: 0,
          errorCode: "DECODE_TYPE_FAILED",
          errorMessage: "检测到音轨但未能解码出有效音频帧",
          libmpvUnavailable: false
        )
      }
      let code = fileLoaded ? "READ_FAILED" : "SOURCE_OPEN_FAILED"
      let msg = fileLoaded
        ? "读取源媒体音轨中途失败 (mpv=\(mpvErr))"
        : "无法打开源媒体文件 (mpv=\(mpvErr))"
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: code,
        errorMessage: msg,
        libmpvUnavailable: false
      )
    }

    let attrs = try? FileManager.default.attributesOfItem(atPath: pcmOutputPath)
    let byteLength = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    if byteLength > 0 {
      let verifiedStartMs: Int64 = hasVerifiedAudioStartPts
        ? Int64((verifiedAudioStartPts * 1000.0).rounded())
        : -1
      let firstTimePosMs: Int64 = verifiedStartMs >= 0
        ? verifiedStartMs
        : (firstTimePos >= 0.0 ? Int64((firstTimePos * 1000.0).rounded()) : -1)
      let actualStartMs: Int64 = verifiedStartMs >= 0
        ? verifiedStartMs
        : ((coarseSeek && firstTimePosMs >= 0) ? firstTimePosMs : startMs)
      return LibmpvDecodeOutcome(
        ok: true,
        byteLength: byteLength,
        errorCode: "",
        errorMessage: "",
        libmpvUnavailable: false,
        actualStartMs: actualStartMs,
        firstTimePosMs: firstTimePosMs,
        audioTrackCount: audioTrackCount,
        openMs: openMs,
        seekMs: seekMs,
        decodeMs: decodeMs
      )
    }

    if (fileLoaded || sawNonEmptyTrackList) && audioTrackCount == 0 {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "NO_AUDIO_STREAM",
        errorMessage: "原视频文件中未检测到可用音轨",
        libmpvUnavailable: false
      )
    }
    if (fileLoaded || sawNonEmptyTrackList) && safeAid != nil && !requestedTrackFound {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "NO_AUDIO_STREAM",
        errorMessage: "未找到指定的音轨（ID: \(safeAid!)）",
        libmpvUnavailable: false
      )
    }
    if (fileLoaded || sawNonEmptyTrackList) && audioTrackCount > 0 {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "DECODE_TYPE_FAILED",
        errorMessage: "检测到音轨但未能解码出有效音频帧",
        libmpvUnavailable: false
      )
    }
    if !fileLoaded {
      return LibmpvDecodeOutcome(
        ok: false,
        byteLength: 0,
        errorCode: "SOURCE_OPEN_FAILED",
        errorMessage: "无法打开源媒体文件以提取音轨",
        libmpvUnavailable: false
      )
    }
    return LibmpvDecodeOutcome(
      ok: false,
      byteLength: 0,
      errorCode: "EMPTY_PCM",
      errorMessage: "未从源音轨中解码到有效音频帧",
      libmpvUnavailable: false
    )
  }

  private static func applyGainAndLimiter(
    samples: inout [Int16],
    gainDb: Int64,
    preventClipping: Bool,
    peakLimited: inout Bool
  ) {
    let clampedGain = clamp(gainDb, min: minGainDb, max: maxGainDb)
    if clampedGain == 0 { return }
    let shouldLimit = preventClipping && clampedGain > 0
    let linearGain = pow(10.0, Double(clampedGain) / 20.0)
    for i in samples.indices {
      var x = (Double(samples[i]) / 32768.0) * linearGain
      if shouldLimit {
        let ax = abs(x)
        if ax > softKneeThreshold {
          let compressed =
            softKneeThreshold + limiterHeadroom * tanh((ax - softKneeThreshold) / limiterHeadroom)
          x = x < 0.0 ? -compressed : compressed
          peakLimited = true
        }
      }
      let clamped = Swift.max(-1.0, Swift.min(1.0, x))
      samples[i] = Int16(clamped * 32767.0)
    }
  }

  private static func copySamples(from sampleBuffer: CMSampleBuffer) -> [Int16] {
    guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return [] }
    let totalBytes = CMBlockBufferGetDataLength(block)
    let sampleCount = totalBytes / 2
    guard sampleCount > 0 else { return [] }
    var out = [Int16](repeating: 0, count: sampleCount)
    let status = out.withUnsafeMutableBytes { rawBuf -> OSStatus in
      guard let base = rawBuf.baseAddress else {
        return kCMBlockBufferBadPointerParameterErr
      }
      return CMBlockBufferCopyDataBytes(
        block,
        atOffset: 0,
        dataLength: sampleCount * 2,
        destination: base
      )
    }
    return status == noErr ? out : []
  }

  private static func makePcmFormatDescription(
    sampleRate: Double,
    channels: Int
  ) -> CMAudioFormatDescription? {
    var asbd = AudioStreamBasicDescription(
      mSampleRate: sampleRate,
      mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
      mBytesPerPacket: UInt32(channels * 2),
      mFramesPerPacket: 1,
      mBytesPerFrame: UInt32(channels * 2),
      mChannelsPerFrame: UInt32(channels),
      mBitsPerChannel: 16,
      mReserved: 0
    )
    var desc: CMAudioFormatDescription?
    let status = CMAudioFormatDescriptionCreate(
      allocator: kCFAllocatorDefault,
      asbd: &asbd,
      layoutSize: 0,
      layout: nil,
      magicCookieSize: 0,
      magicCookie: nil,
      extensions: nil,
      formatDescriptionOut: &desc
    )
    return status == noErr ? desc : nil
  }

  private static func makePcmSampleBuffer(
    samples: [Int16],
    channels: Int,
    sampleRate: Double,
    cursorFrames: Int64,
    formatDesc: CMAudioFormatDescription
  ) -> CMSampleBuffer? {
    let frameCount = samples.count / channels
    guard frameCount > 0 else { return nil }
    let byteLen = frameCount * channels * 2
    var blockBuffer: CMBlockBuffer?
    guard CMBlockBufferCreateWithMemoryBlock(
      allocator: kCFAllocatorDefault,
      memoryBlock: nil,
      blockLength: byteLen,
      blockAllocator: kCFAllocatorDefault,
      customBlockSource: nil,
      offsetToData: 0,
      dataLength: byteLen,
      flags: kCMBlockBufferAssureMemoryNowFlag,
      blockBufferOut: &blockBuffer
    ) == noErr, let block = blockBuffer else { return nil }

    let copyStatus = samples.withUnsafeBytes { rawBuf -> OSStatus in
      guard let base = rawBuf.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
      return CMBlockBufferReplaceDataBytes(
        with: base,
        blockBuffer: block,
        offsetIntoDestination: 0,
        dataLength: byteLen
      )
    }
    guard copyStatus == noErr else { return nil }

    var timing = CMSampleTimingInfo(
      duration: CMTime(value: 1, timescale: CMTimeScale(sampleRate)),
      presentationTimeStamp: CMTime(value: cursorFrames, timescale: CMTimeScale(sampleRate)),
      decodeTimeStamp: .invalid
    )
    var sampleBuffer: CMSampleBuffer?
    let status = CMSampleBufferCreate(
      allocator: kCFAllocatorDefault,
      dataBuffer: block,
      dataReady: true,
      makeDataReadyCallback: nil,
      refcon: nil,
      formatDescription: formatDesc,
      sampleCount: frameCount,
      sampleTimingEntryCount: 1,
      sampleTimingArray: &timing,
      sampleSizeEntryCount: 0,
      sampleSizeArray: nil,
      sampleBufferOut: &sampleBuffer
    )
    return status == noErr ? sampleBuffer : nil
  }

  private func openPcmReader(
    sourcePath: String,
    sampleRate: Double,
    channels: Int,
    startMs: Int64,
    endMs: Int64?,
    headers: [String: String],
    audioTrackId: String?
  ) -> (AVAssetReader, AVAssetReaderTrackOutput)? {
    if Self.isHttpSource(sourcePath) {
      return nil
    }
    guard let asset = Self.makeAsset(sourcePath: sourcePath, headers: headers),
          let track = Self.selectAudioTrack(in: asset, trackId: audioTrackId),
          let reader = try? AVAssetReader(asset: asset) else {
      return nil
    }
    let assetDurSec = CMTimeGetSeconds(asset.duration)
    let clampedStartMs = max(0, startMs)
    if let endMs = endMs {
      let durMs = max(0, endMs - clampedStartMs)
      if durMs <= 0 { return nil }
      if assetDurSec.isFinite && assetDurSec > 0 {
        let assetDurMs = Int64(assetDurSec * 1000.0)
        if clampedStartMs >= assetDurMs { return nil }
        let safeEnd = min(endMs, assetDurMs)
        let safeDur = max(0, safeEnd - clampedStartMs)
        if safeDur <= 0 { return nil }
        reader.timeRange = CMTimeRange(
          start: CMTime(value: clampedStartMs, timescale: 1000),
          duration: CMTime(value: safeDur, timescale: 1000)
        )
      } else {
        reader.timeRange = CMTimeRange(
          start: CMTime(value: clampedStartMs, timescale: 1000),
          duration: CMTime(value: durMs, timescale: 1000)
        )
      }
    } else if clampedStartMs > 0 {
      reader.timeRange = CMTimeRange(
        start: CMTime(value: clampedStartMs, timescale: 1000),
        duration: .positiveInfinity
      )
    }

    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVSampleRateKey: sampleRate,
      AVNumberOfChannelsKey: channels,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false,
    ]
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
    out.alwaysCopiesSampleData = false
    guard reader.canAdd(out) else { return nil }
    reader.add(out)
    return reader.startReading() ? (reader, out) : nil
  }

  private func extractToM4a(
    extractionId: String?,
    sourcePath: String,
    outputPath: String,
    startMs: Int64,
    endMs: Int64,
    sampleRate: Double,
    channels: Int,
    bitrateBps: Int,
    headers: [String: String],
    audioTrackId: String?,
    delayMs: Int64,
    gainDb: Int64,
    preventClipping: Bool,
    result: @escaping FlutterResult
  ) {
    registerExtraction(extractionId)
    var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    let endBgTask: () -> Void = {
      DispatchQueue.main.async {
        if bgTaskId != .invalid {
          let idToEnd = bgTaskId
          bgTaskId = .invalid
          UIApplication.shared.endBackgroundTask(idToEnd)
        }
      }
    }
    bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "echo.clip.extract") { [weak self] in
      self?.expireExtractionInBackground(extractionId)
      if bgTaskId != .invalid {
        let idToEnd = bgTaskId
        bgTaskId = .invalid
        UIApplication.shared.endBackgroundTask(idToEnd)
      }
    }
    DispatchQueue.global(qos: .userInitiated).async {
      defer {
        self.finishExtraction(extractionId)
        endBgTask()
      }
      if self.isExtractionBackgroundExpired(extractionId) {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "BACKGROUND_EXPIRED",
              message: "锁屏或后台时间过长，切片保存已中止，请返回后重试",
              details: nil
            )
          )
        }
        return
      }
      if self.isExtractionCancelled(extractionId) {
        DispatchQueue.main.async {
          result(FlutterError(code: "CANCELLED", message: "音频剥离已取消", details: nil))
        }
        return
      }
      let clipDurationMs = endMs - startMs
      let shiftedStartMs = startMs - delayMs
      let shiftedEndMs = endMs - delayMs

      var leadingSilenceMs: Int64 = 0
      var decodeStartMs: Int64 = 0
      var decodeEndMs: Int64 = 0
      var shouldDecode = true
      if shiftedEndMs <= 0 {
        leadingSilenceMs = clipDurationMs
        shouldDecode = false
      } else if shiftedStartMs < 0 {
        leadingSilenceMs = min(clipDurationMs, -shiftedStartMs)
        decodeStartMs = 0
        decodeEndMs = shiftedEndMs
      } else {
        decodeStartMs = shiftedStartMs
        decodeEndMs = shiftedEndMs
      }

      // Decode requested span via stock bundled Mpv.framework first so MKV,
      // AC-3/DD5.1, multi-audio tracks, and SMB/HTTP proxy streams all work.
      let tempPcmPath = "\(outputPath).\(UUID().uuidString).raw.pcm"
      let tempPcmUrl = URL(fileURLWithPath: tempPcmPath)
      defer {
        try? FileManager.default.removeItem(at: tempPcmUrl)
      }

      var useDecodedPcmFile = false
      var openMs: Int64 = 0
      var seekMs: Int64 = 0
      var decodeMs: Int64 = 0
      var pcmBytes: Int64 = 0
      if shouldDecode {
        let mpvRes = self.decodeRangeToRawPcmWithLibmpv(
          extractionId: extractionId,
          sourcePath: sourcePath,
          pcmOutputPath: tempPcmPath,
          sampleRate: sampleRate,
          channels: channels,
          startMs: decodeStartMs,
          endMs: decodeEndMs,
          headers: headers,
          audioTrackId: audioTrackId
        )
        openMs = mpvRes.openMs
        seekMs = mpvRes.seekMs
        decodeMs = mpvRes.decodeMs
        pcmBytes = mpvRes.byteLength
        if mpvRes.ok {
          useDecodedPcmFile = true
        } else if !mpvRes.libmpvUnavailable || Self.isHttpSource(sourcePath) {
          DispatchQueue.main.async {
            result(FlutterError(code: mpvRes.errorCode, message: mpvRes.errorMessage, details: nil))
          }
          return
        }
      }

      let encodeStartTime = CFAbsoluteTimeGetCurrent()

      if self.isExtractionBackgroundExpired(extractionId) {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "BACKGROUND_EXPIRED",
              message: "锁屏或后台时间过长，切片保存已中止，请返回后重试",
              details: nil
            )
          )
        }
        return
      }

      if self.isExtractionCancelled(extractionId) {
        DispatchQueue.main.async {
          result(FlutterError(code: "CANCELLED", message: "音频剥离已取消", details: nil))
        }
        return
      }

      guard let formatDesc = Self.makePcmFormatDescription(
        sampleRate: sampleRate,
        channels: channels
      ) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "EXPORTER_FAILED", message: "无法创建 PCM 格式描述", details: nil))
        }
        return
      }

      let outUrl = URL(fileURLWithPath: outputPath)
      try? FileManager.default.removeItem(at: outUrl)
      guard let writer = try? AVAssetWriter(outputURL: outUrl, fileType: .m4a) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "EXPORTER_FAILED", message: "无法创建 M4A 导出会话", details: nil))
        }
        return
      }

      let aacSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: sampleRate,
        AVNumberOfChannelsKey: channels,
        AVEncoderBitRateKey: bitrateBps,
      ]
      let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: aacSettings)
      writerInput.expectsMediaDataInRealTime = false
      guard writer.canAdd(writerInput) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "EXPORTER_FAILED", message: "无法配置 AAC 编码器", details: nil))
        }
        return
      }
      writer.add(writerInput)
      self.attachExtractionHandles(extractionId, reader: nil, writer: writer)

      guard writer.startWriting() else {
        DispatchQueue.main.async {
          result(FlutterError(code: "EXPORT_FAILED", message: writer.error?.localizedDescription ?? "M4A 写入启动失败", details: nil))
        }
        return
      }
      writer.startSession(atSourceTime: .zero)

      let maxTotalFrames = Int64(Double(clipDurationMs) * sampleRate / 1000.0)
      var cursorFrames: Int64 = 0
      var peakLimited = false

      var writeFailed = false
      func appendSamples(_ samples: [Int16]) -> Bool {
        if samples.isEmpty || cursorFrames >= maxTotalFrames { return true }
        if self.isExtractionCancelled(extractionId) {
          writeFailed = true
          return false
        }
        let maxRemainingSamples = Int(maxTotalFrames - cursorFrames) * channels
        let chunk = samples.count > maxRemainingSamples
          ? Array(samples.prefix(maxRemainingSamples))
          : samples
        var waitTicks = 0
        while !writerInput.isReadyForMoreMediaData {
          if writer.status == .failed || writer.status == .cancelled {
            writeFailed = true
            return false
          }
          waitTicks += 1
          if waitTicks > 10000 { // 10s guard preventing background thread hang
            writeFailed = true
            return false
          }
          Thread.sleep(forTimeInterval: 0.001)
        }
        guard let sb = Self.makePcmSampleBuffer(
          samples: chunk,
          channels: channels,
          sampleRate: sampleRate,
          cursorFrames: cursorFrames,
          formatDesc: formatDesc
        ) else {
          writeFailed = true
          return false
        }
        let ok = writerInput.append(sb)
        if ok {
          cursorFrames += Int64(chunk.count / channels)
        } else {
          writeFailed = true
        }
        return ok
      }

      // Emit leading silence when positive delay shifts source range before 0ms.
      var remainingSilenceFrames = min(
        maxTotalFrames,
        Int64(Double(leadingSilenceMs) * sampleRate / 1000.0)
      )
      let silenceChunkFrames = 2048
      while remainingSilenceFrames > 0 {
        let take = Int(min(remainingSilenceFrames, Int64(silenceChunkFrames)))
        let zeros = [Int16](repeating: 0, count: take * channels)
        if !appendSamples(zeros) { break }
        remainingSilenceFrames -= Int64(take)
      }

      if !writeFailed && shouldDecode && cursorFrames < maxTotalFrames {
        if useDecodedPcmFile {
          guard let inFh = try? FileHandle(forReadingFrom: tempPcmUrl) else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(FlutterError(code: "EMPTY_PCM", message: "无法读取解码后的临时 PCM", details: nil))
            }
            return
          }
          defer { try? inFh.close() }
          let frameBytes = channels * 2
          let chunkBytes = 32768 * frameBytes
          var carry = Data()
          var combined = Data()
          combined.reserveCapacity(chunkBytes + frameBytes)
          while cursorFrames < maxTotalFrames {
            if self.isExtractionCancelled(extractionId) { break }
            let okChunk = autoreleasepool { () -> Bool in
              let raw = inFh.readData(ofLength: chunkBytes)
              if raw.isEmpty { return false }
              combined.removeAll(keepingCapacity: true)
              if !carry.isEmpty {
                combined.append(carry)
                carry.removeAll(keepingCapacity: true)
              }
              combined.append(raw)
              let usableFrames = combined.count / frameBytes
              let usableBytes = usableFrames * frameBytes
              if usableBytes < combined.count {
                carry.append(combined.subdata(in: usableBytes..<combined.count))
              }
              if usableFrames == 0 { return true }
              let sampleCount = usableFrames * channels
              var samples = [Int16](repeating: 0, count: sampleCount)
              _ = samples.withUnsafeMutableBufferPointer { dst in
                combined.copyBytes(
                  to: dst,
                  from: combined.startIndex..<(combined.startIndex + usableBytes)
                )
              }
              Self.applyGainAndLimiter(
                samples: &samples,
                gainDb: gainDb,
                preventClipping: preventClipping,
                peakLimited: &peakLimited
              )
              return appendSamples(samples)
            }
            if !okChunk { break }
          }
        } else {
          guard let (reader, out) = self.openPcmReader(
            sourcePath: sourcePath,
            sampleRate: sampleRate,
            channels: channels,
            startMs: decodeStartMs,
            endMs: decodeEndMs,
            headers: headers,
            audioTrackId: audioTrackId
          ) else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(FlutterError(code: "NO_AUDIO_STREAM", message: "无法打开指定的音轨进行提取", details: nil))
            }
            return
          }
          self.attachExtractionHandles(extractionId, reader: reader, writer: writer)
          var stoppedEarly = false
          while cursorFrames < maxTotalFrames, let sb = out.copyNextSampleBuffer() {
            if self.isExtractionCancelled(extractionId) {
              stoppedEarly = true
              break
            }
            var samples = Self.copySamples(from: sb)
            if samples.isEmpty { continue }
            Self.applyGainAndLimiter(
              samples: &samples,
              gainDb: gainDb,
              preventClipping: preventClipping,
              peakLimited: &peakLimited
            )
            if !appendSamples(samples) {
              stoppedEarly = true
              break
            }
          }
          let readerFailed = !stoppedEarly && reader.status == .failed
          let readerErrorMsg = reader.error?.localizedDescription
          reader.cancelReading()
          if readerFailed {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(
                FlutterError(
                  code: "READ_FAILED",
                  message: readerErrorMsg ?? "读取源音轨中途失败",
                  details: nil
                )
              )
            }
            return
          }
        }
      }

      if self.isExtractionBackgroundExpired(extractionId) {
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: outUrl)
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "BACKGROUND_EXPIRED",
              message: "锁屏或后台时间过长，切片保存已中止，请返回后重试",
              details: nil
            )
          )
        }
        return
      }

      if self.isExtractionCancelled(extractionId) {
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: outUrl)
        DispatchQueue.main.async {
          result(FlutterError(code: "CANCELLED", message: "音频剥离已取消", details: nil))
        }
        return
      }

      if writeFailed || writer.status == .failed || writer.status == .cancelled {
        let writerErrMsg = writer.error?.localizedDescription
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: outUrl)
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "EXPORT_FAILED",
              message: writerErrMsg ?? "iOS M4A 编码写入失败",
              details: nil
            )
          )
        }
        return
      }

      if cursorFrames <= 0 {
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: outUrl)
        DispatchQueue.main.async {
          result(FlutterError(code: "EMPTY_SEGMENT", message: "所选时间区间未提取到有效音频帧", details: nil))
        }
        return
      }

      writerInput.markAsFinished()
      let actualDurationMs = max(1, Int64(Double(cursorFrames) * 1000.0 / sampleRate))
      writer.finishWriting {
        let encodeMs = max(0, Int64(((CFAbsoluteTimeGetCurrent() - encodeStartTime) * 1000.0).rounded()))
        DispatchQueue.main.async {
          if writer.status == .completed {
            result([
              "outputPath": outputPath,
              "durationMs": actualDurationMs,
              "peakLimited": peakLimited,
              "openMs": openMs,
              "seekMs": seekMs,
              "decodeMs": decodeMs,
              "encodeMs": encodeMs,
              "pcmBytes": pcmBytes,
            ])
          } else {
            try? FileManager.default.removeItem(at: outUrl)
            result(
              FlutterError(
                code: "EXPORT_FAILED",
                message: writer.error?.localizedDescription ?? "iOS M4A 导出失败",
                details: nil
              )
            )
          }
        }
      }
    }
  }

  private func extractPcm16(
    extractionId: String?,
    sourcePath: String,
    outputPath: String,
    sampleRate: Double,
    startMs: Int64,
    maxMs: Int64,
    coarseSeek: Bool,
    headers: [String: String],
    audioTrackId: String?,
    delayMs: Int64,
    gainDb: Int64,
    preventClipping: Bool,
    result: @escaping FlutterResult
  ) {
    registerExtraction(extractionId)
    var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    let endBgTask: () -> Void = {
      DispatchQueue.main.async {
        if bgTaskId != .invalid {
          let idToEnd = bgTaskId
          bgTaskId = .invalid
          UIApplication.shared.endBackgroundTask(idToEnd)
        }
      }
    }
    bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "echo.subtitle.align") { [weak self] in
      self?.expireExtractionInBackground(extractionId)
      if bgTaskId != .invalid {
        let idToEnd = bgTaskId
        bgTaskId = .invalid
        UIApplication.shared.endBackgroundTask(idToEnd)
      }
    }
    DispatchQueue.global(qos: .userInitiated).async {
      defer {
        self.finishExtraction(extractionId)
        endBgTask()
      }
      if self.isExtractionBackgroundExpired(extractionId) {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "BACKGROUND_EXPIRED",
              message: "锁屏或后台时间过长，自动对齐已暂停，返回后可点击重试",
              details: nil
            )
          )
        }
        return
      }
      if self.isExtractionCancelled(extractionId) {
        DispatchQueue.main.async {
          result(FlutterError(code: "CANCELLED", message: "音频提取已取消", details: nil))
        }
        return
      }

      let clampedStartMs = max(0, startMs)
      let needsDsp = (delayMs != 0) || (gainDb != 0)
      let outUrl = URL(fileURLWithPath: outputPath)

      // Fast path: decode directly to outputPath via stock Mpv.framework when no
      // sample-domain delay/gain rewrite is required.
      if !needsDsp {
        try? FileManager.default.removeItem(at: outUrl)
        let mpvRes = self.decodeRangeToRawPcmWithLibmpv(
          extractionId: extractionId,
          sourcePath: sourcePath,
          pcmOutputPath: outputPath,
          sampleRate: sampleRate,
          channels: 1,
          startMs: clampedStartMs,
          endMs: maxMs > 0 ? (clampedStartMs + maxMs) : nil,
          coarseSeek: coarseSeek,
          probeAudioStartPts: true,
          lavcDownmixToMono: true,
          headers: headers,
          audioTrackId: audioTrackId
        )
        if mpvRes.ok {
          DispatchQueue.main.async {
            result([
              "outputPath": outputPath,
              "sampleRate": Int64(sampleRate),
              "byteLength": mpvRes.byteLength,
              "actualStartMs": mpvRes.actualStartMs,
              "firstTimePosMs": mpvRes.firstTimePosMs,
              "audioTrackCount": mpvRes.audioTrackCount,
              "openMs": mpvRes.openMs,
              "decodeMs": mpvRes.decodeMs,
              "peakLimited": false,
            ])
          }
          return
        }
        try? FileManager.default.removeItem(at: outUrl)
        if !mpvRes.libmpvUnavailable || Self.isHttpSource(sourcePath) || clampedStartMs > 0 {
          DispatchQueue.main.async {
            result(FlutterError(code: mpvRes.errorCode, message: mpvRes.errorMessage, details: nil))
          }
          return
        }
      }

      let maxFrames: Int64 = (maxMs > 0 && !coarseSeek)
        ? Int64(Double(maxMs) * sampleRate / 1000.0)
        : Int64.max
      var leadingSilenceFrames: Int64 = 0
      var decodeStartMs: Int64 = 0
      var decodeEndMs: Int64? = nil
      var shouldDecode = true
      let shiftedStartMs = clampedStartMs - delayMs
      let shiftedEndMs: Int64? = maxMs > 0 ? (clampedStartMs + maxMs - delayMs) : nil

      if let sEnd = shiftedEndMs, sEnd <= 0 {
        leadingSilenceFrames = Int64(Double(maxMs) * sampleRate / 1000.0)
        shouldDecode = false
      } else if shiftedStartMs < 0 {
        let clampedSilenceMs = maxMs > 0 ? min(maxMs, -shiftedStartMs) : -shiftedStartMs
        leadingSilenceFrames = Int64(Double(clampedSilenceMs) * sampleRate / 1000.0)
        decodeStartMs = 0
        decodeEndMs = shiftedEndMs
      } else {
        decodeStartMs = shiftedStartMs
        decodeEndMs = shiftedEndMs
      }

      let tempRawPcmPath = "\(outputPath).\(UUID().uuidString).raw.pcm"
      let tempRawPcmUrl = URL(fileURLWithPath: tempRawPcmPath)
      defer {
        try? FileManager.default.removeItem(at: tempRawPcmUrl)
      }

      var useDecodedPcmFile = false
      var decodedActualStartMs = decodeStartMs
      var dspFirstTimePosMs: Int64 = -1
      var dspAudioTrackCount: Int64 = 0
      var dspOpenMs: Int64 = 0
      var dspDecodeMs: Int64 = 0
      if shouldDecode && needsDsp {
        let mpvRes = self.decodeRangeToRawPcmWithLibmpv(
          extractionId: extractionId,
          sourcePath: sourcePath,
          pcmOutputPath: tempRawPcmPath,
          sampleRate: sampleRate,
          channels: 1,
          startMs: decodeStartMs,
          endMs: decodeEndMs,
          coarseSeek: coarseSeek,
          probeAudioStartPts: true,
          lavcDownmixToMono: true,
          headers: headers,
          audioTrackId: audioTrackId
        )
        if mpvRes.ok {
          useDecodedPcmFile = true
          decodedActualStartMs = mpvRes.actualStartMs
          dspFirstTimePosMs = mpvRes.firstTimePosMs
          dspAudioTrackCount = mpvRes.audioTrackCount
          dspOpenMs = mpvRes.openMs
          dspDecodeMs = mpvRes.decodeMs
        } else if !mpvRes.libmpvUnavailable || Self.isHttpSource(sourcePath) || clampedStartMs > 0 {
          DispatchQueue.main.async {
            result(FlutterError(code: mpvRes.errorCode, message: mpvRes.errorMessage, details: nil))
          }
          return
        }
      }

      FileManager.default.createFile(atPath: outputPath, contents: nil)
      guard let fh = try? FileHandle(forWritingTo: outUrl) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "OUTPUT_OPEN_FAILED", message: "无法写入临时音频", details: nil))
        }
        return
      }

      var writtenFrames: Int64 = 0
      var peakLimited = false

      var remSilence = min(maxFrames, leadingSilenceFrames)
      do {
        while remSilence > 0 {
          if self.isExtractionCancelled(extractionId) {
            try? fh.close()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(FlutterError(code: "CANCELLED", message: "音频提取已取消", details: nil))
            }
            return
          }
          let take = Int(min(remSilence, Int64(2048)))
          let zeros = Data(count: take * 2)
          try fh.write(contentsOf: zeros)
          writtenFrames += Int64(take)
          remSilence -= Int64(take)
        }
      } catch {
        try? fh.close()
        try? FileManager.default.removeItem(at: outUrl)
        DispatchQueue.main.async {
          result(FlutterError(code: "OUTPUT_WRITE_FAILED", message: error.localizedDescription, details: nil))
        }
        return
      }

      if shouldDecode && writtenFrames < maxFrames {
        if useDecodedPcmFile {
          guard let inFh = try? FileHandle(forReadingFrom: tempRawPcmUrl) else {
            try? fh.close()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(FlutterError(code: "EMPTY_PCM", message: "无法读取解码后的临时 PCM", details: nil))
            }
            return
          }
          defer { try? inFh.close() }
          do {
            var carry = Data()
            while writtenFrames < maxFrames {
              if self.isExtractionCancelled(extractionId) {
                try? fh.close()
                try? FileManager.default.removeItem(at: outUrl)
                DispatchQueue.main.async {
                  result(FlutterError(code: "CANCELLED", message: "音频提取已取消", details: nil))
                }
                return
              }
              let raw = inFh.readData(ofLength: 8192)
              if raw.isEmpty { break }
              var combined = carry
              combined.append(raw)
              let usableSamples = combined.count / 2
              let usableBytes = usableSamples * 2
              carry = usableBytes < combined.count ? combined.subdata(in: usableBytes..<combined.count) : Data()
              if usableSamples == 0 { continue }
              var samples = [Int16](repeating: 0, count: usableSamples)
              _ = samples.withUnsafeMutableBufferPointer { dst in
                combined.copyBytes(
                  to: dst,
                  from: combined.startIndex..<(combined.startIndex + usableBytes)
                )
              }
              let remaining = Int(min(Int64(samples.count), maxFrames - writtenFrames))
              if remaining < samples.count {
                samples = Array(samples.prefix(remaining))
              }
              Self.applyGainAndLimiter(
                samples: &samples,
                gainDb: gainDb,
                preventClipping: preventClipping,
                peakLimited: &peakLimited
              )
              let data = samples.withUnsafeBufferPointer { Data(buffer: $0) }
              try fh.write(contentsOf: data)
              writtenFrames += Int64(samples.count)
            }
          } catch {
            try? fh.close()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(FlutterError(code: "OUTPUT_WRITE_FAILED", message: error.localizedDescription, details: nil))
            }
            return
          }
        } else {
          guard let (reader, out) = self.openPcmReader(
            sourcePath: sourcePath,
            sampleRate: sampleRate,
            channels: 1,
            startMs: decodeStartMs,
            endMs: decodeEndMs,
            headers: headers,
            audioTrackId: audioTrackId
          ) else {
            try? fh.close()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(FlutterError(code: "NO_AUDIO_STREAM", message: "未找到可用音轨", details: nil))
            }
            return
          }
          self.attachExtractionHandles(extractionId, reader: reader, writer: nil)
          do {
            while writtenFrames < maxFrames, let sb = out.copyNextSampleBuffer() {
              if self.isExtractionCancelled(extractionId) {
                reader.cancelReading()
                try? fh.close()
                try? FileManager.default.removeItem(at: outUrl)
                DispatchQueue.main.async {
                  result(FlutterError(code: "CANCELLED", message: "音频提取已取消", details: nil))
                }
                return
              }
              var samples = Self.copySamples(from: sb)
              if samples.isEmpty { continue }
              let remaining = Int(min(Int64(samples.count), maxFrames - writtenFrames))
              if remaining < samples.count {
                samples = Array(samples.prefix(remaining))
              }
              Self.applyGainAndLimiter(
                samples: &samples,
                gainDb: gainDb,
                preventClipping: preventClipping,
                peakLimited: &peakLimited
              )
              let data = samples.withUnsafeBufferPointer { Data(buffer: $0) }
              try fh.write(contentsOf: data)
              writtenFrames += Int64(samples.count)
            }
          } catch {
            reader.cancelReading()
            try? fh.close()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(FlutterError(code: "OUTPUT_WRITE_FAILED", message: error.localizedDescription, details: nil))
            }
            return
          }
          let readerFailed = writtenFrames < maxFrames && reader.status == .failed
          let readerErrorMsg = reader.error?.localizedDescription
          reader.cancelReading()
          if readerFailed {
            try? fh.close()
            try? FileManager.default.removeItem(at: outUrl)
            DispatchQueue.main.async {
              result(
                FlutterError(
                  code: "READ_FAILED",
                  message: readerErrorMsg ?? "解码 PCM 中途失败",
                  details: nil
                )
              )
            }
            return
          }
        }
      }

      try? fh.close()
      let byteLength = writtenFrames * 2
      let leadingSilenceMs = sampleRate > 0
        ? Int64((Double(leadingSilenceFrames) * 1000.0 / sampleRate).rounded())
        : 0
      let resolvedActualStartMs: Int64 = shouldDecode
        ? max(0, decodedActualStartMs + delayMs - leadingSilenceMs)
        : clampedStartMs
      DispatchQueue.main.async {
        if byteLength <= 0 {
          try? FileManager.default.removeItem(at: outUrl)
          result(FlutterError(code: "EMPTY_PCM", message: "无可用音频帧", details: nil))
        } else {
          result([
            "outputPath": outputPath,
            "sampleRate": Int64(sampleRate),
            "byteLength": byteLength,
            "actualStartMs": resolvedActualStartMs,
            "firstTimePosMs": dspFirstTimePosMs,
            "audioTrackCount": dspAudioTrackCount,
            "openMs": dspOpenMs,
            "decodeMs": dspDecodeMs,
            "peakLimited": peakLimited,
          ])
        }
      }
    }
  }

  private func extractEnvelope(
    sourcePath: String,
    frameMs: Int,
    maxMs: Int,
    headers: [String: String],
    result: @escaping FlutterResult
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let maxF = max(1, maxMs / frameMs)
      var bytes = [UInt8]()
      guard let (reader, out) = self.openPcmReader(
        sourcePath: sourcePath,
        sampleRate: 16000,
        channels: 1,
        startMs: 0,
        endMs: Int64(maxMs),
        headers: headers,
        audioTrackId: nil
      ) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "NO_AUDIO_STREAM", message: "未找到可用音轨", details: nil))
        }
        return
      }
      let spf = max(1, 16000 * frameMs / 1000)
      let alpha = 0.9107
      var hpY = 0.0
      var prevX = 0.0
      var prevHp = 0.0
      var sumSq = 0.0
      var count = 0
      var zc = 0
      while bytes.count < maxF, let sb = out.copyNextSampleBuffer() {
        let samples = Self.copySamples(from: sb)
        if samples.isEmpty { continue }
        for s in samples {
          let x = Double(s) / 32768.0
          hpY = alpha * (hpY + x - prevX)
          prevX = x
          sumSq += hpY * hpY
          if (hpY >= 0 && prevHp < 0) || (hpY < 0 && prevHp >= 0) { zc += 1 }
          prevHp = hpY
          count += 1
          if count >= spf {
            let e = sqrt(sumSq / Double(count)) * (Double(zc) / Double(count) > 0.35 ? 0.45 : 1.0)
            let db = 20.0 * log10(e + 1e-5)
            bytes.append(UInt8(min(255.0, max(0.0, ((db + 60.0) / 60.0 * 255.0).rounded()))))
            sumSq = 0
            count = 0
            zc = 0
            if bytes.count >= maxF { break }
          }
        }
      }
      let readerFailed = bytes.count < maxF && reader.status == .failed
      let readerErrorMsg = reader.error?.localizedDescription
      reader.cancelReading()
      if readerFailed {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "READ_FAILED",
              message: readerErrorMsg ?? "提取音轨包络中途失败",
              details: nil
            )
          )
        }
        return
      }
      DispatchQueue.main.async {
        if bytes.isEmpty {
          result(FlutterError(code: "EMPTY_ENVELOPE", message: "无可用音频帧", details: nil))
        } else {
          result(["frameMs": frameMs, "levels": FlutterStandardTypedData(bytes: Data(bytes))])
        }
      }
    }
  }
}
