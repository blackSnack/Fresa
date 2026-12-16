import AVFoundation
import Flutter

public final class ShadowRecorderPlugin: NSObject, FlutterPlugin {
  private var engine: AVAudioEngine?
  private let bufferLock = NSLock()
  private var pcmBuffer = Data()

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "app.echospeak/shadow_recorder",
      binaryMessenger: registrar.messenger()
    )
    let instance = ShadowRecorderPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startPcmCapture":
      do {
        try startCapture()
        result(["sampleRateHz": 16000])
      } catch {
        result(FlutterError(code: "CAPTURE_ERROR", message: error.localizedDescription, details: nil))
      }
    case "pollPcmCapture":
      result(FlutterStandardTypedData(bytes: drainPcm()))
    case "stopPcmCapture":
      result(FlutterStandardTypedData(bytes: stopCapture()))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startCapture() throws {
    _ = stopCapture()
    let audioEngine = AVAudioEngine()
    let inputNode = audioEngine.inputNode
    let inputFormat = inputNode.outputFormat(forBus: 0)
    guard let targetFormat = AVAudioFormat(
      commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true
    ), let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
      throw NSError(domain: "ShadowRecorder", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法配置 16kHz PCM 格式"])
    }

    inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
      guard let self = self else { return }
      let ratio = 16000.0 / max(1.0, inputFormat.sampleRate)
      let outCap = AVAudioFrameCount(max(64, Int(ceil(Double(buffer.frameLength) * ratio)) + 16))
      guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCap) else { return }
      var consumed = false
      var convErr: NSError?
      converter.convert(to: outBuf, error: &convErr) { _, outStatus in
        if consumed {
          outStatus.pointee = .noDataNow
          return nil
        }
        consumed = true
        outStatus.pointee = .haveData
        return buffer
      }
      if convErr == nil, let chData = outBuf.int16ChannelData?[0], outBuf.frameLength > 0 {
        let byteCount = Int(outBuf.frameLength) * MemoryLayout<Int16>.size
        let chunk = Data(bytes: chData, count: byteCount)
        self.bufferLock.lock()
        self.pcmBuffer.append(chunk)
        self.bufferLock.unlock()
      }
    }

    audioEngine.prepare()
    try audioEngine.start()
    engine = audioEngine
  }

  private func drainPcm() -> Data {
    bufferLock.lock()
    let copy = pcmBuffer
    pcmBuffer = Data()
    bufferLock.unlock()
    return copy
  }

  private func stopCapture() -> Data {
    if let active = engine {
      active.inputNode.removeTap(onBus: 0)
      active.stop()
      engine = nil
    }
    return drainPcm()
  }
}
