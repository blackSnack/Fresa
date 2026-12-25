import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter/services.dart';

/// Native `MethodChannel('app.echospeak/tts')` bridge driving Windows SAPI5 COM
/// (`NativeTtsPlugin`) and iOS `AVSpeechSynthesizer` (`AudioSessionPlugin`).
///
/// Follows the system default output device boundary; never participates in
/// Windows playback output device switching.
final class PlatformPronunciationSpeaker implements PronunciationSpeaker {
  PlatformPronunciationSpeaker({
    MethodChannel? channel,
    PronunciationSpeaker? fallback,
    bool? isSupportedPlatformOverride,
    this.onBeforeSpeak,
    this.onAfterStop,
  })  : _channel = channel ?? const MethodChannel('app.echospeak/tts'),
        _fallback = fallback ?? FakePronunciationSpeaker(),
        _supportsNative =
            isSupportedPlatformOverride ?? (Platform.isWindows || Platform.isIOS);

  final MethodChannel _channel;
  final PronunciationSpeaker _fallback;
  final bool _supportsNative;
  final Future<Result<void, EchoError>> Function()? onBeforeSpeak;
  final void Function()? onAfterStop;

  @override
  Future<Result<void, EchoError>> speak(
    String text, {
    required PronunciationAccent accent,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const Ok<void, EchoError>(null);
    }
    final before = onBeforeSpeak;
    if (before != null) {
      final focusRes = await before();
      if (focusRes.isErr) {
        return focusRes;
      }
    }
    if (!_supportsNative) {
      return _fallback.speak(trimmed, accent: accent);
    }
    try {
      await _channel.invokeMethod<void>(
        'speak',
        <String, Object?>{
          'text': trimmed,
          'localeTag': accent.localeTag,
        },
      );
      return const Ok<void, EchoError>(null);
    } on MissingPluginException {
      return _fallback.speak(trimmed, accent: accent);
    } on PlatformException catch (e) {
      final localized = switch (e.code) {
        'TTS_INIT_FAILED' => '无法初始化系统语音合成引擎',
        'TTS_SPEAK_FAILED' => '系统语音朗读调用失败',
        _ => e.message ?? '系统发音调用失败',
      };
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: localized,
          cause: e,
        ),
      );
    }
  }

  @override
  Future<void> stop() async {
    onAfterStop?.call();
    if (!_supportsNative) {
      await _fallback.stop();
      return;
    }
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      await _fallback.stop();
    } on PlatformException {
      // Safe no-op during teardown.
    }
  }
}
