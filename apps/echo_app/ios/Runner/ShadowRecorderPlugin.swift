import AVFoundation
import Flutter

public final class ShadowRecorderPlugin: NSObject, FlutterPlugin {
  private var engine: AVAudioEngine?
  private var channel: FlutterMethodChannel?
  private var configObserver: NSObjectProtocol?
  private let bufferLock = NSLock()
  private var pcmBuffer = Data()
  private var lastDisconnectError: String?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "app.echospeak/shadow_recorder",
      binaryMessenger: registrar.messenger()
    )
    let instance = ShadowRecorderPlugin()
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  deinit {
    removeConfigObserver()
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
      if let disconnectMsg = takeDisconnectError() {
        result(FlutterError(code: "AUDIO_DEVICE_DISCONNECTED", message: disconnectMsg, details: nil))
      } else {
        result(FlutterStandardTypedData(bytes: drainPcm()))
      }
    case "stopPcmCapture":
      result(FlutterStandardTypedData(bytes: stopCapture()))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func takeDisconnectError() -> String? {
    bufferLock.lock()
    let err = lastDisconnectError
    lastDisconnectError = nil
    bufferLock.unlock()
    return err
  }

  private func removeConfigObserver() {
    if let obs = configObserver {
      NotificationCenter.default.removeObserver(obs)
      configObserver = nil
    }
  }

  private func startCapture() throws {
    _ = stopCapture()
    bufferLock.lock()
    lastDisconnectError = nil
    bufferLock.unlock()

    let audioEngine = AVAudioEngine()
    let inputNode = audioEngine.inputNode
    let inputFormat = inputNode.outputFormat(forBus: 0)
    guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
      throw NSError(
        domain: "ShadowRecorder",
        code: -2,
        userInfo: [NSLocalizedDescriptionKey: "No active microphone input format"]
      )
    }
    guard let targetFormat = AVAudioFormat(
      commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true
    ), let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
      throw NSError(
        domain: "ShadowRecorder",
        code: -1,
        userInfo: [NSLocalizedDescriptionKey: "无法配置 16kHz PCM 格式"]
      )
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

    removeConfigObserver()
    configObserver = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange,
      object: audioEngine,
      queue: .main
    ) { [weak self] _ in
      guard let self = self, self.engine != nil else { return }
      let msg = "音频输入路由已变更或断开"
      self.bufferLock.lock()
      self.lastDisconnectError = msg
      self.bufferLock.unlock()
      _ = self.stopCapture()
      self.channel?.invokeMethod(
        "onRecorderEvent",
        arguments: ["kind": "captureDisconnected", "message": msg]
      )
    }

    audioEngine.prepare()
    do {
      try audioEngine.start()
    } catch {
      inputNode.removeTap(onBus: 0)
      removeConfigObserver()
      throw error
    }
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
    removeConfigObserver()
    if let active = engine {
      active.inputNode.removeTap(onBus: 0)
      active.stop()
      engine = nil
    }
    return drainPcm()
  }
}
