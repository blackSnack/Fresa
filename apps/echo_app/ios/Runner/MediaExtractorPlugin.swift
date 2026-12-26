import AVFoundation
import CoreMedia
import Flutter
import Foundation

public final class MediaExtractorPlugin: NSObject, FlutterPlugin {
  private static let minDelayMs: Int64 = -10000
  private static let maxDelayMs: Int64 = 10000
  private static let minGainDb: Int64 = -20
  private static let maxGainDb: Int64 = 20
  private static let softKneeThreshold: Double = 0.80
  private static let limiterCeiling: Double = 0.95
  private static let limiterHeadroom: Double = 0.15

  private let extractionLock = NSLock()
  private var cancelledExtractionIds = Set<String>()
  private var activeExtractions: [String: (reader: AVAssetReader?, writer: AVAssetWriter?)] = [:]

  private func registerExtraction(_ id: String?) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    cancelledExtractionIds.remove(id)
    activeExtractions[id] = (reader: nil, writer: nil)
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
      activeExtractions[id] = (reader: reader, writer: writer)
    }
    extractionLock.unlock()
    if alreadyCancelled {
      reader?.cancelReading()
      writer?.cancelWriting()
    }
  }

  private func finishExtraction(_ id: String?) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    activeExtractions.removeValue(forKey: id)
    cancelledExtractionIds.remove(id)
    extractionLock.unlock()
  }

  private func cancelExtraction(_ id: String?) {
    guard let id = id, !id.isEmpty else { return }
    extractionLock.lock()
    cancelledExtractionIds.insert(id)
    let handles = activeExtractions[id]
    extractionLock.unlock()
    handles?.reader?.cancelReading()
    handles?.writer?.cancelWriting()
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
      let maxMs = max(0, (args["maxDurationMs"] as? NSNumber)?.int64Value ?? 0)
      extractPcm16(
        sourcePath: srcPath,
        outputPath: outPath,
        sampleRate: sampleRate,
        maxMs: maxMs,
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
    let url = (sourcePath.hasPrefix("http://") || sourcePath.hasPrefix("https://"))
      ? URL(string: sourcePath)
      : URL(fileURLWithPath: sourcePath)
    guard let srcUrl = url else { return nil }
    if !headers.isEmpty && (sourcePath.hasPrefix("http://") || sourcePath.hasPrefix("https://")) {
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
    DispatchQueue.global(qos: .userInitiated).async {
      defer {
        self.finishExtraction(extractionId)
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
          if waitTicks > 2000 { // 10s guard preventing background thread hang
            writeFailed = true
            return false
          }
          Thread.sleep(forTimeInterval: 0.005)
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
        DispatchQueue.main.async {
          if writer.status == .completed {
            result([
              "outputPath": outputPath,
              "durationMs": actualDurationMs,
              "peakLimited": peakLimited,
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
    sourcePath: String,
    outputPath: String,
    sampleRate: Double,
    maxMs: Int64,
    headers: [String: String],
    audioTrackId: String?,
    delayMs: Int64,
    gainDb: Int64,
    preventClipping: Bool,
    result: @escaping FlutterResult
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let maxFrames: Int64 = maxMs > 0 ? Int64(Double(maxMs) * sampleRate / 1000.0) : Int64.max
      var leadingSilenceFrames: Int64 = 0
      var decodeStartMs: Int64 = 0
      var decodeEndMs: Int64? = nil
      var shouldDecode = true

      if delayMs > 0 {
        let clampedSilenceMs = maxMs > 0 ? min(maxMs, delayMs) : delayMs
        leadingSilenceFrames = Int64(Double(clampedSilenceMs) * sampleRate / 1000.0)
        if maxMs > 0 {
          if maxMs <= delayMs {
            shouldDecode = false
          } else {
            decodeEndMs = maxMs - delayMs
          }
        }
      } else if delayMs < 0 {
        decodeStartMs = -delayMs
        if maxMs > 0 {
          decodeEndMs = decodeStartMs + maxMs
        }
      } else if maxMs > 0 {
        decodeEndMs = maxMs
      }

      let outUrl = URL(fileURLWithPath: outputPath)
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
        do {
          while writtenFrames < maxFrames, let sb = out.copyNextSampleBuffer() {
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

      try? fh.close()
      let byteLength = writtenFrames * 2
      DispatchQueue.main.async {
        if byteLength <= 0 {
          result(FlutterError(code: "EMPTY_PCM", message: "无可用音频帧", details: nil))
        } else {
          result([
            "outputPath": outputPath,
            "sampleRate": Int64(sampleRate),
            "byteLength": byteLength,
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
