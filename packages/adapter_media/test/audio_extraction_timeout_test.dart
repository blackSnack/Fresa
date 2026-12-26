import 'dart:async';

import 'package:adapter_media/adapter_media.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('#131 PlatformAudioExtractionAdapter returns explicit timeout error when native channel hangs',
      () async {
    const channel = MethodChannel('app.echospeak/media_extractor_timeout_test');
    final completer = Completer<Map<String, Object?>?>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) => completer.future);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (!completer.isCompleted) completer.complete(null);
    });

    final adapter = PlatformAudioExtractionAdapter(
      channel: channel,
      supportsNative: true,
      channelTimeout: const Duration(milliseconds: 60),
    );

    final res = await adapter.extractClip(
      AudioExtractionRequest(
        source: MediaSourceHandle(
          uri: 'https://example.com/clip.mp4',
          scheme: MediaSourceScheme.stream,
        ),
        startMs: 0,
        endMs: 3000,
      ),
    );

    expect(res.isErr, isTrue);
    expect(res.errorOrNull!.message, contains('超时'));
  });
}
