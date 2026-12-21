import AVFoundation
import Flutter

public final class MediaExtractorPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "app.echospeak/media_extractor",
      binaryMessenger: registrar.messenger()
    )
    let instance = MediaExtractorPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    if call.method == "extractAudioEnvelope" {
      guard let srcPath = args["sourcePath"] as? String, !srcPath.isEmpty else {
        result(FlutterError(code: "INVALID_ARGS", message: "音频包络参数无效", details: nil))
        return
      }
      let frameMs = Int((args["frameMs"] as? NSNumber)?.int64Value ?? 100)
      let maxMs = Int((args["maxDurationMs"] as? NSNumber)?.int64Value ?? 600000)
      extractEnvelope(sourcePath: srcPath, frameMs: max(20, frameMs), maxMs: max(1000, maxMs), result: result)
      return
    }
    guard call.method == "extractClipToM4a" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let srcPath = args["sourcePath"] as? String, !srcPath.isEmpty,
          let outPath = args["outputPath"] as? String, !outPath.isEmpty,
          let startMs = (args["startMs"] as? NSNumber)?.int64Value,
          let endMs = (args["endMs"] as? NSNumber)?.int64Value,
          endMs > startMs else {
      result(FlutterError(code: "INVALID_ARGS", message: "音频剥离参数无效", details: nil))
      return
    }
    extractToM4a(sourcePath: srcPath, outputPath: outPath, startMs: startMs, endMs: endMs, result: result)
  }

  private func extractToM4a(
    sourcePath: String, outputPath: String, startMs: Int64, endMs: Int64, result: @escaping FlutterResult
  ) {
    let srcUrl = sourcePath.hasPrefix("http://") || sourcePath.hasPrefix("https://")
      ? URL(string: sourcePath) : URL(fileURLWithPath: sourcePath)
    guard let url = srcUrl else {
      result(FlutterError(code: "INVALID_SOURCE", message: "媒体路径无效", details: nil))
      return
    }
    let asset = AVURLAsset(url: url)
    let audioTracks = asset.tracks(withMediaType: .audio)
    guard let srcTrack = audioTracks.first else {
      result(FlutterError(code: "NO_AUDIO", message: "源媒体文件不包含有效音轨", details: nil))
      return
    }

    let composition = AVMutableComposition()
    guard let compTrack = composition.addMutableTrack(
      withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid
    ) else {
      result(FlutterError(code: "COMPOSITION_FAILED", message: "创建音轨合成容器失败", details: nil))
      return
    }

    let start = CMTime(value: max(0, startMs), timescale: 1000)
    let end = CMTime(value: min(endMs, Int64(CMTimeGetSeconds(asset.duration) * 1000.0)), timescale: 1000)
    let range = CMTimeRange(start: start, end: max(start, end))
    do {
      try compTrack.insertTimeRange(range, of: srcTrack, at: .zero)
    } catch {
      result(FlutterError(code: "INSERT_FAILED", message: error.localizedDescription, details: nil))
      return
    }

    let outUrl = URL(fileURLWithPath: outputPath)
    try? FileManager.default.removeItem(at: outUrl)
    guard let exporter = AVAssetExportSession(
      asset: composition, presetName: AVAssetExportPresetAppleM4A
    ) else {
      result(FlutterError(code: "EXPORTER_FAILED", message: "无法创建 M4A 导出会话", details: nil))
      return
    }
    exporter.outputURL = outUrl
    exporter.outputFileType = .m4a
    exporter.exportAsynchronously {
      DispatchQueue.main.async {
        if exporter.status == .completed {
          let durMs = Int64(max(1.0, CMTimeGetSeconds(range.duration) * 1000.0))
          result(["outputPath": outputPath, "durationMs": durMs])
        } else {
          let msg = exporter.error?.localizedDescription ?? "iOS M4A 导出失败"
          result(FlutterError(code: "EXPORT_FAILED", message: msg, details: nil))
        }
      }
    }
  }

  private func extractEnvelope(sourcePath: String, frameMs: Int, maxMs: Int, result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      let url = sourcePath.hasPrefix("http") ? URL(string: sourcePath) : URL(fileURLWithPath: sourcePath)
      guard let srcUrl = url,
            let track = AVURLAsset(url: srcUrl).tracks(withMediaType: .audio).first,
            let reader = try? AVAssetReader(asset: track.asset!) else {
        DispatchQueue.main.async { result(FlutterError(code: "NO_AUDIO", message: "未找到可用音轨", details: nil)) }
        return
      }
      let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
        AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
      ]
      let out = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
      reader.add(out)
      guard reader.startReading() else {
        DispatchQueue.main.async { result(FlutterError(code: "READ_FAILED", message: "音轨解码失败", details: nil)) }
        return
      }
      let spf = max(1, 16000 * frameMs / 1000), maxF = max(1, maxMs / frameMs), alpha = 0.9107
      var bytes = [UInt8](), hpY = 0.0, prevX = 0.0, prevHp = 0.0, sumSq = 0.0, count = 0, zc = 0
      while bytes.count < maxF, let sb = out.copyNextSampleBuffer() {
        guard let block = CMSampleBufferGetDataBuffer(sb) else { continue }
        var len = 0; var ptr: UnsafeMutablePointer<Int8>?
        CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &len, dataPointerOut: &ptr)
        guard let base = ptr else { continue }
        let samples = base.withMemoryRebound(to: Int16.self, capacity: len / 2) { Array(UnsafeBufferPointer(start: $0, count: len / 2)) }
        for s in samples {
          let x = Double(s) / 32768.0; hpY = alpha * (hpY + x - prevX); prevX = x; sumSq += hpY * hpY
          if (hpY >= 0 && prevHp < 0) || (hpY < 0 && prevHp >= 0) { zc += 1 }
          prevHp = hpY; count += 1
          if count >= spf {
            let zcr = Double(zc) / Double(count)
            let e = sqrt(sumSq / Double(count)) * (zcr > 0.35 ? 0.45 : 1.0)
            let db = 20.0 * log10(e + 1e-5)
            bytes.append(UInt8(min(255.0, max(0.0, ((db + 60.0) / 60.0 * 255.0).rounded()))))
            sumSq = 0; count = 0; zc = 0
            if bytes.count >= maxF { break }
          }
        }
      }
      DispatchQueue.main.async {
        if bytes.isEmpty { result(FlutterError(code: "EMPTY_ENVELOPE", message: "无可用音频帧", details: nil)) }
        else { result(["frameMs": frameMs, "levels": FlutterStandardTypedData(bytes: Data(bytes))]) }
      }
    }
  }
}
