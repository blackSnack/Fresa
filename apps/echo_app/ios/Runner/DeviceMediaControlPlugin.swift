import AVFoundation
import Flutter
import MediaPlayer
import UIKit

/// Native iOS/iPadOS system volume and screen brightness control plugin for
/// fullscreen player gestures (ADR-0013 / #366).
final class DeviceMediaControlPlugin: NSObject, FlutterPlugin {
  private static let channelName = "app.echospeak/device_media_control"
  private var hiddenVolumeView: MPVolumeView?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = DeviceMediaControlPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getVolume":
      let vol = Double(AVAudioSession.sharedInstance().outputVolume)
      result(min(max(vol, 0.0), 1.0))

    case "setVolume":
      guard let args = call.arguments as? [String: Any],
            let raw = args["volume"] as? NSNumber else {
        result(FlutterError(code: "INVALID_INPUT", message: "Missing volume", details: nil))
        return
      }
      let clamped = min(max(raw.floatValue, 0.0), 1.0)
      DispatchQueue.main.async {
        self.applySystemVolume(clamped)
        result(Double(clamped))
      }

    case "getBrightness":
      DispatchQueue.main.async {
        let screen = self.activeScreen()
        let clamped = min(max(Double(screen.brightness), 0.1), 1.0)
        result(clamped)
      }

    case "setBrightness":
      guard let args = call.arguments as? [String: Any],
            let raw = args["brightness"] as? NSNumber else {
        result(FlutterError(code: "INVALID_INPUT", message: "Missing brightness", details: nil))
        return
      }
      let clamped = min(max(CGFloat(raw.doubleValue), 0.1), 1.0)
      DispatchQueue.main.async {
        let screen = self.activeScreen()
        screen.brightness = clamped
        result(Double(clamped))
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func activeScreen() -> UIScreen {
    for scene in UIApplication.shared.connectedScenes {
      if let windowScene = scene as? UIWindowScene,
         windowScene.activationState == .foregroundActive {
        return windowScene.screen
      }
    }
    return UIScreen.main
  }

  private func ensureVolumeView() -> MPVolumeView {
    if let existing = hiddenVolumeView {
      return existing
    }
    let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
    view.alpha = 0.01
    if let window = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .flatMap({ $0.windows })
      .first(where: { $0.isKeyWindow }) {
      window.addSubview(view)
    }
    hiddenVolumeView = view
    return view
  }

  private func applySystemVolume(_ value: Float) {
    let view = ensureVolumeView()
    if let slider = view.subviews.first(where: { $0 is UISlider }) as? UISlider {
      slider.setValue(value, animated: false)
      slider.sendActions(for: .touchUpInside)
    }
  }
}
