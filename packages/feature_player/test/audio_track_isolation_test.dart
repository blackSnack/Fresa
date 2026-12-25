import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_player_ports.dart';

final class _SharedSwitchingEngine implements IMediaEngine {
  final StreamController<MediaPlaybackState> _stateController =
      StreamController<MediaPlaybackState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  MediaPlaybackState _state = const MediaPlaybackState();
  Completer<void>? nextOpenGate;
  bool emitTracksOnOpen = false;
  List<AudioTrackInfo> tracksToEmitOnOpen = const <AudioTrackInfo>[];

  void seedLoaded({
    required String uri,
    required List<AudioTrackInfo> tracks,
    String? activeTrackId,
    Duration duration = const Duration(seconds: 30),
  }) {
    _state = MediaPlaybackState(
      sourceUri: uri,
      duration: duration,
      audioTracks: tracks,
      activeAudioTrackId: activeTrackId ?? (tracks.isNotEmpty ? tracks.first.id : null),
      isPlaying: true,
    );
    _stateController.add(_state);
  }

  void emitRaw(MediaPlaybackState next) {
    _state = next;
    _stateController.add(next);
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
    final gate = nextOpenGate;
    nextOpenGate = null;
    if (gate != null) {
      await gate.future;
    }
    _state = MediaPlaybackState(
      sourceUri: uri,
      position: initialPosition,
      duration: const Duration(seconds: 30),
      isPlaying: false,
      audioTracks: emitTracksOnOpen ? tracksToEmitOnOpen : const <AudioTrackInfo>[],
      activeAudioTrackId: emitTracksOnOpen && tracksToEmitOnOpen.isNotEmpty
          ? tracksToEmitOnOpen.first.id
          : null,
    );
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
    _state = _state.copyWith(isPlaying: false);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    _state = _state.copyWith(position: position);
    _stateController.add(_state);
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
        EchoError(code: EchoErrorCode.unknown, message: 'unsupported'),
      );

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _positionController.close();
  }
}

final class _RecordingTrackPersistence implements TrackAndSkipPersistencePort {
  final Map<String, List<MediaAudioTrackSettingRecord>> rowsByMedia =
      <String, List<MediaAudioTrackSettingRecord>>{};
  final Map<String, String> selectedByMedia = <String, String>{};
  final List<MediaAudioTrackSettingRecord> writes =
      <MediaAudioTrackSettingRecord>[];
  Completer<void>? loadSettingsGate;
  Completer<void>? onLoadSettingsEntered;

  @override
  Future<Result<EpisodeLaunchSkipContext, EchoError>> loadEpisodeLaunchContext(
    String mediaId,
  ) async =>
      const Ok<EpisodeLaunchSkipContext, EchoError>(EpisodeLaunchSkipContext());

  @override
  Future<Result<String?, EchoError>> loadSelectedAudioTrackId(
    String mediaId,
  ) async =>
      Ok<String?, EchoError>(selectedByMedia[mediaId]);

  @override
  Future<Result<List<MediaAudioTrackSettingRecord>, EchoError>>
      loadAudioTrackSettings(String mediaId) async {
    if (onLoadSettingsEntered != null && !onLoadSettingsEntered!.isCompleted) {
      onLoadSettingsEntered!.complete();
    }
    final gate = loadSettingsGate;
    loadSettingsGate = null;
    if (gate != null) {
      await gate.future;
    }
    return Ok<List<MediaAudioTrackSettingRecord>, EchoError>(
      List<MediaAudioTrackSettingRecord>.from(
        rowsByMedia[mediaId] ?? const <MediaAudioTrackSettingRecord>[],
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> saveAudioTrackSetting(
    MediaAudioTrackSettingRecord setting, {
    bool selectAsActive = false,
  }) async {
    writes.add(setting);
    final list = rowsByMedia.putIfAbsent(
      setting.mediaId,
      () => <MediaAudioTrackSettingRecord>[],
    );
    list.removeWhere((r) => r.trackId == setting.trackId);
    list.add(setting);
    if (selectAsActive) {
      selectedByMedia[setting.mediaId] = setting.trackId;
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<SeriesAudioEpisodeCandidate>, EchoError>>
      loadSeriesAudioCandidates(String containerId) async =>
          const Ok<List<SeriesAudioEpisodeCandidate>, EchoError>(
            <SeriesAudioEpisodeCandidate>[],
          );

  @override
  Future<Result<SeriesAudioBatchOutcome, EchoError>>
      applySeriesAudioTrackConfig({
    required String containerId,
    required AudioTrackConfig sourceConfig,
    required Map<String, String> resolvedTrackIdsByEpisode,
  }) async =>
          const Ok<SeriesAudioBatchOutcome, EchoError>(
            SeriesAudioBatchOutcome(
              updatedEpisodeCount: 0,
              skippedEpisodeCount: 0,
            ),
          );

  @override
  Future<Result<SkipIntroOutroConfig, EchoError>> loadSkipConfig(
    String mediaId,
  ) async =>
      const Ok<SkipIntroOutroConfig, EchoError>(SkipIntroOutroConfig.disabled);

  @override
  Future<Result<void, EchoError>> saveSkipConfig(
    String mediaId,
    SkipIntroOutroConfig config,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<int, EchoError>> applySeriesSkipConfig({
    required String containerId,
    required SkipIntroOutroConfig config,
  }) async =>
      const Ok<int, EchoError>(0);
}

void main() {
  const tracksA = <AudioTrackInfo>[
    AudioTrackInfo(id: '1', title: 'English 440Hz', languageCode: 'eng'),
    AudioTrackInfo(id: '2', title: 'Japanese 880Hz', languageCode: 'jpn'),
  ];
  const tracksB = <AudioTrackInfo>[
    AudioTrackInfo(id: '1', title: 'Mono Dialogue', languageCode: 'und'),
  ];
  const reqA = PlayerLaunchRequest(
    mediaId: 'clip_test_dual_audio',
    title: 'Dual Audio',
    sourceScheme: 'local',
    sourceUri: '/dual.mkv',
    cues: <PlayerCueItem>[],
  );
  const reqB = PlayerLaunchRequest(
    mediaId: 'a85edd75-c755-41ea-af1e-c5ec50025167',
    title: 'dialogue_no_subtitles',
    sourceScheme: 'local',
    sourceUri: '/dialogue_no_subs.mp4',
    cues: <PlayerCueItem>[],
  );

  Future<void> flushMicrotasks() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test(
    'rapid A -> B switch never writes dual-audio tracks from A into media B (P2 #12)',
    () async {
      final engine = _SharedSwitchingEngine();
      final persistence = _RecordingTrackPersistence();
      addTearDown(engine.dispose);

      // Media A is currently playing on the shared engine.
      engine.seedLoaded(uri: reqA.playableUri, tracks: tracksA);
      final controllerA = IntensivePlayerController(
        engine: engine,
        request: reqA,
        trackAndSkipPersistence: persistence,
      );
      await flushMicrotasks();

      // Switch rapidly to Media B while Media B's open is still in flight.
      final openBGate = Completer<void>();
      engine.nextOpenGate = openBGate;
      engine.emitTracksOnOpen = true;
      engine.tracksToEmitOnOpen = tracksB;

      // Dispose A (emits pause() carrying A's stale tracks) right around B creation.
      final controllerB = IntensivePlayerController(
        engine: engine,
        request: reqB,
        trackAndSkipPersistence: persistence,
      );
      addTearDown(controllerB.dispose);
      controllerA.dispose();

      // Extra stale emission from A while B is still opening.
      engine.emitRaw(
        const MediaPlaybackState(
          sourceUri: '/dual.mkv',
          isPlaying: false,
          duration: Duration(seconds: 30),
          audioTracks: tracksA,
          activeAudioTrackId: '1',
        ),
      );
      await flushMicrotasks();

      // Media B must have zero tracks leaked from Media A.
      expect(
        persistence.rowsByMedia[reqB.mediaId] ?? const <MediaAudioTrackSettingRecord>[],
        isEmpty,
      );
      expect(controllerB.audioTrackController.state.tracks, isEmpty);

      // Finish opening Media B; only B's real track may persist under B.
      openBGate.complete();
      await flushMicrotasks();
      final bRows = persistence.rowsByMedia[reqB.mediaId] ?? const <MediaAudioTrackSettingRecord>[];
      expect(bRows.map((r) => r.title).toList(), <String>['Mono Dialogue']);
    },
  );

  test(
    'reverse B -> A and rapid A -> B -> A same-URI ping-pong isolate tracks cleanly and restore A DSP',
    () async {
      final engine = _SharedSwitchingEngine();
      final persistence = _RecordingTrackPersistence()
        ..rowsByMedia[reqA.mediaId] = const <MediaAudioTrackSettingRecord>[
          MediaAudioTrackSettingRecord(
            mediaId: 'clip_test_dual_audio',
            trackId: '2',
            delayMs: 150,
            gainDb: 4,
            languageCode: 'jpn',
            title: 'Japanese 880Hz',
            updatedAt: 100,
          ),
        ]
        ..selectedByMedia[reqA.mediaId] = '2';
      addTearDown(engine.dispose);

      // Start on B.
      engine.seedLoaded(uri: reqB.playableUri, tracks: tracksB);
      final openAGate = Completer<void>();
      engine.nextOpenGate = openAGate;
      engine.emitTracksOnOpen = true;
      engine.tracksToEmitOnOpen = tracksA;

      final controllerA1 = IntensivePlayerController(
        engine: engine,
        request: reqA,
        trackAndSkipPersistence: persistence,
      );
      await flushMicrotasks();
      // While A1's open is pending, B's tracks must NOT leak into A1.
      expect(
        controllerA1.audioTrackController.state.tracks,
        isEmpty,
      );
      expect(
        persistence.writes.where((w) => w.mediaId == reqA.mediaId && w.title == 'Mono Dialogue'),
        isEmpty,
      );

      // Finish A1, dispose immediately, and re-open same URI as A2 while A1's tracks linger.
      openAGate.complete();
      await flushMicrotasks();
      expect(controllerA1.audioTrackController.state.activeTrackId, '2');
      expect(controllerA1.audioTrackController.state.activeConfig?.delayMs, 150);
      expect(controllerA1.audioTrackController.state.activeConfig?.gainDb, 4);

      final openA2Gate = Completer<void>();
      engine.nextOpenGate = openA2Gate;
      final controllerA2 = IntensivePlayerController(
        engine: engine,
        request: reqA,
        trackAndSkipPersistence: persistence,
      );
      addTearDown(controllerA2.dispose);
      controllerA1.dispose();
      await flushMicrotasks();
      expect(controllerA2.audioTrackController.state.tracks, isEmpty);

      openA2Gate.complete();
      await flushMicrotasks();
      expect(controllerA2.audioTrackController.state.tracks, hasLength(2));
      expect(controllerA2.audioTrackController.state.activeTrackId, '2');
      expect(
        persistence.writes.where((w) => w.mediaId == reqA.mediaId && w.title == 'Mono Dialogue'),
        isEmpty,
      );
    },
  );

  test(
    'workspace switch mid-flight aborts pending discovered track persistence even if switched back',
    () async {
      final engine = _SharedSwitchingEngine();
      final persistence = _RecordingTrackPersistence();
      final container = ProviderContainer(
        overrides: <Override>[
          ...requiredFakePlayerPortOverrides(),
          audioSessionBridgeProvider
              .overrideWithValue(FakeAudioSessionBridge()),
          playerMediaEngineProvider.overrideWithValue(engine),
          playerTrackAndSkipPersistenceProvider.overrideWithValue(persistence),
          playerActiveLibraryIdProvider.overrideWith((_) => StudyLibraryId.en),
        ],
      );
      final gate = Completer<void>();
      addTearDown(() async {
        if (!gate.isCompleted) gate.complete();
        container.dispose();
        await engine.dispose();
      });

      final sub = container.listen(
        intensivePlayerControllerProvider(reqA),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);
      await flushMicrotasks();

      // Pause the discovered-metadata load mid-flight.
      final entered = Completer<void>();
      persistence.onLoadSettingsEntered = entered;
      persistence.loadSettingsGate = gate;

      engine.emitRaw(
        MediaPlaybackState(
          sourceUri: reqA.playableUri,
          duration: const Duration(seconds: 30),
          audioTracks: tracksA,
          activeAudioTrackId: '1',
        ),
      );
      await entered.future;

      // Switch workspace en -> ja -> en while write is still paused.
      container.read(playerActiveLibraryIdProvider.notifier).state =
          StudyLibraryId.ja;
      container.read(playerActiveLibraryIdProvider.notifier).state =
          StudyLibraryId.en;

      gate.complete();
      await flushMicrotasks();
      expect(persistence.writes, isEmpty);
    },
  );

  test(
    'disposed AudioTrackSessionController drops pending load and mutation writes',
    () async {
      final persistence = _RecordingTrackPersistence();
      final entered = Completer<void>();
      final gate = Completer<void>();
      persistence.onLoadSettingsEntered = entered;
      persistence.loadSettingsGate = gate;

      final session = AudioTrackSessionController(
        mediaId: reqB.mediaId,
        tracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(id: '1', title: 'Track 1', languageCode: 'eng'),
        ],
        persistence: persistence,
      );

      final loadFuture = session.load();
      await entered.future;
      final disposeFuture = session.dispose();
      gate.complete();
      final loadRes = await loadFuture;
      await disposeFuture;

      expect(persistence.writes, isEmpty);
      expect(loadRes.errorOrNull?.code, EchoErrorCode.cancelled);
    },
  );
}
