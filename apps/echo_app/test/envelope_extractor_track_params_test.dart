import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.echospeak/media_extractor');
  late Directory tempDir;
  late File fakeMedia;
  final recordedCalls = <MethodCall>[];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_env_track_test_');
    fakeMedia = File('${tempDir.path}${Platform.pathSeparator}sample.mkv');
    await fakeMedia.writeAsBytes(const <int>[0, 1, 2, 3]);
    recordedCalls.clear();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('rejects out-of-range delayMs and gainDb before invoking native channel',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call);
      return null;
    });

    final extractor = PlatformAudioEnvelopeExtractor(
      channel: channel,
      cacheDirectory: tempDir,
    );

    final badDelay = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
      delayMs: AudioTrackConfig.maxDelayMs + 50,
    );
    expect(badDelay.isErr, isTrue);
    expect(badDelay.errorOrNull?.code, EchoErrorCode.invalidInput);

    final badGain = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
      gainDb: AudioTrackConfig.minGainDb - 1,
    );
    expect(badGain.isErr, isTrue);
    expect(badGain.errorOrNull?.code, EchoErrorCode.invalidInput);

    final badTrackId = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
      audioTrackId: 'bad;track id',
    );
    expect(badTrackId.isErr, isTrue);
    expect(badTrackId.errorOrNull?.code, EchoErrorCode.invalidInput);

    expect(recordedCalls, isEmpty);
  });

  test(
      'forwards audioTrackId, delayMs, gainDb, and preventClipping to extractPcm16ToFile and does not fall back to default track on native failure',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call);
      if (call.method == 'extractPcm16ToFile') {
        throw PlatformException(
          code: 'NO_AUDIO_STREAM',
          message: 'requested track missing',
        );
      }
      return <String, Object?>{
        'frameMs': 100,
        'levels': Uint8List.fromList(<int>[10, 20, 30]),
      };
    });

    final extractor = PlatformAudioEnvelopeExtractor(
      channel: channel,
      cacheDirectory: tempDir,
    );

    final res = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
      audioTrackId: '2',
      delayMs: 500,
      gainDb: 3,
    );

    expect(res.isErr, isTrue);
    expect(recordedCalls, hasLength(1));
    final call = recordedCalls.single;
    expect(call.method, 'extractPcm16ToFile');
    final args = (call.arguments as Map).cast<String, Object?>();
    expect(args['audioTrackId'], '2');
    expect(args['delayMs'], 500);
    expect(args['gainDb'], 3);
    expect(args['preventClipping'], isTrue);
  });

  test('cache key isolates distinct audioTrackId and delayMs combinations', () {
    final keyDefault = PlatformAudioEnvelopeExtractor.buildCacheKeyForTest(
      fakeMedia.path,
      frameMs: 100,
    );
    final keyTrack2 = PlatformAudioEnvelopeExtractor.buildCacheKeyForTest(
      fakeMedia.path,
      frameMs: 100,
      audioTrackId: '2',
    );
    final keyTrack2Delayed =
        PlatformAudioEnvelopeExtractor.buildCacheKeyForTest(
      fakeMedia.path,
      frameMs: 100,
      audioTrackId: '2',
      delayMs: 500,
    );
    final keyTrack2Gained = PlatformAudioEnvelopeExtractor.buildCacheKeyForTest(
      fakeMedia.path,
      frameMs: 100,
      audioTrackId: '2',
      delayMs: 500,
      gainDb: 4,
    );

    expect(
      <String>{keyDefault, keyTrack2, keyTrack2Delayed, keyTrack2Gained}.length,
      4,
    );
  });

  test(
      'default track params return explicit Err on extractPcm16ToFile failure and never invoke extractAudioEnvelope (#153)',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call);
      if (call.method == 'extractPcm16ToFile') {
        throw PlatformException(
          code: 'DECODE_TYPE_FAILED',
          message: 'codec unsupported',
        );
      }
      return <String, Object?>{
        'frameMs': 100,
        'levels': Uint8List.fromList(<int>[10, 20, 30]),
      };
    });

    final extractor = PlatformAudioEnvelopeExtractor(
      channel: channel,
      cacheDirectory: tempDir,
    );

    final res = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
    );

    expect(res.isErr, isTrue);
    expect(
      recordedCalls.where((c) => c.method == 'extractAudioEnvelope'),
      isEmpty,
    );
    expect(recordedCalls.map((c) => c.method), <String>['extractPcm16ToFile']);
  });

  test(
      'default track params return explicit Err when Silero VAD fails on fake PCM and never invoke extractAudioEnvelope (#153)',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call);
      if (call.method == 'extractPcm16ToFile') {
        final args = (call.arguments as Map).cast<String, Object?>();
        final outPath = args['outputPath']! as String;
        final fakePcm = List<int>.filled(64, 7);
        await File(outPath).writeAsBytes(fakePcm, flush: true);
        return <String, Object?>{'byteLength': fakePcm.length};
      }
      return <String, Object?>{
        'frameMs': 100,
        'levels': Uint8List.fromList(<int>[10, 20, 30]),
      };
    });

    final extractor = PlatformAudioEnvelopeExtractor(
      channel: channel,
      cacheDirectory: tempDir,
    );

    final res = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
    );

    expect(res.isErr, isTrue);
    expect(res.errorOrNull?.message, contains('Silero VAD'));
    expect(
      recordedCalls.where((c) => c.method == 'extractAudioEnvelope'),
      isEmpty,
    );
    expect(recordedCalls.map((c) => c.method), <String>['extractPcm16ToFile']);
  });

  test(
      'distinguishes remote SMB/HTTP open & read failures from genuine NO_AUDIO_STREAM (#263)',
      () async {
    const httpSmbUri = 'http://127.0.0.1:45678/token/1/Shameless.S01E01.mkv';

    for (final tc in <({
      String nativeCode,
      EchoErrorCode expectedCode,
      String expectedSnippet,
    })>[
      (
        nativeCode: 'SOURCE_OPEN_FAILED',
        expectedCode: EchoErrorCode.networkError,
        expectedSnippet: '无法读取远程/SMB 媒体源',
      ),
      (
        nativeCode: 'READ_FAILED',
        expectedCode: EchoErrorCode.networkError,
        expectedSnippet: '读取远程/SMB 音轨中途中断',
      ),
      (
        nativeCode: 'NO_AUDIO_STREAM',
        expectedCode: EchoErrorCode.notFound,
        expectedSnippet: '原视频文件中未检测到可用音轨',
      ),
      (
        nativeCode: 'DECODE_TYPE_FAILED',
        expectedCode: EchoErrorCode.unknown,
        expectedSnippet: '暂不支持原生解码自动对齐',
      ),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        if (call.method == 'extractPcm16ToFile') {
          throw PlatformException(code: tc.nativeCode, message: 'native detail');
        }
        return null;
      });
      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
      );
      final res = await extractor.extractSpeechEnvelope(
        sourceUri: httpSmbUri,
        audioTrackId: '1',
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, tc.expectedCode);
      expect(res.errorOrNull!.message, contains(tc.expectedSnippet));
    }
  });

  test(
      'passes extractionId and forwards cancelExtraction to native channel on CancelToken (#263/#230)',
      () async {
    final cancelToken = CancelToken();
    String? sentExtractionId;
    String? cancelledExtractionId;
    final nativeCompleter = Completer<Map<String, Object?>?>();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call);
      final args = (call.arguments as Map).cast<String, Object?>();
      if (call.method == 'extractPcm16ToFile') {
        sentExtractionId = args['extractionId'] as String?;
        return nativeCompleter.future;
      }
      if (call.method == 'cancelExtraction') {
        cancelledExtractionId = args['extractionId'] as String?;
        if (!nativeCompleter.isCompleted) {
          nativeCompleter.completeError(
            PlatformException(code: 'CANCELLED', message: 'cancelled'),
          );
        }
        return null;
      }
      return null;
    });

    final extractor = PlatformAudioEnvelopeExtractor(
      channel: channel,
      cacheDirectory: tempDir,
    );
    final future = extractor.extractSpeechEnvelope(
      sourceUri: 'http://127.0.0.1:45678/tok/1/Shameless.S01E01.mkv',
      audioTrackId: '1',
      cancelToken: cancelToken,
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    cancelToken.cancel('user tapped cancel');

    final res = await future;
    expect(res.isErr, isTrue);
    expect(res.errorOrNull!.code, EchoErrorCode.cancelled);
    expect(sentExtractionId, isNotNull);
    expect(cancelledExtractionId, equals(sentExtractionId));
  });

  test(
      'cache key embeds explicit algorithm version so legacy unversioned cache misses, new vad512 cache is written and reused on subsequent calls (#278/#279)',
      () async {
    // Compute the exact legacy unversioned FNV-1a key produced before vad512.
    String computeLegacyUnversionedKey(File file, int frameMs) {
      final stat = file.statSync();
      final sig =
          '${file.path}|${stat.size}|${stat.modified.millisecondsSinceEpoch}|'
          '$frameMs|default|0|0';
      var h = 0xcbf29ce484222325;
      for (final b in utf8.encode(sig)) {
        h ^= b;
        h = (h * 0x100000001b3) & 0x7fffffffffffffff;
      }
      return h.toRadixString(16).padLeft(16, '0');
    }

    final legacyKey = computeLegacyUnversionedKey(fakeMedia, 100);
    final versionedKey = PlatformAudioEnvelopeExtractor.buildCacheKeyForTest(
      fakeMedia.path,
      frameMs: 100,
    );
    final otherVersionKey = PlatformAudioEnvelopeExtractor.buildCacheKeyForTest(
      fakeMedia.path,
      frameMs: 100,
      algoVersion: 'vad_next',
    );
    expect(PlatformAudioEnvelopeExtractor.kCacheAlgoVersion, 'vad512_pts1');
    expect(versionedKey, isNot(equals(legacyKey)));
    expect(versionedKey, isNot(equals(otherVersionKey)));

    // Seed a corrupted legacy unversioned cache file that must NOT be hit.
    final legacyCacheFile = File(
      '${tempDir.path}${Platform.pathSeparator}vad_$legacyKey.json',
    );
    await legacyCacheFile.writeAsString(
      jsonEncode(<String, Object?>{
        'durationMs': 60000,
        'spans': const <Map<String, int>>[
          <String, int>{'startMs': 100, 'endMs': 200},
        ],
      }),
      flush: true,
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call);
      if (call.method == 'extractPcm16ToFile') {
        final args = (call.arguments as Map).cast<String, Object?>();
        final outPath = args['outputPath']! as String;
        final fakePcm = List<int>.filled(64, 1);
        await File(outPath).writeAsBytes(fakePcm, flush: true);
        return <String, Object?>{'byteLength': fakePcm.length};
      }
      return null;
    });

    var vadRuns = 0;
    const freshSpans = <AudioSpeechSpan>[
      AudioSpeechSpan(startMs: 2200, endMs: 4600),
      AudioSpeechSpan(startMs: 11400, endMs: 14800),
    ];
    final extractor = PlatformAudioEnvelopeExtractor(
      channel: channel,
      cacheDirectory: tempDir,
      vadRunner: ({
        required String pcmPath,
        required int frameMs,
        CancelToken? cancelToken,
      }) async {
        vadRuns++;
        return AudioSpeechEnvelope.fromSpeechSpans(
          freshSpans,
          durationMs: 60000,
          frameMs: frameMs,
          isNeuralVad: true,
        );
      },
    );

    // 1. First call MUST miss the legacy unversioned cache, run extraction +
    //    VAD, and persist the new versioned cache file.
    final firstRes = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
      frameMs: 100,
    );
    expect(firstRes.isOk, isTrue);
    expect(recordedCalls.map((c) => c.method), <String>['extractPcm16ToFile']);
    expect(vadRuns, 1);
    expect(firstRes.valueOrNull!.speechSpans, hasLength(2));
    expect(firstRes.valueOrNull!.speechSpans.first.startMs, 2200);

    final newCacheFile = File(
      '${tempDir.path}${Platform.pathSeparator}vad_$versionedKey.json',
    );
    expect(newCacheFile.existsSync(), isTrue);
    final savedJson =
        jsonDecode(await newCacheFile.readAsString()) as Map<String, dynamic>;
    expect(
      savedJson['algoVersion'],
      PlatformAudioEnvelopeExtractor.kCacheAlgoVersion,
    );

    // 2. Second call MUST hit & reuse the new versioned cache without invoking
    //    native extraction or Silero VAD again.
    recordedCalls.clear();
    final progressMessages = <String>[];
    final secondRes = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
      frameMs: 100,
      onProgress: (p) => progressMessages.add(p.message),
    );
    expect(secondRes.isOk, isTrue);
    expect(recordedCalls, isEmpty);
    expect(vadRuns, 1);
    expect(progressMessages, contains('已命中人声缓存，正在对齐…'));
    expect(secondRes.valueOrNull!.speechSpans, hasLength(2));
    expect(secondRes.valueOrNull!.speechSpans.first.startMs, 2200);

    // 3. Even if a stale payload without matching algoVersion occupies the
    //    cache file path, _loadCachedEnvelope rejects it and recomputes.
    await newCacheFile.writeAsString(
      jsonEncode(<String, Object?>{
        'durationMs': 60000,
        'spans': const <Map<String, int>>[
          <String, int>{'startMs': 100, 'endMs': 200},
        ],
      }),
      flush: true,
    );
    final thirdRes = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
      frameMs: 100,
    );
    expect(thirdRes.isOk, isTrue);
    expect(recordedCalls.map((c) => c.method), <String>['extractPcm16ToFile']);
    expect(vadRuns, 2);
    expect(thirdRes.valueOrNull!.speechSpans.first.startMs, 2200);
  });

  test(
    'refreshes stale loopback SMB URI before native decode and retries once with forceRebind on SOURCE_OPEN_FAILED (#128/#263)',
    () async {
      const deadUri = 'http://127.0.0.1:57770/oldtok/4/Shameless.S01E01.mkv';
      const firstLiveUri = 'http://127.0.0.1:57856/tok2/4/Shameless.S01E01.mkv';
      const reboundUri = 'http://127.0.0.1:57999/tok3/4/Shameless.S01E01.mkv';
      final seenNativePaths = <String>[];
      final refreshForceFlags = <bool>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        if (call.method == 'extractPcm16ToFile') {
          final args = (call.arguments as Map).cast<String, Object?>();
          final src = args['sourcePath']! as String;
          seenNativePaths.add(src);
          if (src == firstLiveUri) {
            throw PlatformException(
              code: 'SOURCE_OPEN_FAILED',
              message: 'Connection refused',
            );
          }
          final outPath = args['outputPath']! as String;
          final fakePcm = List<int>.filled(64, 3);
          await File(outPath).writeAsBytes(fakePcm, flush: true);
          return <String, Object?>{'byteLength': fakePcm.length};
        }
        return null;
      });

      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        loopbackUriRefresher: (uri, {bool forceRebind = false}) async {
          refreshForceFlags.add(forceRebind);
          return forceRebind ? reboundUri : firstLiveUri;
        },
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async =>
            AudioSpeechEnvelope.fromSpeechSpans(
          const <AudioSpeechSpan>[
            AudioSpeechSpan(startMs: 1200, endMs: 3600),
          ],
          durationMs: 30000,
          frameMs: frameMs,
          isNeuralVad: true,
        ),
      );

      final res = await extractor.extractSpeechEnvelope(
        sourceUri: deadUri,
        audioTrackId: '1',
      );
      expect(res.isOk, isTrue);
      expect(refreshForceFlags, <bool>[false, true]);
      expect(seenNativePaths, <String>[firstLiveUri, reboundUri]);
      expect(res.valueOrNull!.speechSpans.single.startMs, 1200);
    },
  );

  test(
    'fails fast with truthful error when loopback SMB proxy URI is expired/unregistered (#128/#263)',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return null;
      });

      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        loopbackUriRefresher: (_, {bool forceRebind = false}) async => null,
      );

      final res = await extractor.extractSpeechEnvelope(
        sourceUri: 'http://127.0.0.1:57770/deadtoken/4/Shameless.S01E01.mkv',
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.networkError);
      expect(res.errorOrNull!.message, contains('SMB 串流代理已失效'));
      expect(recordedCalls, isEmpty);
    },
  );

  test(
    'converts loopback proxy refresh/rebind exceptions into Err(networkError) without throwing across package boundary (#128/#263)',
    () async {
      const deadUri = 'http://127.0.0.1:57770/oldtok/4/Shameless.S01E01.mkv';
      const firstLiveUri = 'http://127.0.0.1:57856/tok2/4/Shameless.S01E01.mkv';

      // 1. Initial refresh throws SocketException (e.g. HttpServer.bind fails).
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return null;
      });
      final failOnInitial = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        loopbackUriRefresher: (_, {bool forceRebind = false}) async {
          throw const SocketException('bind failed');
        },
      );
      final initialErr = await failOnInitial.extractSpeechEnvelope(
        sourceUri: deadUri,
      );
      expect(initialErr.isErr, isTrue);
      expect(initialErr.errorOrNull!.code, EchoErrorCode.networkError);
      expect(initialErr.errorOrNull!.message, contains('SMB 串流代理重建失败'));
      expect(recordedCalls, isEmpty);

      // 2. Forced rebind during retry throws SocketException.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        if (call.method == 'extractPcm16ToFile') {
          throw PlatformException(
            code: 'SOURCE_OPEN_FAILED',
            message: 'Connection refused',
          );
        }
        return null;
      });
      final failOnRetryRebind = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        loopbackUriRefresher: (uri, {bool forceRebind = false}) async {
          if (forceRebind) {
            throw const SocketException('forced rebind failed');
          }
          return firstLiveUri;
        },
      );
      final retryErr = await failOnRetryRebind.extractSpeechEnvelope(
        sourceUri: deadUri,
      );
      expect(retryErr.isErr, isTrue);
      expect(retryErr.errorOrNull!.code, EchoErrorCode.networkError);
      expect(retryErr.errorOrNull!.message, contains('SMB 串流代理重建失败'));
      expect(recordedCalls.map((c) => c.method), <String>['extractPcm16ToFile']);
    },
  );

  test(
    'maps native OPEN_TIMEOUT, READ_TIMEOUT, and AUDIO_OUTPUT_UNAVAILABLE cleanly and bounds hung native calls (#263)',
    () async {
      const smbUri = 'http://127.0.0.1:57856/tok/4/Shameless.S01E01.mkv';
      for (final tc in <({
        String code,
        EchoErrorCode expectedCode,
        String snippet,
      })>[
        (
          code: 'OPEN_TIMEOUT',
          expectedCode: EchoErrorCode.networkError,
          snippet: '连接远程/SMB 媒体源超时',
        ),
        (
          code: 'READ_TIMEOUT',
          expectedCode: EchoErrorCode.networkError,
          snippet: '提取远程/SMB 音轨长时间无进展',
        ),
        (
          code: 'AUDIO_OUTPUT_UNAVAILABLE',
          expectedCode: EchoErrorCode.unknown,
          snippet: '系统音频解码输出组件不可用',
        ),
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'extractPcm16ToFile') {
            throw PlatformException(code: tc.code, message: 'native');
          }
          return null;
        });
        final extractor = PlatformAudioEnvelopeExtractor(
          channel: channel,
          cacheDirectory: tempDir,
        );
        final res = await extractor.extractSpeechEnvelope(sourceUri: smbUri);
        expect(res.isErr, isTrue);
        expect(res.errorOrNull!.code, tc.expectedCode);
        expect(res.errorOrNull!.message, contains(tc.snippet));
      }

      // Hung native call ignoring cancelExtraction must still terminate via
      // cancelGraceTimeout on cancel AND nativeCallTimeout on stall.
      var cancelCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          return Completer<Map<String, Object?>?>().future;
        }
        if (call.method == 'cancelExtraction') {
          cancelCalls++;
          return null;
        }
        return null;
      });

      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        nativeCallTimeout: const Duration(milliseconds: 120),
        cancelGraceTimeout: const Duration(milliseconds: 80),
      );

      final cancelToken = CancelToken();
      final cancelFuture = extractor.extractSpeechEnvelope(
        sourceUri: smbUri,
        cancelToken: cancelToken,
      );
      await Future<void>.delayed(const Duration(milliseconds: 15));
      cancelToken.cancel('user cancelled');
      final cancelledRes = await cancelFuture;
      expect(cancelledRes.isErr, isTrue);
      expect(cancelledRes.errorOrNull!.code, EchoErrorCode.cancelled);
      expect(cancelCalls, greaterThanOrEqualTo(1));

      final timedOutRes = await extractor.extractSpeechEnvelope(
        sourceUri: smbUri,
      );
      expect(timedOutRes.isErr, isTrue);
      expect(timedOutRes.errorOrNull!.code, EchoErrorCode.networkError);
      expect(timedOutRes.errorOrNull!.message, contains('无进展'));
      expect(cancelCalls, greaterThanOrEqualTo(2));
    },
  );

  test(
    'forwards httpHeaders and caches remote SMB loopback VAD envelope across primary/secondary & proxy rebind while rejecting unregistered URIs (#263)',
    () async {
      var nativeDecodeCalls = 0;
      Map<String, Object?>? lastArgs;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          nativeDecodeCalls++;
          final args = (call.arguments as Map).cast<String, Object?>();
          lastArgs = args;
          final outPath = args['outputPath']! as String;
          await File(outPath).writeAsBytes(List<int>.filled(64, 1), flush: true);
          return <String, Object?>{'byteLength': 64};
        }
        return null;
      });

      var isRegistered = true;
      var activePort = 51001;
      var activeToken = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        loopbackUriRefresher: (rawUri, {bool forceRebind = false}) async {
          if (!isRegistered) return null;
          return 'http://127.0.0.1:$activePort/$activeToken/42/Shameless.S01E01.mkv';
        },
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async =>
            AudioSpeechEnvelope.fromSpeechSpans(
          const <AudioSpeechSpan>[
            AudioSpeechSpan(startMs: 4000, endMs: 7500),
          ],
          durationMs: 90000,
          frameMs: frameMs,
          isNeuralVad: true,
        ),
      );

      // 1. First SMB call decodes & caches.
      final first = await extractor.extractSpeechEnvelope(
        sourceUri: 'http://127.0.0.1:$activePort/$activeToken/42/Shameless.S01E01.mkv',
        httpHeaders: const <String, String>{'Authorization': 'Basic YWJj'},
        audioTrackId: '2',
      );
      expect(first.isOk, isTrue);
      expect(nativeDecodeCalls, 1);
      expect(
        (lastArgs?['httpHeaders'] as Map?)?['Authorization'],
        'Basic YWJj',
      );
      expect(lastArgs?['audioTrackId'], '2');

      // 2. Second call (e.g. secondary subtitle align after proxy rebind) hits session cache.
      activePort = 52002;
      activeToken = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
      final second = await extractor.extractSpeechEnvelope(
        sourceUri: 'http://127.0.0.1:51001/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/42/Shameless.S01E01.mkv',
        httpHeaders: const <String, String>{'Authorization': 'Basic YWJj'},
        audioTrackId: '2',
      );
      expect(second.isOk, isTrue);
      expect(nativeDecodeCalls, 1);

      // 3. Different audioTrackId MUST miss cache and decode the new track.
      final track1 = await extractor.extractSpeechEnvelope(
        sourceUri: 'http://127.0.0.1:$activePort/$activeToken/42/Shameless.S01E01.mkv',
        httpHeaders: const <String, String>{'Authorization': 'Basic YWJj'},
        audioTrackId: '1',
      );
      expect(track1.isOk, isTrue);
      expect(nativeDecodeCalls, 2);

      // 4. Unregistered proxy URI MUST fail fast instead of returning stale cache.
      isRegistered = false;
      final dead = await extractor.extractSpeechEnvelope(
        sourceUri: 'http://127.0.0.1:$activePort/$activeToken/42/Shameless.S01E01.mkv',
        httpHeaders: const <String, String>{'Authorization': 'Basic YWJj'},
        audioTrackId: '2',
      );
      expect(dead.isErr, isTrue);
      expect(dead.errorOrNull!.code, EchoErrorCode.networkError);
    },
  );

  test(
    'sparse multi-window pipeline extracts targeted windows with coarseSeek, emits monotonic real progress, triggers adaptive fallback when primary speech is sparse, and caches result (#263)',
    () async {
      final decodedStarts = <int>[];
      final coarseFlags = <bool>[];
      var callIdx = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          final args = (call.arguments as Map).cast<String, Object?>();
          final outPath = args['outputPath']! as String;
          final startMs = (args['startMs'] as num?)?.toInt() ?? 0;
          final coarse = (args['coarseSeek'] as bool?) ?? false;
          decodedStarts.add(startMs);
          coarseFlags.add(coarse);
          // Write 25s of PCM bytes (16kHz * 2B = 32000 B/s => 800000 B).
          await File(outPath).writeAsBytes(Uint8List(80000), flush: true);
          callIdx++;
          return <String, Object?>{
            'byteLength': 800000,
            'actualStartMs': startMs - 400, // simulate keyframe landing 400ms early
          };
        }
        return null;
      });

      var vadCalls = 0;
      final progressFractions = <double>[];
      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async {
          vadCalls++;
          // Make first 2 primary windows silent/music so adaptive fallback fires!
          final spans = vadCalls <= 2
              ? const <AudioSpeechSpan>[]
              : const <AudioSpeechSpan>[
                  AudioSpeechSpan(startMs: 1000, endMs: 8000),
                  AudioSpeechSpan(startMs: 10000, endMs: 19000),
                ];
          return AudioSpeechEnvelope.fromSpeechSpans(
            spans,
            durationMs: 25000,
            frameMs: frameMs,
            isNeuralVad: true,
          );
        },
      );

      const primary = <AudioProbeWindow>[
        AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
        AudioProbeWindow(targetStartMs: 1800000, durationMs: 25000),
        AudioProbeWindow(targetStartMs: 2900000, durationMs: 25000),
      ];
      const fallback = <AudioProbeWindow>[
        AudioProbeWindow(targetStartMs: 1200000, durationMs: 25000),
        AudioProbeWindow(targetStartMs: 2300000, durationMs: 25000),
      ];

      final res = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        probeWindows: primary,
        fallbackProbeWindows: fallback,
        onProgress: (p) => progressFractions.add(p.fraction),
      );

      expect(res.isOk, isTrue);
      final env = res.valueOrNull!;
      expect(env.isSparse, isTrue);
      // 3 primary + 2 fallback = 5 windows because only 1 primary window had speech.
      expect(decodedStarts, <int>[700000, 1800000, 2900000, 1200000, 2300000]);
      expect(coarseFlags, everyElement(isFalse));
      expect(env.probeWindows, hasLength(5));
      expect(env.probeWindows.first.startMs, 700000 - 400);
      // Monotonic real progress ticks (never moves backwards, ends at 1.0).
      expect(progressFractions.length, greaterThanOrEqualTo(6));
      for (var i = 1; i < progressFractions.length; i++) {
        expect(progressFractions[i], greaterThanOrEqualTo(progressFractions[i - 1]));
      }
      expect(progressFractions.last, 1.0);

      // Second invocation MUST hit local sparse disk cache (zero extra native calls).
      final cachedRes = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        probeWindows: primary,
        fallbackProbeWindows: fallback,
      );
      expect(cachedRes.isOk, isTrue);
      expect(callIdx, 5);
      expect(cachedRes.valueOrNull!.probeWindows, hasLength(5));
    },
  );

  test('maps native BACKGROUND_EXPIRED cleanly to cancelled user-actionable error (#263)', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'extractPcm16ToFile') {
        throw PlatformException(
          code: 'BACKGROUND_EXPIRED',
          message: 'expired',
        );
      }
      return null;
    });

    final extractor = PlatformAudioEnvelopeExtractor(
      channel: channel,
      cacheDirectory: tempDir,
    );
    final res = await extractor.extractSpeechEnvelope(
      sourceUri: fakeMedia.path,
      probeWindows: const <AudioProbeWindow>[
        AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
      ],
    );
    expect(res.isErr, isTrue);
    expect(res.errorOrNull!.code, EchoErrorCode.cancelled);
    expect(res.errorOrNull!.message, contains('锁屏或后台时间过长'));
  });

  test(
    'pipelined sparse VAD failure while next window PCM decode is in flight converts cleanly to Err with zero uncaught async Zone errors (PR #338 P1)',
    () async {
      final window1DecodeStarted = Completer<void>();
      final window1DecodeRelease = Completer<void>();
      var decodeCalls = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          decodeCalls++;
          final args = (call.arguments as Map).cast<String, Object?>();
          final outPath = args['outputPath']! as String;
          final startMs = (args['startMs'] as num?)?.toInt() ?? 0;
          if (decodeCalls == 2) {
            window1DecodeStarted.complete();
            await window1DecodeRelease.future;
          }
          await File(outPath).writeAsBytes(Uint8List(80000), flush: true);
          return <String, Object?>{
            'byteLength': 800000,
            'actualStartMs': startMs,
          };
        }
        return null;
      });

      final unhandledErrors = <Object>[];
      Result<AudioSpeechEnvelope, EchoError>? result;

      await runZonedGuarded(
        () async {
          final extractor = PlatformAudioEnvelopeExtractor(
            channel: channel,
            cacheDirectory: tempDir,
            vadRunner: ({
              required String pcmPath,
              required int frameMs,
              CancelToken? cancelToken,
            }) async {
              // Ensure window 1 decode has actually started overlapping before
              // window 0 VAD rejects so the error completes while window 1
              // native extraction is still in flight.
              await window1DecodeStarted.future;
              Future<void>.delayed(
                const Duration(milliseconds: 40),
                () {
                  if (!window1DecodeRelease.isCompleted) {
                    window1DecodeRelease.complete();
                  }
                },
              );
              throw StateError('simulated silero inference crash');
            },
          );

          result = await extractor.extractSpeechEnvelope(
            sourceUri: fakeMedia.path,
            probeWindows: const <AudioProbeWindow>[
              AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
              AudioProbeWindow(targetStartMs: 1800000, durationMs: 25000),
            ],
          );
        },
        (error, stackTrace) {
          unhandledErrors.add(error);
        },
      );

      expect(unhandledErrors, isEmpty);
      expect(decodeCalls, 2);
      expect(result, isNotNull);
      expect(result!.isErr, isTrue);
      expect(result!.errorOrNull!.code, EchoErrorCode.unknown);
      expect(result!.errorOrNull!.message, contains('Silero VAD'));
      expect(
        result!.errorOrNull!.message,
        contains('simulated silero inference crash'),
      );
    },
  );

  test(
    'sparse model initialization failure stays inside Result boundary and returns Err instead of throwing (PR #338 P1)',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        return null;
      });

      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        vadModelLoader: ({required Directory modelCacheDir}) async {
          throw const FileSystemException('No space left on device');
        },
      );

      final res = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        probeWindows: const <AudioProbeWindow>[
          AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
        ],
      );

      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.unknown);
      expect(res.errorOrNull!.message, contains('Silero VAD'));
      expect(res.errorOrNull!.message, contains('No space left on device'));
      expect(recordedCalls, isEmpty);
    },
  );

  test(
    'sparse path preserves desktop ffmpeg fallback on MissingPluginException (macOS parity) and respects D9/definitive-error boundaries (PR #338 P2)',
    () async {
      var channelCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        channelCalls++;
        if (call.method == 'extractPcm16ToFile') {
          throw MissingPluginException(
            'No implementation found for method extractPcm16ToFile',
          );
        }
        return null;
      });

      final fallbackRequests =
          <({String sourcePath, int startMs, int maxDurationMs})>[];
      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        ffmpegFallback: (
          String sourcePath, {
          required String outputPath,
          int startMs = 0,
          required int maxDurationMs,
          CancelToken? cancelToken,
        }) async {
          fallbackRequests.add((
            sourcePath: sourcePath,
            startMs: startMs,
            maxDurationMs: maxDurationMs,
          ));
          await File(outputPath).writeAsBytes(Uint8List(80000), flush: true);
          return true;
        },
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async =>
            AudioSpeechEnvelope.fromSpeechSpans(
          const <AudioSpeechSpan>[
            AudioSpeechSpan(startMs: 1000, endMs: 9000),
          ],
          durationMs: 25000,
          frameMs: frameMs,
          isNeuralVad: true,
        ),
      );

      const primary = <AudioProbeWindow>[
        AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
        AudioProbeWindow(targetStartMs: 1800000, durationMs: 25000),
        AudioProbeWindow(targetStartMs: 2900000, durationMs: 25000),
        AudioProbeWindow(targetStartMs: 3600000, durationMs: 25000),
      ];

      final okRes = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        probeWindows: primary,
      );

      expect(okRes.isOk, isTrue);
      final env = okRes.valueOrNull!;
      expect(env.isSparse, isTrue);
      // Once MissingPluginException is observed by an active worker, remaining
      // queued windows skip the missing native channel and go directly to
      // window-aware ffmpeg fallback (at most maxConcurrency=3 probes for 4
      // windows).
      expect(channelCalls, inInclusiveRange(1, 3));
      expect(channelCalls, lessThan(primary.length));
      expect(fallbackRequests, hasLength(4));
      expect(
        fallbackRequests.map((r) => (r.startMs, r.maxDurationMs)).toList(),
        unorderedEquals(
          <(int, int)>[
            (700000, 25000),
            (1800000, 25000),
            (2900000, 25000),
            (3600000, 25000),
          ],
        ),
      );
      expect(
        env.probeWindows.map((w) => w.startMs).toList(),
        <int>[700000, 1800000, 2900000, 3600000],
      );
      expect(env.speechSpans.first.startMs, 701000);

      // D9 guard: explicit audioTrackId/delayMs MUST NOT silently fall back to
      // untargeted ffmpeg default stream.
      fallbackRequests.clear();
      final d9Res = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        audioTrackId: '2',
        probeWindows: primary,
      );
      expect(d9Res.isErr, isTrue);
      expect(fallbackRequests, isEmpty);

      // Definitive native error MUST NOT invoke ffmpeg fallback.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          throw PlatformException(code: 'NO_AUDIO_STREAM', message: 'none');
        }
        return null;
      });
      final noAudioRes = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        probeWindows: const <AudioProbeWindow>[
          AudioProbeWindow(targetStartMs: 500000, durationMs: 25000),
        ],
      );
      expect(noAudioRes.isErr, isTrue);
      expect(noAudioRes.errorOrNull!.code, EchoErrorCode.notFound);
      expect(fallbackRequests, isEmpty);
    },
  );

  test(
    'emits sanitized per-window align_sparse_win telemetry carrying native firstTimePosMs/bytes/tracks/spans without path or token leakage (#263)',
    () async {
      final diag = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          final args = (call.arguments as Map).cast<String, Object?>();
          final outPath = args['outputPath']! as String;
          final startMs = (args['startMs'] as num?)?.toInt() ?? 0;
          await File(outPath).writeAsBytes(Uint8List(64), flush: true);
          return <String, Object?>{
            'byteLength': 1280000,
            'actualStartMs': startMs,
            'firstTimePosMs': startMs + 20,
            'audioTrackCount': 2,
            'openMs': 140,
            'decodeMs': 310,
          };
        }
        return null;
      });

      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        onDiagnostic: diag.add,
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async =>
            AudioSpeechEnvelope.fromSpeechSpans(
          const <AudioSpeechSpan>[
            AudioSpeechSpan(startMs: 2000, endMs: 14000),
            AudioSpeechSpan(startMs: 18000, endMs: 28000),
          ],
          durationMs: 40000,
          frameMs: frameMs,
          isNeuralVad: true,
        ),
      );

      final res = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        audioTrackId: '2',
        probeWindows: const <AudioProbeWindow>[
          AudioProbeWindow(targetStartMs: 60000, durationMs: 40000),
          AudioProbeWindow(targetStartMs: 150000, durationMs: 40000),
        ],
      );
      expect(res.isOk, isTrue);
      final joined = diag.join('\n');
      expect(
        joined,
        matches(
          RegExp(
            r'align_sparse_win idx=0 reqStartMs=60000 actualStartMs=60000 '
            r'firstPosMs=60020 bytes=1280000 pcmDurMs=40000 openMs=140 '
            r'decodeMs=310 vadMs=\d+ tracks=2 spans=2 cov=0\.55',
          ),
        ),
      );
      expect(joined, contains('align_sparse_win idx=1 reqStartMs=150000 actualStartMs=150000 firstPosMs=150020'));
      expect(joined, isNot(contains('sample.mkv')));
    },
  );

  test(
    'full-track extractSpeechEnvelope rebases speech spans and durationMs by native actualStartMs for edit-list/offset audio streams (#263)',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        if (call.method == 'extractPcm16ToFile') {
          final args = (call.arguments as Map).cast<String, Object?>();
          final outPath = args['outputPath']! as String;
          await File(outPath).writeAsBytes(Uint8List(64), flush: true);
          return <String, Object?>{
            'byteLength': 64,
            'actualStartMs': 1779,
            'firstTimePosMs': 1779,
          };
        }
        return null;
      });

      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async =>
            AudioSpeechEnvelope.fromSpeechSpans(
          const <AudioSpeechSpan>[
            AudioSpeechSpan(startMs: 2200, endMs: 5500),
            AudioSpeechSpan(startMs: 18600, endMs: 21900),
          ],
          durationMs: 42000,
          frameMs: frameMs,
          isNeuralVad: true,
        ),
      );

      final res = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        frameMs: 100,
      );
      expect(res.isOk, isTrue);
      final env = res.valueOrNull!;
      // AudioSpeechEnvelope.fromSpeechSpans aligns durationMs to 100ms frame grid.
      expect(env.durationMs, 43800);
      expect(env.speechSpans, hasLength(2));
      expect(env.speechSpans[0].startMs, 3979);
      expect(env.speechSpans[0].endMs, 7279);
      expect(env.speechSpans[1].startMs, 20379);
      expect(env.speechSpans[1].endMs, 23679);

      // Re-reading from versioned disk cache preserves the rebased spans.
      recordedCalls.clear();
      final cachedRes = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        frameMs: 100,
      );
      expect(cachedRes.isOk, isTrue);
      expect(recordedCalls, isEmpty);
      expect(cachedRes.valueOrNull!.speechSpans[0].startMs, 3979);
      expect(cachedRes.valueOrNull!.durationMs, 43800);
    },
  );

  test(
    'full-track actualStartMs rebase preserves isNeuralVad=false for non-neural custom VAD (spans and levels-only) (#263)',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          final args = (call.arguments as Map).cast<String, Object?>();
          final outPath = args['outputPath']! as String;
          await File(outPath).writeAsBytes(Uint8List(64), flush: true);
          return <String, Object?>{
            'byteLength': 64,
            'actualStartMs': 1800,
          };
        }
        return null;
      });

      // Case 1: non-neural custom VAD with spans must keep isNeuralVad=false.
      final cache1 = await tempDir.createTemp('non_neural_spans_');
      final extSpans = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: cache1,
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async =>
            AudioSpeechEnvelope.fromSpeechSpans(
          const <AudioSpeechSpan>[
            AudioSpeechSpan(startMs: 1000, endMs: 3000),
          ],
          durationMs: 10000,
          frameMs: frameMs,
          isNeuralVad: false,
        ),
      );
      final resSpans = await extSpans.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        frameMs: 100,
      );
      expect(resSpans.isOk, isTrue);
      expect(resSpans.valueOrNull!.isNeuralVad, isFalse);
      expect(resSpans.valueOrNull!.speechSpans.single.startMs, 2800);
      expect(resSpans.valueOrNull!.speechSpans.single.endMs, 4800);

      // Case 2: non-neural custom VAD with levels-only (no spans) must pad
      // leading zero frames and keep isNeuralVad=false.
      final cache2 = await tempDir.createTemp('non_neural_levels_');
      final rawLevels = Uint8List.fromList(<int>[0, 200, 210, 0, 180]);
      final extLevels = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: cache2,
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async =>
            AudioSpeechEnvelope(
          frameMs: frameMs,
          levels: rawLevels,
          isNeuralVad: false,
        ),
      );
      final resLevels = await extLevels.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        frameMs: 100,
      );
      expect(resLevels.isOk, isTrue);
      final envLevels = resLevels.valueOrNull!;
      expect(envLevels.isNeuralVad, isFalse);
      expect(envLevels.speechSpans, isEmpty);
      expect(envLevels.levels.length, 18 + rawLevels.length);
      expect(envLevels.levels.sublist(0, 18), everyElement(0));
      expect(envLevels.levels.sublist(18), orderedEquals(rawLevels));
    },
  );

  test(
    'sparse bounded 2-way worker pool overlaps 2 windows concurrently and preserves deterministic window ordering on out-of-order completion (#263)',
    () async {
      var inFlight = 0;
      var maxInFlight = 0;
      final twoConcurrent = Completer<void>();
      final releaseWin0 = Completer<void>();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          final args = (call.arguments as Map).cast<String, Object?>();
          final outPath = args['outputPath']! as String;
          final startMs = (args['startMs'] as num?)?.toInt() ?? 0;
          inFlight++;
          if (inFlight > maxInFlight) maxInFlight = inFlight;
          if (inFlight >= 2 && !twoConcurrent.isCompleted) {
            twoConcurrent.complete();
          }
          try {
            if (startMs == 700000) {
              // Hold window 0 until window 1 has finished decoding so window 1
              // completes out of order before window 0.
              await twoConcurrent.future;
              await releaseWin0.future;
            } else if (startMs == 1800000) {
              await twoConcurrent.future;
            }
            await File(outPath).writeAsBytes(Uint8List(80000), flush: true);
            return <String, Object?>{
              'byteLength': 800000,
              'actualStartMs': startMs,
            };
          } finally {
            inFlight--;
            if (startMs == 1800000 && !releaseWin0.isCompleted) {
              releaseWin0.complete();
            }
          }
        }
        return null;
      });

      final progressFractions = <double>[];
      final extractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: tempDir,
        sparseMaxConcurrencyOverride: 2,
        vadRunner: ({
          required String pcmPath,
          required int frameMs,
          CancelToken? cancelToken,
        }) async =>
            AudioSpeechEnvelope.fromSpeechSpans(
          const <AudioSpeechSpan>[
            AudioSpeechSpan(startMs: 1000, endMs: 9000),
          ],
          durationMs: 25000,
          frameMs: frameMs,
          isNeuralVad: true,
        ),
      );

      final res = await extractor.extractSpeechEnvelope(
        sourceUri: fakeMedia.path,
        probeWindows: const <AudioProbeWindow>[
          AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
          AudioProbeWindow(targetStartMs: 1800000, durationMs: 25000),
          AudioProbeWindow(targetStartMs: 2900000, durationMs: 25000),
        ],
        onProgress: (p) => progressFractions.add(p.fraction),
      );

      expect(res.isOk, isTrue);
      expect(maxInFlight, 2);
      final env = res.valueOrNull!;
      expect(
        env.probeWindows.map((w) => w.startMs).toList(),
        <int>[700000, 1800000, 2900000],
      );
      expect(
        env.speechSpans.map((s) => s.startMs).toList(),
        <int>[701000, 1801000, 2901000],
      );
      for (var i = 1; i < progressFractions.length; i++) {
        expect(
          progressFractions[i],
          greaterThanOrEqualTo(progressFractions[i - 1]),
        );
      }
      expect(progressFractions.last, 1.0);
    },
  );

  test(
    'sparse bounded 2-way worker pool cancels in-flight sibling extraction on error or parent CancelToken with zero uncaught Zone errors (#263)',
    () async {
      // Case A: worker 0 fails with NO_AUDIO_STREAM while worker 1 is active.
      final cancelledIds = <String>[];
      final activeDecodeCompleters = <String, Completer<Map<String, Object?>>>{};
      final twoStarted = Completer<void>();
      var startedCount = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        final args = (call.arguments as Map).cast<String, Object?>();
        if (call.method == 'cancelExtraction') {
          final id = args['extractionId'] as String? ?? '';
          cancelledIds.add(id);
          final pending = activeDecodeCompleters.remove(id);
          if (pending != null && !pending.isCompleted) {
            pending.completeError(
              PlatformException(code: 'CANCELLED', message: 'cancelled'),
            );
          }
          return null;
        }
        if (call.method == 'extractPcm16ToFile') {
          final id = args['extractionId']! as String;
          final startMs = (args['startMs'] as num?)?.toInt() ?? 0;
          startedCount++;
          if (startedCount >= 2 && !twoStarted.isCompleted) {
            twoStarted.complete();
          }
          if (startMs == 700000) {
            await twoStarted.future;
            throw PlatformException(code: 'NO_AUDIO_STREAM', message: 'none');
          }
          final c = Completer<Map<String, Object?>>();
          activeDecodeCompleters[id] = c;
          return c.future;
        }
        return null;
      });

      final unhandledErrors = <Object>[];
      Result<AudioSpeechEnvelope, EchoError>? errRes;
      await runZonedGuarded(
        () async {
          final extractor = PlatformAudioEnvelopeExtractor(
            channel: channel,
            cacheDirectory: tempDir,
            sparseMaxConcurrencyOverride: 2,
          );
          errRes = await extractor.extractSpeechEnvelope(
            sourceUri: fakeMedia.path,
            probeWindows: const <AudioProbeWindow>[
              AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
              AudioProbeWindow(targetStartMs: 1800000, durationMs: 25000),
            ],
          );
        },
        (error, _) => unhandledErrors.add(error),
      );

      expect(unhandledErrors, isEmpty);
      expect(errRes, isNotNull);
      expect(errRes!.isErr, isTrue);
      expect(errRes!.errorOrNull!.code, EchoErrorCode.notFound);
      expect(cancelledIds, hasLength(1));

      // Case B: parent CancelToken cancels BOTH in-flight workers.
      cancelledIds.clear();
      activeDecodeCompleters.clear();
      final bothInFlight = Completer<void>();
      var caseBStarted = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        final args = (call.arguments as Map).cast<String, Object?>();
        if (call.method == 'cancelExtraction') {
          final id = args['extractionId'] as String? ?? '';
          cancelledIds.add(id);
          final pending = activeDecodeCompleters.remove(id);
          if (pending != null && !pending.isCompleted) {
            pending.completeError(
              PlatformException(code: 'CANCELLED', message: 'cancelled'),
            );
          }
          return null;
        }
        if (call.method == 'extractPcm16ToFile') {
          final id = args['extractionId']! as String;
          caseBStarted++;
          final c = Completer<Map<String, Object?>>();
          activeDecodeCompleters[id] = c;
          if (caseBStarted >= 2 && !bothInFlight.isCompleted) {
            bothInFlight.complete();
          }
          return c.future;
        }
        return null;
      });

      final cancelToken = CancelToken();
      Result<AudioSpeechEnvelope, EchoError>? cancelRes;
      await runZonedGuarded(
        () async {
          final extractor = PlatformAudioEnvelopeExtractor(
            channel: channel,
            cacheDirectory: tempDir,
            sparseMaxConcurrencyOverride: 2,
          );
          final future = extractor.extractSpeechEnvelope(
            sourceUri: fakeMedia.path,
            probeWindows: const <AudioProbeWindow>[
              AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
              AudioProbeWindow(targetStartMs: 1800000, durationMs: 25000),
              AudioProbeWindow(targetStartMs: 2900000, durationMs: 25000),
            ],
            cancelToken: cancelToken,
          );
          await bothInFlight.future;
          cancelToken.cancel('user-cancelled');
          cancelRes = await future;
        },
        (error, _) => unhandledErrors.add(error),
      );

      expect(unhandledErrors, isEmpty);
      expect(cancelRes, isNotNull);
      expect(cancelRes!.isErr, isTrue);
      expect(cancelRes!.errorOrNull!.code, EchoErrorCode.cancelled);
      expect(cancelledIds.toSet(), hasLength(2));
    },
  );

  test(
    'sparse extraction keeps managed SMB loopback proxy serialized at concurrency=1 while allowing 2-way concurrency on direct HTTP Range (#263)',
    () async {
      var inFlight = 0;
      var maxInFlight = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'extractPcm16ToFile') {
          final args = (call.arguments as Map).cast<String, Object?>();
          final outPath = args['outputPath']! as String;
          final startMs = (args['startMs'] as num?)?.toInt() ?? 0;
          inFlight++;
          if (inFlight > maxInFlight) maxInFlight = inFlight;
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await File(outPath).writeAsBytes(Uint8List(80000), flush: true);
          inFlight--;
          return <String, Object?>{
            'byteLength': 800000,
            'actualStartMs': startMs,
          };
        }
        return null;
      });

      const windows = <AudioProbeWindow>[
        AudioProbeWindow(targetStartMs: 700000, durationMs: 25000),
        AudioProbeWindow(targetStartMs: 1800000, durationMs: 25000),
        AudioProbeWindow(targetStartMs: 2900000, durationMs: 25000),
      ];
      Future<AudioSpeechEnvelope> fakeVad({
        required String pcmPath,
        required int frameMs,
        CancelToken? cancelToken,
      }) async =>
          AudioSpeechEnvelope.fromSpeechSpans(
            const <AudioSpeechSpan>[
              AudioSpeechSpan(startMs: 1000, endMs: 9000),
            ],
            durationMs: 25000,
            frameMs: frameMs,
            isNeuralVad: true,
          );

      // 1. Managed SMB loopback proxy MUST stay serialized (maxInFlight == 1).
      final smbExtractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: await tempDir.createTemp('smb_serial_'),
        vadRunner: fakeVad,
        loopbackUriRefresher: (uri, {bool forceRebind = false}) async => uri,
      );
      final smbRes = await smbExtractor.extractSpeechEnvelope(
        sourceUri:
            'http://127.0.0.1:51001/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/42/ep1.mkv',
        probeWindows: windows,
      );
      expect(smbRes.isOk, isTrue);
      expect(maxInFlight, 1);

      // 2. Direct HTTP/WebDAV Range server uses bounded concurrency (2-way on
      // 2-3 cores, 3-way on 4+ cores).
      inFlight = 0;
      maxInFlight = 0;
      final httpExtractor = PlatformAudioEnvelopeExtractor(
        channel: channel,
        cacheDirectory: await tempDir.createTemp('http_parallel_'),
        vadRunner: fakeVad,
      );
      final httpRes = await httpExtractor.extractSpeechEnvelope(
        sourceUri: 'http://198.51.100.10:8080/media/ep1.mp4',
        probeWindows: windows,
      );
      expect(httpRes.isOk, isTrue);
      final expectedHttpConcurrency = Platform.numberOfProcessors >= 4
          ? 3
          : (Platform.numberOfProcessors >= 2 ? 2 : 1);
      expect(maxInFlight, expectedHttpConcurrency);
    },
  );
}
