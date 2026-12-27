import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

void main() {
  group('Stage 2.6 Shadowing UX & Auto-Compare', () {
    late FakeMediaEngine fakeEngine;
    late FakeAudioSessionBridge fakeAudioBridge;
    late SimulatedShadowAudioRecorder fakeRecorder;
    late PlayerLaunchRequest request;
    late List<Uint8List> playedWavBytes;
    late int stopAudioCalls;

    setUp(() {
      fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
      fakeAudioBridge = FakeAudioSessionBridge();
      fakeRecorder = SimulatedShadowAudioRecorder(emitInitialBurst: true);
      playedWavBytes = <Uint8List>[];
      stopAudioCalls = 0;
      request = const PlayerLaunchRequest(
        mediaId: 'shadow-demo-1',
        title: 'Shadowing Studio Lesson',
        sourceScheme: 'local',
        sourceUri: r'H:\video-test\Understand FAST English in 2027 [480p].mp4',
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 3000,
            endMs: 5000,
            text: 'Echo speaks with studio clarity.',
            translation: '清晰录音与对比。',
          ),
          PlayerCueItem(
            index: 1,
            startMs: 8000,
            endMs: 10000,
            text: 'Silence between cues is skipped.',
            translation: '长空白片段可自动跳过。',
          ),
        ],
      );
    });

    tearDown(() async {
      await fakeRecorder.dispose();
      await fakeEngine.dispose();
    });

    Widget buildHarness({
      PlayerLaunchRequest? customRequest,
      ShadowAudioRecorder? customRecorder,
      bool autoCompare = true,
    }) {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      return ProviderScope(
        overrides: [
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(fakeEngine),
          audioSessionBridgeProvider.overrideWithValue(fakeAudioBridge),
          shadowAudioRecorderProvider
              .overrideWithValue(customRecorder ?? fakeRecorder),
          playerShadowAutoCompareProvider.overrideWith((_) => autoCompare),
          playerPlayAudioBytesProvider.overrideWithValue((bytes, speed) async {
            playedWavBytes.add(bytes);
          }),
          playerStopAudioBytesProvider.overrideWithValue(() async {
            stopAudioCalls++;
          }),
        ],
        child: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: Scaffold(
              body: IntensivePlayerView(
                request: customRequest ?? request,
                onBack: () {},
              ),
            ),
          ),
        ),
      );
    }

    testWidgets(
      'zero layout shift, auto-compares original then WAV take, and shows 3-bar waveform during both',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        final idleSize = tester.getSize(toggle);
        final idleTopLeft = tester.getTopLeft(toggle);
        expect(idleSize, const Size(48, 48));
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('player_shadow_replay_btn')),
          findsNothing,
        );

        // Start recording via V shortcut.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.pump(const Duration(milliseconds: 250));
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsOneWidget,
        );
        expect(tester.getSize(toggle), idleSize);
        expect(tester.getTopLeft(toggle), idleTopLeft);
        expect(
          fakeAudioBridge.currentState.mode,
          AudioRouteMode.shadowingAntiHfp,
        );

        fakeRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(640, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 150));

        // Stop recording -> auto-compare plays original cue, keeping waveform visible
        // with zero layout shift and NO extra replay button/pill.
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.getSize(toggle), idleSize);
        expect(tester.getTopLeft(toggle), idleTopLeft);
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('player_shadow_replay_btn')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('player_shadow_status_pill')),
          findsNothing,
        );
        expect(fakeAudioBridge.currentState.mode, AudioRouteMode.playbackA2dp);
        expect(
          fakeEngine.currentState.position,
          const Duration(milliseconds: 3000),
        );
        expect(fakeEngine.currentState.isPlaying, isTrue);

        // Finish original cue -> WAV self-recording plays.
        await fakeEngine.seek(const Duration(milliseconds: 5000));
        await tester.pump(const Duration(milliseconds: 200));
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(playedWavBytes, hasLength(1));
        expect(
          String.fromCharCodes(playedWavBytes.single.sublist(0, 4)),
          'RIFF',
        );
        expect(
          String.fromCharCodes(playedWavBytes.single.sublist(8, 12)),
          'WAVE',
        );
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsOneWidget,
        );

        // After WAV duration finishes, button returns to idle mic with zero shift.
        await tester.pump(const Duration(seconds: 2));
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('player_shadow_replay_btn')),
          findsNothing,
        );
        expect(tester.getTopLeft(toggle), idleTopLeft);
      },
    );

    testWidgets(
      'tapping the button mid-comparison stops comparison immediately without starting a new recording',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        fakeRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(640, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Stop recording -> enters original comparison playback.
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        expect(fakeEngine.currentState.isPlaying, isTrue);
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsOneWidget,
        );

        // Tap again mid-comparison -> stops playback cleanly, does NOT record.
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 150));
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(fakeRecorder.isRecording, isFalse);
        expect(stopAudioCalls, greaterThanOrEqualTo(1));
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsNothing,
        );
        expect(playedWavBytes, isEmpty);
      },
    );

    testWidgets(
      'auto-compare still runs on unsubtitled media (cues empty)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const unsubtitledRequest = PlayerLaunchRequest(
          mediaId: 'unsub-1',
          title: 'A Better Way to Learn English Vocabulary [480p]',
          sourceScheme: 'local',
          sourceUri:
              r'H:\video-test\A Better Way to Learn English Vocabulary [480p].mp4',
          cues: <PlayerCueItem>[],
        );

        await tester.pumpWidget(
          buildHarness(customRequest: unsubtitledRequest),
        );
        await tester.pumpAndSettle();

        await fakeEngine.seek(const Duration(milliseconds: 6000));
        await tester.pump(const Duration(milliseconds: 50));

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        fakeRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(6400, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 150));

        // Replays recent window ending at 6000ms before playing self WAV.
        expect(fakeEngine.currentState.isPlaying, isTrue);
        expect(fakeEngine.currentState.position.inMilliseconds, lessThan(6000));

        await fakeEngine.seek(const Duration(milliseconds: 6000));
        await tester.pump(const Duration(milliseconds: 200));
        expect(playedWavBytes, hasLength(1));
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'pure silence surfaces top non-displacing overlay toast with zero layout shift',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final silentRecorder = SimulatedShadowAudioRecorder(
          emitSyntheticChunks: false,
          emitInitialBurst: false,
        );
        addTearDown(silentRecorder.dispose);

        await tester.pumpWidget(buildHarness(customRecorder: silentRecorder));
        await tester.pumpAndSettle();

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        final idleTopLeft = tester.getTopLeft(toggle);
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        silentRecorder.pushTestPcmChunk(Int16List(640));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(SnackBar), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('echo_overlay_toast')),
          findsOneWidget,
        );
        expect(
          find.text('未检测到有效录音，请检查麦克风或输入设备设置'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('player_shadow_error_pill')),
          findsNothing,
        );
        expect(tester.getTopLeft(toggle), idleTopLeft);
        expect(playedWavBytes, isEmpty);
      },
    );

    testWidgets(
      '3-bar recording waveform bounces smoothly from compact capsules (silent) to tall bars (loud)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final controlledRecorder = SimulatedShadowAudioRecorder(
          emitSyntheticChunks: false,
          emitInitialBurst: false,
        );
        addTearDown(controlledRecorder.dispose);

        await tester.pumpWidget(
          buildHarness(
            customRecorder: controlledRecorder,
            autoCompare: false,
          ),
        );
        await tester.pumpAndSettle();

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 50));

        final waveFinder =
            find.byKey(const ValueKey<String>('player_recording_waveform'));
        expect(waveFinder, findsOneWidget);

        double maxBarHeight() {
          final boxes = tester.widgetList<AnimatedContainer>(
            find.descendant(
              of: waveFinder,
              matching: find.byType(AnimatedContainer),
            ),
          );
          expect(boxes, hasLength(3));
          return boxes
              .map((c) => c.constraints?.maxHeight ?? 0.0)
              .fold<double>(0.0, (a, b) => a > b ? a : b);
        }

        controlledRecorder.pushTestPcmChunk(Int16List(640));
        await tester.pump(const Duration(milliseconds: 120));
        final silentHeight = maxBarHeight();

        controlledRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(640, 24000)),
        );
        await tester.pump(const Duration(milliseconds: 120));
        final loudHeight = maxBarHeight();

        expect(silentHeight, closeTo(8.0, 0.5));
        expect(loudHeight, greaterThan(18.0));

        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets(
      'tapping shadowing button mid-comparison stops and stays on locked cue without jumping to next cue',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const overlappingRequest = PlayerLaunchRequest(
          mediaId: 'overlap-shadow-1',
          title: 'Understand FAST English in 2027 [480p]',
          sourceScheme: 'local',
          sourceUri: r'H:\video-test\Understand FAST English in 2027 [480p].mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 3000,
              endMs: 6000,
              text: "I'm kind of a water snob, which means I",
              translation: '我有点挑剔水质，也就是说我',
            ),
            PlayerCueItem(
              index: 1,
              startMs: 4500,
              endMs: 8000,
              text: 'love good quality water.',
              translation: '喜欢高质量的水。',
            ),
          ],
        );

        await tester.pumpWidget(
          buildHarness(customRequest: overlappingRequest),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(IntensivePlayerView)),
        );
        final controllerProvider =
            intensivePlayerControllerProvider(overlappingRequest);

        await fakeEngine.seek(const Duration(milliseconds: 3200));
        await tester.pump(const Duration(milliseconds: 50));
        expect(container.read(controllerProvider).activeCueIndex, 0);

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        fakeRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(640, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Stop recording -> enters auto-compare for cue 0.
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        expect(fakeEngine.currentState.isPlaying, isTrue);

        // Advance into overlapping cue 1 and slightly past cue 0 endMs.
        await fakeEngine.seek(const Duration(milliseconds: 5000));
        await tester.pump(const Duration(milliseconds: 50));
        expect(container.read(controllerProvider).activeCueIndex, 0);

        // Tap mid-comparison -> pauses, cancels, stays on cue 0, seeks to 3000ms.
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 150));
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(
          container.read(shadowingEngineProvider).state.comparisonTarget,
          ShadowComparisonTarget.none,
        );
        expect(container.read(controllerProvider).activeCueIndex, 0);
        expect(
          fakeEngine.currentState.position,
          const Duration(milliseconds: 3000),
        );
      },
    );

    testWidgets(
      'tapping shadowing button during self-recording playback stays on locked cue',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const overlappingRequest = PlayerLaunchRequest(
          mediaId: 'overlap-shadow-2',
          title: 'Understand FAST English in 2027 [480p]',
          sourceScheme: 'local',
          sourceUri: r'H:\video-test\Understand FAST English in 2027 [480p].mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 3000,
              endMs: 6000,
              text: "I'm kind of a water snob, which means I",
              translation: '我有点挑剔水质，也就是说我',
            ),
            PlayerCueItem(
              index: 1,
              startMs: 4500,
              endMs: 8000,
              text: 'love good quality water.',
              translation: '喜欢高质量的水。',
            ),
          ],
        );

        await tester.pumpWidget(
          buildHarness(customRequest: overlappingRequest),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(IntensivePlayerView)),
        );
        final controllerProvider =
            intensivePlayerControllerProvider(overlappingRequest);

        await fakeEngine.seek(const Duration(milliseconds: 3200));
        await tester.pump(const Duration(milliseconds: 50));

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        fakeRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(16000, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Finish recording and finish original cue playback -> enters selfRecording.
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        await fakeEngine.seek(const Duration(milliseconds: 6050));
        await tester.pump(const Duration(milliseconds: 150));
        expect(
          container.read(shadowingEngineProvider).state.comparisonTarget,
          ShadowComparisonTarget.selfRecording,
        );
        expect(container.read(controllerProvider).activeCueIndex, 0);

        // Tap during self-recording playback -> stops WAV and resets to cue 0.
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 150));
        expect(stopAudioCalls, greaterThanOrEqualTo(1));
        expect(
          container.read(shadowingEngineProvider).state.comparisonTarget,
          ShadowComparisonTarget.none,
        );
        expect(container.read(controllerProvider).activeCueIndex, 0);
        expect(
          fakeEngine.currentState.position,
          const Duration(milliseconds: 3000),
        );
      },
    );

    testWidgets(
      'auto-compare normalizes quiet PCM, adds silence padding, and keeps cue locked even with echoAutoPause and skipSilence enabled',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final controlledRecorder = SimulatedShadowAudioRecorder(
          emitSyntheticChunks: false,
          emitInitialBurst: false,
        );
        addTearDown(controlledRecorder.dispose);

        await tester.pumpWidget(
          buildHarness(customRecorder: controlledRecorder),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(IntensivePlayerView)),
        );
        final shadowEngine = container.read(shadowingEngineProvider);
        shadowEngine.updateConfig(
          shadowEngine.state.config.copyWith(
            echoAutoPause: true,
            skipSilence: true,
          ),
        );
        final controllerProvider = intensivePlayerControllerProvider(request);

        await fakeEngine.seek(const Duration(milliseconds: 3200));
        await tester.pump(const Duration(milliseconds: 50));

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));

        const rawSamples = 6400;
        final quietSine = Int16List(rawSamples);
        for (var i = 0; i < rawSamples; i++) {
          quietSine[i] =
              (1200 * math.sin(2 * math.pi * 440.0 * i / 16000)).round();
        }
        controlledRecorder.pushTestPcmChunk(quietSine);
        await tester.pump(const Duration(milliseconds: 100));

        // Stop recording -> plays cue 0 [3000, 5000].
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
        await fakeEngine.seek(const Duration(milliseconds: 5100));
        await tester.pump(const Duration(milliseconds: 200));

        expect(playedWavBytes, hasLength(1));
        final wav = playedWavBytes.single;
        expect(wav.length, equals(44 + (rawSamples + 2880 + 1920) * 2));

        final view = ByteData.sublistView(wav);
        var maxBodyAbs = 0;
        for (var i = 0; i < rawSamples; i++) {
          final sample = view.getInt16(44 + (2880 + i) * 2, Endian.little).abs();
          if (sample > maxBodyAbs) maxBodyAbs = sample;
        }
        expect(maxBodyAbs, greaterThan(1200 * 3));

        // Finish self-playback -> remains on cue 0 at 3000ms.
        await tester.pump(const Duration(seconds: 2));
        expect(container.read(controllerProvider).activeCueIndex, 0);
        expect(
          fakeEngine.currentState.position,
          const Duration(milliseconds: 3000),
        );
      },
    );

    testWidgets(
      '3-bar recording waveform stays completely still under ambient room noise below speech gate',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final controlledRecorder = SimulatedShadowAudioRecorder(
          emitSyntheticChunks: false,
          emitInitialBurst: false,
        );
        addTearDown(controlledRecorder.dispose);

        await tester.pumpWidget(
          buildHarness(
            customRecorder: controlledRecorder,
            autoCompare: false,
          ),
        );
        await tester.pumpAndSettle();

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 50));

        final waveFinder =
            find.byKey(const ValueKey<String>('player_recording_waveform'));
        expect(waveFinder, findsOneWidget);

        List<double> barHeights() {
          final boxes = tester.widgetList<AnimatedContainer>(
            find.descendant(
              of: waveFinder,
              matching: find.byType(AnimatedContainer),
            ),
          );
          expect(boxes, hasLength(3));
          return boxes
              .map((c) => c.constraints?.maxHeight ?? 0.0)
              .toList(growable: false);
        }

        // Low-level room hum (amplitude 600 -> RMS ~0.018 < 0.035 gate): no jitter.
        controlledRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(640, 600)),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(barHeights(), equals(const <double>[6.0, 8.0, 6.0]));

        // Real speech (amplitude 16000) -> center bar clearly responds.
        controlledRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(640, 16000)),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(barHeights()[1], greaterThan(16.0));

        // Return to quiet ambient room noise (3 chunks flush recent 3-bar window).
        for (var i = 0; i < 3; i++) {
          controlledRecorder.pushTestPcmChunk(
            Int16List.fromList(List<int>.filled(640, 500)),
          );
        }
        await tester.pump(const Duration(milliseconds: 120));
        expect(barHeights(), equals(const <double>[6.0, 8.0, 6.0]));

        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}
