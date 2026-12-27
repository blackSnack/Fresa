import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic [IMediaEngine] test double that models real `libmpv` behavior:
/// `seek()` can update [currentState] optimistically (like `MediaKitEngineAdapter`)
/// or leave it stale until the decoder settles, while `emitRawState()` injects
/// buffered pre-seek position ticks or progressive playback ticks.
final class _StaleTickMediaEngine implements IMediaEngine {
  _StaleTickMediaEngine({
    Duration duration = const Duration(seconds: 30),
    double rate = 1.0,
    Duration initialPosition = Duration.zero,
    this.optimisticSeek = true,
  }) : _state = MediaPlaybackState(
          duration: duration,
          rate: rate,
          position: initialPosition,
        );

  final bool optimisticSeek;
  final StreamController<MediaPlaybackState> _stateController =
      StreamController<MediaPlaybackState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  MediaPlaybackState _state;
  final List<Duration> seekHistory = <Duration>[];
  final List<({Duration start, Duration end})> abLoopHistory =
      <({Duration start, Duration end})>[];
  final List<Completer<void>> seekGates = <Completer<void>>[];
  bool gateSeeks = false;
  int playCalls = 0;
  int pauseCalls = 0;
  int clearAbLoopCalls = 0;

  @override
  MediaPlaybackState get currentState => _state;

  @override
  Stream<MediaPlaybackState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  void emitRawState({
    required Duration position,
    bool? isPlaying,
    double? rate,
  }) {
    _state = _state.copyWith(
      position: position,
      isPlaying: isPlaying ?? _state.isPlaying,
      rate: rate ?? _state.rate,
    );
    if (!_stateController.isClosed) _stateController.add(_state);
    if (!_positionController.isClosed) _positionController.add(_state.position);
  }

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) async {
    _state = _state.copyWith(
      sourceUri: uri,
      position: initialPosition,
      isPlaying: false,
    );
    if (!_stateController.isClosed) _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> play() async {
    playCalls++;
    _state = _state.copyWith(isPlaying: true);
    if (!_stateController.isClosed) _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    pauseCalls++;
    _state = _state.copyWith(isPlaying: false);
    if (!_stateController.isClosed) _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    seekHistory.add(position);
    if (gateSeeks) {
      final gate = Completer<void>();
      seekGates.add(gate);
      await gate.future;
    }
    if (optimisticSeek) {
      _state = _state.copyWith(position: position);
      if (!_stateController.isClosed) _stateController.add(_state);
      if (!_positionController.isClosed) _positionController.add(position);
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async {
    _state = _state.copyWith(rate: rate);
    if (!_stateController.isClosed) _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async {
    abLoopHistory.add((start: start, end: end));
    _state = _state.copyWith(abLoop: AbLoopRange(start: start, end: end));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> clearAbLoop() async {
    clearAbLoopCalls++;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async =>
      const Err<CapturedFrame, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Not needed in test',
        ),
      );

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _positionController.close();
  }
}

PlayerLaunchRequest _buildRequest({
  int cue0StartMs = 3000,
  int cue0EndMs = 5000,
}) =>
    PlayerLaunchRequest(
      mediaId: 'issue275-phase2-media',
      title: 'Shadowing Phase 2 Regression',
      sourceScheme: 'local',
      sourceUri: '/virtual/sample.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: cue0StartMs,
          endMs: cue0EndMs,
          text: 'OK, come on, let us go.',
          translation: '好了，快走吧。',
        ),
        const PlayerCueItem(
          index: 1,
          startMs: 12000,
          endMs: 15000,
          text: 'We should not miss the train.',
          translation: '我们别错过火车。',
        ),
      ],
    );

void main() {
  group('Issue #275 Phase 2 — _autoCompareTake runtime truncation guards', () {
    for (final optimisticSeek in const <bool>[true, false]) {
      testWidgets(
        'ignores stale pre-seek ticks (~45ms past endMs and near-end same-cue) until real post-seek playback completes (optimisticSeek=$optimisticSeek)',
        (tester) async {
          final engine = _StaleTickMediaEngine(
            initialPosition: const Duration(milliseconds: 9500),
            optimisticSeek: optimisticSeek,
          );
          final bridge = FakeAudioSessionBridge();
          final recorder = SimulatedShadowAudioRecorder(
            emitSyntheticChunks: false,
            emitInitialBurst: false,
          );
          final shadowEngine = ShadowingEngine(
            audioSessionBridge: bridge,
            recorder: recorder,
          );
          final playedWavBytes = <Uint8List>[];
          final controller = IntensivePlayerController(
            request: _buildRequest(cue0StartMs: 3000, cue0EndMs: 5000),
            engine: engine,
            shadowingEngine: shadowEngine,
            readShadowAutoCompare: () => true,
            playAudioBytes: (bytes, speed) async {
              playedWavBytes.add(bytes);
            },
          );
          addTearDown(() async {
            controller.dispose();
            await shadowEngine.dispose();
            await recorder.dispose();
            await engine.dispose();
          });

          // Select cue 0 [3000, 5000], then start recording.
          await controller.jumpToCue(0);
          expect(controller.state.activeCueIndex, 0);

          await controller.toggleShadowRecording();
          recorder.pushTestPcmChunk(
            Int16List.fromList(List<int>.filled(6400, 12000)),
          );
          await tester.pump(const Duration(milliseconds: 100));

          await controller.toggleShadowRecording();
          await tester.pump();
          expect(engine.seekHistory.last, const Duration(milliseconds: 3000));
          expect(engine.currentState.isPlaying, isTrue);
          expect(
            shadowEngine.state.comparisonTarget,
            ShadowComparisonTarget.originalCue,
          );

          // +45ms: buffered libmpv stale pre-seek ticks arrive:
          // 1) far past endMs (9500ms), 2) just past endMs (5150ms),
          // 3) stale near-end same-cue tick (4800ms) followed by 5020ms.
          await tester.pump(const Duration(milliseconds: 45));
          engine.emitRawState(
            position: const Duration(milliseconds: 9500),
            isPlaying: true,
          );
          await tester.pump();
          expect(
            engine.currentState.isPlaying,
            isTrue,
            reason:
                'Far stale pre-seek tick at +45ms must not truncate original playback',
          );
          expect(playedWavBytes, isEmpty);

          engine.emitRawState(
            position: const Duration(milliseconds: 5150),
            isPlaying: true,
          );
          await tester.pump();
          expect(
            engine.currentState.isPlaying,
            isTrue,
            reason:
                'Near-end stale pre-seek tick (5150ms) at +45ms must not truncate original playback',
          );
          expect(playedWavBytes, isEmpty);

          engine.emitRawState(
            position: const Duration(milliseconds: 4800),
            isPlaying: true,
          );
          engine.emitRawState(
            position: const Duration(milliseconds: 5020),
            isPlaying: true,
          );
          await tester.pump();
          expect(
            engine.currentState.isPlaying,
            isTrue,
            reason:
                'Stale same-cue tail jump (4800->5020ms) at +45ms must not truncate original playback',
          );
          expect(playedWavBytes, isEmpty);

          // Even a late far stale pre-seek jump at +150ms (9500ms) is rejected.
          await tester.pump(const Duration(milliseconds: 105));
          engine.emitRawState(
            position: const Duration(milliseconds: 9500),
            isPlaying: true,
          );
          await tester.pump();
          expect(engine.currentState.isPlaying, isTrue);
          expect(playedWavBytes, isEmpty);

          // Real post-seek playback now settles and progresses through the cue.
          engine.emitRawState(
            position: const Duration(milliseconds: 3050),
            isPlaying: true,
          );
          await tester.pump(const Duration(milliseconds: 950));
          engine.emitRawState(
            position: const Duration(milliseconds: 4000),
            isPlaying: true,
          );
          await tester.pump();
          expect(engine.currentState.isPlaying, isTrue);
          expect(playedWavBytes, isEmpty);

          // Real cue end reached -> pauses, seeks back to 3000ms, plays WAV.
          await tester.pump(const Duration(milliseconds: 1020));
          engine.emitRawState(
            position: const Duration(milliseconds: 5020),
            isPlaying: true,
          );
          await tester.pump();
          expect(engine.currentState.isPlaying, isFalse);
          expect(engine.seekHistory.last, const Duration(milliseconds: 3000));
          expect(playedWavBytes, hasLength(1));
          expect(
            shadowEngine.state.comparisonTarget,
            ShadowComparisonTarget.selfRecording,
          );

          // Let self-recording playback complete cleanly.
          await tester.pump(const Duration(seconds: 2));
          expect(
            shadowEngine.state.comparisonTarget,
            ShadowComparisonTarget.none,
          );
        },
      );
    }

    for (final testCase in <({
      String label,
      double rate,
      int cueDurationMs,
      int mustStillBePlayingAtMs,
      int fallbackExpectedMs,
    })>[
      (
        label: '0.5x slow playback does not truncate at unscaled 4400ms',
        rate: 0.5,
        cueDurationMs: 4000,
        mustStillBePlayingAtMs: 7500,
        fallbackExpectedMs: 8600,
      ),
      (
        label: '0.75x slow playback scales fallback timeout beyond 5334ms',
        rate: 0.75,
        cueDurationMs: 4000,
        mustStillBePlayingAtMs: 5100,
        fallbackExpectedMs: 5934,
      ),
      (
        label: '1.0x normal playback scales fallback timeout to 4600ms',
        rate: 1.0,
        cueDurationMs: 4000,
        mustStillBePlayingAtMs: 4200,
        fallbackExpectedMs: 4600,
      ),
      (
        label: '1.5x fast playback scales fallback timeout to 3267ms',
        rate: 1.5,
        cueDurationMs: 4000,
        mustStillBePlayingAtMs: 2800,
        fallbackExpectedMs: 3267,
      ),
      (
        label: '2.0x fast playback scales fallback timeout to 2600ms',
        rate: 2.0,
        cueDurationMs: 4000,
        mustStillBePlayingAtMs: 2200,
        fallbackExpectedMs: 2600,
      ),
    ]) {
      testWidgets(
        'fallback timer scales with playback rate: ${testCase.label}',
        (tester) async {
          final engine = _StaleTickMediaEngine(
            rate: testCase.rate,
            initialPosition: const Duration(milliseconds: 3000),
          );
          final bridge = FakeAudioSessionBridge();
          final recorder = SimulatedShadowAudioRecorder(
            emitSyntheticChunks: false,
            emitInitialBurst: false,
          );
          final shadowEngine = ShadowingEngine(
            audioSessionBridge: bridge,
            recorder: recorder,
          );
          final playedWavBytes = <Uint8List>[];
          final controller = IntensivePlayerController(
            request: _buildRequest(
              cue0StartMs: 3000,
              cue0EndMs: 3000 + testCase.cueDurationMs,
            ),
            engine: engine,
            shadowingEngine: shadowEngine,
            readShadowAutoCompare: () => true,
            playAudioBytes: (bytes, speed) async {
              playedWavBytes.add(bytes);
            },
          );
          addTearDown(() async {
            controller.dispose();
            await shadowEngine.dispose();
            await recorder.dispose();
            await engine.dispose();
          });

          await controller.toggleShadowRecording();
          recorder.pushTestPcmChunk(
            Int16List.fromList(List<int>.filled(6400, 12000)),
          );
          await tester.pump(const Duration(milliseconds: 100));

          // Stop recording -> starts original playback at testCase.rate.
          await controller.toggleShadowRecording();
          await tester.pump();
          expect(engine.currentState.isPlaying, isTrue);

          // Advance to mustStillBePlayingAtMs without sending an endMs tick:
          // original playback MUST still be running (never cut early).
          await tester.pump(
            Duration(milliseconds: testCase.mustStillBePlayingAtMs),
          );
          expect(
            engine.currentState.isPlaying,
            isTrue,
            reason:
                'Original playback at ${testCase.rate}x must not truncate before ${testCase.mustStillBePlayingAtMs}ms',
          );
          expect(playedWavBytes, isEmpty);

          // Advance past the rate-scaled fallback ceiling -> hands off to WAV.
          final remainingToFallback =
              (testCase.fallbackExpectedMs - testCase.mustStillBePlayingAtMs) +
                  50;
          await tester.pump(Duration(milliseconds: remainingToFallback));
          expect(engine.currentState.isPlaying, isFalse);
          expect(playedWavBytes, hasLength(1));

          await tester.pump(const Duration(seconds: 2));
        },
      );
    }

    testWidgets(
      'switching cue via jumpToCue mid-comparison cancels old generation cleanly without yanking position or playing stale WAV',
      (tester) async {
        final engine = _StaleTickMediaEngine(
          initialPosition: const Duration(milliseconds: 3000),
        );
        final bridge = FakeAudioSessionBridge();
        final recorder = SimulatedShadowAudioRecorder(
          emitSyntheticChunks: false,
          emitInitialBurst: false,
        );
        final shadowEngine = ShadowingEngine(
          audioSessionBridge: bridge,
          recorder: recorder,
        );
        final playedWavBytes = <Uint8List>[];
        var stopAudioCalls = 0;
        final controller = IntensivePlayerController(
          request: _buildRequest(cue0StartMs: 3000, cue0EndMs: 5000),
          engine: engine,
          shadowingEngine: shadowEngine,
          readShadowAutoCompare: () => true,
          playAudioBytes: (bytes, speed) async {
            playedWavBytes.add(bytes);
          },
          stopAudioBytes: () async {
            stopAudioCalls++;
          },
        );
        addTearDown(() async {
          controller.dispose();
          await shadowEngine.dispose();
          await recorder.dispose();
          await engine.dispose();
        });

        await controller.toggleShadowRecording();
        recorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(6400, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Stop recording -> enters original comparison on cue 0 [3000, 5000].
        await controller.toggleShadowRecording();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          shadowEngine.state.comparisonTarget,
          ShadowComparisonTarget.originalCue,
        );

        // User switches to cue 1 [12000, 15000] mid-comparison.
        await controller.jumpToCue(1);
        await tester.pump();
        expect(controller.state.activeCueIndex, 1);
        expect(
          engine.currentState.position,
          const Duration(milliseconds: 12000),
        );
        expect(
          shadowEngine.state.comparisonTarget,
          ShadowComparisonTarget.none,
        );
        expect(stopAudioCalls, greaterThanOrEqualTo(1));

        // Advance well past old cue 0's fallback timeout: old generation must
        // never seek back to 3000ms or trigger cue 0's self-recording WAV.
        await tester.pump(const Duration(seconds: 5));
        expect(controller.state.activeCueIndex, 1);
        expect(
          engine.currentState.position,
          const Duration(milliseconds: 12000),
        );
        expect(playedWavBytes, isEmpty);
      },
    );

    testWidgets(
      'jumpToCue with null or idle shadowingEngine never clears AB loop or stops isolated audio bytes',
      (tester) async {
        // Case 1: shadowingEngine is null (ordinary player without shadowing).
        final engineNoShadow = _StaleTickMediaEngine(
          initialPosition: const Duration(milliseconds: 3000),
        );
        var stopAudioNoShadow = 0;
        final controllerNoShadow = IntensivePlayerController(
          request: _buildRequest(cue0StartMs: 3000, cue0EndMs: 5000),
          engine: engineNoShadow,
          shadowingEngine: null,
          stopAudioBytes: () async {
            stopAudioNoShadow++;
          },
        );
        addTearDown(() async {
          controllerNoShadow.dispose();
          await engineNoShadow.dispose();
        });

        await controllerNoShadow.jumpToCue(1);
        await tester.pump();
        expect(controllerNoShadow.state.activeCueIndex, 1);
        expect(
          engineNoShadow.currentState.position,
          const Duration(milliseconds: 12000),
        );
        expect(
          engineNoShadow.clearAbLoopCalls,
          0,
          reason: 'Normal jumpToCue without shadowingEngine must not clear AB loop',
        );
        expect(
          stopAudioNoShadow,
          0,
          reason:
              'Normal jumpToCue without shadowingEngine must not stop isolated audio bytes',
        );

        // Case 2: shadowingEngine is present but idle (comparisonTarget == none).
        final engineIdleShadow = _StaleTickMediaEngine(
          initialPosition: const Duration(milliseconds: 3000),
        );
        final bridge = FakeAudioSessionBridge();
        final recorder = SimulatedShadowAudioRecorder(
          emitSyntheticChunks: false,
          emitInitialBurst: false,
        );
        final idleShadowEngine = ShadowingEngine(
          audioSessionBridge: bridge,
          recorder: recorder,
        );
        var stopAudioIdleShadow = 0;
        final controllerIdleShadow = IntensivePlayerController(
          request: _buildRequest(cue0StartMs: 3000, cue0EndMs: 5000),
          engine: engineIdleShadow,
          shadowingEngine: idleShadowEngine,
          stopAudioBytes: () async {
            stopAudioIdleShadow++;
          },
        );
        addTearDown(() async {
          controllerIdleShadow.dispose();
          await idleShadowEngine.dispose();
          await recorder.dispose();
          await engineIdleShadow.dispose();
        });

        await controllerIdleShadow.jumpToCue(1);
        await tester.pump();
        expect(controllerIdleShadow.state.activeCueIndex, 1);
        expect(engineIdleShadow.clearAbLoopCalls, 0);
        expect(stopAudioIdleShadow, 0);
      },
    );

    testWidgets(
      'jumpToCue on back-to-back cues resists libmpv -1ms seek PTS rounding so shadowing locks the selected cue instead of snapping back to previous cue',
      (tester) async {
        const backToBackRequest = PlayerLaunchRequest(
          mediaId: 'issue275-back-to-back',
          title: 'Back-to-Back Segmented Cues',
          sourceScheme: 'local',
          sourceUri: '/virtual/back_to_back.mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 0,
              endMs: 6423,
              text: 'Are you ready to speak real English?',
            ),
            PlayerCueItem(
              index: 1,
              startMs: 6423,
              endMs: 9400,
              text: "Yes? Well, you're in the right place.",
            ),
          ],
        );

        final engine = _StaleTickMediaEngine(
          duration: const Duration(seconds: 30),
          initialPosition: Duration.zero,
        );
        final bridge = FakeAudioSessionBridge();
        final recorder = SimulatedShadowAudioRecorder(
          emitSyntheticChunks: false,
          emitInitialBurst: false,
        );
        final shadowEngine = ShadowingEngine(
          audioSessionBridge: bridge,
          recorder: recorder,
        );
        final playedWavBytes = <Uint8List>[];
        final controller = IntensivePlayerController(
          request: backToBackRequest,
          engine: engine,
          shadowingEngine: shadowEngine,
          readShadowAutoCompare: () => true,
          playAudioBytes: (bytes, speed) async {
            playedWavBytes.add(bytes);
          },
        );
        addTearDown(() async {
          controller.dispose();
          await shadowEngine.dispose();
          await recorder.dispose();
          await engine.dispose();
        });

        // Let `_openInitialMedia()` complete, then jump to Cue 1 [6423..9400].
        await tester.pump();
        await controller.jumpToCue(1);
        engine.emitRawState(
          position: const Duration(milliseconds: 6422),
          isPlaying: false,
        );
        await tester.pump();
        expect(
          controller.state.activeCueIndex,
          1,
          reason:
              'libmpv -1ms seek rounding (6423->6422ms) must not snap activeCueIndex back to Cue 0',
        );

        // Start & stop shadow recording -> must lock & replay Cue 1 [6423..9400], NOT Cue 0 [0..6423].
        await controller.toggleShadowRecording();
        recorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(6400, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await controller.toggleShadowRecording();
        await tester.pump();

        expect(
          engine.seekHistory.last,
          const Duration(milliseconds: 6423),
          reason: 'Auto-compare must seek to Cue 1 startMs (6423), not Cue 0 (0)',
        );

        // Real playback starts at 6422ms, advances through Cue 1, finishes at 9420ms.
        engine.emitRawState(
          position: const Duration(milliseconds: 6422),
          isPlaying: true,
        );
        await tester.pump(const Duration(milliseconds: 1000));
        engine.emitRawState(
          position: const Duration(milliseconds: 7500),
          isPlaying: true,
        );
        await tester.pump(const Duration(milliseconds: 2000));
        engine.emitRawState(
          position: const Duration(milliseconds: 9420),
          isPlaying: true,
        );
        await tester.pump();
        expect(engine.currentState.isPlaying, isFalse);
        expect(engine.seekHistory.last, const Duration(milliseconds: 6423));
        expect(playedWavBytes, hasLength(1));

        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'jumpToCue pin survives async pre-seek stale tick before real 6422ms settle while clearing on user seek, rapid cue switch, playback exit, and ultra-short adjacent cues',
      (tester) async {
        // --- Part A: In-flight & post-seek stale ticks before real 6422ms settle ---
        const backToBackReq = PlayerLaunchRequest(
          mediaId: 'issue275-pin-boundaries',
          title: 'Pin Boundary Matrix',
          sourceScheme: 'local',
          sourceUri: '/virtual/pin_matrix.mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 0,
              endMs: 6423,
              text: 'Cue zero.',
            ),
            PlayerCueItem(
              index: 1,
              startMs: 6423,
              endMs: 9400,
              text: 'Cue one.',
            ),
            PlayerCueItem(
              index: 2,
              startMs: 9400,
              endMs: 13000,
              text: 'Cue two.',
            ),
          ],
        );

        final engine = _StaleTickMediaEngine(
          duration: const Duration(seconds: 30),
          initialPosition: const Duration(milliseconds: 12000),
          optimisticSeek: false,
        );
        final controller = IntensivePlayerController(
          request: backToBackReq,
          engine: engine,
        );
        addTearDown(() async {
          controller.dispose();
          await engine.dispose();
        });
        await tester.pump();

        // A1: In-flight async seek -> stale 12000ms arrives BEFORE seek finishes ->
        // seek resolves -> real 6422ms arrives -> must stay on Cue 1 (NOT snap to 0).
        engine.gateSeeks = true;
        final jump1Future = controller.jumpToCue(1);
        await tester.pump();
        expect(engine.seekGates, hasLength(1));

        engine.emitRawState(
          position: const Duration(milliseconds: 12000),
          isPlaying: true,
        );
        await tester.pump();
        expect(controller.state.activeCueIndex, 1);

        engine.seekGates.single.complete();
        await jump1Future;
        engine.gateSeeks = false;
        engine.seekGates.clear();

        // A2: Post-seek stale pre-seek tick (500ms, far outside 50ms band) arrives
        // 20ms after seek returns, followed by real settled 6422ms at 40ms.
        await tester.pump(const Duration(milliseconds: 20));
        engine.emitRawState(
          position: const Duration(milliseconds: 500),
          isPlaying: false,
        );
        await tester.pump(const Duration(milliseconds: 20));
        engine.emitRawState(
          position: const Duration(milliseconds: 6422),
          isPlaying: false,
        );
        await tester.pump();
        expect(
          controller.state.activeCueIndex,
          1,
          reason:
              'Stale pre-seek tick must not clear pin early before real 6422ms settle tick arrives',
        );

        // --- Part B: User active seekToPosition clears pin immediately (zero false lock) ---
        await controller.seekToPosition(const Duration(milliseconds: 6420));
        engine.emitRawState(
          position: const Duration(milliseconds: 6420),
          isPlaying: false,
        );
        await tester.pump();
        expect(
          controller.state.activeCueIndex,
          0,
          reason:
              'Explicit user seekToPosition into Cue 0 near boundary must clear pin immediately',
        );

        // --- Part C: Rapid consecutive jumpToCue with out-of-order async seek completion ---
        engine.gateSeeks = true;
        final rapid1 = controller.jumpToCue(1); // 6423ms (gate 0)
        final rapid2 = controller.jumpToCue(2); // 9400ms (gate 1)
        await tester.pump();
        expect(engine.seekGates, hasLength(2));

        // First jump resolves late and emits stale 6422ms.
        engine.seekGates[0].complete();
        await rapid1;
        engine.emitRawState(
          position: const Duration(milliseconds: 6422),
          isPlaying: false,
        );
        await tester.pump();
        expect(controller.state.activeCueIndex, 2);

        // Second jump resolves and settles at 9399ms (-1ms rounding).
        engine.seekGates[1].complete();
        await rapid2;
        engine.gateSeeks = false;
        engine.seekGates.clear();
        engine.emitRawState(
          position: const Duration(milliseconds: 9399),
          isPlaying: false,
        );
        await tester.pump();
        expect(
          controller.state.activeCueIndex,
          2,
          reason: 'Rapid consecutive jumpToCue must keep latest target Cue 2 on 9399ms settle',
        );

        // --- Part D: Playback advancing past startMs releases pin cleanly ---
        engine.emitRawState(
          position: const Duration(milliseconds: 9460),
          isPlaying: true,
        );
        await tester.pump();
        expect(controller.state.activeCueIndex, 2);

        // Once pin is released by forward progress, moving back to 9399ms resolves to Cue 1.
        engine.emitRawState(
          position: const Duration(milliseconds: 9399),
          isPlaying: false,
        );
        await tester.pump();
        expect(
          controller.state.activeCueIndex,
          1,
          reason: 'Pin must be released after playback advances past startMs',
        );

        // Also when paused past the grace window, external position outside band clears pin.
        await controller.jumpToCue(1);
        await tester.pump(const Duration(milliseconds: 200));
        engine.emitRawState(
          position: const Duration(milliseconds: 2000),
          isPlaying: false,
        );
        await tester.pump();
        expect(controller.state.activeCueIndex, 0);

        // --- Part E: Ultra-short adjacent cues (30ms each) never false-lock ---
        const ultraShortReq = PlayerLaunchRequest(
          mediaId: 'issue275-ultra-short',
          title: 'Ultra Short Adjacent Cues',
          sourceScheme: 'local',
          sourceUri: '/virtual/ultra_short.mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(index: 0, startMs: 1000, endMs: 1030, text: 'A.'),
            PlayerCueItem(index: 1, startMs: 1030, endMs: 1060, text: 'B.'),
            PlayerCueItem(index: 2, startMs: 1060, endMs: 3000, text: 'C.'),
          ],
        );
        final shortEngine = _StaleTickMediaEngine(
          duration: const Duration(seconds: 10),
          initialPosition: Duration.zero,
        );
        final shortController = IntensivePlayerController(
          request: ultraShortReq,
          engine: shortEngine,
        );
        addTearDown(() async {
          shortController.dispose();
          await shortEngine.dispose();
        });
        await tester.pump();

        // Jump to 30ms Cue 1 [1030..1060]: -1ms (1029ms) stays Cue 1.
        await shortController.jumpToCue(1);
        shortEngine.emitRawState(
          position: const Duration(milliseconds: 1029),
          isPlaying: false,
        );
        await tester.pump();
        expect(shortController.state.activeCueIndex, 1);

        // Playing forward out of the 30ms cue (35ms later -> 1065ms) must advance to Cue 2 immediately.
        await tester.pump(const Duration(milliseconds: 35));
        shortEngine.emitRawState(
          position: const Duration(milliseconds: 1065),
          isPlaying: true,
        );
        await tester.pump();
        expect(
          shortController.state.activeCueIndex,
          2,
          reason: 'Ultra-short 30ms cue must not stay sticky-locked when playback advances to Cue 2',
        );

        // Re-jump to Cue 1, wait past its short grace, then position 1015ms (middle of 30ms Cue 0,
        // inside a naive 50ms tolerance!) must NOT false-lock to Cue 1.
        await shortController.jumpToCue(1);
        await tester.pump(const Duration(milliseconds: 45));
        shortEngine.emitRawState(
          position: const Duration(milliseconds: 1015),
          isPlaying: false,
        );
        await tester.pump();
        expect(
          shortController.state.activeCueIndex,
          0,
          reason:
              'Tolerance must be bounded by adjacent cue duration so 1015ms in 30ms Cue 0 never false-locks to Cue 1',
        );
      },
    );

    testWidgets(
      'jumpToCue with active cueLoop still applies setAbLoop when an in-cue tick (start+1ms) arrives before async seek resolves, while rapid cue switch and user seek still block stale setAbLoop',
      (tester) async {
        const loopReq = PlayerLaunchRequest(
          mediaId: 'issue275-jump-cueloop-ab',
          title: 'Jump CueLoop AB Preservation',
          sourceScheme: 'local',
          sourceUri: '/virtual/loop.mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(index: 0, startMs: 0, endMs: 6423, text: 'Cue 0.'),
            PlayerCueItem(index: 1, startMs: 6423, endMs: 9400, text: 'Cue 1.'),
            PlayerCueItem(index: 2, startMs: 9400, endMs: 13000, text: 'Cue 2.'),
          ],
        );

        final engine = _StaleTickMediaEngine(
          duration: const Duration(seconds: 30),
          initialPosition: Duration.zero,
          optimisticSeek: false,
        );
        final controller = IntensivePlayerController(
          request: loopReq,
          engine: engine,
        );
        addTearDown(() async {
          controller.dispose();
          await engine.dispose();
        });
        await tester.pump();

        // Enable infinite single-cue loop (off -> once -> infinite) on Cue 0.
        await controller.toggleSingleCueLoop();
        await controller.toggleSingleCueLoop();
        expect(controller.state.cueLoopMode, PlayerCueLoopMode.infinite);
        engine.abLoopHistory.clear();

        // Case 1: Delayed seek on jumpToCue(1) receives target in-cue tick
        // (start+1ms = 6424ms) BEFORE engine.seek completes. Natural pin
        // release must NOT invalidate jump generation or skip setAbLoop.
        engine.gateSeeks = true;
        final jump1 = controller.jumpToCue(1);
        await tester.pump();
        expect(engine.seekGates, hasLength(1));

        engine.emitRawState(
          position: const Duration(milliseconds: 6424),
          isPlaying: true,
        );
        await tester.pump();
        expect(controller.state.activeCueIndex, 1);

        engine.seekGates.single.complete();
        await jump1;
        engine.seekGates.clear();

        expect(
          engine.abLoopHistory,
          hasLength(1),
          reason:
              'In-cue tick (start+1ms) during async seek must not skip setAbLoop for active cueLoop',
        );
        expect(
          engine.abLoopHistory.single,
          (
            start: const Duration(milliseconds: 6423),
            end: const Duration(milliseconds: 9400),
          ),
        );

        // Case 2: Rapid jumpToCue(1) superseded by jumpToCue(2) must STILL
        // skip Cue 1's stale setAbLoop when seek #1 resolves.
        engine.abLoopHistory.clear();
        final staleJump = controller.jumpToCue(1);
        final freshJump = controller.jumpToCue(2);
        await tester.pump();
        expect(engine.seekGates, hasLength(2));

        engine.seekGates[0].complete();
        await staleJump;
        expect(
          engine.abLoopHistory,
          isEmpty,
          reason: 'Superseded jumpToCue(1) must not write stale AB loop',
        );

        engine.seekGates[1].complete();
        await freshJump;
        engine.seekGates.clear();
        expect(engine.abLoopHistory, hasLength(1));
        expect(
          engine.abLoopHistory.single,
          (
            start: const Duration(milliseconds: 9400),
            end: const Duration(milliseconds: 13000),
          ),
        );

        // Case 3: jumpToCue(1) interrupted by explicit user seekToPosition
        // must STILL skip Cue 1's stale setAbLoop when seek resolves.
        engine.abLoopHistory.clear();
        final interruptedJump = controller.jumpToCue(1);
        await tester.pump();
        expect(engine.seekGates, hasLength(1));

        engine.gateSeeks = false;
        await controller.seekToPosition(const Duration(milliseconds: 2000));
        engine.seekGates.single.complete();
        await interruptedJump;
        engine.seekGates.clear();
        expect(
          engine.abLoopHistory,
          isEmpty,
          reason:
              'jumpToCue interrupted by explicit user seekToPosition must not apply stale AB loop',
        );
      },
    );

    testWidgets(
      'cancel via second toggle and dispose mid-comparison leave zero leaked timers or late WAV playback',
      (tester) async {
        final engine = _StaleTickMediaEngine(
          initialPosition: const Duration(milliseconds: 3000),
        );
        final bridge = FakeAudioSessionBridge();
        final recorder = SimulatedShadowAudioRecorder(
          emitSyntheticChunks: false,
          emitInitialBurst: false,
        );
        final shadowEngine = ShadowingEngine(
          audioSessionBridge: bridge,
          recorder: recorder,
        );
        final playedWavBytes = <Uint8List>[];
        final controller = IntensivePlayerController(
          request: _buildRequest(cue0StartMs: 3000, cue0EndMs: 7000),
          engine: engine,
          shadowingEngine: shadowEngine,
          readShadowAutoCompare: () => true,
          playAudioBytes: (bytes, speed) async {
            playedWavBytes.add(bytes);
          },
        );
        addTearDown(() async {
          await shadowEngine.dispose();
          await recorder.dispose();
          await engine.dispose();
        });

        // First round: start -> stop -> cancel via second tap mid-comparison.
        await controller.toggleShadowRecording();
        recorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(6400, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await controller.toggleShadowRecording();
        await tester.pump(const Duration(milliseconds: 200));

        await controller.toggleShadowRecording();
        await tester.pump();
        expect(engine.currentState.isPlaying, isFalse);
        expect(
          shadowEngine.state.comparisonTarget,
          ShadowComparisonTarget.none,
        );
        await tester.pump(const Duration(seconds: 6));
        expect(playedWavBytes, isEmpty);

        // Second round: dispose mid-comparison -> no errors, no late WAV.
        await controller.toggleShadowRecording();
        recorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(6400, 12000)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await controller.toggleShadowRecording();
        await tester.pump(const Duration(milliseconds: 150));

        controller.dispose();
        await tester.pump(const Duration(seconds: 10));
        expect(playedWavBytes, isEmpty);
      },
    );
  });
}
