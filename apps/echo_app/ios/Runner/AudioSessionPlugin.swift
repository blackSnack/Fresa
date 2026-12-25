import AVFoundation
import Flutter

public final class AudioSessionPlugin: NSObject, FlutterPlugin {
  private let synthesizer = AVSpeechSynthesizer()
  private var sessionChannel: FlutterMethodChannel?
  private var currentMode = "playbackA2dp"
  private var observers: [NSObjectProtocol] = []

  public static func register(with registrar: FlutterPluginRegistrar) {
    let sessionChannel = FlutterMethodChannel(name: "app.echospeak/audio_session", binaryMessenger: registrar.messenger())
    let ttsChannel = FlutterMethodChannel(name: "app.echospeak/tts", binaryMessenger: registrar.messenger())
    let instance = AudioSessionPlugin()
    instance.sessionChannel = sessionChannel
    instance.startObserving()
    registrar.addMethodCallDelegate(instance, channel: sessionChannel)
    registrar.addMethodCallDelegate(instance, channel: ttsChannel)
  }

  deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

  private func startObserving() {
    let nc = NotificationCenter.default
    observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in self?.handleInterruption(n) })
    observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in self?.handleRouteChange(n) })
  }

  private func handleInterruption(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
    let kind = type == .began ? "interruptionBegan" : "interruptionEnded"
    let msg = type == .began ? "系统音频会话已中断" : "系统音频中断已结束"
    sessionChannel?.invokeMethod("onAudioSessionEvent", arguments: ["kind": kind, "message": msg])
  }

  private func handleRouteChange(_ note: Notification) {
    let reason = AVAudioSession.RouteChangeReason(rawValue: note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0)
    let reasonKey: String
    switch reason {
    case .oldDeviceUnavailable: reasonKey = "oldDeviceUnavailable"
    case .newDeviceAvailable: reasonKey = "newDeviceAvailable"
    case .categoryChange: reasonKey = "categoryChange"
    case .override: reasonKey = "configurationChanged"
    default: reasonKey = "unknown"
    }
    sessionChannel?.invokeMethod("onAudioSessionEvent", arguments: [
      "kind": "routeChanged", "routeReason": reasonKey, "routeState": routeSnapshot(mode: currentMode),
    ])
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "configurePlaybackA2dp", "exitShadowingToPlayback": configurePlaybackA2dp(result: result)
    case "enterShadowingAntiHfp": enterShadowingAntiHfp(result: result)
    case "ensureMicrophonePermission": ensureMicrophonePermission(result: result)
    case "listAudioDevices": result(listDevices())
    case "selectWindowsDevices": result(routeSnapshot(mode: currentMode))
    case "speak":
      let text = (args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      speakText(text, localeTag: args["localeTag"] as? String ?? "en-US")
      result(nil)
    case "stop":
      synthesizer.stopSpeaking(at: .immediate)
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func speakText(_ text: String, localeTag: String) {
    guard !text.isEmpty else { return }
    if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = AVSpeechSynthesisVoice(language: localeTag) ?? AVSpeechSynthesisVoice(language: "en-US")
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate
    synthesizer.speak(utterance)
  }

  private func configurePlaybackA2dp(result: @escaping FlutterResult) {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setPreferredInput(nil)
      try session.setCategory(.playback, mode: .moviePlayback, options: [])
      try session.setActive(true)
      currentMode = "playbackA2dp"
      result(routeSnapshot(mode: currentMode))
    } catch {
      result(FlutterError(code: "AUDIO_SESSION_ERROR", message: error.localizedDescription, details: nil))
    }
  }

  private func enterShadowingAntiHfp(result: @escaping FlutterResult) {
    let session = AVAudioSession.sharedInstance()
    do {
      // Omit .allowBluetooth to prevent iOS from renegotiating 8kHz mono HFP.
      try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker])
      if let mic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
        try session.setPreferredInput(mic)
      }
      try session.setActive(true)
      currentMode = "shadowingAntiHfp"
      result(routeSnapshot(mode: currentMode))
    } catch {
      var details: String?
      do {
        try session.setPreferredInput(nil); try session.setCategory(.playback, mode: .moviePlayback, options: []); try session.setActive(true)
        currentMode = "playbackA2dp"
      } catch let rbErr { details = "rollbackFailed: \(rbErr.localizedDescription)" }
      result(FlutterError(code: "ANTI_HFP_SESSION_ERROR", message: error.localizedDescription, details: details))
    }
  }

  private func ensureMicrophonePermission(result: @escaping FlutterResult) {
    let session = AVAudioSession.sharedInstance()
    switch session.recordPermission {
    case .granted: result(true)
    case .denied: result(false)
    case .undetermined: session.requestRecordPermission { granted in DispatchQueue.main.async { result(granted) } }
    @unknown default: result(false)
    }
  }

  private func listDevices() -> [[String: Any]] {
    let s = AVAudioSession.sharedInstance()
    let ins = (s.availableInputs ?? []).map { p -> [String: Any] in
      let bt = p.portType == .bluetoothHFP
      return ["id": p.uid, "name": p.portName, "isInput": true, "isBluetooth": bt,
              "isHandsFree": bt, "isBuiltIn": p.portType == .builtInMic, "isDefault": p.portType == .builtInMic]
    }
    let outs = s.currentRoute.outputs.map { o -> [String: Any] in
      let bt = o.portType == .bluetoothA2DP || o.portType == .bluetoothLE || o.portType == .bluetoothHFP
      return ["id": o.uid, "name": o.portName, "isInput": false, "isBluetooth": bt, "isHandsFree": o.portType == .bluetoothHFP,
              "isBuiltIn": o.portType == .builtInSpeaker || o.portType == .builtInReceiver, "isDefault": true]
    }
    return ins + outs
  }

  private func routeSnapshot(mode: String) -> [String: Any] {
    let route = AVAudioSession.sharedInstance().currentRoute
    let (inPort, outPort) = (route.inputs.first, route.outputs.first)
    let isHfp = inPort?.portType == .bluetoothHFP
    let isBtOut = outPort.map { $0.portType == .bluetoothA2DP || $0.portType == .bluetoothLE || $0.portType == .bluetoothHFP } ?? false
    return ["mode": isHfp ? "handsFreeCall" : mode, "isHfpProtected": !isHfp, "isBluetoothOutput": isBtOut,
            "inputDeviceId": inPort?.uid ?? "builtin_mic", "inputDeviceName": inPort?.portName ?? "Built-in Microphone",
            "outputDeviceId": outPort?.uid ?? "default_out", "outputDeviceName": outPort?.portName ?? "System Output",
            "hasHfpWarning": isHfp]
  }
}
