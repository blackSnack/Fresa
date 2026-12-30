import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Method channel hosted by `MainFlutterWindow.swift` on macOS to probe whether
/// the current GPU supports `media_kit_video`'s `TextureHW` CGL pixel format.
const MethodChannel macosVideoProbeChannel =
    MethodChannel('app.echospeak/macos_video_probe');

/// Resolves whether `media_kit_video` should use hardware OpenGL rendering
/// (`TextureHW`) on the current host.
///
/// - On non-macOS platforms, always returns `true` without calling native code.
/// - On macOS, probes the exact CGL/CoreVideo capability required by
///   `media_kit_video 2.0.1` (`TextureHW`). Any unsupported result, missing
///   plugin, timeout, or exception fails safe to `false` (`TextureSW`) so
///   headless VMs and restricted GPUs never crash with `SIGILL` at startup.
/// - Pure in-memory startup check: no persistent setting, no UI, no env flag.
Future<bool> resolveVideoHardwareAcceleration({
  MethodChannel? channel,
  bool? isMacOSOverride,
  Duration timeout = const Duration(seconds: 2),
}) async {
  if (!(isMacOSOverride ?? Platform.isMacOS)) {
    return true;
  }
  final effectiveChannel = channel ?? macosVideoProbeChannel;
  try {
    final supported = await effectiveChannel
        .invokeMethod<bool>('supportsHardwareVideoTexture')
        .timeout(timeout);
    return supported == true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  } on TimeoutException {
    return false;
  } catch (_) {
    return false;
  }
}
