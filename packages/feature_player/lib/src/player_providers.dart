import 'dart:async';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'media_kit_engine_adapter.dart';
import 'player_models.dart';
import 'subtitle_track_manager_sheet.dart';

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

/// Configurable Echo Speak cloud gateway base URL.
final subtitleGatewayBaseUrlProvider = StateProvider<String>(
  (ref) => 'https://api.echospeak.app',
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
    this.iphoneTranscriptMode = false,
    this.isClipperExpanded = false,
    this.rateBeforeTempSlow,
  });

  final PlayerLaunchRequest launchRequest;
  final MediaPlaybackState playback;
  final int activeCueIndex;
  final PlayerSubtitleDisplayMode displayMode;
  final bool isSubtitleHidden;
  final bool isSingleLoopEnabled;
  final String? selectedWord;
  final bool iphoneTranscriptMode;
  final bool isClipperExpanded;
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
    bool? iphoneTranscriptMode,
    bool? isClipperExpanded,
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
      iphoneTranscriptMode: iphoneTranscriptMode ?? this.iphoneTranscriptMode,
      isClipperExpanded: isClipperExpanded ?? this.isClipperExpanded,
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
  }) : super(
          PlayerUiState(
            launchRequest: request,
            playback: engine.currentState,
            activeCueIndex: _cueIndexAtPosition(
              request.cues,
              request.initialPositionMs,
            ),
          ),
        ) {
    _stateSub = engine.stateStream.listen(_onPlaybackState);
    unawaited(
      engine.open(
        request.playableUri,
        initialPosition: Duration(milliseconds: request.initialPositionMs),
        httpHeaders: request.httpHeaders,
      ),
    );
  }

  final IMediaEngine engine;
  StreamSubscription<MediaPlaybackState>? _stateSub;

  void _onPlaybackState(MediaPlaybackState next) {
    final posMs = next.position.inMilliseconds;
    final cueIdx = state.launchRequest.cues.isEmpty
        ? 0
        : _cueIndexAtPosition(state.launchRequest.cues, posMs);
    state = state.copyWith(
      playback: next,
      activeCueIndex: cueIdx,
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

  Future<void> selectWord(String word) async {
    await engine.pause();
    state = state.copyWith(selectedWord: word);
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
    unawaited(_stateSub?.cancel());
    super.dispose();
  }
}

final intensivePlayerControllerProvider = StateNotifierProvider.autoDispose
    .family<IntensivePlayerController, PlayerUiState, PlayerLaunchRequest>(
  (ref, request) {
    final engine = ref.watch(playerMediaEngineProvider);
    return IntensivePlayerController(engine: engine, request: request);
  },
);
