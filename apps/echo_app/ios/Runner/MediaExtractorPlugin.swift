import AVFoundation
import Flutter

public final class MediaExtractorPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "app.echospeak/media_extractor", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(MediaExtractorPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let srcPath = args["sourcePath"] as? String ?? ""
    if call.method == "extractPcm16ToFile" {
      let outPath = args["outputPath"] as? String ?? ""
      guard !srcPath.isEmpty, !outPath.isEmpty else { result(FlutterError(code: "INVALID_ARGS", message: "PCM 提取参数无效", details: nil)); return }
      extractPcm16(sourcePath: srcPath, outputPath: outPath, sampleRate: (args["sampleRate"] as? NSNumber)?.doubleValue ?? 16000, maxMs: (args["maxDurationMs"] as? NSNumber)?.int64Value ?? 0, result: result)
      return
    }
    if call.method == "extractAudioEnvelope" {
      guard !srcPath.isEmpty else { result(FlutterError(code: "INVALID_ARGS", message: "音频包络参数无效", details: nil)); return }
      extractEnvelope(sourcePath: srcPath, frameMs: max(20, Int((args["frameMs"] as? NSNumber)?.int64Value ?? 100)), maxMs: max(1000, Int((args["maxDurationMs"] as? NSNumber)?.int64Value ?? 600000)), result: result)
      return
    }
    guard call.method == "extractClipToM4a" else { result(FlutterMethodNotImplemented); return }
    guard !srcPath.isEmpty, let outPath = args["outputPath"] as? String, !outPath.isEmpty,
          let startMs = (args["startMs"] as? NSNumber)?.int64Value,
          let endMs = (args["endMs"] as? NSNumber)?.int64Value, endMs > startMs else {
      result(FlutterError(code: "INVALID_ARGS", message: "音频剥离参数无效", details: nil)); return
    }
    extractToM4a(sourcePath: srcPath, outputPath: outPath, startMs: startMs, endMs: endMs, result: result)
  }

  private func extractToM4a(sourcePath: String, outputPath: String, startMs: Int64, endMs: Int64, result: @escaping FlutterResult) {
    let url = sourcePath.hasPrefix("http") ? URL(string: sourcePath) : URL(fileURLWithPath: sourcePath)
    guard let srcUrl = url else {
      result(FlutterError(code: "INVALID_SOURCE", message: "媒体路径无效", details: nil)); return
    }
    let asset = AVURLAsset(url: srcUrl)
    guard let srcTrack = asset.tracks(withMediaType: .audio).first else {
      result(FlutterError(code: "NO_AUDIO", message: "源媒体文件不包含有效音轨", details: nil)); return
    }
    let composition = AVMutableComposition()
    guard let compTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
      result(FlutterError(code: "COMPOSITION_FAILED", message: "创建音轨合成容器失败", details: nil)); return
    }
    let start = CMTime(value: max(0, startMs), timescale: 1000)
    let end = CMTime(value: min(endMs, Int64(CMTimeGetSeconds(asset.duration) * 1000.0)), timescale: 1000)
    let range = CMTimeRange(start: start, end: max(start, end))
    do { try compTrack.insertTimeRange(range, of: srcTrack, at: .zero) }
    catch { result(FlutterError(code: "INSERT_FAILED", message: error.localizedDescription, details: nil)); return }
    let outUrl = URL(fileURLWithPath: outputPath)
    try? FileManager.default.removeItem(at: outUrl)
    guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
      result(FlutterError(code: "EXPORTER_FAILED", message: "无法创建 M4A 导出会话", details: nil)); return
    }
    exporter.outputURL = outUrl; exporter.outputFileType = .m4a
    exporter.exportAsynchronously {
      DispatchQueue.main.async {
        if exporter.status == .completed {
          result(["outputPath": outputPath, "durationMs": Int64(max(1.0, CMTimeGetSeconds(range.duration) * 1000.0))])
        } else {
          result(FlutterError(code: "EXPORT_FAILED", message: exporter.error?.localizedDescription ?? "iOS M4A 导出失败", details: nil))
        }
      }
    }
  }

  private func openPcmReader(sourcePath: String, sampleRate: Double) -> (AVAssetReader, AVAssetReaderTrackOutput)? {
    let url = sourcePath.hasPrefix("http") ? URL(string: sourcePath) : URL(fileURLWithPath: sourcePath)
    guard let srcUrl = url, let track = AVURLAsset(url: srcUrl).tracks(withMediaType: .audio).first,
          let reader = try? AVAssetReader(asset: track.asset!) else { return nil }
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate,
      AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
    ]
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
    reader.add(out)
    return reader.startReading() ? (reader, out) : nil
  }

  private func extractPcm16(sourcePath: String, outputPath: String, sampleRate: Double, maxMs: Int64, result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      guard let (_, out) = self.openPcmReader(sourcePath: sourcePath, sampleRate: sampleRate) else {
        DispatchQueue.main.async { result(FlutterError(code: "NO_AUDIO", message: "未找到可用音轨", details: nil)) }; return
      }
      let outUrl = URL(fileURLWithPath: outputPath)
      FileManager.default.createFile(atPath: outputPath, contents: nil)
      guard let fh = try? FileHandle(forWritingTo: outUrl) else {
        DispatchQueue.main.async { result(FlutterError(code: "OUTPUT_OPEN_FAILED", message: "无法写入临时音频", details: nil)) }; return
      }
      let maxBytes: Int64 = maxMs > 0 ? Int64(Double(maxMs) * sampleRate / 1000.0) * 2 : Int64.max
      var written: Int64 = 0
      while written < maxBytes, let sb = out.copyNextSampleBuffer() {
        guard let block = CMSampleBufferGetDataBuffer(sb) else { continue }
        var len = 0; var ptr: UnsafeMutablePointer<Int8>?
        CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &len, dataPointerOut: &ptr)
        guard let base = ptr, len > 0 else { continue }
        let take = Int(min(Int64(len), maxBytes - written))
        fh.write(Data(bytes: base, count: take))
        written += Int64(take)
      }
      try? fh.close()
      DispatchQueue.main.async {
        if written <= 0 { result(FlutterError(code: "EMPTY_PCM", message: "无可用音频帧", details: nil)) }
        else { result(["outputPath": outputPath, "sampleRate": Int64(sampleRate), "byteLength": written]) }
      }
    }
  }

  private func extractEnvelope(sourcePath: String, frameMs: Int, maxMs: Int, result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      guard let (_, out) = self.openPcmReader(sourcePath: sourcePath, sampleRate: 16000) else {
        DispatchQueue.main.async { result(FlutterError(code: "NO_AUDIO", message: "未找到可用音轨", details: nil)) }; return
      }
      let spf = max(1, 16000 * frameMs / 1000), maxF = max(1, maxMs / frameMs), alpha = 0.9107
      var bytes = [UInt8](), hpY = 0.0, prevX = 0.0, prevHp = 0.0, sumSq = 0.0, count = 0, zc = 0
      while bytes.count < maxF, let sb = out.copyNextSampleBuffer() {
        guard let block = CMSampleBufferGetDataBuffer(sb) else { continue }
        var len = 0; var ptr: UnsafeMutablePointer<Int8>?
        CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &len, dataPointerOut: &ptr)
        guard let base = ptr else { continue }
        for s in base.withMemoryRebound(to: Int16.self, capacity: len / 2, { Array(UnsafeBufferPointer(start: $0, count: len / 2)) }) {
          let x = Double(s) / 32768.0; hpY = alpha * (hpY + x - prevX); prevX = x; sumSq += hpY * hpY
          if (hpY >= 0 && prevHp < 0) || (hpY < 0 && prevHp >= 0) { zc += 1 }
          prevHp = hpY; count += 1
          if count >= spf {
            let e = sqrt(sumSq / Double(count)) * (Double(zc) / Double(count) > 0.35 ? 0.45 : 1.0)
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
