import 'dart:async';
import 'dart:io';

import 'package:adapter_media/adapter_media.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _validFtypBytes() => <int>[
      0x00, 0x00, 0x00, 0x18,
      0x66, 0x74, 0x79, 0x70,
      0x4D, 0x34, 0x41, 0x20,
      0x00, 0x00, 0x00, 0x00,
      0x4D, 0x34, 0x41, 0x20,
      0x6D, 0x70, 0x34, 0x32,
      ...List<int>.filled(128, 0x42),
    ];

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

  test('#131 PlatformAudioExtractionAdapter aborts immediately on CancelToken, sends cancelExtraction, cleans up late temp output, and releases bookmark',
      () async {
    const channel = MethodChannel('app.echospeak/media_extractor_cancel_test');
    final tempDir =
        await Directory.systemTemp.createTemp('echo_131_cancel_cleanup_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final extractCompleter = Completer<Map<String, Object?>?>();
    final calls = <MethodCall>[];
    String? capturedOutputPath;
    var bookmarkReleased = 0;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      if (call.method == 'extractClipToM4a') {
        final args = call.arguments as Map<Object?, Object?>;
        capturedOutputPath = args['outputPath'] as String?;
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
      tempDirectory: tempDir,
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

    // Simulate native thread writing a late partial file after Dart cancelled.
    expect(capturedOutputPath, isNotNull);
    File(capturedOutputPath!).writeAsBytesSync(_validFtypBytes(), flush: true);
    extractCompleter.complete(<String, Object?>{
      'outputPath': capturedOutputPath,
      'durationMs': 3000,
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));

    // Late-written temp output must be cleaned up with zero orphan files.
    expect(tempDir.listSync(), isEmpty);
  });

  test('#131 PlatformAudioExtractionAdapter refreshes SMB loopback URI and retries once on SOURCE_OPEN_FAILED with forceRebind',
      () async {
    const channel = MethodChannel('app.echospeak/media_extractor_rebind_test');
    final tempDir =
        await Directory.systemTemp.createTemp('echo_131_rebind_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final seenPaths = <String>[];
    final rebindFlags = <bool>[];
    var nativeCallCount = 0;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'extractClipToM4a') {
        nativeCallCount++;
        final args = call.arguments as Map<Object?, Object?>;
        final srcPath = args['sourcePath'] as String;
        final outPath = args['outputPath'] as String;
        seenPaths.add(srcPath);
        if (nativeCallCount == 1) {
          throw PlatformException(
            code: 'SOURCE_OPEN_FAILED',
            message: 'Connection refused on stale loopback port',
          );
        }
        File(outPath).writeAsBytesSync(_validFtypBytes(), flush: true);
        return <String, Object?>{
          'outputPath': outPath,
          'durationMs': 2401,
          'peakLimited': false,
        };
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final adapter = PlatformAudioExtractionAdapter(
      channel: channel,
      tempDirectory: tempDir,
      supportsNative: true,
      loopbackUriRefresher: (uri, {bool forceRebind = false}) async {
        rebindFlags.add(forceRebind);
        if (!forceRebind) {
          return 'http://127.0.0.1:41002/tok_v2/1/shameless.mkv';
        }
        return 'http://127.0.0.1:41003/tok_v3/1/shameless.mkv';
      },
    );

    final res = await adapter.extractClip(
      AudioExtractionRequest(
        source: MediaSourceHandle(
          uri: 'http://127.0.0.1:41001/tok_v1/1/shameless.mkv',
          scheme: MediaSourceScheme.smb,
        ),
        startMs: 1864381,
        endMs: 1866782,
      ),
    );

    expect(res.isOk, isTrue);
    expect(rebindFlags, <bool>[false, true]);
    expect(seenPaths, <String>[
      'http://127.0.0.1:41002/tok_v2/1/shameless.mkv',
      'http://127.0.0.1:41003/tok_v3/1/shameless.mkv',
    ]);
    expect(res.valueOrNull!.durationMs, 2401);
    expect(tempDir.listSync(), isEmpty);
  });

  test('#131 PlatformAudioExtractionAdapter classifies expired loopback URI and remote READ_TIMEOUT as networkError',
      () async {
    const channel = MethodChannel('app.echospeak/media_extractor_err_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'extractClipToM4a') {
        throw PlatformException(
          code: 'READ_TIMEOUT',
          message: 'Remote read stalled',
        );
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final expiredAdapter = PlatformAudioExtractionAdapter(
      channel: channel,
      supportsNative: true,
      loopbackUriRefresher: (_, {bool forceRebind = false}) async => null,
    );
    final expiredRes = await expiredAdapter.extractClip(
      AudioExtractionRequest(
        source: MediaSourceHandle(
          uri: 'http://127.0.0.1:41001/deadbeef00112233445566778899aabb/1/ep.mkv',
          scheme: MediaSourceScheme.smb,
        ),
        startMs: 1864381,
        endMs: 1866782,
      ),
    );
    expect(expiredRes.isErr, isTrue);
    expect(expiredRes.errorOrNull!.code, EchoErrorCode.networkError);
    expect(expiredRes.errorOrNull!.message, contains('SMB 串流代理已失效'));

    final remoteAdapter = PlatformAudioExtractionAdapter(
      channel: channel,
      supportsNative: true,
    );
    final timeoutRes = await remoteAdapter.extractClip(
      AudioExtractionRequest(
        source: MediaSourceHandle(
          uri: 'https://dav.example.com/shameless.mkv',
          scheme: MediaSourceScheme.webdav,
        ),
        startMs: 1864381,
        endMs: 1866782,
      ),
    );
    expect(timeoutRes.isErr, isTrue);
    expect(timeoutRes.errorOrNull!.code, EchoErrorCode.networkError);
    expect(timeoutRes.errorOrNull!.message, contains('超时'));
  });
}
