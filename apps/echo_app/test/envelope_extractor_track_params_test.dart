import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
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
}
