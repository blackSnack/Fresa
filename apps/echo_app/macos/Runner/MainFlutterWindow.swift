import Cocoa
import CoreVideo
import FlutterMacOS
import OpenGL.GL
import OpenGL.GL3

private enum MacosVideoGlProbe {
  /// Mirrors `media_kit_video 2.0.1` `OpenGLHelpers` (`createPixelFormat` +
  /// `createContext` + `createTextureCache`) without force-unwrapping or
  /// `exit(1)`. Releases CGL handles unconditionally via LIFO `defer`.
  static func supportsMediaKitTextureHW() -> Bool {
    let attributes: [CGLPixelFormatAttribute] = [
      kCGLPFAOpenGLProfile,
      CGLPixelFormatAttribute(kCGLOGLPVersion_3_2_Core.rawValue),
      kCGLPFAAccelerated,
      kCGLPFADoubleBuffer,
      kCGLPFAColorSize, _CGLPixelFormatAttribute(rawValue: 64),
      kCGLPFAColorFloat,
      kCGLPFABackingStore,
      kCGLPFAAllowOfflineRenderers,
      kCGLPFASupportsAutomaticGraphicsSwitching,
      _CGLPixelFormatAttribute(rawValue: 0),
    ]

    var npix: GLint = 0
    var pixelFormat: CGLPixelFormatObj?
    let pfErr = CGLChoosePixelFormat(attributes, &pixelFormat, &npix)
    guard pfErr == kCGLNoError, let pf = pixelFormat, npix > 0 else {
      if let pf = pixelFormat {
        CGLReleasePixelFormat(pf)
      }
      return false
    }
    defer {
      CGLReleasePixelFormat(pf)
    }

    var context: CGLContextObj?
    let ctxErr = CGLCreateContext(pf, nil, &context)
    guard ctxErr == kCGLNoError, let ctx = context else {
      if let ctx = context {
        CGLReleaseContext(ctx)
      }
      return false
    }
    defer {
      CGLReleaseContext(ctx)
    }

    var textureCache: CVOpenGLTextureCache?
    let cvRet = CVOpenGLTextureCacheCreate(
      kCFAllocatorDefault,
      nil,
      ctx,
      pf,
      nil,
      &textureCache
    )
    guard cvRet == kCVReturnSuccess, let cache = textureCache else {
      return false
    }
    CVOpenGLTextureCacheFlush(cache, 0)
    return true
  }
}

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let videoProbeChannel = FlutterMethodChannel(
      name: "app.echospeak/macos_video_probe",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    videoProbeChannel.setMethodCallHandler { call, result in
      guard call.method == "supportsHardwareVideoTexture" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(MacosVideoGlProbe.supportsMediaKitTextureHW())
    }

    super.awakeFromNib()
  }
}
