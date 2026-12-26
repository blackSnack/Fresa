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

  test('#131 PlatformAudioExtractionAdapter aborts immediately on CancelToken, sends cancelExtraction, and releases bookmark',
      () async {
    const channel = MethodChannel('app.echospeak/media_extractor_cancel_test');
    final extractCompleter = Completer<Map<String, Object?>?>();
    final calls = <MethodCall>[];
    var bookmarkReleased = 0;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      if (call.method == 'extractClipToM4a') {
        return extractCompleter.future;
      }
      return Future<Object?>.value(null);
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (!extractCompleter.isCompleted) extractCompleter.complete(null);
    });

    final adapter = PlatformAudioExtractionAdapter(
      channel: channel,
      supportsNative: true,
      channelTimeout: const Duration(seconds: 30),
      bookmarkResolver: (uri) async => Ok((
        resolvedPath: uri,
        release: () async {
          bookmarkReleased++;
        },
      )),
    );

    final token = CancelToken();
    final future = adapter.extractClip(
      AudioExtractionRequest(
        source: MediaSourceHandle(
          uri: 'local-bookmark://TOK_131',
          scheme: MediaSourceScheme.local,
        ),
        startMs: 0,
        endMs: 3000,
      ),
      cancelToken: token,
    );

    await Future<void>.delayed(const Duration(milliseconds: 20));
    token.cancel('user_cancelled');

    final res = await future.timeout(const Duration(seconds: 2));
    expect(res.isErr, isTrue);
    expect(res.errorOrNull!.code, EchoErrorCode.cancelled);
    expect(bookmarkReleased, 1);

    final extractArgs =
        calls.firstWhere((c) => c.method == 'extractClipToM4a').arguments
            as Map<Object?, Object?>;
    final extractionId = extractArgs['extractionId'] as String?;
    expect(extractionId, isNotNull);
    expect(extractionId, isNotEmpty);

    final cancelCall = calls.firstWhere((c) => c.method == 'cancelExtraction');
    expect(
      (cancelCall.arguments as Map<Object?, Object?>)['extractionId'],
      extractionId,
    );
  });
}
