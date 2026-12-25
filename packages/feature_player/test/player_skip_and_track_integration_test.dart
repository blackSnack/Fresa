import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

final class _ControllableMediaEngine implements IMediaEngine {
  final StreamController<MediaPlaybackState> _stateController =
      StreamController<MediaPlaybackState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  MediaPlaybackState _state = const MediaPlaybackState(
    duration: Duration(minutes: 45),
    audioTracks: <AudioTrackInfo>[
      AudioTrackInfo(id: '1', title: 'English (Main)', languageCode: 'en'),
      AudioTrackInfo(id: '2', title: 'Español (Dub)', languageCode: 'es'),
    ],
    activeAudioTrackId: '1',
  );

  final List<Duration> seeks = <Duration>[];
  int pauseCount = 0;

  void emitTick({
    required Duration position,
    Duration? duration,
    bool isPlaying = true,
    AbLoopRange? abLoop,
    bool clearAbLoop = false,
  }) {
    _state = _state.copyWith(
      position: position,
      duration: duration ?? _state.duration,
      isPlaying: isPlaying,
      abLoop: abLoop,
      clearAbLoop: clearAbLoop,
    );
    _stateController.add(_state);
    _positionController.add(position);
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
    _state = _state.copyWith(sourceUri: uri, position: initialPosition);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> play() async {
    _state = _state.copyWith(isPlaying: true);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    pauseCount++;
    _state = _state.copyWith(isPlaying: false);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    seeks.add(position);
    _state = _state.copyWith(position: position);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async {
    _state = _state.copyWith(rate: rate);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) async {
    _state = _state.copyWith(activeAudioTrackId: trackId);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async {
    _state = _state.copyWith(abLoop: AbLoopRange(start: start, end: end));
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> clearAbLoop() async {
    _state = _state.copyWith(clearAbLoop: true);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async =>
      const Err<CapturedFrame, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'not supported'),
      );

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _positionController.close();
  }
}

void main() {
  group('IntensivePlayerController skip intro/outro integration (D39–D43)', () {
    test(
      'auto-skips intro on fresh open, advances on outro in continuous play, and suppresses during AB loop and manual seek',
      () async {
        final engine = _ControllableMediaEngine();
        final persistence = InMemoryTrackAndSkipPersistence(
          skipConfigsByMedia: <String, SkipIntroOutroConfig>{
            'ep1': SkipIntroOutroConfig(
              introDurationMs: 90 * 1000,
              outroDurationMs: 120 * 1000,
            ),
          },
        );
        var advanced = 0;

        const req = PlayerLaunchRequest(
          mediaId: 'ep1',
          title: 'Episode 1',
          sourceScheme: 'local',
          sourceUri: '/ep1.mp4',
          containerId: 'series-1',
          nextEpisodeId: 'ep2',
          skipIntroMs: 90 * 1000,
          skipOutroMs: 120 * 1000,
          cues: <PlayerCueItem>[
            PlayerCueItem(index: 0, startMs: 0, endMs: 5000, text: 'Hello'),
          ],
        );

        final controller = IntensivePlayerController(
          engine: engine,
          request: req,
          trackAndSkipPersistence: persistence,
          onAdvanceToNextEpisode: () => advanced++,
        );
        addTearDown(() {
          controller.dispose();
          unawaited(engine.dispose());
        });

        await Future<void>.delayed(Duration.zero);
        expect(engine.seeks, contains(const Duration(seconds: 90)));

        // AB loop suppresses outro advance.
        engine.emitTick(
          position: const Duration(minutes: 43, seconds: 5),
          abLoop: const AbLoopRange(
            start: Duration(minutes: 42),
            end: Duration(minutes: 44),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(advanced, 0);

        // Clearing AB loop and manually seeking into outro suppresses advance.
        engine.emitTick(
          position: const Duration(minutes: 42),
          clearAbLoop: true,
          isPlaying: true,
        );
        await Future<void>.delayed(Duration.zero);
        await controller.seekToPosition(const Duration(minutes: 43, seconds: 10));
        engine.emitTick(
          position: const Duration(minutes: 43, seconds: 15),
          isPlaying: true,
        );
        await Future<void>.delayed(Duration.zero);
        expect(advanced, 0);

        // Seeking back into main content re-arms outro advance for continuous play.
        await controller.seekToPosition(const Duration(minutes: 20));
        await Future<void>.delayed(Duration.zero);
        engine.emitTick(
          position: const Duration(minutes: 43),
          isPlaying: true,
        );
        await Future<void>.delayed(Duration.zero);
        expect(advanced, 1);
      },
    );
  });

  testWidgets(
    'IntensivePlayerView header more icon opens centered SkipIntroOutroDialog and persists series batch',
    (tester) async {
      final engine = _ControllableMediaEngine();
      final persistence = InMemoryTrackAndSkipPersistence(
        seriesCandidatesByContainer: const <String, List<SeriesAudioEpisodeCandidate>>{
          'series-1': <SeriesAudioEpisodeCandidate>[
            SeriesAudioEpisodeCandidate(episodeId: 'ep1', tracks: <AudioTrackDescriptor>[]),
            SeriesAudioEpisodeCandidate(episodeId: 'ep2', tracks: <AudioTrackDescriptor>[]),
          ],
        },
      );
      addTearDown(engine.dispose);

      const req = PlayerLaunchRequest(
        mediaId: 'ep1',
        title: 'Episode 1',
        sourceScheme: 'local',
        sourceUri: '/ep1.mp4',
        containerId: 'series-1',
        nextEpisodeId: 'ep2',
        cues: <PlayerCueItem>[
          PlayerCueItem(index: 0, startMs: 0, endMs: 5000, text: 'Hello'),
        ],
      );

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(engine),
            playerTrackAndSkipPersistenceProvider.overrideWithValue(persistence),
            audioSessionBridgeProvider
                .overrideWithValue(FakeAudioSessionBridge()),
            shadowAudioRecorderProvider.overrideWith((ref) {
              final rec = SimulatedShadowAudioRecorder();
              ref.onDispose(() => unawaited(rec.dispose()));
              return rec;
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
                  request: req,
                  onBack: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Advance playback to 43:00 of a 45:00 episode.
      engine.emitTick(position: const Duration(minutes: 43), isPlaying: false);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('player_more_menu_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('跳过片头片尾'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('player_more_skip_item')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('skip_intro_outro_dialog')),
        findsOneWidget,
      );

      // Capture outro duration using live position: 45:00 - 43:00 = 02:00.
      await tester.tap(
        find.byKey(const ValueKey<String>('skip_outro_use_current_btn')),
      );
      await tester.pumpAndSettle();

      // Explicit batch apply to series.
      await tester.tap(
        find.byKey(const ValueKey<String>('skip_apply_series_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('skip_apply_series_confirm_btn')),
      );
      await tester.pumpAndSettle();

      final ep2Skip = (await persistence.loadSkipConfig('ep2')).valueOrNull!;
      expect(ep2Skip.outroDurationMs, 2 * 60 * 1000);
      expect(ep2Skip.outroStartMsFor(50 * 60 * 1000), 48 * 60 * 1000);
    },
  );

  test('PlayerLaunchRequest equality distinguishes skip and auto-advance fields', () {
    const base = PlayerLaunchRequest(
      mediaId: 'ep1',
      title: 'Ep 1',
      sourceScheme: 'local',
      sourceUri: '/ep1.mp4',
      cues: <PlayerCueItem>[],
      containerId: 's1',
      skipIntroMs: 0,
      skipOutroMs: 0,
      nextEpisodeId: 'ep2',
      autoAdvanceFromPreviousOutro: false,
    );
    const autoAdv = PlayerLaunchRequest(
      mediaId: 'ep1',
      title: 'Ep 1',
      sourceScheme: 'local',
      sourceUri: '/ep1.mp4',
      cues: <PlayerCueItem>[],
      containerId: 's1',
      skipIntroMs: 0,
      skipOutroMs: 0,
      nextEpisodeId: 'ep2',
      autoAdvanceFromPreviousOutro: true,
    );
    expect(base == autoAdv, isFalse);
    expect(base.hashCode == autoAdv.hashCode, isFalse);
  });
}
