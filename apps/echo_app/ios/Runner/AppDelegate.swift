import AVFoundation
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
    if let mediaControlRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "DeviceMediaControlPlugin") {
      DeviceMediaControlPlugin.register(with: mediaControlRegistrar)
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
  }
}
