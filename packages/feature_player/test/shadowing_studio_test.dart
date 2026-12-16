import 'dart:typed_data';

import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Stage 2D Shadowing Studio UI (#26)', () {
    late FakeMediaEngine fakeEngine;
    late FakeAudioSessionBridge fakeAudioBridge;
    late SimulatedShadowAudioRecorder fakeRecorder;
    late PlayerLaunchRequest request;

    setUp(() {
      fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
      fakeAudioBridge = FakeAudioSessionBridge();
      fakeRecorder = SimulatedShadowAudioRecorder(emitInitialBurst: true);
      request = const PlayerLaunchRequest(
        mediaId: 'shadow-demo-1',
        title: 'Shadowing Studio Lesson',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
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

    Widget buildHarness() {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      return ProviderScope(
        overrides: [
          playerMediaEngineProvider.overrideWithValue(fakeEngine),
          audioSessionBridgeProvider.overrideWithValue(fakeAudioBridge),
          shadowAudioRecorderProvider.overrideWithValue(fakeRecorder),
        ],
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: IntensivePlayerView(
              request: request,
              onBack: () {},
            ),
          ),
        ),
      );
    }

    testWidgets(
      'V shortcut/button opens ShadowingStudioPanel, enforces Anti-HFP recording, comparison, repeat N, echo auto-pause & silence skip',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();

        // Open Shadowing Studio via toolbar toggle button
        await tester.tap(find.byKey(const ValueKey<String>('player_shadow_toggle_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('shadowing_studio_panel')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('shadow_route_badge')), findsOneWidget);

        // Keyboard shortcut 'V' collapses and re-expands Shadowing Studio
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('shadowing_studio_panel')), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('shadowing_studio_panel')), findsOneWidget);

        // Start playback then tap Mic record -> pauses media, enables Anti-HFP built-in mic
        await fakeEngine.play();
        await tester.pump();

        final recordBtn = find.byKey(const ValueKey<String>('shadow_record_btn'));
        await tester.ensureVisible(recordBtn);
        await tester.tap(recordBtn);
        await tester.pump(const Duration(milliseconds: 160));

        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(fakeAudioBridge.currentState.mode, AudioRouteMode.shadowingAntiHfp);
        expect(fakeAudioBridge.currentState.isHfpProtected, isTrue);
        expect(find.textContaining('Built-in Microphone'), findsOneWidget);

        // Inject deterministic PCM samples, then stop recording -> enables comparison buttons
        fakeRecorder.pushTestPcmChunk(Int16List.fromList(List<int>.filled(640, 12000)));
        await tester.pump();
        await tester.tap(recordBtn);
        await tester.pumpAndSettle();

        expect(fakeAudioBridge.currentState.mode, AudioRouteMode.playbackA2dp);
        expect(find.textContaining('自录回放 ('), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey<String>('shadow_play_recording_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('shadow_play_original_btn')));
        await tester.pumpAndSettle();
        expect(fakeEngine.currentState.isPlaying, isTrue);

        // Enable repeat 2x + echo auto-pause + skip silence
        final repeat2 = find.byKey(const ValueKey<String>('shadow_repeat_2'));
        await tester.ensureVisible(repeat2);
        await tester.tap(repeat2);
        await tester.pumpAndSettle();

        final autoPause = find.byKey(const ValueKey<String>('shadow_autopause_switch'));
        await tester.ensureVisible(autoPause);
        await tester.tap(autoPause);
        await tester.pumpAndSettle();

        final skipSilence = find.byKey(const ValueKey<String>('shadow_skip_silence_switch'));
        await tester.ensureVisible(skipSilence);
        await tester.tap(skipSilence);
        await tester.pumpAndSettle();

        // Pass 1 hits end of cue 0 (5050ms) -> rewinds to start of cue 0 (3000ms)
        await fakeEngine.play();
        await fakeEngine.seek(const Duration(milliseconds: 5050));
        await tester.pumpAndSettle();
        expect(fakeEngine.currentState.position.inMilliseconds, 3000);

        // Pass 2 stays inside cue (4200ms) then hits end (5050ms) -> auto-pauses for echo
        await fakeEngine.seek(const Duration(milliseconds: 4200));
        await tester.pump();
        await fakeEngine.seek(const Duration(milliseconds: 5050));
        await tester.pumpAndSettle();
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(find.byKey(const ValueKey<String>('shadow_resume_echo_btn')), findsOneWidget);

        // Resume after echo & test silence skipping across 5300ms gap -> 7800ms
        await tester.tap(find.byKey(const ValueKey<String>('shadow_resume_echo_btn')));
        await tester.pumpAndSettle();
        expect(fakeEngine.currentState.isPlaying, isTrue);

        await fakeEngine.seek(const Duration(milliseconds: 5300));
        await tester.pumpAndSettle();
        expect(fakeEngine.currentState.position.inMilliseconds, 7800);
      },
    );
  });
}
