import AVFoundation
import Flutter

public final class AudioSessionPlugin: NSObject, FlutterPlugin {
  private let synthesizer = AVSpeechSynthesizer()

  public static func register(with registrar: FlutterPluginRegistrar) {
    let sessionChannel = FlutterMethodChannel(
      name: "app.echospeak/audio_session",
      binaryMessenger: registrar.messenger()
    )
    let ttsChannel = FlutterMethodChannel(
      name: "app.echospeak/tts",
      binaryMessenger: registrar.messenger()
    )
    let instance = AudioSessionPlugin()
    registrar.addMethodCallDelegate(instance, channel: sessionChannel)
    registrar.addMethodCallDelegate(instance, channel: ttsChannel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "configurePlaybackA2dp", "exitShadowingToPlayback":
      result(configurePlaybackA2dp())
    case "enterShadowingAntiHfp":
      result(enterShadowingAntiHfp())
    case "ensureMicrophonePermission":
      ensureMicrophonePermission(result: result)
    case "listAudioDevices":
      result(listDevices())
    case "selectWindowsDevices":
      result(routeSnapshot(mode: "playbackA2dp"))
    case "speak":
      let text = (args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let localeTag = args["localeTag"] as? String ?? "en-US"
      speakText(text, localeTag: localeTag)
      result(nil)
    case "stop":
      synthesizer.stopSpeaking(at: .immediate)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func speakText(_ text: String, localeTag: String) {
    guard !text.isEmpty else { return }
    if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = AVSpeechSynthesisVoice(language: localeTag)
      ?? AVSpeechSynthesisVoice(language: "en-US")
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate
    synthesizer.speak(utterance)
  }

  private func configurePlaybackA2dp() -> [String: Any] {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setPreferredInput(nil)
      try session.setCategory(.playback, mode: .moviePlayback, options: [])
      try session.setActive(true)
    } catch {}
    return routeSnapshot(mode: "playbackA2dp")
  }

  private func enterShadowingAntiHfp() -> [String: Any] {
    let session = AVAudioSession.sharedInstance()
    do {
      // Omit .allowBluetooth to prevent iOS from renegotiating 8kHz mono HFP.
      try session.setCategory(
        .playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker]
      )
      if let mic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
        try session.setPreferredInput(mic)
      }
      try session.setActive(true)
    } catch {}
    return routeSnapshot(mode: "shadowingAntiHfp")
  }

  private func ensureMicrophonePermission(result: @escaping FlutterResult) {
    let session = AVAudioSession.sharedInstance()
    switch session.recordPermission {
    case .granted: result(true)
    case .denied: result(false)
    case .undetermined:
      session.requestRecordPermission { granted in
        DispatchQueue.main.async { result(granted) }
      }
    @unknown default: result(false)
    }
  }

  private func listDevices() -> [[String: Any]] {
    let session = AVAudioSession.sharedInstance()
    var list: [[String: Any]] = []
    for port in session.availableInputs ?? [] {
      let isBt = port.portType == .bluetoothHFP
      list.append([
        "id": port.uid, "name": port.portName, "isInput": true,
        "isBluetooth": isBt, "isHandsFree": isBt,
        "isBuiltIn": port.portType == .builtInMic,
        "isDefault": port.portType == .builtInMic,
      ])
    }
    for out in session.currentRoute.outputs {
      let isBt = out.portType == .bluetoothA2DP || out.portType == .bluetoothLE ||
        out.portType == .bluetoothHFP
      list.append([
        "id": out.uid, "name": out.portName, "isInput": false,
        "isBluetooth": isBt, "isHandsFree": out.portType == .bluetoothHFP,
        "isBuiltIn": out.portType == .builtInSpeaker || out.portType == .builtInReceiver,
        "isDefault": true,
      ])
    }
    return list
  }

  private func routeSnapshot(mode: String) -> [String: Any] {
    let route = AVAudioSession.sharedInstance().currentRoute
    let inputPort = route.inputs.first
    let outputPort = route.outputs.first
    let isHfp = inputPort?.portType == .bluetoothHFP
    let isBtOut = outputPort.map {
      $0.portType == .bluetoothA2DP || $0.portType == .bluetoothLE || $0.portType == .bluetoothHFP
    } ?? false
    return [
      "mode": isHfp ? "handsFreeCall" : mode, "isHfpProtected": !isHfp,
      "isBluetoothOutput": isBtOut,
      "inputDeviceId": inputPort?.uid ?? "builtin_mic",
      "inputDeviceName": inputPort?.portName ?? "Built-in Microphone",
      "outputDeviceId": outputPort?.uid ?? "default_out",
      "outputDeviceName": outputPort?.portName ?? "System Output",
      "hasHfpWarning": isHfp,
    ]
  }
}
