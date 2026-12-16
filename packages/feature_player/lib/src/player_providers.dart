import 'dart:async';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'media_kit_engine_adapter.dart';
import 'player_models.dart';
import 'subtitle_track_manager_sheet.dart';

/// Cross-platform audio session bridge seam (iOS AVAudioSession & Windows WASAPI).
final audioSessionBridgeProvider = Provider<AudioSessionPlatformBridge>((ref) {
  return FakeAudioSessionBridge();
});

/// Live microphone PCM recorder seam for Shadowing Studio.
final shadowAudioRecorderProvider = Provider<ShadowAudioRecorder>((ref) {
  final recorder = SimulatedShadowAudioRecorder(emitInitialBurst: true);
  ref.onDispose(() {
    unawaited(recorder.dispose());
  });
  return recorder;
});

/// Preferred Windows WASAPI / platform input device ID synced with Settings.
final selectedAudioInputDeviceIdProvider =
    StateProvider<String?>((ref) => null);

/// Preferred Windows WASAPI / platform output device ID synced with Settings.
final selectedAudioOutputDeviceIdProvider =
    StateProvider<String?>((ref) => null);

/// Shared [ShadowingEngine] managing Anti-HFP routing, PCM waveform, repeat N,
/// echo auto-pause, and silence skipping.
final shadowingEngineProvider = Provider<ShadowingEngine>((ref) {
  final bridge = ref.watch(audioSessionBridgeProvider);
  final recorder = ref.watch(shadowAudioRecorderProvider);
  final inputId = ref.watch(selectedAudioInputDeviceIdProvider);
  final outputId = ref.watch(selectedAudioOutputDeviceIdProvider);
  final engine = ShadowingEngine(
    audioSessionBridge: bridge,
    recorder: recorder,
    config: ShadowingConfig(
      preferredInputDeviceId: inputId,
      preferredOutputDeviceId: outputId,
    ),
  );
  ref.onDispose(() {
    unawaited(engine.dispose());
  });
  return engine;
});

/// Shared media engine seam overridden at app root (`MediaKitEngineAdapter`)
/// or in tests (`FakeMediaEngine`).
final playerMediaEngineProvider = Provider<IMediaEngine>((ref) {
  final engine = MediaKitEngineAdapter();
  ref.onDispose(() {
    unawaited(engine.dispose());
  });
  return engine;
});

/// Optional database seam for subtitle & vocabulary persistence inside [IntensivePlayerView].
/// Defaults to `null` so isolated player widget tests only needing playback do
/// not have to override it.
final playerDatabaseProvider = Provider<EchoDatabase?>((ref) => null);

/// Optional cross-feature domain event bus seam.
final playerEventBusProvider = Provider<DomainEventBus?>((ref) => null);

/// Subtitle repository derived from [playerDatabaseProvider] when available.
final subtitleRepositoryProvider = Provider<SubtitleRepository?>((ref) {
  final db = ref.watch(playerDatabaseProvider);
  if (db == null) return null;
  return SubtitleRepository(db: db);
});

/// Configurable Echo Speak cloud gateway base URL (empty until configured in Settings).
final subtitleGatewayBaseUrlProvider = StateProvider<String>(
  (ref) => '',
);

/// Shared HTTP client seam for gateway requests.
final subtitleGatewayHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Online subtitle search & translation gateway client.
final subtitleGatewayClientProvider = Provider<SubtitleGatewayClient>((ref) {
  return HttpSubtitleGatewayClient(
    baseUrl: ref.watch(subtitleGatewayBaseUrlProvider),
    httpClient: ref.watch(subtitleGatewayHttpClientProvider),
  );
});

/// Cached secondary Smart Translation service derived from repository & gateway.
final smartTranslationServiceProvider =
    Provider<SmartTranslationService?>((ref) {
  final repo = ref.watch(subtitleRepositoryProvider);
  if (repo == null) return null;
  return SmartTranslationService(
    repository: repo,
    gateway: ref.watch(subtitleGatewayClientProvider),
  );
});

/// Platform local subtitle file picker seam; defaults to returning `null`.
final localSubtitlePickerProvider = Provider<LocalSubtitlePicker>((ref) {
  return () async => null;
});

/// Compact offline SQLite English dictionary (zero external runtime calls).
final coreEnDictionaryProvider = Provider<CoreEnDictionary>((ref) {
  final dict = CoreEnDictionary.inMemory();
  ref.onDispose(dict.dispose);
  return dict;
});

/// CEFR threshold + lemmatization analyzer.
final cefrAnalyzerProvider = Provider<CefrAnalyzer>((ref) {
  return CefrAnalyzer(dictionary: ref.watch(coreEnDictionaryProvider));
});

/// Offline UK/US pronunciation TTS seam (override on device or with Fake in tests).
final pronunciationSpeakerProvider = Provider<PronunciationSpeaker>((ref) {
  final speaker = FakePronunciationSpeaker();
  ref.onDispose(() {
    unawaited(speaker.stop());
  });
  return speaker;
});

/// Language profile & flashcard collector service derived from [playerDatabaseProvider].
final languageProfileServiceProvider = Provider<LanguageProfileService?>((ref) {
  final db = ref.watch(playerDatabaseProvider);
  if (db == null) return null;
  return LanguageProfileService(
    db: db,
    eventBus: ref.watch(playerEventBusProvider),
  );
});

/// Content-addressed blob storage seam derived from [playerDatabaseProvider].
final casAssetStoreProvider = Provider<CasAssetStore?>((ref) {
  final db = ref.watch(playerDatabaseProvider);
  if (db == null) return null;
  return CasAssetStore(db: db);
});

/// Audio stripper seam producing ~80KB 64kbps M4A clip segments.
final audioExtractorProvider = Provider<AudioExtractor>((ref) {
  return StubM4aAudioExtractor();
});

/// Orchestrates clip audio extraction, CAS storage, and multi-module sync.
final clipRepositoryProvider = Provider<ClipRepository?>((ref) {
  final db = ref.watch(playerDatabaseProvider);
  final store = ref.watch(casAssetStoreProvider);
  if (db == null || store == null) return null;
  return ClipRepository(
    db: db,
    casStore: store,
    extractor: ref.watch(audioExtractorProvider),
    eventBus: ref.watch(playerEventBusProvider),
  );
});

/// Active CEFR threshold for the player's target subtitle language (default B1).
final activeCefrLevelProvider = StateProvider<CefrLevel>((ref) => CefrLevel.b1);

/// Active vocabulary recognition switches (`autoAddToFlashcards` defaults OFF).
final vocabRecognitionPrefsProvider = StateProvider<VocabRecognitionPrefs>(
  (ref) => const VocabRecognitionPrefs.defaults(),
);

/// Presentation state for [IntensivePlayerView].
final class PlayerUiState {
  const PlayerUiState({
    required this.launchRequest,
    required this.playback,
    this.activeCueIndex = 0,
    this.displayMode = PlayerSubtitleDisplayMode.bilingual,
    this.isSubtitleHidden = false,
    this.isSingleLoopEnabled = false,
    this.selectedWord,
    this.popoverWord,
    this.isCurrentCueBookmarked = false,
    this.iphoneTranscriptMode = false,
    this.isClipperExpanded = false,
    this.isShadowingExpanded = false,
    this.shadowingState = const ShadowingSessionState(),
    this.rateBeforeTempSlow,
  });

  final PlayerLaunchRequest launchRequest;
  final MediaPlaybackState playback;
  final int activeCueIndex;
  final PlayerSubtitleDisplayMode displayMode;
  final bool isSubtitleHidden;
  final bool isSingleLoopEnabled;
  final String? selectedWord;
  /// Word currently shown in the phone-only floating dictionary popover.
  final String? popoverWord;
  final bool isCurrentCueBookmarked;
  final bool iphoneTranscriptMode;
  final bool isClipperExpanded;
  final bool isShadowingExpanded;
  final ShadowingSessionState shadowingState;
  final double? rateBeforeTempSlow;

  PlayerCueItem? get activeCue {
    final cues = launchRequest.cues;
    if (cues.isEmpty) return null;
    final idx = activeCueIndex.clamp(0, cues.length - 1);
    return cues[idx];
  }

  PlayerUiState copyWith({
    PlayerLaunchRequest? launchRequest,
    MediaPlaybackState? playback,
    int? activeCueIndex,
    PlayerSubtitleDisplayMode? displayMode,
    bool? isSubtitleHidden,
    bool? isSingleLoopEnabled,
    String? selectedWord,
    bool clearSelectedWord = false,
    String? popoverWord,
    bool clearPopoverWord = false,
    bool? isCurrentCueBookmarked,
    bool? iphoneTranscriptMode,
    bool? isClipperExpanded,
    bool? isShadowingExpanded,
    ShadowingSessionState? shadowingState,
    double? rateBeforeTempSlow,
    bool clearRateBeforeTempSlow = false,
  }) {
    return PlayerUiState(
      launchRequest: launchRequest ?? this.launchRequest,
      playback: playback ?? this.playback,
      activeCueIndex: activeCueIndex ?? this.activeCueIndex,
      displayMode: displayMode ?? this.displayMode,
      isSubtitleHidden: isSubtitleHidden ?? this.isSubtitleHidden,
      isSingleLoopEnabled: isSingleLoopEnabled ?? this.isSingleLoopEnabled,
      selectedWord:
          clearSelectedWord ? null : (selectedWord ?? this.selectedWord),
      popoverWord:
          clearPopoverWord ? null : (popoverWord ?? this.popoverWord),
      isCurrentCueBookmarked:
          isCurrentCueBookmarked ?? this.isCurrentCueBookmarked,
      iphoneTranscriptMode: iphoneTranscriptMode ?? this.iphoneTranscriptMode,
      isClipperExpanded: isClipperExpanded ?? this.isClipperExpanded,
      isShadowingExpanded: isShadowingExpanded ?? this.isShadowingExpanded,
      shadowingState: shadowingState ?? this.shadowingState,
      rateBeforeTempSlow: clearRateBeforeTempSlow
          ? null
          : (rateBeforeTempSlow ?? this.rateBeforeTempSlow),
    );
  }
}

/// Controller bridging [IMediaEngine] streams with cue navigation and UI state.
final class IntensivePlayerController extends StateNotifier<PlayerUiState> {
  IntensivePlayerController({
    required this.engine,
    required PlayerLaunchRequest request,
    ShadowingEngine? shadowingEngine,
  })  : _shadowingEngine = shadowingEngine,
        super(
          PlayerUiState(
            launchRequest: request,
            playback: engine.currentState,
            activeCueIndex: _cueIndexAtPosition(
              request.cues,
              request.initialPositionMs,
            ),
            shadowingState:
                shadowingEngine?.state ?? const ShadowingSessionState(),
          ),
        ) {
    _stateSub = engine.stateStream.listen(_onPlaybackState);
    _shadowSub = _shadowingEngine?.stateStream.listen((nextShadow) {
      state = state.copyWith(shadowingState: nextShadow);
    });
    unawaited(
      engine.open(
        request.playableUri,
        initialPosition: Duration(milliseconds: request.initialPositionMs),
        httpHeaders: request.httpHeaders,
      ),
    );
  }

  final IMediaEngine engine;
  final ShadowingEngine? _shadowingEngine;
  StreamSubscription<MediaPlaybackState>? _stateSub;
  StreamSubscription<ShadowingSessionState>? _shadowSub;

  void _onPlaybackState(MediaPlaybackState next) {
    final posMs = next.position.inMilliseconds;
    final cues = state.launchRequest.cues;
    final naturalIdx = cues.isEmpty ? 0 : _cueIndexAtPosition(cues, posMs);
    final prevIdx = state.activeCueIndex;
    final prevCue = state.activeCue;
    final holdingFinishedCue = prevCue != null &&
        cues.isNotEmpty &&
        posMs >= prevCue.endMs &&
        (naturalIdx == prevIdx ||
            (naturalIdx > prevIdx && posMs < cues[naturalIdx].startMs));
    final evalIdx = holdingFinishedCue ? prevIdx : naturalIdx;

    final shadow = _shadowingEngine;
    var resolvedIdx =
        (holdingFinishedCue && (shadow?.state.isWaitingForEcho ?? false))
            ? prevIdx
            : naturalIdx;
    if (shadow != null && cues.isNotEmpty) {
      final spans = cues
          .map(
            (c) => ShadowingCueSpan(
              index: c.index,
              startMs: c.startMs,
              endMs: c.endMs,
            ),
          )
          .toList(growable: false);
      final directive = shadow.evaluatePositionTick(
        positionMs: posMs,
        cues: spans,
        activeCueIndex: evalIdx,
        isPlaying: next.isPlaying,
      );
      switch (directive.kind) {
        case ShadowPlaybackDirectiveKind.none:
          break;
        case ShadowPlaybackDirectiveKind.seekAndPlay:
          resolvedIdx = evalIdx;
          final target = directive.targetPositionMs;
          if (target != null) {
            unawaited(engine.seek(Duration(milliseconds: target)));
            if (!next.isPlaying) {
              unawaited(engine.play());
            }
          }
        case ShadowPlaybackDirectiveKind.pauseForEcho:
          resolvedIdx = evalIdx;
          unawaited(engine.pause());
        case ShadowPlaybackDirectiveKind.skipSilenceTo:
          final target = directive.targetPositionMs;
          if (target != null) {
            unawaited(engine.seek(Duration(milliseconds: target)));
          }
      }
    }

    state = state.copyWith(
      playback: next,
      activeCueIndex: resolvedIdx,
    );
  }

  static int _cueIndexAtPosition(List<PlayerCueItem> cues, int posMs) {
    if (cues.isEmpty) return 0;
    for (var i = 0; i < cues.length; i++) {
      if (posMs >= cues[i].startMs && posMs <= cues[i].endMs) {
        return i;
      }
    }
    for (var i = 0; i < cues.length; i++) {
      if (cues[i].startMs >= posMs) {
        return i;
      }
    }
    return cues.length - 1;
  }

  Future<void> togglePlayPause() async {
    if (state.playback.isPlaying) {
      await engine.pause();
    } else {
      await engine.play();
    }
  }

  Future<void> jumpToCue(int index) async {
    final cues = state.launchRequest.cues;
    if (cues.isEmpty) return;
    final clamped = index.clamp(0, cues.length - 1);
    final cue = cues[clamped];
    state = state.copyWith(activeCueIndex: clamped);
    await engine.seek(Duration(milliseconds: cue.startMs));
    if (state.isSingleLoopEnabled) {
      await engine.setAbLoop(
        Duration(milliseconds: cue.startMs),
        Duration(milliseconds: cue.endMs),
      );
    }
  }

  Future<void> stepCue(int delta) async {
    await jumpToCue(state.activeCueIndex + delta);
  }

  Future<void> toggleSingleCueLoop() async {
    final cue = state.activeCue;
    if (cue == null) return;
    if (state.isSingleLoopEnabled) {
      await engine.clearAbLoop();
      state = state.copyWith(isSingleLoopEnabled: false);
    } else {
      final res = await engine.setAbLoop(
        Duration(milliseconds: cue.startMs),
        Duration(milliseconds: cue.endMs),
      );
      if (res.isOk) {
        state = state.copyWith(isSingleLoopEnabled: true);
      }
    }
  }

  Future<void> setSpeed(double rate) async {
    await engine.setRate(rate);
  }

  Future<void> beginTempSlowSpeed() async {
    if (state.rateBeforeTempSlow != null) return;
    final prev = state.playback.rate;
    state = state.copyWith(rateBeforeTempSlow: prev);
    await engine.setRate(0.7);
  }

  Future<void> endTempSlowSpeed() async {
    final prev = state.rateBeforeTempSlow;
    if (prev == null) return;
    state = state.copyWith(clearRateBeforeTempSlow: true);
    await engine.setRate(prev);
  }

  void cycleDisplayMode() {
    state = state.copyWith(displayMode: state.displayMode.next());
  }

  void toggleSubtitleHidden() {
    state = state.copyWith(isSubtitleHidden: !state.isSubtitleHidden);
  }

  void toggleBlindModeShortcut() {
    final next = state.displayMode == PlayerSubtitleDisplayMode.blind
        ? PlayerSubtitleDisplayMode.bilingual
        : PlayerSubtitleDisplayMode.blind;
    state = state.copyWith(displayMode: next);
  }

  void toggleIphoneTranscriptMode() {
    state = state.copyWith(iphoneTranscriptMode: !state.iphoneTranscriptMode);
  }

  void toggleClipperExpanded() {
    state = state.copyWith(isClipperExpanded: !state.isClipperExpanded);
  }

  void toggleShadowingExpanded() {
    state = state.copyWith(isShadowingExpanded: !state.isShadowingExpanded);
  }

  Future<void> toggleShadowRecording() async {
    final shadow = _shadowingEngine;
    if (shadow == null) return;
    if (shadow.state.isRecording) {
      await shadow.stopRecording();
      return;
    }
    if (state.playback.isPlaying) {
      await engine.pause();
    }
    await shadow.startRecording(cueIndex: state.activeCueIndex);
  }

  Future<void> playOriginalForShadowComparison() async {
    final cue = state.activeCue;
    if (cue == null) return;
    _shadowingEngine?.playOriginal(state.activeCueIndex);
    await engine.seek(Duration(milliseconds: cue.startMs));
    await engine.play();
  }

  Future<void> resumeAfterEchoPause() async {
    _shadowingEngine?.resumeAfterEcho();
    await engine.play();
  }

  Future<void> selectWord(String word) async {
    await engine.pause();
    state = state.copyWith(
      selectedWord: word,
      popoverWord: word,
    );
  }

  void clearWordPopover() {
    state = state.copyWith(clearPopoverWord: true);
  }

  void toggleCurrentCueBookmark() {
    state = state.copyWith(
      isCurrentCueBookmarked: !state.isCurrentCueBookmarked,
    );
  }

  void updateCues(PlayerLaunchRequest updatedRequest) {
    state = state.copyWith(
      launchRequest: updatedRequest,
      activeCueIndex: _cueIndexAtPosition(
        updatedRequest.cues,
        state.playback.position.inMilliseconds,
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_shadowSub?.cancel());
    unawaited(_stateSub?.cancel());
    super.dispose();
  }
}

final intensivePlayerControllerProvider = StateNotifierProvider.autoDispose
    .family<IntensivePlayerController, PlayerUiState, PlayerLaunchRequest>(
  (ref, request) {
    final engine = ref.watch(playerMediaEngineProvider);
    final shadowing = ref.watch(shadowingEngineProvider);
    return IntensivePlayerController(
      engine: engine,
      request: request,
      shadowingEngine: shadowing,
    );
  },
);
