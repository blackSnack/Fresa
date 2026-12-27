import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

final class _FakeAudioExtractionPort implements AudioExtractionPort {
  _FakeAudioExtractionPort({
    this.delay = Duration.zero,
    this.errorToReturn,
  });

  final Duration delay;
  EchoError? errorToReturn;
  final List<AudioExtractionRequest> requests = <AudioExtractionRequest>[];
  final List<CancelToken?> tokens = <CancelToken?>[];

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    requests.add(request);
    tokens.add(cancelToken);
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
      );
    }
    if (errorToReturn != null) {
      return Err<ExtractedAudioClip, EchoError>(errorToReturn!);
    }
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: Uint8List.fromList(<int>[0x52, 0x49, 0x46, 0x46, 1, 2, 3]),
        durationMs: request.endMs - request.startMs,
      ),
    );
  }

  @override
  Future<Result<ExtractedPcmAudio, EchoError>> extractPcm16(
    PcmExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    return const Err<ExtractedPcmAudio, EchoError>(
      EchoError(code: EchoErrorCode.unknown, message: 'unused'),
    );
  }
}

void main() {
  const sampleCue = PlayerCueItem(
    index: 3,
    startMs: 12000,
    endMs: 15500,
    text: 'Hold on, the gate is open now.',
    translation: '等一下，门现在开着。',
  );

  const nextCue = PlayerCueItem(
    index: 4,
    startMs: 16000,
    endMs: 19200,
    text: 'Let us walk through quietly.',
    translation: '我们安静地走过去吧。',
  );

  group('#270 CueAudioPlaybackController', () {
    test('extracts exact SMB slice with headers/track config and handles play/pause/resume/complete/replay', () async {
      final extractor = _FakeAudioExtractionPort();
      final completed = StreamController<bool>.broadcast();
      addTearDown(completed.close);

      var playCalls = 0;
      var pauseCalls = 0;
      var resumeCalls = 0;
      var stopCalls = 0;

      final controller = CueAudioPlaybackController(
        audioExtractionPort: extractor,
        playAudioBytes: (bytes, speed) async {
          playCalls++;
        },
        pauseAudioBytes: () async {
          pauseCalls++;
        },
        resumeAudioBytes: () async {
          resumeCalls++;
        },
        stopAudioBytes: () async {
          stopCalls++;
        },
        completedStream: completed.stream,
      );
      addTearDown(controller.dispose);

      final target = CueAudioTarget(
        mediaId: 'smb-1',
        sourceScheme: 'smb',
        sourceUri: 'http://127.0.0.1:51234/movie.mkv',
        cueIndex: 3,
        startMs: 12000,
        endMs: 15500,
        httpHeaders: const <String, String>{'X-Echo-Token': 'abc'},
        audioTrackConfig: AudioTrackConfig(
          trackId: '2',
          delayMs: 150,
          gainDb: 3,
        ),
      );

      // 1. First tap extracts exact segment and starts playback.
      await controller.toggle(target);
      expect(controller.state.status, CueAudioPlaybackStatus.playing);
      expect(extractor.requests.length, 1);
      final req = extractor.requests.single;
      expect(req.source.uri, 'http://127.0.0.1:51234/movie.mkv');
      expect(req.source.httpHeaders, const <String, String>{'X-Echo-Token': 'abc'});
      expect(req.startMs, 12000);
      expect(req.endMs, 15500);
      expect(req.audioTrackId, '2');
      expect(req.delayMs, 150);
      expect(req.gainDb, 3);
      expect(playCalls, 1);

      // 2. Tap while playing pauses isolated audio.
      await controller.toggle(target);
      expect(controller.state.status, CueAudioPlaybackStatus.paused);
      expect(pauseCalls, 1);

      // 3. Tap while paused resumes isolated audio.
      await controller.toggle(target);
      expect(controller.state.status, CueAudioPlaybackStatus.playing);
      expect(resumeCalls, 1);

      // 4. Real completion transitions to completed.
      completed.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.status, CueAudioPlaybackStatus.completed);

      // 5. Tap after completed replays from start reusing cached bytes.
      await controller.toggle(target);
      expect(controller.state.status, CueAudioPlaybackStatus.playing);
      expect(extractor.requests.length, 1);
      expect(playCalls, 2);

      // 6. Switching cue stops playback cleanly.
      const other = CueAudioTarget(
        mediaId: 'smb-1',
        sourceScheme: 'http',
        sourceUri: 'http://127.0.0.1:51234/movie.mkv',
        cueIndex: 4,
        startMs: 16000,
        endMs: 19200,
      );
      await controller.switchTarget(other);
      expect(controller.state.status, CueAudioPlaybackStatus.idle);
      expect(stopCalls, 1);
    });

    test('surfaces extraction errors without throwing and cancels in-flight extract on stop', () async {
      final failingExtractor = _FakeAudioExtractionPort(
        errorToReturn: const EchoError(
          code: EchoErrorCode.networkError,
          message: 'SMB 连接已断开',
        ),
      );
      final controller = CueAudioPlaybackController(
        audioExtractionPort: failingExtractor,
        playAudioBytes: (_, __) async {},
      );
      addTearDown(controller.dispose);

      const target = CueAudioTarget(
        mediaId: 'smb-1',
        sourceScheme: 'http',
        sourceUri: 'http://127.0.0.1:51234/movie.mkv',
        cueIndex: 3,
        startMs: 12000,
        endMs: 15500,
      );

      await controller.toggle(target);
      expect(controller.state.status, CueAudioPlaybackStatus.error);
      expect(controller.state.errorMessage, contains('SMB'));

      // Cancel in-flight request.
      final slowExtractor = _FakeAudioExtractionPort(
        delay: const Duration(milliseconds: 200),
      );
      final slowController = CueAudioPlaybackController(
        audioExtractionPort: slowExtractor,
        playAudioBytes: (_, __) async {},
      );
      addTearDown(slowController.dispose);

      final pending = slowController.toggle(target);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await slowController.stop();
      await pending;

      expect(slowExtractor.tokens.single?.isCancelled, isTrue);
      expect(slowController.state.status, CueAudioPlaybackStatus.idle);
    });

    test('surfaces playback start failure when backend/device/open fails instead of staying playing', () async {
      final extractor = _FakeAudioExtractionPort();
      final controller = CueAudioPlaybackController(
        audioExtractionPort: extractor,
        playAudioBytesWithResult: (_, __) async => const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '输出设备不可用或音频引擎未就绪',
          ),
        ),
      );
      addTearDown(controller.dispose);

      const target = CueAudioTarget(
        mediaId: 'local-1',
        sourceScheme: 'local',
        sourceUri: r'C:\media\demo.mp4',
        cueIndex: 0,
        startMs: 1000,
        endMs: 3000,
      );

      await controller.toggle(target);
      expect(controller.state.status, CueAudioPlaybackStatus.error);
      expect(controller.state.errorMessage, contains('输出设备不可用'));
    });

    test('handles completion event arriving before play start future resolves', () async {
      final extractor = _FakeAudioExtractionPort();
      final completed = StreamController<bool>.broadcast();
      addTearDown(completed.close);

      final controller = CueAudioPlaybackController(
        audioExtractionPort: extractor,
        playAudioBytesWithResult: (_, __) async {
          // Simulate a very short clip or synchronous backend completing
          // before the openAndPlay/playBytes future returns.
          completed.add(true);
          await Future<void>.delayed(Duration.zero);
          return const Ok<void, EchoError>(null);
        },
        completedStream: completed.stream,
      );
      addTearDown(controller.dispose);

      const target = CueAudioTarget(
        mediaId: 'local-1',
        sourceScheme: 'local',
        sourceUri: r'C:\media\demo.mp4',
        cueIndex: 0,
        startMs: 1000,
        endMs: 2000,
      );

      await controller.toggle(target);
      expect(controller.state.status, CueAudioPlaybackStatus.completed);
    });

    test('delayed old stop or pause never overwrites a newly started cue', () async {
      final extractor = _FakeAudioExtractionPort();
      final completed = StreamController<bool>.broadcast();
      addTearDown(completed.close);

      final pauseGate = Completer<void>();
      final stopGate = Completer<void>();

      final controller = CueAudioPlaybackController(
        audioExtractionPort: extractor,
        playAudioBytesWithResult: (_, __) async => const Ok<void, EchoError>(null),
        pauseAudioBytes: () => pauseGate.future,
        stopAudioBytes: () => stopGate.future,
        completedStream: completed.stream,
      );
      addTearDown(controller.dispose);

      const cue1 = CueAudioTarget(
        mediaId: 'm-1',
        sourceScheme: 'local',
        sourceUri: r'C:\media\demo.mp4',
        cueIndex: 1,
        startMs: 1000,
        endMs: 3000,
      );
      const cue2 = CueAudioTarget(
        mediaId: 'm-1',
        sourceScheme: 'local',
        sourceUri: r'C:\media\demo.mp4',
        cueIndex: 2,
        startMs: 4000,
        endMs: 6000,
      );

      // Start cue 1, begin slow pause, then immediately start cue 2.
      await controller.playFromStart(cue1);
      expect(controller.state.status, CueAudioPlaybackStatus.playing);
      expect(controller.state.cueIndex, 1);

      final slowPause = controller.pause();
      await controller.playFromStart(cue2);
      expect(controller.state.status, CueAudioPlaybackStatus.playing);
      expect(controller.state.cueIndex, 2);

      // Old pause finally resolves -> must NOT overwrite cue 2 to paused.
      pauseGate.complete();
      await slowPause;
      expect(controller.state.status, CueAudioPlaybackStatus.playing);
      expect(controller.state.cueIndex, 2);

      // Now begin slow stop on cue 2, then immediately start cue 1 again.
      final slowStop = controller.stop();
      await controller.playFromStart(cue1);
      expect(controller.state.status, CueAudioPlaybackStatus.playing);
      expect(controller.state.cueIndex, 1);

      // Old stop finally resolves -> must NOT overwrite cue 1 to idle.
      stopGate.complete();
      await slowStop;
      expect(controller.state.status, CueAudioPlaybackStatus.playing);
      expect(controller.state.cueIndex, 1);
    });
  });

  group('#270 & #272 SentenceStudySheet + ShadowingStudioPanel', () {
    Future<void> capturePngIfRequested(
      WidgetTester tester,
      GlobalKey boundaryKey,
      String fileName,
    ) async {
      final captureDir = Platform.environment['ECHO_SCREENSHOT_DIR'];
      if (captureDir == null || captureDir.isEmpty) return;
      final boundary = boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          final dir = Directory(captureDir);
          if (!dir.existsSync()) dir.createSync(recursive: true);
          await File('${dir.path}${Platform.pathSeparator}$fileName')
              .writeAsBytes(byteData.buffer.asUint8List());
        }
      });
    }

    Widget buildSheetHarness({
      required FakeMediaEngine engine,
      required AudioExtractionPort extractor,
      required StreamController<bool> completed,
      required PlayerCueItem cue,
      required GlobalKey boundaryKey,
      required VoidCallback onPlay,
      required VoidCallback onPause,
      required VoidCallback onResume,
      required VoidCallback onStop,
      ShadowAudioRecorder? recorder,
      AudioSessionPlatformBridge? bridge,
      String sourceScheme = 'local',
      String sourceUri = r'C:\media\demo.mp4',
      bool captureMode = false,
    }) {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      final overrides = <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(engine),
        playerAudioExtractionPortProvider.overrideWithValue(extractor),
        playerPlayAudioBytesProvider.overrideWithValue((_, __) async {
          onPlay();
        }),
        playerPauseAudioBytesProvider.overrideWithValue(() async {
          onPause();
        }),
        playerResumeAudioBytesProvider.overrideWithValue(() async {
          onResume();
        }),
        playerStopAudioBytesProvider.overrideWithValue(() async {
          onStop();
        }),
        playerAudioBytesCompletedStreamProvider
            .overrideWithValue(completed.stream),
        if (bridge != null)
          audioSessionBridgeProvider.overrideWith((_) => bridge),
        if (recorder != null)
          shadowAudioRecorderProvider.overrideWith((_) => recorder),
      ];
      return ProviderScope(
        overrides: overrides,
        child: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: Scaffold(
              backgroundColor: tokens.bgCanvas,
              body: Center(
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SentenceStudySheet(
                      cue: cue,
                      mediaId: 'm-270',
                      languageCode: 'en',
                      sourceScheme: sourceScheme,
                      sourceUri: sourceUri,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets(
      'plays isolated cue without touching main player, toggles waveform/pause/replay, streamlines shadowing UI, and captures small-screen PNGs',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final engine = FakeMediaEngine(duration: const Duration(seconds: 40));
        await engine.seek(const Duration(milliseconds: 5200));
        addTearDown(engine.dispose);

        final extractor = _FakeAudioExtractionPort();
        final completed = StreamController<bool>.broadcast();
        addTearDown(completed.close);
        final recorder = SimulatedShadowAudioRecorder(emitInitialBurst: true);
        addTearDown(recorder.dispose);
        final bridge = FakeAudioSessionBridge();

        var playCalls = 0;
        var pauseCalls = 0;
        var resumeCalls = 0;
        var stopCalls = 0;
        final boundaryKey = GlobalKey();

        await tester.pumpWidget(
          buildSheetHarness(
            engine: engine,
            extractor: extractor,
            completed: completed,
            cue: sampleCue,
            boundaryKey: boundaryKey,
            onPlay: () => playCalls++,
            onPause: () => pauseCalls++,
            onResume: () => resumeCalls++,
            onStop: () => stopCalls++,
            recorder: recorder,
            bridge: bridge,
          ),
        );
        await tester.pumpAndSettle();

        // Main player starts paused at 5.2s.
        expect(engine.currentState.isPlaying, isFalse);
        expect(engine.currentState.position, const Duration(milliseconds: 5200));

        // 1. Tap top cue play button -> isolated waveform starts, main player untouched.
        final playBtn = find.byKey(const ValueKey<String>('sentence_cue_play_btn'));
        await tester.tap(playBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(playCalls, 1);
        expect(engine.currentState.isPlaying, isFalse);
        expect(engine.currentState.position, const Duration(milliseconds: 5200));
        expect(
          find.byKey(const ValueKey<String>('sentence_cue_play_waveform')),
          findsOneWidget,
        );
        await capturePngIfRequested(tester, boundaryKey, 'issue270_playing_iphone.png');

        // 2. Tap while playing -> pauses and stops waveform.
        await tester.tap(playBtn);
        await tester.pump();
        expect(pauseCalls, 1);
        expect(
          find.byKey(const ValueKey<String>('sentence_cue_play_waveform')),
          findsNothing,
        );

        // 3. Tap while paused -> resumes isolated audio.
        await tester.tap(playBtn);
        await tester.pump();
        expect(resumeCalls, 1);
        expect(
          find.byKey(const ValueKey<String>('sentence_cue_play_waveform')),
          findsOneWidget,
        );

        // 4. Natural end stops waveform, next tap replays cached audio from start.
        completed.add(true);
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('sentence_cue_play_waveform')),
          findsNothing,
        );
        await tester.tap(playBtn);
        await tester.pump();
        expect(playCalls, 2);
        expect(extractor.requests.length, 1);

        // 5. Switch to 跟读 tab while isolated cue audio is playing ->
        // verify shared original waveform sync & streamlined #272 layout.
        await tester.tap(find.text('跟读'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('回声影子跟读'), findsNothing);
        expect(find.text('单句连读:'), findsNothing);
        expect(find.text('回声自动暂停'), findsNothing);
        expect(find.text('跳过静音空白'), findsNothing);
        expect(find.text('蓝牙防降质'), findsNothing);
        expect(find.byKey(const ValueKey<String>('shadow_route_badge')), findsNothing);
        expect(find.byKey(const ValueKey<String>('shadow_repeat_1')), findsNothing);
        expect(find.byKey(const ValueKey<String>('shadow_autopause_switch')), findsNothing);
        expect(find.byKey(const ValueKey<String>('shadow_skip_silence_switch')), findsNothing);
        expect(find.byKey(const ValueKey<String>('shadow_antihfp_switch')), findsNothing);

        // Core 3 controls present.
        final originalBtn =
            find.byKey(const ValueKey<String>('shadow_play_original_btn'));
        final recordBtn =
            find.byKey(const ValueKey<String>('shadow_record_btn'));
        final selfBtn =
            find.byKey(const ValueKey<String>('shadow_play_recording_btn'));
        expect(originalBtn, findsOneWidget);
        expect(recordBtn, findsOneWidget);
        expect(selfBtn, findsOneWidget);
        expect(tester.widget<OutlinedButton>(selfBtn).onPressed, isNull);
        expect(
          find.byKey(const ValueKey<String>('shadow_original_waveform')),
          findsOneWidget,
        );

        // End original playback to capture the calm idle state.
        completed.add(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          find.byKey(const ValueKey<String>('shadow_original_waveform')),
          findsNothing,
        );
        await capturePngIfRequested(tester, boundaryKey, 'issue272_shadow_idle_iphone.png');

        // Start recording -> live EchoLiveWaveBars appears on the 56x56 circular button,
        // zero layout shift, main player stays paused at 5.2s.
        final idleSize = tester.getSize(recordBtn);
        await tester.tap(recordBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.getSize(recordBtn), idleSize);
        expect(
          find.byKey(const ValueKey<String>('shadow_recording_waveform')),
          findsOneWidget,
        );
        expect(engine.currentState.isPlaying, isFalse);
        await capturePngIfRequested(tester, boundaryKey, 'issue272_shadow_recording_iphone.png');

        // Stop recording -> take saved and self playback enabled.
        await tester.tap(recordBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.widget<OutlinedButton>(selfBtn).onPressed, isNotNull);

        // Start original cue playback via 原声对比, then switch cue ->
        // must stop active playback cleanly and clear waveform.
        await tester.tap(originalBtn);
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('shadow_original_waveform')),
          findsOneWidget,
        );
        await tester.pumpWidget(
          buildSheetHarness(
            engine: engine,
            extractor: extractor,
            completed: completed,
            cue: nextCue,
            boundaryKey: boundaryKey,
            onPlay: () => playCalls++,
            onPause: () => pauseCalls++,
            onResume: () => resumeCalls++,
            onStop: () => stopCalls++,
            recorder: recorder,
            bridge: bridge,
          ),
        );
        await tester.pump();
        expect(stopCalls, greaterThanOrEqualTo(1));
        expect(
          find.byKey(const ValueKey<String>('sentence_cue_play_waveform')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('shadow_original_waveform')),
          findsNothing,
        );
      },
    );
  });
}
