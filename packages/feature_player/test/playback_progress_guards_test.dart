import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_player_ports.dart';

/// Slow/controllable writer used to prove serialized writes never reorder.
final class _ControllableMetadataWriter implements MediaMetadataWritePort {
  _ControllableMetadataWriter({this.autoComplete = false});

  final bool autoComplete;
  final List<({String mediaId, int positionMs, int? durationMs})> calls =
      <({String mediaId, int positionMs, int? durationMs})>[];
  final List<Completer<void>> pending = <Completer<void>>[];

  @override
  Future<Result<void, EchoError>> updateContainerCover({
    required String containerId,
    required String coverBlobHash,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> updateMediaMetadata({
    required String mediaId,
    int? durationMs,
    String? coverBlobHash,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> updatePlaybackPosition({
    required String mediaId,
    required int positionMs,
    int? durationMs,
  }) async {
    calls.add((mediaId: mediaId, positionMs: positionMs, durationMs: durationMs));
    if (!autoComplete) {
      final gate = Completer<void>();
      pending.add(gate);
      await gate.future;
    }
    return const Ok<void, EchoError>(null);
  }
}

/// Counting wrapper around [FakeMediaEngine] with an optional pause gate so
/// exit-chain tests can verify single-flight and idempotent transport cleanup.
final class _CountingMediaEngine implements IMediaEngine {
  _CountingMediaEngine(this.inner);

  final FakeMediaEngine inner;
  int pauseCalls = 0;
  int clearAbLoopCalls = 0;
  Completer<void>? pauseGate;

  @override
  MediaPlaybackState get currentState => inner.currentState;

  @override
  Stream<MediaPlaybackState> get stateStream => inner.stateStream;

  @override
  Stream<Duration> get positionStream => inner.positionStream;

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) =>
      inner.open(
        uri,
        initialPosition: initialPosition,
        httpHeaders: httpHeaders,
      );

  @override
  Future<Result<void, EchoError>> play() => inner.play();

  @override
  Future<Result<void, EchoError>> pause() async {
    pauseCalls++;
    final gate = pauseGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    return inner.pause();
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) =>
      inner.seek(position);

  @override
  Future<Result<void, EchoError>> setRate(double rate) => inner.setRate(rate);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) =>
      inner.selectAudioTrack(trackId);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) =>
      inner.setAbLoop(start, end);

  @override
  Future<Result<void, EchoError>> clearAbLoop() {
    clearAbLoopCalls++;
    return inner.clearAbLoop();
  }

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) =>
      inner.captureCurrentFrame(maxWidth: maxWidth);

  @override
  Future<void> dispose() => inner.dispose();
}

/// Custom controllable engine to emit arbitrary transient pre-seek ticks
/// (such as libmpv emitting position 0 while buffering over SMB before `start`
/// settles).
final class _ScriptedMediaEngine implements IMediaEngine {
  final StreamController<MediaPlaybackState> _stateController =
      StreamController<MediaPlaybackState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  MediaPlaybackState _state = const MediaPlaybackState();

  void emit(MediaPlaybackState next) {
    _state = next;
    if (!_stateController.isClosed) _stateController.add(next);
    if (!_positionController.isClosed) _positionController.add(next.position);
  }

  @override
  MediaPlaybackState get currentState => _state;

  @override
  Stream<MediaPlaybackState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) async {
    emit(
      _state.copyWith(
        sourceUri: uri,
        position: Duration.zero,
        duration: Duration.zero,
        isPlaying: false,
      ),
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> play() async {
    emit(_state.copyWith(isPlaying: true));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    emit(_state.copyWith(isPlaying: false));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    emit(_state.copyWith(position: position));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> clearAbLoop() async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async =>
      const Err<CapturedFrame, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'no frame'),
      );

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _positionController.close();
  }
}

void main() {
  group('Issue #297 guarded playback progress persistence', () {
    testWidgets(
      'opening a session does not emit a spurious 0 write and foreign-source ticks never persist under current mediaId',
      (tester) async {
        final engine = FakeMediaEngine(duration: const Duration(seconds: 30));
        addTearDown(engine.dispose);
        final writer = InMemoryMediaMetadataWritePort();
        final container = ProviderContainer(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(engine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            playerMediaMetadataWritePortProvider.overrideWithValue(writer),
          ],
        );
        addTearDown(container.dispose);
        const request = PlayerLaunchRequest(
          mediaId: 'episode-a',
          title: 'Episode A',
          sourceScheme: 'asset',
          sourceUri: 'assets/a.mp4',
          cues: <PlayerCueItem>[],
        );
        final keepAlive = container.listen(
          intensivePlayerControllerProvider(request),
          (_, __) {},
        );
        addTearDown(keepAlive.close);
        container.read(intensivePlayerControllerProvider(request).notifier);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          writer.lastPositionByMediaId.containsKey('episode-a'),
          isFalse,
          reason: 'opening without advancing must not emit a redundant 0 write',
        );

        await engine.play();
        engine.advance(const Duration(seconds: 4));
        await tester.pump(const Duration(seconds: 1));
        expect(writer.lastPositionByMediaId['episode-a'], 4000);

        // Simulate an overlapping next-episode open on the shared engine.
        await engine.open(
          'asset:///assets/b.mp4',
          initialPosition: const Duration(seconds: 9),
        );
        await engine.play();
        await engine.pause();
        await tester.pump(const Duration(seconds: 1));

        expect(
          writer.lastPositionByMediaId['episode-a'],
          4000,
          reason:
              'old controller must not persist the next episode position under its own id',
        );
      },
    );

    testWidgets(
      'resumed session ignores transient pre-seek 0 ticks even while playing until transport settles near target',
      (tester) async {
        final engine = _ScriptedMediaEngine();
        addTearDown(engine.dispose);
        final writer = InMemoryMediaMetadataWritePort();
        final container = ProviderContainer(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(engine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            playerMediaMetadataWritePortProvider.overrideWithValue(writer),
          ],
        );
        addTearDown(container.dispose);

        const request = PlayerLaunchRequest(
          mediaId: 'episode-resumed',
          title: 'Resumed Episode',
          sourceScheme: 'smb',
          sourceUri: 'http://127.0.0.1:4444/ep2.mkv',
          initialPositionMs: 45000,
          cues: <PlayerCueItem>[],
        );
        final keepAlive = container.listen(
          intensivePlayerControllerProvider(request),
          (_, __) {},
        );
        addTearDown(keepAlive.close);
        final controller =
            container.read(intensivePlayerControllerProvider(request).notifier);
        await tester.pump(const Duration(milliseconds: 50));

        // Simulate slow SMB buffering: duration arrives while position is still 0,
        // and user taps Play before mpv finishes applying start=45s.
        engine.emit(
          const MediaPlaybackState(
            sourceUri: 'http://127.0.0.1:4444/ep2.mkv',
            position: Duration.zero,
            duration: Duration(seconds: 120),
            isPlaying: true,
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(
          writer.lastPositionByMediaId.containsKey('episode-resumed'),
          isFalse,
          reason: 'pre-seek pos=0 buffering tick must never clobber 45s',
        );

        // Once mpv lands at ~45s and advances to 47s, persistence unlocks.
        engine.emit(
          const MediaPlaybackState(
            sourceUri: 'http://127.0.0.1:4444/ep2.mkv',
            position: Duration(seconds: 45),
            duration: Duration(seconds: 120),
            isPlaying: true,
          ),
        );
        engine.emit(
          const MediaPlaybackState(
            sourceUri: 'http://127.0.0.1:4444/ep2.mkv',
            position: Duration(seconds: 47),
            duration: Duration(seconds: 120),
            isPlaying: true,
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(writer.lastPositionByMediaId['episode-resumed'], 47000);

        // User explicitly seeks back to 2s after settling: must be saved.
        await controller.seekToPosition(const Duration(seconds: 2));
        await controller.flushPlaybackPositionNow();
        expect(writer.lastPositionByMediaId['episode-resumed'], 2000);
      },
    );

    testWidgets(
      'clipper preview seeks never overwrite the real playback position',
      (tester) async {
        final engine = FakeMediaEngine(duration: const Duration(seconds: 30));
        addTearDown(engine.dispose);
        final writer = InMemoryMediaMetadataWritePort();
        final container = ProviderContainer(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(engine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            playerMediaMetadataWritePortProvider.overrideWithValue(writer),
          ],
        );
        addTearDown(container.dispose);
        const request = PlayerLaunchRequest(
          mediaId: 'episode-clip',
          title: 'Episode Clip',
          sourceScheme: 'asset',
          sourceUri: 'assets/a.mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 1000,
              endMs: 3000,
              text: 'First cue',
            ),
            PlayerCueItem(
              index: 1,
              startMs: 6000,
              endMs: 9000,
              text: 'Second cue',
            ),
          ],
        );
        final keepAlive = container.listen(
          intensivePlayerControllerProvider(request),
          (_, __) {},
        );
        addTearDown(keepAlive.close);
        final controller =
            container.read(intensivePlayerControllerProvider(request).notifier);
        await tester.pump(const Duration(milliseconds: 100));
        await engine.seek(const Duration(seconds: 7));
        await engine.play();
        await tester.pump(const Duration(seconds: 1));
        expect(writer.lastPositionByMediaId['episode-clip'], 7000);

        // Enter clipper: it pauses and seeks to the active cue start (6s).
        controller.toggleClipperExpanded();
        await tester.pump(const Duration(milliseconds: 200));
        expect(engine.currentState.position, const Duration(seconds: 6));
        expect(
          writer.lastPositionByMediaId['episode-clip'],
          7000,
          reason: 'clipper preview cursor must not overwrite real progress',
        );

        // Closing clipper restores the saved 7s position (and keeps it saved).
        controller.toggleClipperExpanded();
        await tester.pump(const Duration(milliseconds: 300));
        expect(engine.currentState.position, const Duration(seconds: 7));
        expect(writer.lastPositionByMediaId['episode-clip'], 7000);
      },
    );

    testWidgets(
      'serialized persistence queue ensures newer writes wait for older in-flight writes and records durationMs',
      (tester) async {
        final engine = FakeMediaEngine(duration: const Duration(seconds: 90));
        addTearDown(engine.dispose);
        final writer = _ControllableMetadataWriter();
        final container = ProviderContainer(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(engine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            playerMediaMetadataWritePortProvider.overrideWithValue(writer),
          ],
        );
        addTearDown(container.dispose);

        const request = PlayerLaunchRequest(
          mediaId: 'episode-serial',
          title: 'Serial Episode',
          sourceScheme: 'asset',
          sourceUri: 'assets/a.mp4',
          cues: <PlayerCueItem>[],
        );
        final keepAlive = container.listen(
          intensivePlayerControllerProvider(request),
          (_, __) {},
        );
        addTearDown(keepAlive.close);
        final controller =
            container.read(intensivePlayerControllerProvider(request).notifier);
        await tester.pump(const Duration(milliseconds: 50));

        // First write (10s) starts and blocks in-flight.
        await engine.seek(const Duration(seconds: 10));
        await tester.pump();
        expect(writer.calls.length, 1);
        expect(writer.calls[0].positionMs, 10000);
        expect(writer.calls[0].durationMs, 90000);

        // Second write (25s) must queue behind the first instead of racing it.
        await engine.seek(const Duration(seconds: 25));
        final exitFuture = controller.handleExitPlayer();
        await tester.pump();
        expect(
          writer.calls.length,
          1,
          reason: 'second write must wait until first in-flight write completes',
        );

        writer.pending[0].complete();
        await tester.pump();
        expect(writer.calls.length, 2);
        expect(writer.calls[1].positionMs, 25000);
        expect(
          writer.calls[1].durationMs,
          isNull,
          reason: 'unchanged durationMs need not be rewritten every tick',
        );

        writer.pending[1].complete();
        await exitFuture;
      },
    );

    testWidgets(
      'handleExitPlayer is single-flight and idempotent, issues one pause/clear/flush, and suppresses redundant dispose cleanup',
      (tester) async {
        final inner = FakeMediaEngine(duration: const Duration(seconds: 90));
        final engine = _CountingMediaEngine(inner);
        addTearDown(inner.dispose);
        final writer = _ControllableMetadataWriter(autoComplete: true);
        final container = ProviderContainer(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(engine),
            audioSessionBridgeProvider.overrideWithValue(
              FakeAudioSessionBridge(),
            ),
            playerMediaMetadataWritePortProvider.overrideWithValue(writer),
          ],
        );

        const request = PlayerLaunchRequest(
          mediaId: 'episode-single-exit',
          title: 'Single Exit Episode',
          sourceScheme: 'asset',
          sourceUri: 'assets/single.mp4',
          cues: <PlayerCueItem>[],
        );
        final keepAlive = container.listen(
          intensivePlayerControllerProvider(request),
          (_, __) {},
        );
        final controller =
            container.read(intensivePlayerControllerProvider(request).notifier);
        await tester.pump(const Duration(milliseconds: 50));

        await inner.play();
        inner.advance(const Duration(seconds: 12));
        await tester.pump();

        // Hold pause in-flight and invoke handleExitPlayer twice concurrently.
        final pauseGate = Completer<void>();
        engine.pauseGate = pauseGate;
        engine.pauseCalls = 0;
        engine.clearAbLoopCalls = 0;
        writer.calls.clear();

        final exit1 = controller.handleExitPlayer();
        final exit2 = controller.handleExitPlayer();
        await tester.pump();
        expect(engine.pauseCalls, 1);
        expect(engine.clearAbLoopCalls, 1);

        pauseGate.complete();
        await Future.wait<void>(<Future<void>>[exit1, exit2]);
        await tester.pump();

        expect(engine.pauseCalls, 1);
        expect(engine.clearAbLoopCalls, 1);
        expect(writer.calls.length, 1);
        expect(writer.calls.single.positionMs, 12000);

        // Repeat call after completion must be an immediate no-op.
        engine.pauseGate = null;
        await controller.handleExitPlayer();
        expect(engine.pauseCalls, 1);
        expect(engine.clearAbLoopCalls, 1);
        expect(writer.calls.length, 1);

        // Disposing after a completed exit must NOT re-emit pause/clearAbLoop.
        keepAlive.close();
        container.dispose();
        await tester.pump(const Duration(milliseconds: 1));
        expect(engine.pauseCalls, 1);
        expect(engine.clearAbLoopCalls, 1);
        expect(writer.calls.length, 1);
      },
    );
  });
}
