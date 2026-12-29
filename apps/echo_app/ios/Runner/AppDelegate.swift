import AVFoundation
import Foundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    try? AVAudioSession.sharedInstance().setActive(true)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let bookmarkRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "SecurityBookmarkPlugin") {
      SecurityBookmarkPlugin.register(with: bookmarkRegistrar)
    }
    if let photoPickerRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "PhotoPickerPlugin") {
      PhotoPickerPlugin.register(with: photoPickerRegistrar)
    }
    if let audioRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "AudioSessionPlugin") {
      AudioSessionPlugin.register(with: audioRegistrar)
    }
    if let recorderRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "ShadowRecorderPlugin") {
      ShadowRecorderPlugin.register(with: recorderRegistrar)
    }
    if let extractorRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "MediaExtractorPlugin") {
      MediaExtractorPlugin.register(with: extractorRegistrar)
    }
    if let deviceRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "DeviceIdentityChannel") {
      let channel = FlutterMethodChannel(
        name: "app.echospeak/device_identity",
        binaryMessenger: deviceRegistrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "getUserInterfaceIdiom" else {
          result(FlutterMethodNotImplemented)
          return
        }
        switch UIDevice.current.userInterfaceIdiom {
        case .pad:
          result("pad")
        case .mac:
          result("mac")
        default:
          result("phone")
        }
      }
    }
    #if targetEnvironment(simulator)
    if let diagRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "E131DiagAvPlayerProbe") {
      let diagChannel = FlutterMethodChannel(
        name: "app.echospeak/e131_diag_avplayer",
        binaryMessenger: diagRegistrar.messenger())
      diagChannel.setMethodCallHandler { call, result in
        guard call.method == "probeCasM4a",
              let args = call.arguments as? [String: Any],
              let path = args["path"] as? String,
              !path.isEmpty else {
          result(FlutterError(code: "INVALID_ARGS", message: "Missing path", details: nil))
          return
        }
        Self.runE131AvAudioPlayerProbe(path: path, result: result)
      }
    }
    #endif
  }

  #if targetEnvironment(simulator)
  /// DIAG-ONLY test harness probe (Plan C): plays a real persisted CAS `.m4a`
  /// via native iOS `AVAudioPlayer` and reads back decoded PCM samples via
  /// `AVAudioFile` + `AVAudioPCMBuffer`. NEVER a substitute for `media_kit`
  /// playback PASS.
  private static func runE131AvAudioPlayerProbe(
    path: String,
    result: @escaping FlutterResult
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let url = URL(fileURLWithPath: path)
      do {
        // 1. Decode PCM sample readback via AVAudioFile + AVAudioPCMBuffer.
        let audioFile = try AVAudioFile(forReading: url)
        let format = audioFile.processingFormat
        let sampleRate = format.sampleRate
        let channels = Int(format.channelCount)
        let totalLength = audioFile.length
        let capacity = AVAudioFrameCount(max(0, min(totalLength, Int64(UInt32.max))))
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
          DispatchQueue.main.async {
            result(FlutterError(code: "PCM_BUFFER_ERROR", message: "Failed to allocate AVAudioPCMBuffer", details: nil))
          }
          return
        }
        try audioFile.read(into: pcmBuffer)
        let frameCount = Int(pcmBuffer.frameLength)
        let decodedDurationSec = sampleRate > 0 ? Double(frameCount) / sampleRate : 0.0
        var sumSq: Double = 0.0
        var peakAbs: Double = 0.0
        var nonZeroSamples = 0
        var zeroCrossings = 0
        var sampleReadback: [Double] = []
        if let channelData = pcmBuffer.floatChannelData, frameCount > 0 {
          let ch0 = channelData[0]
          var prev: Double = Double(ch0[0])
          for i in 0..<frameCount {
            let s = Double(ch0[i])
            sumSq += s * s
            let a = abs(s)
            if a > peakAbs { peakAbs = a }
            if a > 1e-6 { nonZeroSamples += 1 }
            if i > 0 && ((prev < 0.0 && s >= 0.0) || (prev >= 0.0 && s < 0.0)) {
              zeroCrossings += 1
            }
            prev = s
          }
          let mid = frameCount / 2
          let count = min(8, frameCount - mid)
          for k in 0..<count {
            let rounded = (Double(ch0[mid + k]) * 100000.0).rounded() / 100000.0
            sampleReadback.append(rounded)
          }
        }
        let rms = frameCount > 0 ? sqrt(sumSq / Double(frameCount)) : 0.0
        let estFreqHz = decodedDurationSec > 0.0
          ? (Double(zeroCrossings) / 2.0) / decodedDurationSec
          : 0.0

        // 2. Real-time playback via native iOS AVAudioPlayer on the main
        // RunLoop (non-blocking Timer polling) + live metering.
        DispatchQueue.main.async {
          do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
            let routeOutputs = session.currentRoute.outputs.map {
              "\($0.portType.rawValue):\($0.portName)"
            }

            let player = try AVAudioPlayer(contentsOf: url)
            player.isMeteringEnabled = true
            player.volume = 1.0
            let prepared = player.prepareToPlay()
            let durationMs = Int((player.duration * 1000.0).rounded())
            let startTimeMs = Int((player.currentTime * 1000.0).rounded())
            let started = player.play()

            var timelineMs: [Int] = [startTimeMs]
            var wasPlaying = player.isPlaying
            var maxAvgDb: Double = -160.0
            var maxPeakDb: Double = -160.0
            var ticks = 0

            Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
              ticks += 1
              player.updateMeters()
              let curMs = Int((player.currentTime * 1000.0).rounded())
              let avgDb = Double(player.averagePower(forChannel: 0))
              let peakDb = Double(player.peakPower(forChannel: 0))
              if player.isPlaying { wasPlaying = true }
              if avgDb > maxAvgDb { maxAvgDb = avgDb }
              if peakDb > maxPeakDb { maxPeakDb = peakDb }
              timelineMs.append(curMs)

              if (ticks >= 8 && curMs >= 800) || ticks >= 15 {
                timer.invalidate()
                let endTimeMs = Int((player.currentTime * 1000.0).rounded())
                player.stop()
                let payload: [String: Any] = [
                  "prepared": prepared,
                  "started": started,
                  "wasPlaying": wasPlaying,
                  "durationMs": durationMs,
                  "startTimeMs": startTimeMs,
                  "endTimeMs": endTimeMs,
                  "maxAvgDb": (maxAvgDb * 100.0).rounded() / 100.0,
                  "maxPeakDb": (maxPeakDb * 100.0).rounded() / 100.0,
                  "timelineMs": timelineMs,
                  "routeOutputs": routeOutputs,
                  "sampleRate": sampleRate,
                  "channels": channels,
                  "frameCount": frameCount,
                  "decodedDurationMs": Int((decodedDurationSec * 1000.0).rounded()),
                  "rms": (rms * 100000.0).rounded() / 100000.0,
                  "peakAbs": (peakAbs * 100000.0).rounded() / 100000.0,
                  "nonZeroSamples": nonZeroSamples,
                  "estFreqHz": (estFreqHz * 10.0).rounded() / 10.0,
                  "sampleReadback": sampleReadback,
                ]
                result(payload)
              }
            }
          } catch {
            result(FlutterError(
              code: "AV_PROBE_ERROR",
              message: error.localizedDescription,
              details: nil
            ))
          }
        }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(
            code: "AV_PROBE_ERROR",
            message: error.localizedDescription,
            details: nil
          ))
        }
      }
    }
  }
  #endif
}
