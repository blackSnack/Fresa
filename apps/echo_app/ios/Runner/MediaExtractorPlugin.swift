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
    guard call.method == "extractClipToM4a" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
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
}
