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
    late List<Uint8List> playedWavBytes;

    setUp(() {
      fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
      fakeAudioBridge = FakeAudioSessionBridge();
      fakeRecorder = SimulatedShadowAudioRecorder(emitInitialBurst: true);
      playedWavBytes = <Uint8List>[];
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
          playerShadowAutoCompareProvider.overrideWith((_) => true),
          playerPlayAudioBytesProvider.overrideWithValue((bytes, speed) async {
            playedWavBytes.add(bytes);
          }),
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
      'one-tap mic and V shortcut record without a drawer, then auto-compare original and WAV take',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();

        final toggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        final idleSize = tester.getSize(toggle);
        expect(idleSize, const Size(48, 48));
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey<String>('shadowing_studio_panel')),
            findsNothing);

        // V is the same one-tap recording action as the minimalist mic button.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.pump(const Duration(milliseconds: 250));
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsOneWidget,
        );
        expect(tester.getSize(toggle), idleSize);
        expect(
            fakeAudioBridge.currentState.mode, AudioRouteMode.shadowingAntiHfp);
        expect(fakeAudioBridge.currentState.isHfpProtected, isTrue);
        expect(find.byKey(const ValueKey<String>('shadowing_studio_panel')),
            findsNothing);

        fakeRecorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(640, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 250));

        // The second tap stops recording; it does not open a panel below controls.
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byKey(const ValueKey<String>('player_recording_waveform')),
          findsNothing,
        );
        expect(tester.getSize(toggle), idleSize);
        expect(fakeAudioBridge.currentState.mode, AudioRouteMode.playbackA2dp);
        expect(find.byKey(const ValueKey<String>('shadowing_studio_panel')),
            findsNothing);

        // Auto-compare starts the original cue at its start position.
        expect(fakeEngine.currentState.position,
            const Duration(milliseconds: 3000));
        expect(fakeEngine.currentState.isPlaying, isTrue);

        // Drive the fake engine to endMs so the comparison timer and subscription
        // complete deterministically, then assert the encoded WAV was played.
        await fakeEngine.seek(const Duration(milliseconds: 5000));
        await tester.pump(const Duration(milliseconds: 250));
        expect(fakeEngine.currentState.isPlaying, isFalse);
        expect(playedWavBytes, hasLength(1));
        expect(playedWavBytes.single.length, greaterThan(44));
        expect(
          String.fromCharCodes(playedWavBytes.single.sublist(0, 4)),
          'RIFF',
        );
        expect(
          String.fromCharCodes(playedWavBytes.single.sublist(8, 12)),
          'WAVE',
        );
      },
    );
  });
}
