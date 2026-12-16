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
    if let audioRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "AudioSessionPlugin") {
      AudioSessionPlugin.register(with: audioRegistrar)
    }
    if let recorderRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "ShadowRecorderPlugin") {
      ShadowRecorderPlugin.register(with: recorderRegistrar)
    }
    if let extractorRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "MediaExtractorPlugin") {
      MediaExtractorPlugin.register(with: extractorRegistrar)
    }
  }
}
