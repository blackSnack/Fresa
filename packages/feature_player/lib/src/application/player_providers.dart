import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:meta/meta.dart';
import 'package:riverpod/riverpod.dart';

import 'audio_track_session_controller.dart';
import 'blind_gloss_view_model.dart';
import 'clip_save_coordinator.dart';
import 'clip_use_case.dart';
import 'player_models.dart';
import 'player_subtitle_ops.dart';
import 'sentence_flashcard_use_case.dart';
import 'subtitle_track_models.dart';
import 'track_and_skip_models.dart';

/// Defines what happens to playback when the intensive player is exited.
enum PlayerExitBehavior {
  pauseAndClose,
  miniFloatingPlayer,
}

/// Player exit policy. The default deliberately releases active playback.
final playerExitBehaviorProvider = StateProvider<PlayerExitBehavior>(
  (_) => PlayerExitBehavior.pauseAndClose,
);

/// Optional platform audio-byte playback seam used for recorded shadowing takes.
final playerPlayAudioBytesProvider =
    Provider<Future<void> Function(Uint8List bytes, double speed)?>(
  (_) => null,
);

/// Optional result-returning playback hook matching
/// [playerPlayAudioBytesProvider] so single-cue audition surfaces real backend,
/// device, audio-focus, and open failures instead of staying stuck in
/// `playing` (#270 review).
final playerPlayAudioBytesWithResultProvider = Provider<
    Future<Result<void, EchoError>> Function(Uint8List bytes, double speed)?>(
  (_) => null,
);

/// Optional stop hook matching [playerPlayAudioBytesProvider] so cancelling a
/// shadowing comparison stops self-recording WAV playback immediately.
final playerStopAudioBytesProvider = Provider<Future<void> Function()?>(
  (_) => null,
);

/// Optional pause hook matching [playerPlayAudioBytesProvider] for isolated
/// single-cue playback pause without touching the main player (#270).
final playerPauseAudioBytesProvider = Provider<Future<void> Function()?>(
  (_) => null,
);

/// Optional resume hook matching [playerPauseAudioBytesProvider] for isolated
/// single-cue playback resume without touching the main player (#270).
final playerResumeAudioBytesProvider = Provider<Future<void> Function()?>(
  (_) => null,
);

/// Optional completion stream matching [playerPlayAudioBytesProvider] so
/// isolated single-cue playback transitions accurately to `completed` (#270).
final playerAudioBytesCompletedStreamProvider = Provider<Stream<bool>?>(
  (_) => null,
);

/// Optional [AudioExtractionPort] seam used to slice `[cue.startMs, cue.endMs]`
/// for isolated single-cue audition in `SentenceStudySheet` (#270).
final playerAudioExtractionPortProvider = Provider<AudioExtractionPort?>(
  (_) => null,
);

/// Automatically compare the original cue and a newly recorded take.
final playerShadowAutoCompareProvider = StateProvider<bool>((_) => true);

/// Whether tapping a subtitle word pauses playback automatically.
final playerAutoPauseOnWordTapProvider = StateProvider<bool>((_) => true);

/// Whether media/audio continues playing when the app enters background.
final playerBackgroundPlaybackProvider = StateProvider<bool>((_) => true);

/// Backdrop presentation style for fullscreen subtitles.
enum SubtitleBackdropStyle {
  shadow,
  pill,
  band,
}

/// Vertical anchor position for fullscreen subtitles above the safe area.
enum SubtitleVerticalPosition {
  bottom,
  middle,
  high,
}

/// Persisted appearance preferences for fullscreen subtitles (shared across
/// subtitle drawer controls and fullscreen rendering).
@immutable
final class SubtitleAppearancePrefs {
  const SubtitleAppearancePrefs({
    this.fontScale = 1.0,
    this.verticalPosition = SubtitleVerticalPosition.bottom,
    this.backdropStyle = SubtitleBackdropStyle.pill,
    this.backdropOpacity = 0.62,
    this.highlightVocab = true,
    this.blindRevealUnfamiliar = true,
    this.blindShowGloss = true,
  });

  final double fontScale;
  final SubtitleVerticalPosition verticalPosition;
  final SubtitleBackdropStyle backdropStyle;
  final double backdropOpacity;
  final bool highlightVocab;
  final bool blindRevealUnfamiliar;
  final bool blindShowGloss;

  SubtitleAppearancePrefs copyWith({
    double? fontScale,
    SubtitleVerticalPosition? verticalPosition,
    SubtitleBackdropStyle? backdropStyle,
    double? backdropOpacity,
    bool? highlightVocab,
    bool? blindRevealUnfamiliar,
    bool? blindShowGloss,
  }) {
    return SubtitleAppearancePrefs(
      fontScale: (fontScale ?? this.fontScale).clamp(0.8, 1.5),
      verticalPosition: verticalPosition ?? this.verticalPosition,
      backdropStyle: backdropStyle ?? this.backdropStyle,
      backdropOpacity:
          (backdropOpacity ?? this.backdropOpacity).clamp(0.0, 0.95),
      highlightVocab: highlightVocab ?? this.highlightVocab,
      blindRevealUnfamiliar:
          blindRevealUnfamiliar ?? this.blindRevealUnfamiliar,
      blindShowGloss: blindShowGloss ?? this.blindShowGloss,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SubtitleAppearancePrefs &&
        other.fontScale == fontScale &&
        other.verticalPosition == verticalPosition &&
        other.backdropStyle == backdropStyle &&
        other.backdropOpacity == backdropOpacity &&
        other.highlightVocab == highlightVocab &&
        other.blindRevealUnfamiliar == blindRevealUnfamiliar &&
        other.blindShowGloss == blindShowGloss;
  }

  @override
  int get hashCode => Object.hash(
        fontScale,
        verticalPosition,
        backdropStyle,
        backdropOpacity,
        highlightVocab,
        blindRevealUnfamiliar,
        blindShowGloss,
      );
}

/// Availability of the active learning language's semantic resource pack for
/// the "盲听显示极简释义" control (ADR-0009 §5, #170).
///
/// Defaults to fail-closed (`packMissing`) so unconfigured hosts never fall
/// back silently to legacy dictionary auto-glosses.
final playerBlindGlossPackAvailabilityProvider =
    Provider<LanguageResourcePackAvailability>(
  (ref) => const LanguageResourcePackAvailability.unavailable(
    studyLanguage: StudyLibraryId.en,
    reason: ResourceUnavailableReason.packMissing,
  ),
);

/// Concise user-facing reason shown when "盲听显示极简释义" is disabled.
String blindGlossUnavailableReasonText(ResourceUnavailableReason reason) =>
    switch (reason) {
      ResourceUnavailableReason.unsupportedLanguage =>
        '当前学习语言暂不支持盲听极简释义（无语义资源包），手动查词不受影响',
      ResourceUnavailableReason.packMissing =>
        '未安装离线语义资源包，盲听极简释义暂不可用，手动查词不受影响',
      ResourceUnavailableReason.packUninstalled =>
        '离线语义资源包已卸载，重新安装后可开启，手动查词不受影响',
      ResourceUnavailableReason.integrityCheckFailed =>
        '离线语义资源包校验失败，已停用，请重新下载或卸载，手动查词不受影响',
      ResourceUnavailableReason.tierUnavailable =>
        '离线语义层级暂不可用，盲听极简释义已停用，手动查词不受影响',
    };

/// Optional callback keeping Settings blind-gloss preference mirror in sync.
final playerOnBlindGlossEnabledChangedProvider =
    Provider<void Function(bool)? >((ref) => null);

/// Active native/gloss language used in the 6-tuple [SubtitleRevision].
/// Defaults to fail-closed `null`; hosts/tests explicitly supply a tag
/// (`apps/echo_app` overrides from `settingsNativeLanguageProvider`).
final playerBlindGlossGlossLanguageProvider = Provider<LanguageTag?>(
  (ref) => null,
);

/// Single shared provider resolving the live 6-tuple [SubtitleRevision] for
/// [request], returning `null` (fail-closed blank) whenever any precondition
/// is missing, mismatched, or unavailable.
final playerSubtitleRevisionProvider =
    Provider.autoDispose.family<SubtitleRevision?, PlayerLaunchRequest>(
  (ref, request) => resolvePlayerSubtitleRevision(
    request: request,
    studyLanguage: ref.watch(playerActiveLibraryIdProvider),
    glossLanguage: ref.watch(playerBlindGlossGlossLanguageProvider),
    packAvailability: ref.watch(playerBlindGlossPackAvailabilityProvider),
  ),
);

/// Optional two-tier background blind-gloss pre-analyzer injected by the
/// composition root (`apps/echo_app`) or controlled Gate A widget tests.
final playerBlindGlossPreAnalyzerProvider = Provider<BlindGlossPreAnalyzer?>(
  (ref) => null,
);

/// Reactive counter bumped when a ready [CueGlossSnapshot] completes, cancels,
/// or invalidates so all three player views rebuild from the same cache.
final playerCueGlossSnapshotTickProvider = StateProvider<int>((ref) => 0);

/// Single authoritative read seam returning the ready immutable
/// [CueGlossSnapshot] matching the exact 6-tuple [SubtitleRevision] and cue ID,
/// or `null` (strict blanking) whenever unready, unavailable, or mismatched.
final playerCueGlossSnapshotProvider = Provider.autoDispose
    .family<CueGlossSnapshot?, ({SubtitleRevision? revision, String cueId})>(
  (ref, key) {
    final revision = key.revision;
    if (revision == null || key.cueId.trim().isEmpty) return null;
    final analyzer = ref.watch(playerBlindGlossPreAnalyzerProvider);
    if (analyzer == null) return null;
    ref.watch(playerCueGlossSnapshotTickProvider);
    return analyzer.getReadySnapshot(revision, key.cueId);
  },
);

/// Shared fullscreen subtitle appearance state.
final subtitleAppearancePrefsProvider = StateProvider<SubtitleAppearancePrefs>(
  (_) => const SubtitleAppearancePrefs(),
);

/// Maximum duration of a saved clip, in seconds.
final playerClipMaxDurationSecProvider = StateProvider<int>((_) => 20);

/// Fail-fast cross-platform audio session bridge seam (iOS AVAudioSession &
/// Windows WASAPI). Must be overridden at the composition root or in tests.
final audioSessionBridgeProvider = Provider<AudioSessionPlatformBridge>(
  (ref) => requirePortOverride(
    'audioSessionBridge',
    moduleName: 'feature_player',
  ),
);

/// Optional shared 5-channel [AudioFocusCoordinator] injected by `apps/echo_app`.
final audioFocusCoordinatorProvider = Provider<AudioFocusCoordinator?>(
  (ref) => null,
);

/// Live microphone PCM recorder seam for Shadowing Studio.
final shadowAudioRecorderProvider = Provider<ShadowAudioRecorder>(
  (ref) => requirePortOverride(
    'shadowAudioRecorder',
    moduleName: 'feature_player',
  ),
);

/// Preferred Windows WASAPI / platform input device ID synced with Settings.
final selectedAudioInputDeviceIdProvider =
    StateProvider<String?>((ref) => null);

/// Preferred Windows WASAPI / platform output device ID synced with Settings.
final selectedAudioOutputDeviceIdProvider =
    StateProvider<String?>((ref) => null);

/// Cross-platform shadowing policy configuration synced with Settings.
final shadowingConfigProvider = StateProvider<ShadowingConfig>(
  (ref) => const ShadowingConfig(),
);

/// Shared [ShadowingEngine] managing Anti-HFP routing, PCM waveform, repeat N,
/// echo auto-pause, and silence skipping.
final shadowingEngineProvider = Provider<ShadowingEngine>((ref) {
  final bridge = ref.watch(audioSessionBridgeProvider);
  final recorder = ref.watch(shadowAudioRecorderProvider);
  final coordinator = ref.watch(audioFocusCoordinatorProvider);
  final inputId = ref.watch(selectedAudioInputDeviceIdProvider);
  final outputId = ref.watch(selectedAudioOutputDeviceIdProvider);
  final baseConfig = ref.read(shadowingConfigProvider);
  final engine = ShadowingEngine(
    audioSessionBridge: bridge,
    recorder: recorder,
    audioFocusCoordinator: coordinator,
    config: baseConfig.copyWith(
      preferredInputDeviceId: inputId ?? baseConfig.preferredInputDeviceId,
      preferredOutputDeviceId: outputId ?? baseConfig.preferredOutputDeviceId,
    ),
  );
  coordinator?.bindHandlers(
    onAbortShadowRecording: (reason, {error}) =>
        engine.abortFromCoordinator(reason: reason, error: error),
  );
  ref.listen<ShadowingConfig>(shadowingConfigProvider, (_, next) {
    engine.updateConfig(
      next.copyWith(
        preferredInputDeviceId: inputId ?? next.preferredInputDeviceId,
        preferredOutputDeviceId: outputId ?? next.preferredOutputDeviceId,
      ),
    );
  });
  ref.onDispose(() {
    unawaited(engine.dispose());
  });
  return engine;
});

/// Fail-fast shared media engine seam overridden at app root
/// (`TransportMediaEngineBridge` over `PlaybackTransportPort`) or in tests
/// (`FakeMediaEngine`).
final playerMediaEngineProvider = Provider<IMediaEngine>(
  (ref) => requirePortOverride('playerMediaEngine', moduleName: 'feature_player'),
);

/// Pure-Dart clip timeline & thumbnail facade backed by `clipTimelineStrategyProvider`
/// and optional `frameThumbnailPortProvider`.
final playerClipTimelineFacadeProvider = Provider<PlayerClipTimelineFacade>(
  (ref) => PlayerClipTimelineFacade(
    strategy: ref.watch(clipTimelineStrategyProvider),
    thumbnailPort: ref.watch(clipThumbnailFetcherProvider) == null
        ? ref.watch(frameThumbnailPortProvider)
        : null,
  ),
);

/// Opaque render surface owned by the active `PlaybackTransportPort`.
final playerVideoRenderSurfaceProvider =
    Provider<VideoRenderSurface?>((ref) => null);

/// Optional per-track audio adjustment forwarded when saving a clip.
final playerActiveAudioTrackConfigProvider =
    StateProvider<AudioTrackConfig?>((ref) => null);

/// Optional [PlaybackTransportPort] seam enabling per-track live delay/gain
/// adjustments inside [AudioTrackSessionController] (D37).
final playerPlaybackTransportProvider =
    Provider<PlaybackTransportPort?>((ref) => null);

/// Application-layer facade bridging [DeviceMediaControlPort] into
/// `feature_player/lib/src/ui/` without importing `engine_playback` from UI
/// widgets (ADR-0005, ADR-0007, ADR-0013).
final class PlayerDeviceMediaControlFacade {
  const PlayerDeviceMediaControlFacade(this._port);

  final DeviceMediaControlPort? _port;

  bool get supportsVolumeControl => _port?.supportsVolumeControl ?? false;
  bool get supportsBrightnessControl =>
      _port?.supportsBrightnessControl ?? false;

  Future<Result<double, EchoError>> getVolume() {
    final port = _port;
    if (port == null || !port.supportsVolumeControl) {
      return Future<Result<double, EchoError>>.value(
        const Err<double, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '当前平台暂不支持系统音量调节',
          ),
        ),
      );
    }
    return port.getVolume();
  }

  Future<Result<double, EchoError>> setVolume(double volume) {
    final port = _port;
    if (port == null || !port.supportsVolumeControl) {
      return Future<Result<double, EchoError>>.value(
        const Err<double, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '当前平台暂不支持系统音量调节',
          ),
        ),
      );
    }
    return port.setVolume(volume);
  }

  Future<Result<double, EchoError>> getBrightness() {
    final port = _port;
    if (port == null || !port.supportsBrightnessControl) {
      return Future<Result<double, EchoError>>.value(
        const Err<double, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '当前平台暂不支持屏幕亮度调节',
          ),
        ),
      );
    }
    return port.getBrightness();
  }

  Future<Result<double, EchoError>> setBrightness(double brightness) {
    final port = _port;
    if (port == null || !port.supportsBrightnessControl) {
      return Future<Result<double, EchoError>>.value(
        const Err<double, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '当前平台暂不支持屏幕亮度调节',
          ),
        ),
      );
    }
    return port.setBrightness(brightness);
  }
}

/// Optional [DeviceMediaControlPort] seam overridden by composition root.
final playerDeviceMediaControlPortProvider =
    Provider<DeviceMediaControlPort?>((ref) => null);

/// UI-safe capability facade for fullscreen volume and brightness gestures.
final playerDeviceMediaControlFacadeProvider =
    Provider<PlayerDeviceMediaControlFacade>(
  (ref) => PlayerDeviceMediaControlFacade(
    ref.watch(playerDeviceMediaControlPortProvider),
  ),
);

/// Optional persistence seam for audio track delay/gain and skip intro/outro
/// settings (D30–D42). Overridden at composition root against SQLite.
final playerTrackAndSkipPersistenceProvider =
    Provider<TrackAndSkipPersistencePort?>((ref) => null);

/// Fail-fast persistence seam for playback progress & metadata updates.
final playerMediaMetadataWritePortProvider =
    Provider<MediaMetadataWritePort?>(
  (ref) => null,
);

/// Cross-feature domain event bus seam (must be overridden in composition root).
final playerEventBusProvider = Provider<DomainEventBus>(
  (ref) => requirePortOverride('playerEventBus', moduleName: 'feature_player'),
);

/// Pure-Dart subtitle repository port (must be overridden when subtitle editing
/// or track management is active).
final subtitleRepositoryProvider = Provider<SubtitleRepository?>(
  (ref) => null,
);

/// Single effective subtitle snapshot port shared across player, fullscreen,
/// single-cue study, and magnetic clipper (#153).
final playerSubtitleSnapshotPortProvider = Provider<SubtitleSnapshotPort?>(
  (ref) => ref.watch(subtitleRepositoryProvider),
);

/// Active study library identifier scoped for subtitle mismatch evaluation.
final playerActiveLibraryIdProvider = StateProvider<StudyLibraryId>(
  (ref) => StudyLibraryId.en,
);

/// Modular service provider store port (injected by composition root / tests).
final playerServiceProviderStoreProvider =
    Provider<ServiceProviderStorePort?>((ref) => null);

/// Provider quota tracker port (injected by composition root / tests).
final playerProviderQuotaPortProvider =
    Provider<ProviderQuotaPort?>((ref) => null);

/// UI-safe language pack summaries derived from [languagePackRegistryProvider].
final playerLanguagePackSummariesProvider =
    Provider<List<LanguagePackSummary>>(
  (ref) => ref.watch(languagePackRegistryProvider).summaries,
);

/// Pure-Dart language tag inference helper backed by [languagePackRegistryProvider]
/// so UI widgets never import `engine_language` directly.
final playerInferSubtitleLanguageProvider =
    Provider<String Function(String fileName)>(
  (ref) => ref.watch(languagePackRegistryProvider).inferKnownLanguageTagFromFileName,
);

/// Default zoom progress step matching `MagneticSnapMath.zoomProgressStep`.
const double kClipTimelineZoomProgressStep = MagneticSnapMath.zoomProgressStep;

/// Exposes `PlayerClipTimelineFacade` without leaking `engine_media` types
/// directly to UI imports.
final class PlayerShadowStateSnapshot {
  const PlayerShadowStateSnapshot({
    required this.isRecording,
    required this.isWaitingForEcho,
    required this.comparisonTarget,
    required this.activeCueIndex,
    required this.currentCueRepeatIteration,
    required this.routeState,
    required this.liveBars,
    required this.recordedTakes,
    required this.config,
    this.lastErrorMessage,
    this.hasPermissionError = false,
  });

  final bool isRecording;
  final bool isWaitingForEcho;
  final ShadowComparisonTarget comparisonTarget;
  final int activeCueIndex;
  final int currentCueRepeatIteration;
  final AudioRouteState routeState;
  final List<double> liveBars;
  final Map<int, Object> recordedTakes;
  final ShadowingConfig config;
  final String? lastErrorMessage;
  final bool hasPermissionError;
}

/// Registry of subtitle search & translation provider factories.
///
/// Must be overridden by the composition root (`apps/echo_app`) using
/// `adapter_providers` (or overridden with fakes in tests).
final playerServiceProviderRegistryProvider =
    Provider<ServiceProviderRegistry>(
  (ref) => requirePortOverride(
    'playerServiceProviderRegistryProvider',
    moduleName: 'feature_player',
  ),
);

/// Concurrent subtitle search aggregator.
///
/// Must be overridden in `apps/echo_app` with `HttpImdbIdResolver` from
/// `adapter_providers` (or overridden with a test instance in tests).
final playerSubtitleSearchAggregatorProvider =
    Provider<SubtitleSearchAggregator>(
  (ref) => requirePortOverride(
    'playerSubtitleSearchAggregatorProvider',
    moduleName: 'feature_player',
  ),
);

/// Optional platform audio speech-envelope extractor for auto-aligning subtitles.
final playerAudioEnvelopeExtractorProvider =
    Provider<MediaAudioEnvelopeExtractor?>((ref) => null);

/// Optional callback computing OSDB 64-bit hash for a media item.
typedef OsdbHashComputer = Future<({String? hash, int? fileSize})> Function(
  String mediaId,
  String sourceScheme,
  String sourceUri,
);

final playerComputeOsdbHashProvider =
    Provider<OsdbHashComputer?>((ref) => null);

/// Strictly resolves the explicitly selected, enabled, configured
/// [SubtitleTranslationProvider] matching [instanceId].
///
/// Never falls back to another provider or a legacy gateway.
Future<Result<SubtitleTranslationProvider, EchoError>>
    resolveSelectedTranslationProvider({
  required ServiceProviderStorePort? store,
  required ServiceProviderRegistry registry,
  required String instanceId,
}) async {
  final normalizedId = instanceId.trim();
  if (normalizedId.isEmpty || normalizedId == 'local_asr') {
    return const Err<SubtitleTranslationProvider, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: '端侧本地模型未安装，请先选择已启用的翻译供应商',
      ),
    );
  }
  if (store == null) {
    return const Err<SubtitleTranslationProvider, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: '尚未配置翻译供应商',
      ),
    );
  }
  await store.ensureSeededAndMigrated();
  final listRes = await store.listByDomain(ServiceDomains.subtitleTranslation);
  if (listRes.isErr) {
    return Err<SubtitleTranslationProvider, EchoError>(listRes.errorOrNull!);
  }
  ServiceProviderInstance? matched;
  for (final item in listRes.valueOrNull!) {
    if (item.instanceId == normalizedId) {
      matched = item;
      break;
    }
  }
  if (matched == null) {
    return const Err<SubtitleTranslationProvider, EchoError>(
      EchoError(
        code: EchoErrorCode.notFound,
        message: '所选翻译供应商不存在或已被删除',
      ),
    );
  }
  if (!matched.enabled) {
    return Err<SubtitleTranslationProvider, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '所选翻译供应商「${matched.displayName}」未启用',
      ),
    );
  }
  final descriptor = registry.descriptorFor(matched.typeId);
  if (!isServiceProviderConfigured(matched, descriptor: descriptor)) {
    return Err<SubtitleTranslationProvider, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '所选翻译供应商「${matched.displayName}」尚未完成配置',
      ),
    );
  }
  final built = registry.build(matched);
  if (built is SubtitleTranslationProvider) {
    return Ok<SubtitleTranslationProvider, EchoError>(built);
  }
  return Err<SubtitleTranslationProvider, EchoError>(
    EchoError(
      code: EchoErrorCode.resourceUnavailable,
      message: '翻译供应商「${matched.displayName}」不可用',
    ),
  );
}

/// Platform local subtitle file picker seam; defaults to returning `null`.
final localSubtitlePickerProvider = Provider<LocalSubtitlePicker>((ref) {
  return () async => null;
});

/// Compact offline SQLite English dictionary (zero external runtime calls).
/// Kept strictly as composition-root backing for the transitional English
/// `DictionaryPort` adapter until `#174` removes legacy dictionary assets.
final coreEnDictionaryProvider = Provider<CoreEnDictionary>(
  (ref) => requirePortOverride(
    'coreEnDictionary',
    moduleName: 'feature_player',
  ),
);

/// Capability-gating outcome produced by [playerCueAnalysisProvider] (#222,
/// ADR-0010).
enum PlayerCueAnalysisStatus {
  mismatch,
  snapshotBacked,
  pendingSnapshot,
  unavailable,
}

/// UI-safe cue token analysis result shared by normal desktop/phone,
/// fullscreen, and single-sentence study views (#222).
@immutable
final class PlayerCueAnalysisView {
  const PlayerCueAnalysisView({
    required this.status,
    required this.studyLanguage,
    required this.tokens,
    required this.isLanguageRegistered,
    this.snapshot,
    this.unavailableReason,
    this.unavailableNotice,
  });

  final PlayerCueAnalysisStatus status;
  final StudyLibraryId studyLanguage;
  final List<AnalyzedToken> tokens;
  final bool isLanguageRegistered;
  final CueGlossSnapshot? snapshot;
  final ResourceUnavailableReason? unavailableReason;
  final String? unavailableNotice;

  bool get isMismatch => status == PlayerCueAnalysisStatus.mismatch;
  bool get isUnavailable => status == PlayerCueAnalysisStatus.unavailable;
  bool get hasSnapshot => snapshot != null;
}

typedef PlayerCueAnalysisQuery = ({
  String text,
  int? cueIndex,
  SubtitleRevision? subtitleRevision,
  bool isPrimaryLanguageMismatch,
  StudyLibraryId studyLanguage,
});

final RegExp _cueWhitespaceSplit = RegExp(r'\s+');
final RegExp _cueUnicodeEdgePunct = RegExp(
  r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$',
  unicode: true,
);

List<AnalyzedToken> _rawCueTokensWithoutAnalysis(
  String text, {
  BaseLanguagePack? pack,
  bool forceWhitespace = false,
}) {
  final chunks =
      text.split(_cueWhitespaceSplit).where((s) => s.isNotEmpty);
  final result = <AnalyzedToken>[];
  for (final raw in chunks) {
    if (!forceWhitespace && pack != null) {
      final tokenized = pack.tokenizeSentence(raw);
      if (tokenized.isNotEmpty) {
        final joined = tokenized
            .map((t) => '${t.leadingPunctuation}${t.word}${t.trailingPunctuation}')
            .join();
        if (joined == raw) {
          for (final t in tokenized) {
            final surface =
                '${t.leadingPunctuation}${t.word}${t.trailingPunctuation}';
            final normalized = t.word.trim().toLowerCase();
            result.add(
              AnalyzedToken(
                surface: surface,
                normalized: normalized,
                lemma: normalized,
                isWord: normalized.isNotEmpty,
                isUnfamiliar: false,
              ),
            );
          }
          continue;
        }
      } else {
        // Standalone punctuation / musical symbols / emoji carry no word runes;
        // preserve them verbatim so playback subtitles never drop display spans.
        result.add(
          AnalyzedToken(
            surface: raw,
            normalized: '',
            lemma: '',
            isWord: false,
            isUnfamiliar: false,
          ),
        );
        continue;
      }
    }
    final cleaned = raw.replaceAll(_cueUnicodeEdgePunct, '').toLowerCase();
    result.add(
      AnalyzedToken(
        surface: raw,
        normalized: cleaned,
        lemma: cleaned,
        isWord: cleaned.isNotEmpty,
        isUnfamiliar: false,
      ),
    );
  }
  return List<AnalyzedToken>.unmodifiable(result);
}

/// Single capability-gated cue analysis provider for all 3 player views (#222,
/// ADR-0010).
///
/// Guarantees zero reads of legacy English analyzers or `coreEnDictionaryProvider`:
/// all languages read uniformly from the pre-analyzed [CueGlossSnapshot] when
/// ready, stay cleanly blank (`pendingSnapshot`) while computing, and report
/// explicit `unavailable` with zero English fallback for languages without
/// offline dictionary/semantic resources.
final playerCueAnalysisProvider =
    Provider.autoDispose.family<PlayerCueAnalysisView, PlayerCueAnalysisQuery>(
  (ref, query) {
    if (query.isPrimaryLanguageMismatch) {
      return PlayerCueAnalysisView(
        status: PlayerCueAnalysisStatus.mismatch,
        studyLanguage: query.studyLanguage,
        isLanguageRegistered: true,
        tokens: _rawCueTokensWithoutAnalysis(
          query.text,
          forceWhitespace: true,
        ),
      );
    }

    final packAvailability = ref.watch(playerBlindGlossPackAvailabilityProvider);
    final blindGlossAvailable = packAvailability.isAvailable &&
        packAvailability.studyLanguage == query.studyLanguage;
    final expectedRevision = query.subtitleRevision;
    final expectedCueId =
        query.cueIndex != null ? formatBlindGlossCueId(query.cueIndex!) : null;
    final rawSnapshot =
        (!blindGlossAvailable || expectedRevision == null || expectedCueId == null)
            ? null
            : ref.watch(
                playerCueGlossSnapshotProvider((
                  revision: expectedRevision,
                  cueId: expectedCueId,
                )),
              );
    final activeSnapshot = rawSnapshot != null &&
            rawSnapshot.cueId == expectedCueId &&
            rawSnapshot.subtitleRevision == expectedRevision
        ? rawSnapshot
        : null;

    if (activeSnapshot != null) {
      return PlayerCueAnalysisView(
        status: PlayerCueAnalysisStatus.snapshotBacked,
        studyLanguage: query.studyLanguage,
        isLanguageRegistered: true,
        snapshot: activeSnapshot,
        tokens: _rawCueTokensWithoutAnalysis(
          query.text,
          forceWhitespace: true,
        ),
      );
    }

    final pack = ref
        .watch(languagePackRegistryProvider)
        .byCode(query.studyLanguage.value);
    if (pack == null) {
      return PlayerCueAnalysisView(
        status: PlayerCueAnalysisStatus.unavailable,
        studyLanguage: query.studyLanguage,
        isLanguageRegistered: false,
        unavailableReason: ResourceUnavailableReason.unsupportedLanguage,
        unavailableNotice: '当前学习语种暂不支持离线词汇难度分析，手动点词不受影响',
        tokens: _rawCueTokensWithoutAnalysis(
          query.text,
          forceWhitespace: true,
        ),
      );
    }

    if (!blindGlossAvailable) {
      return PlayerCueAnalysisView(
        status: PlayerCueAnalysisStatus.unavailable,
        studyLanguage: query.studyLanguage,
        isLanguageRegistered: true,
        unavailableReason: packAvailability.unavailableReason ??
            ResourceUnavailableReason.unsupportedLanguage,
        unavailableNotice: pack.semanticUnavailableNoticeZh,
        tokens: _rawCueTokensWithoutAnalysis(query.text, pack: pack),
      );
    }

    return PlayerCueAnalysisView(
      status: PlayerCueAnalysisStatus.pendingSnapshot,
      studyLanguage: query.studyLanguage,
      isLanguageRegistered: true,
      tokens: _rawCueTokensWithoutAnalysis(query.text, pack: pack),
    );
  },
);

/// Outcome state returned by [manualWordLookupProvider] across all 4 manual
/// dictionary entry points (desktop, phone, fullscreen, single-sentence study).
enum ManualWordLookupStatus {
  mismatch,
  found,
  notFound,
  unavailable,
}

/// UI-safe view object shielding `feature_player/lib/src/ui/` from direct
/// `DictEntry`, `CoreEnDictionary`, and `CefrAnalyzer` references (#217).
@immutable
final class ManualWordLookupView {
  const ManualWordLookupView({
    required this.status,
    required this.lemma,
    required this.studyLanguage,
    this.pos = '',
    this.ipaUk = '',
    this.ipaUs = '',
    this.meaningPrimary = '',
    this.meaningEn = '',
    this.examples = const <String>[],
    this.cefrLevel,
    this.sourceId = '',
    this.unavailableReason,
    this.unavailableMessage,
  });

  final ManualWordLookupStatus status;
  final String lemma;
  final StudyLibraryId studyLanguage;
  final String pos;
  final String ipaUk;
  final String ipaUs;
  final String meaningPrimary;
  final String meaningEn;
  final List<String> examples;
  final CefrLevel? cefrLevel;
  final String sourceId;
  final ResourceUnavailableReason? unavailableReason;
  final String? unavailableMessage;

  bool get isMismatch => status == ManualWordLookupStatus.mismatch;
  bool get isFound => status == ManualWordLookupStatus.found;
  bool get isNotFound => status == ManualWordLookupStatus.notFound;
  bool get isUnavailable => status == ManualWordLookupStatus.unavailable;

  /// Converts a found or not-found lookup into legacy [DictEntry] solely at
  /// the application boundary for [LanguageProfileService.saveWordToFlashcard].
  DictEntry? toFlashcardDictEntry({CefrLevel? fallbackCefr}) {
    if (isFound) {
      return DictEntry(
        lemma: lemma,
        cefr: cefrLevel ?? fallbackCefr ?? CefrLevel.a1,
        ipaUk: ipaUk,
        ipaUs: ipaUs,
        pos: pos,
        meaningZh: meaningPrimary,
        meaningEn: meaningEn,
        example: examples.isNotEmpty ? examples.first : '',
      );
    }
    if (isNotFound) {
      return DictEntry(
        lemma: lemma,
        cefr: cefrLevel ?? fallbackCefr ?? CefrLevel.c1,
        ipaUk: '',
        ipaUs: '',
        pos: 'word',
        meaningZh: '离线词库暂无详释',
        meaningEn: '',
      );
    }
    return null;
  }
}

/// Pure lemma normalizer bound to the active [StudyLibraryId] and
/// [dictionaryPortProvider] (used for tap-to-pronounce without calling
/// `CefrAnalyzer.lemmatize` from UI widgets).
final manualLemmaNormalizerProvider = Provider<String Function(String)>(
  (ref) {
    final dictionary = ref.watch(dictionaryPortProvider);
    final studyLanguage = ref.watch(playerActiveLibraryIdProvider);
    return (String surfaceWord) {
      final result = dictionary.normalizeLemma(
        studyLanguage: studyLanguage,
        surfaceWord: surfaceWord,
      );
      return result.fold(
        onOk: (normalized) => normalized.isEmpty ? surfaceWord : normalized,
        onErr: (_) => surfaceWord,
      );
    };
  },
);

/// Shared manual word-lookup provider backed strictly by [dictionaryPortProvider],
/// an explicit [StudyLibraryId], and [playerBlindGlossGlossLanguageProvider].
///
/// Short-circuits on `isMismatch == true` with zero port invocations and maps
/// missing/unregistered adapters to [ManualWordLookupStatus.unavailable] with
/// zero fallback to English.
final manualWordLookupProvider = FutureProvider.autoDispose.family<
    ManualWordLookupView,
    ({StudyLibraryId studyLanguage, String surfaceWord, bool isMismatch})>(
  (ref, query) async {
    final studyLanguage = query.studyLanguage;
    if (query.isMismatch) {
      return ManualWordLookupView(
        status: ManualWordLookupStatus.mismatch,
        lemma: query.surfaceWord,
        studyLanguage: studyLanguage,
      );
    }
    final dictionary = ref.watch(dictionaryPortProvider);
    final glossLanguage = ref.watch(playerBlindGlossGlossLanguageProvider) ??
        LanguageTag.undetermined;
    final result = await dictionary.lookupWord(
      studyLanguage: studyLanguage,
      surfaceWord: query.surfaceWord,
      glossLanguage: glossLanguage,
    );
    return result.fold(
      onOk: (detail) {
        if (detail == null) {
          final normalizedLemma = dictionary
              .normalizeLemma(
                studyLanguage: studyLanguage,
                surfaceWord: query.surfaceWord,
              )
              .fold(
                onOk: (lemma) => lemma.isEmpty ? query.surfaceWord : lemma,
                onErr: (_) => query.surfaceWord,
              );
          return ManualWordLookupView(
            status: ManualWordLookupStatus.notFound,
            lemma: normalizedLemma,
            studyLanguage: studyLanguage,
            cefrLevel:
                studyLanguage == StudyLibraryId.en ? CefrLevel.c1 : null,
          );
        }
        return ManualWordLookupView(
          status: ManualWordLookupStatus.found,
          lemma: detail.lemma,
          studyLanguage: studyLanguage,
          pos: detail.pos,
          ipaUk: detail.ipaUk,
          ipaUs: detail.ipaUs,
          meaningPrimary: detail.meanings.isNotEmpty
              ? detail.meanings.take(3).join(' · ')
              : '',
          meaningEn: detail.meaningEn,
          examples: detail.examples,
          cefrLevel: detail.cefrLevel,
          sourceId: detail.sourceId,
        );
      },
      onErr: (error) => ManualWordLookupView(
        status: ManualWordLookupStatus.unavailable,
        lemma: query.surfaceWord,
        studyLanguage: studyLanguage,
        unavailableReason: error.cause is ResourceUnavailableReason
            ? error.cause as ResourceUnavailableReason
            : null,
        unavailableMessage: error.message.trim().isNotEmpty
            ? error.message.trim()
            : '当前学习语种离线词典暂不可用',
      ),
    );
  },
);

/// Application-layer helper converting [view] to legacy [DictEntry] and saving
/// into [view.studyLanguage] (never `'und'`).
Future<Result<String, EchoError>> saveManualWordFlashcard({
  required LanguageProfileService profileService,
  required ManualWordLookupView view,
  String? contextSentence,
  String? contextTrans,
  required String mediaId,
  int? timestampMs,
  CefrLevel? fallbackCefr,
}) {
  final entry = view.toFlashcardDictEntry(fallbackCefr: fallbackCefr);
  if (entry == null) {
    return Future<Result<String, EchoError>>.value(
      const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '当前词条不可收入闪卡',
        ),
      ),
    );
  }
  return profileService.saveWordToFlashcard(
    languageCode: view.studyLanguage.value,
    entry: entry,
    contextSentence: contextSentence,
    contextTrans: contextTrans,
    mediaId: mediaId,
    timestampMs: timestampMs,
  );
}

/// Offline UK/US pronunciation TTS seam (override on device or with Fake in tests).
final pronunciationSpeakerProvider = Provider<PronunciationSpeaker>(
  (ref) => requirePortOverride(
    'pronunciationSpeaker',
    moduleName: 'feature_player',
  ),
);

/// Optional timeline thumbnail seam. When null the clipper asks
/// [frameThumbnailPortProvider] to capture isolated frames; tests can
/// override this to supply deterministic image bytes without native engines.
typedef ClipThumbnailFetcher = Future<Uint8List?> Function(
  String uri,
  Duration position,
);

final clipThumbnailFetcherProvider = Provider<ClipThumbnailFetcher?>((ref) {
  return null;
});

/// Language profile & flashcard collector port (overridden by composition root).
final languageProfileServiceProvider = Provider<LanguageProfileService?>(
  (ref) => null,
);

/// Whether a word already exists as an active `word` flashcard.
final wordFlashcardSavedProvider = FutureProvider.autoDispose
    .family<bool, ({String languageCode, String lemma})>((ref, key) async {
  final service = ref.watch(languageProfileServiceProvider);
  if (service == null) return false;
  final result = await service.isWordInFlashcards(
    languageCode: key.languageCode,
    lemma: key.lemma,
  );
  return result.valueOrNull ?? false;
});

/// Content-addressed blob storage port (overridden by composition root).
final casAssetStoreProvider = Provider<CasAssetStorePort?>((ref) => null);

/// Audio stripper seam producing ~80KB 64kbps M4A clip segments.
final audioExtractorProvider = Provider<AudioExtractor>(
  (ref) => requirePortOverride(
    'audioExtractor',
    moduleName: 'feature_player',
  ),
);

/// Pure-Dart clip extraction and single-transaction atomic persistence use case
/// overridden at the composition root (`apps/echo_app`) against
/// [AudioExtractionPort] and [LearningRecordPort] (#124 §5, #154).
final clipUseCaseProvider = Provider<ClipUseCase?>((ref) => null);

/// Optional diagnostic sink for [ClipSaveCoordinator] (wired to [EchoLogger]
/// in `apps/echo_app` so `feature_player` stays decoupled from concrete logs).
final clipSaveDiagnosticSinkProvider =
    Provider<void Function(String line)?>((ref) => null);

/// Optional durable task store for crash-recoverable clip saves (#131).
final clipSaveTaskStoreProvider = Provider<ClipSaveTaskStore?>((ref) => null);

/// Optional source resolver for recovering pending clip saves after restart (#131).
final clipSaveSourceResolverProvider =
    Provider<ClipSaveSourceResolver?>((ref) => null);

/// Optional deferred in-app SmartDelete executor invoked strictly after all
/// in-flight clip saves for a media item finish or cancel (#131).
final clipSaveDeferredDeleteExecutorProvider =
    Provider<ClipSaveDeferredDeleteExecutor?>((ref) => null);

/// Optional deferred in-app series SmartDelete executor (#131).
final clipSaveDeferredSeriesDeleteExecutorProvider =
    Provider<ClipSaveDeferredSeriesDeleteExecutor?>((ref) => null);

/// App-scoped single-worker background FIFO coordinator for durable,
/// non-blocking clip saving (#131). Intentionally non-`autoDispose` so
/// queued/running saves finish cleanly even after the user exits the player
/// or switches media.
final clipSaveCoordinatorProvider = Provider<ClipSaveCoordinator?>(
  (ref) {
    final useCase = ref.watch(clipUseCaseProvider);
    if (useCase == null) return null;
    final coordinator = ClipSaveCoordinator(
      useCase: useCase,
      taskStore: ref.watch(clipSaveTaskStoreProvider),
      sourceResolver: ref.watch(clipSaveSourceResolverProvider),
      deferredDeleteExecutor: ref.watch(clipSaveDeferredDeleteExecutorProvider),
      deferredSeriesDeleteExecutor:
          ref.watch(clipSaveDeferredSeriesDeleteExecutorProvider),
      onDiagnostic: ref.watch(clipSaveDiagnosticSinkProvider),
    );
    ref.onDispose(() {
      unawaited(coordinator.dispose());
    });
    return coordinator;
  },
  dependencies: <ProviderOrFamily>[
    clipUseCaseProvider,
    clipSaveTaskStoreProvider,
    clipSaveSourceResolverProvider,
    clipSaveDeferredDeleteExecutorProvider,
    clipSaveDeferredSeriesDeleteExecutorProvider,
    clipSaveDiagnosticSinkProvider,
  ],
);

/// Pure-Dart use case persisting subtitle cues from Single-Sentence Study as
/// real `subtitle` flashcards (#137), overridden at the composition root.
final sentenceFlashcardUseCaseProvider =
    Provider<SentenceFlashcardUseCase?>((ref) => null);

/// Active CEFR threshold for the player's target subtitle language (default B1).
final activeCefrLevelProvider = StateProvider<CefrLevel>((ref) => CefrLevel.b1);

/// Active vocabulary recognition switches (`autoAddToFlashcards` defaults OFF).
final vocabRecognitionPrefsProvider = StateProvider<VocabRecognitionPrefs>(
  (ref) => const VocabRecognitionPrefs.defaults(),
);

/// Playback loop mode for the active subtitle cue.
enum PlayerCueLoopMode {
  off,
  once,
  infinite,
}

extension PlayerCueLoopModeLabels on PlayerCueLoopMode {
  String get label => switch (this) {
        PlayerCueLoopMode.off => '不循环',
        PlayerCueLoopMode.once => '循环1次',
        PlayerCueLoopMode.infinite => '无限循环',
      };
}

/// Presentation state for [IntensivePlayerView].
final class PlayerUiState {
  const PlayerUiState({
    required this.launchRequest,
    required this.playback,
    this.activeCueIndex = 0,
    this.displayMode = PlayerSubtitleDisplayMode.bilingual,
    this.isSubtitleHidden = false,
    this.isSingleLoopEnabled = false,
    this.cueLoopMode = PlayerCueLoopMode.off,
    this.selectedWord,
    this.popoverWord,
    this.isCurrentCueBookmarked = false,
    this.iphoneTranscriptMode = false,
    this.isClipperExpanded = false,
    this.clipStartMs,
    this.clipEndMs,
    this.isShadowingExpanded = false,
    this.shadowingState = const ShadowingSessionState(),
    this.rateBeforeTempSlow,
    this.skipConfig = SkipIntroOutroConfig.disabled,
    this.audioTrackState,
  });

  final PlayerLaunchRequest launchRequest;
  final MediaPlaybackState playback;
  final int activeCueIndex;
  final PlayerSubtitleDisplayMode displayMode;
  final bool isSubtitleHidden;
  final bool isSingleLoopEnabled;
  final PlayerCueLoopMode cueLoopMode;
  final String? selectedWord;

  /// Word currently shown in the phone-only floating dictionary popover.
  final String? popoverWord;
  final bool isCurrentCueBookmarked;
  final bool iphoneTranscriptMode;
  final bool isClipperExpanded;
  final int? clipStartMs;
  final int? clipEndMs;
  final bool isShadowingExpanded;
  final ShadowingSessionState shadowingState;
  final double? rateBeforeTempSlow;
  final SkipIntroOutroConfig skipConfig;
  final AudioTrackSessionState? audioTrackState;

  PlayerCueItem? get activeCue {
    final cues = launchRequest.cues;
    if (cues.isEmpty) return null;
    final idx = activeCueIndex.clamp(0, cues.length - 1);
    return cues[idx];
  }

  /// Clip-relative duration shown while the clipper preview is active.
  Duration? get clipDuration {
    final start = clipStartMs;
    final end = clipEndMs;
    if (start == null || end == null || end <= start) return null;
    return Duration(milliseconds: end - start);
  }

  /// Current playback position rebased to the clip start (0 = clip first frame).
  Duration get clipPosition {
    final start = clipStartMs;
    final end = clipEndMs;
    final pos = playback.position.inMilliseconds;
    if (start == null) return playback.position;
    var rel = pos - start;
    if (rel < 0) rel = 0;
    final max = (end != null && end > start) ? end - start : rel;
    if (rel > max) rel = max;
    return Duration(milliseconds: rel);
  }

  PlayerUiState copyWith({
    PlayerLaunchRequest? launchRequest,
    MediaPlaybackState? playback,
    int? activeCueIndex,
    PlayerSubtitleDisplayMode? displayMode,
    bool? isSubtitleHidden,
    bool? isSingleLoopEnabled,
    PlayerCueLoopMode? cueLoopMode,
    String? selectedWord,
    bool clearSelectedWord = false,
    String? popoverWord,
    bool clearPopoverWord = false,
    bool? isCurrentCueBookmarked,
    bool? iphoneTranscriptMode,
    bool? isClipperExpanded,
    int? clipStartMs,
    int? clipEndMs,
    bool clearClipRange = false,
    bool? isShadowingExpanded,
    ShadowingSessionState? shadowingState,
    double? rateBeforeTempSlow,
    bool clearRateBeforeTempSlow = false,
    SkipIntroOutroConfig? skipConfig,
    AudioTrackSessionState? audioTrackState,
  }) {
    return PlayerUiState(
      launchRequest: launchRequest ?? this.launchRequest,
      playback: playback ?? this.playback,
      activeCueIndex: activeCueIndex ?? this.activeCueIndex,
      displayMode: displayMode ?? this.displayMode,
      isSubtitleHidden: isSubtitleHidden ?? this.isSubtitleHidden,
      isSingleLoopEnabled: isSingleLoopEnabled ?? this.isSingleLoopEnabled,
      cueLoopMode: cueLoopMode ?? this.cueLoopMode,
      selectedWord:
          clearSelectedWord ? null : (selectedWord ?? this.selectedWord),
      popoverWord: clearPopoverWord ? null : (popoverWord ?? this.popoverWord),
      isCurrentCueBookmarked:
          isCurrentCueBookmarked ?? this.isCurrentCueBookmarked,
      iphoneTranscriptMode: iphoneTranscriptMode ?? this.iphoneTranscriptMode,
      isClipperExpanded: isClipperExpanded ?? this.isClipperExpanded,
      clipStartMs: clearClipRange ? null : (clipStartMs ?? this.clipStartMs),
      clipEndMs: clearClipRange ? null : (clipEndMs ?? this.clipEndMs),
      isShadowingExpanded: isShadowingExpanded ?? this.isShadowingExpanded,
      shadowingState: shadowingState ?? this.shadowingState,
      rateBeforeTempSlow: clearRateBeforeTempSlow
          ? null
          : (rateBeforeTempSlow ?? this.rateBeforeTempSlow),
      skipConfig: skipConfig ?? this.skipConfig,
      audioTrackState: audioTrackState ?? this.audioTrackState,
    );
  }
}

/// Controller bridging [IMediaEngine] streams with cue navigation and UI state.
final class IntensivePlayerController extends StateNotifier<PlayerUiState> {
  IntensivePlayerController({
    required this.engine,
    required PlayerLaunchRequest request,
    ShadowingEngine? shadowingEngine,
    PlayerExitBehavior exitBehavior = PlayerExitBehavior.pauseAndClose,
    PlayerExitBehavior Function()? readExitBehavior,
    Future<void> Function(Uint8List bytes, double speed)? playAudioBytes,
    Future<void> Function()? stopAudioBytes,
    MediaMetadataWritePort? metadataWriter,
    bool Function()? readShadowAutoCompare,
    bool Function()? readAutoPauseOnWordTap,
    TrackAndSkipPersistencePort? trackAndSkipPersistence,
    PlaybackTransportPort? playbackTransport,
    void Function(AudioTrackConfig?)? onActiveAudioTrackConfigChanged,
    void Function()? onClearActiveAudioTrackConfig,
    void Function()? onAdvanceToNextEpisode,
    BlindGlossPreAnalyzer? blindGlossPreAnalyzer,
    StudyLibraryId Function()? readStudyLanguage,
    LanguageTag? Function()? readGlossLanguage,
    LanguageResourcePackAvailability Function()? readBlindGlossPackAvailability,
    ObjectiveCefrLevel? Function()? readBlindGlossUserLevel,
    void Function()? onCueGlossSnapshotUpdated,
  })  : _shadowingEngine = shadowingEngine,
        _exitBehavior = exitBehavior,
        _readExitBehavior = readExitBehavior,
        _playAudioBytes = playAudioBytes,
        _stopAudioBytes = stopAudioBytes,
        _metadataWriter = metadataWriter,
        _trackAndSkipPersistence = trackAndSkipPersistence,
        _playbackTransport = playbackTransport,
        _onActiveAudioTrackConfigChanged = onActiveAudioTrackConfigChanged,
        _onClearActiveAudioTrackConfig = onClearActiveAudioTrackConfig,
        _onAdvanceToNextEpisode = onAdvanceToNextEpisode,
        _blindGlossPreAnalyzer = blindGlossPreAnalyzer,
        _readStudyLanguage = readStudyLanguage,
        _boundLibraryId = readStudyLanguage?.call(),
        _readGlossLanguage = readGlossLanguage,
        _readBlindGlossPackAvailability = readBlindGlossPackAvailability,
        _readBlindGlossUserLevel = readBlindGlossUserLevel,
        _onCueGlossSnapshotUpdated = onCueGlossSnapshotUpdated,
        _readShadowAutoCompare = readShadowAutoCompare ?? (() => true),
        _readAutoPauseOnWordTap = readAutoPauseOnWordTap ?? (() => true),
        super(
          PlayerUiState(
            launchRequest: request,
            playback: engine.currentState.sourceUri == null ||
                    engine.currentState.sourceUri == request.playableUri
                ? engine.currentState
                : const MediaPlaybackState(),
            activeCueIndex: _cueIndexAtPosition(
              request.cues,
              request.initialPositionMs,
            ),
            shadowingState:
                shadowingEngine?.state ?? const ShadowingSessionState(),
            skipConfig: SkipIntroOutroConfig.create(
                  introDurationMs: request.skipIntroMs,
                  outroDurationMs: request.skipOutroMs,
                ).valueOrNull ??
                SkipIntroOutroConfig.disabled,
          ),
        ) {
    _controllerToken = ++_nextControllerToken;
    _latestEngineOwnerToken[engine] = _controllerToken;
    // A restored position (> 0) must survive open-settle ticks from a transport
    // that has not yet applied `start`; only a settled position may persist.
    _playbackSettled = request.initialPositionMs == 0;
    _mediaId = request.mediaId;
    _initialPositionMs = request.initialPositionMs;
    // Seed with the session's initial position so merely opening a media item
    // without advancing or seeking never emits a redundant write (and never
    // clobbers persisted progress with a stale 0 on open).
    _lastPersistedPositionMs = request.initialPositionMs;
    _audioTrackController = AudioTrackSessionController(
      mediaId: request.mediaId,
      containerId: request.containerId,
      tracks: const <AudioTrackDescriptor>[],
      persistence: _trackAndSkipPersistence,
      transport: _playbackTransport,
      isSessionActive: _isAudioSessionActive,
    );
    _audioTrackSub = _audioTrackController.stateStream.listen((nextAudio) {
      if (_disposed) return;
      state = state.copyWith(audioTrackState: nextAudio);
      if (nextAudio.hasExplicitConfig) {
        _emittedActiveAudioConfig = true;
        _onActiveAudioTrackConfigChanged?.call(nextAudio.activeConfig);
      }
    });
    _stateSub = engine.stateStream.listen(_onPlaybackState);
    _shadowSub = _shadowingEngine?.stateStream.listen((nextShadow) {
      state = state.copyWith(shadowingState: nextShadow);
    });
    unawaited(_loadPersistedSkipAndAudio());
    unawaited(_openInitialMedia());
    syncBlindGlossPreAnalysis();
  }

  List<AudioTrackDescriptor> _buildTrackDescriptors(
    List<AudioTrackInfo> engineTracks,
  ) {
    final transportTracks = _playbackTransport?.currentState.audioTracks ??
        const <PlaybackAudioTrack>[];
    final defaultById = <String, bool>{
      for (final t in transportTracks) t.id: t.isDefault,
    };
    return engineTracks
        .map(
          (t) => AudioTrackDescriptor(
            id: t.id,
            title: t.title,
            languageCode: t.languageCode,
            isDefault: defaultById[t.id] ?? false,
          ),
        )
        .toList(growable: false);
  }

  Future<void> _loadPersistedSkipAndAudio() async {
    final persistence = _trackAndSkipPersistence;
    if (persistence == null) return;
    final skipRes =
        await persistence.loadSkipConfig(state.launchRequest.mediaId);
    if (!_disposed && skipRes.isOk) {
      final loaded = skipRes.valueOrNull!;
      if (loaded != state.skipConfig) {
        state = state.copyWith(skipConfig: loaded);
      }
    }
    await _audioTrackController.load();
  }

  /// Opens the launch media and forwards a hard failure into the UI state.
  /// Previously the result was dropped by `unawaited`, so a failed open looked
  /// exactly like a stalled 00:00 transport.
  Future<void> _openInitialMedia() async {
    final request = state.launchRequest;
    final res = await engine.open(
      request.playableUri,
      initialPosition: Duration(milliseconds: request.initialPositionMs),
      httpHeaders: request.httpHeaders,
    );
    if (_disposed) return;
    final failure = res.errorOrNull;
    if (failure != null) {
      if (failure.code == EchoErrorCode.cancelled) return;
      _initialOpenCompleted = true;
      _initialOpenSucceeded = false;
      state = state.copyWith(
        playback: state.playback.copyWith(errorMessage: failure.message),
      );
      return;
    }
    _initialOpenCompleted = true;
    _initialOpenSucceeded = true;
    _syncAudioTracksIfMatching(engine.currentState);
    final openAction = _skipStateMachine.onEpisodeOpened(
      episodeId: request.mediaId,
      config: state.skipConfig,
      totalDurationMs: engine.currentState.duration.inMilliseconds,
      initialPositionMs: request.initialPositionMs,
      autoAdvanceFromPreviousOutro: request.autoAdvanceFromPreviousOutro,
      isResume: request.initialPositionMs > 0 &&
          !request.autoAdvanceFromPreviousOutro,
    );
    if (openAction.kind == SkipActionKind.skipIntro &&
        openAction.targetPositionMs != null) {
      await engine.seek(Duration(milliseconds: openAction.targetPositionMs!));
    }
    if (!_disposed &&
        request.autoPlayOnOpen &&
        engine.currentState.errorMessage == null) {
      await engine.play();
    }
    if (!_disposed) {
      final latest = engine.currentState;
      final sameSource = latest.sourceUri == null ||
          latest.sourceUri == state.launchRequest.playableUri;
      if (sameSource &&
          (latest.isPlaying != state.playback.isPlaying ||
              latest.position != state.playback.position)) {
        _onPlaybackState(latest);
      }
    }
  }

  static final Expando<int> _latestEngineOwnerToken = Expando<int>();
  static int _nextControllerToken = 0;

  late final int _controllerToken;
  late final String _mediaId;
  late final int _initialPositionMs;
  final IMediaEngine engine;
  final ShadowingEngine? _shadowingEngine;
  final TrackAndSkipPersistencePort? _trackAndSkipPersistence;
  final PlaybackTransportPort? _playbackTransport;
  final void Function(AudioTrackConfig?)? _onActiveAudioTrackConfigChanged;
  final void Function()? _onClearActiveAudioTrackConfig;
  void Function()? _onAdvanceToNextEpisode;
  final BlindGlossPreAnalyzer? _blindGlossPreAnalyzer;
  final StudyLibraryId Function()? _readStudyLanguage;
  final StudyLibraryId? _boundLibraryId;
  final LanguageTag? Function()? _readGlossLanguage;
  final LanguageResourcePackAvailability Function()?
      _readBlindGlossPackAvailability;
  final ObjectiveCefrLevel? Function()? _readBlindGlossUserLevel;
  final void Function()? _onCueGlossSnapshotUpdated;
  SubtitleRevision? _activeGlossRevision;
  StreamSubscription<TaskProgress>? _glossProgressSub;
  int _glossRunSeq = 0;
  final PlaybackSkipStateMachine _skipStateMachine = PlaybackSkipStateMachine();
  late final AudioTrackSessionController _audioTrackController;
  StreamSubscription<AudioTrackSessionState>? _audioTrackSub;
  List<AudioTrackDescriptor>? _lastAudioTracks;
  bool _emittedActiveAudioConfig = false;
  bool _initialOpenCompleted = false;
  bool _initialOpenSucceeded = false;
  bool _playbackSettled = false;

  AudioTrackSessionController get audioTrackController => _audioTrackController;

  bool _isAudioSessionActive() {
    if (_disposed) return false;
    final readLib = _readStudyLanguage;
    final boundLib = _boundLibraryId;
    if (readLib == null || boundLib == null) return true;
    return readLib() == boundLib;
  }

  /// Invalidates in-flight audio track metadata writes when the active study
  /// library changes away from the library bound at player launch.
  void notifyStudyLibraryChanged(StudyLibraryId nextLibraryId) {
    if (_boundLibraryId != null && nextLibraryId != _boundLibraryId) {
      _audioTrackController.invalidateSession();
    }
  }

  bool _matchesCurrentSource(MediaPlaybackState next) {
    if (!_initialOpenCompleted || !_initialOpenSucceeded) return false;
    return next.sourceUri == state.launchRequest.playableUri;
  }

  static bool _sameTrackDescriptors(
    List<AudioTrackDescriptor>? a,
    List<AudioTrackDescriptor> b,
  ) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _syncAudioTracksIfMatching(MediaPlaybackState next) {
    if (_disposed || !_matchesCurrentSource(next)) return;
    final nextTrackDescriptors = _buildTrackDescriptors(next.audioTracks);
    if (!_sameTrackDescriptors(_lastAudioTracks, nextTrackDescriptors)) {
      _lastAudioTracks = nextTrackDescriptors;
      _audioTrackController.updateTracks(
        nextTrackDescriptors,
        preferredActiveTrackId: next.activeAudioTrackId,
      );
    }
  }

  void setAdvanceToNextEpisodeHandler(void Function()? handler) {
    _onAdvanceToNextEpisode = handler;
  }

  Future<Result<void, EchoError>> updateSkipConfig(
    SkipIntroOutroConfig config,
  ) async {
    final previous = state.skipConfig;
    state = state.copyWith(skipConfig: config);
    final persistence = _trackAndSkipPersistence;
    if (persistence == null) {
      return const Ok<void, EchoError>(null);
    }
    final res = await persistence.saveSkipConfig(
      state.launchRequest.mediaId,
      config,
    );
    if (res.isErr && !_disposed) {
      state = state.copyWith(skipConfig: previous);
    }
    return res;
  }

  Future<Result<int, EchoError>> applySkipConfigToSeries(
    SkipIntroOutroConfig config,
  ) async {
    final persistence = _trackAndSkipPersistence;
    if (persistence == null) {
      return const Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前环境未挂载剧集持久化存储',
        ),
      );
    }
    final containerId = state.launchRequest.containerId;
    if (containerId == null || containerId.isEmpty) {
      return const Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '当前媒体不属于任何剧集',
        ),
      );
    }
    final saveRes = await updateSkipConfig(config);
    if (saveRes.isErr) {
      return Err<int, EchoError>(saveRes.errorOrNull!);
    }
    return persistence.applySeriesSkipConfig(
      containerId: containerId,
      config: config,
    );
  }
  PlayerExitBehavior _exitBehavior;
  final PlayerExitBehavior Function()? _readExitBehavior;
  final Future<void> Function(Uint8List bytes, double speed)? _playAudioBytes;
  final Future<void> Function()? _stopAudioBytes;
  final MediaMetadataWritePort? _metadataWriter;
  Timer? _progressPersistTimer;
  int? _pendingPositionMs;
  int? _pendingDurationMs;
  int _lastPersistedPositionMs = -1;
  int _lastPersistedDurationMs = 0;
  Future<void> _persistQueue = Future<void>.value();
  Future<void>? _inFlightExit;
  bool _hasExited = false;

  void setExitBehavior(PlayerExitBehavior next) {
    _exitBehavior = next;
  }

  bool _isPlaybackSettled(MediaPlaybackState next) {
    if (_playbackSettled) return true;
    if (next.errorMessage != null) return false;
    final requestedMs = state.launchRequest.initialPositionMs;
    if (requestedMs <= 0) return true;
    if (next.duration <= Duration.zero) return false;
    final durMs = next.duration.inMilliseconds;
    final targetMs = math.min(requestedMs, durMs);
    final tolerance = math.max(250, targetMs ~/ 10);
    return next.position.inMilliseconds >= targetMs - tolerance;
  }

  void _queuePlaybackPosition(MediaPlaybackState next,
      {bool immediate = false}) {
    if (_metadataWriter == null) return;
    final positionMs = math.max(0, next.position.inMilliseconds);
    _pendingPositionMs = positionMs;
    final durationMs = next.duration.inMilliseconds;
    if (durationMs > 0) {
      _pendingDurationMs = durationMs;
    }
    if (immediate) {
      _progressPersistTimer?.cancel();
      _progressPersistTimer = null;
      unawaited(_flushPlaybackPosition());
      return;
    }
    _progressPersistTimer ??= Timer(const Duration(milliseconds: 750), () {
      _progressPersistTimer = null;
      unawaited(_flushPlaybackPosition());
    });
  }

  /// Captures the authoritative transport position (when same-source, settled,
  /// and outside clipper preview) and flushes immediately through the
  /// serialized persistence queue.
  Future<void> flushPlaybackPositionNow() {
    if (_disposed) return _persistQueue;
    _captureCurrentTransportPositionIfEligible();
    _progressPersistTimer?.cancel();
    _progressPersistTimer = null;
    return _flushPlaybackPosition();
  }

  void _captureCurrentTransportPositionIfEligible() {
    final current = engine.currentState;
    final sameSource = current.sourceUri == null ||
        current.sourceUri == state.launchRequest.playableUri;
    final openReady = _initialOpenSucceeded ||
        current.duration > Duration.zero ||
        current.isPlaying;
    if (!sameSource ||
        !openReady ||
        current.errorMessage != null ||
        state.isClipperExpanded) {
      return;
    }
    if (_playbackSettled || _isPlaybackSettled(current)) {
      _playbackSettled = true;
      _pendingPositionMs = math.max(0, current.position.inMilliseconds);
      final durationMs = current.duration.inMilliseconds;
      if (durationMs > 0) {
        _pendingDurationMs = durationMs;
      }
    }
  }

  /// Serialized so an older in-flight write can never land after a newer one.
  Future<void> _flushPlaybackPosition() {
    final writer = _metadataWriter;
    final pending = _pendingPositionMs;
    if (writer == null || pending == null) return _persistQueue;
    final pendingDur = _pendingDurationMs;
    _pendingPositionMs = null;
    final durationToWrite =
        (pendingDur != null && pendingDur > 0 && pendingDur != _lastPersistedDurationMs)
            ? pendingDur
            : null;
    if (_lastPersistedPositionMs == pending &&
        (durationToWrite == null || pending == _initialPositionMs)) {
      return _persistQueue;
    }
    _lastPersistedPositionMs = pending;
    if (durationToWrite != null) {
      _lastPersistedDurationMs = durationToWrite;
    }
    final mediaId = _mediaId;
    final next = _persistQueue.then((_) async {
      await writer.updatePlaybackPosition(
        mediaId: mediaId,
        positionMs: pending,
        durationMs: durationToWrite,
      );
    }).catchError((Object _, StackTrace __) {});
    _persistQueue = next;
    return next;
  }

  PlayerExitBehavior _currentExitBehavior() =>
      _readExitBehavior != null ? _readExitBehavior() : _exitBehavior;
  final bool Function() _readShadowAutoCompare;
  final bool Function() _readAutoPauseOnWordTap;
  StreamSubscription<MediaPlaybackState>? _stateSub;
  StreamSubscription<ShadowingSessionState>? _shadowSub;
  StreamSubscription<MediaPlaybackState>? _shadowCompareSub;
  Timer? _shadowCompareTimer;
  Timer? _shadowCompareSettleTimer;
  Timer? _shadowCompareMinElapsedTimer;
  Completer<void>? _shadowCompareDone;
  Timer? _selfCompareTimer;
  Completer<void>? _selfCompareDone;
  int _shadowRecordOriginMs = 0;
  int? _shadowLockedCueIndex;
  int? _pinnedJumpCueIndex;
  int? _pinnedJumpStartMs;
  int? _pinnedJumpEndMs;
  int _pinnedJumpToleranceMs = 0;
  int _pinnedJumpGeneration = 0;
  bool _pinnedJumpSeekInFlight = false;
  bool _pinnedJumpInStaleGrace = false;
  Timer? _pinnedJumpStaleGraceTimer;
  int _shadowGeneration = 0;
  bool _shadowBusy = false;
  bool _disposed = false;
  ({Duration position, bool isPlaying})? _clipperEntrySnapshot;

  static const int _shadowWavLeadingSilenceMs = 180;
  static const int _shadowWavTrailingSilenceMs = 120;
  static const int _seekBoundaryRoundingToleranceMs = 50;
  static const int _jumpPinMaxStaleGraceMs = 120;

  /// Releases the active seek-rounding pin without bumping
  /// `_pinnedJumpGeneration`, so an in-flight `jumpToCue()` that legitimately
  /// received an in-cue position tick before `engine.seek()` resolved still
  /// completes its post-seek `setAbLoop()`.
  void _releasePinnedJump() {
    _pinnedJumpCueIndex = null;
    _pinnedJumpStartMs = null;
    _pinnedJumpEndMs = null;
    _pinnedJumpToleranceMs = 0;
    _pinnedJumpSeekInFlight = false;
    _pinnedJumpInStaleGrace = false;
    _pinnedJumpStaleGraceTimer?.cancel();
    _pinnedJumpStaleGraceTimer = null;
  }

  /// Invalidates both the active pin and any in-flight `jumpToCue()` generation
  /// (used on explicit superseding actions: new jump, user seek, cue reload,
  /// or controller dispose).
  void _invalidatePinnedJump() {
    ++_pinnedJumpGeneration;
    _releasePinnedJump();
  }

  void _onPlaybackState(MediaPlaybackState next) {
    if (_disposed) return;
    // Never let a former/overlapping session's transport ticks mutate this
    // controller's UI or persist under this episode's mediaId.
    if (next.sourceUri != null &&
        next.sourceUri != state.launchRequest.playableUri) {
      return;
    }
    final posMs = next.position.inMilliseconds;
    if (state.isClipperExpanded) {
      final end = state.clipEndMs;
      if (end != null && next.isPlaying && posMs >= end - 25) {
        unawaited(engine.pause());
      }
    }
    final cues = state.launchRequest.cues;
    var naturalIdx = cues.isEmpty ? 0 : _cueIndexAtPosition(cues, posMs);
    final pinnedIdx = _pinnedJumpCueIndex;
    final pinnedStart = _pinnedJumpStartMs;
    final pinnedEnd = _pinnedJumpEndMs;
    if (pinnedIdx != null && pinnedStart != null && cues.isNotEmpty) {
      final safePinnedIdx = pinnedIdx.clamp(0, cues.length - 1);
      final inRoundingBand =
          posMs >= pinnedStart - _pinnedJumpToleranceMs && posMs <= pinnedStart;
      final advancedIntoPinnedCue =
          posMs > pinnedStart && (pinnedEnd == null || posMs <= pinnedEnd);
      if (inRoundingBand) {
        naturalIdx = safePinnedIdx;
      } else if (advancedIntoPinnedCue) {
        _releasePinnedJump();
      } else if (_pinnedJumpSeekInFlight || _pinnedJumpInStaleGrace) {
        // Hold pin across buffered pre-seek ticks until the seek settles so a
        // subsequent -1ms libmpv PTS settle tick still resolves to safePinnedIdx.
        naturalIdx = safePinnedIdx;
      } else {
        _releasePinnedJump();
      }
    }
    final prevIdx = state.activeCueIndex;
    final prevCue = state.activeCue;
    final holdingFinishedCue = prevCue != null &&
        cues.isNotEmpty &&
        posMs >= prevCue.endMs &&
        (naturalIdx == prevIdx ||
            (naturalIdx > prevIdx && posMs < cues[naturalIdx].startMs));
    final evalIdx = holdingFinishedCue ? prevIdx : naturalIdx;

    final shadow = _shadowingEngine;
    final isShadowActive = shadow != null &&
        (shadow.state.isRecording ||
            shadow.state.comparisonTarget != ShadowComparisonTarget.none);
    final lockedIdx =
        isShadowActive && _shadowLockedCueIndex != null && cues.isNotEmpty
            ? _shadowLockedCueIndex!.clamp(0, cues.length - 1)
            : null;
    var resolvedIdx = lockedIdx ??
        ((holdingFinishedCue && (shadow?.state.isWaitingForEcho ?? false))
            ? prevIdx
            : naturalIdx);
    if (lockedIdx == null && shadow != null && cues.isNotEmpty) {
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

    final completedSingleLoop = state.cueLoopMode == PlayerCueLoopMode.once &&
        next.abLoop != null &&
        posMs >= next.abLoop!.end.inMilliseconds - 25;
    if (completedSingleLoop) {
      unawaited(engine.clearAbLoop());
    }
    _syncAudioTracksIfMatching(next);

    final skipContext = state.isClipperExpanded
        ? SkipPlaybackContext.clipPreview
        : isShadowActive
            ? SkipPlaybackContext.shadowing
            : state.cueLoopMode != PlayerCueLoopMode.off
                ? SkipPlaybackContext.singleCueLoop
                : next.abLoop != null
                    ? SkipPlaybackContext.abLoop
                    : !next.isPlaying
                        ? SkipPlaybackContext.userSeeking
                        : SkipPlaybackContext.normalContinuous;
    final skipAction = _skipStateMachine.onPositionTick(
      positionMs: posMs,
      totalDurationMs: next.duration.inMilliseconds,
      config: state.skipConfig,
      context: skipContext,
      hasNextEpisode: state.launchRequest.hasNextEpisode,
    );
    switch (skipAction.kind) {
      case SkipActionKind.none:
        break;
      case SkipActionKind.skipIntro:
        final target = skipAction.targetPositionMs;
        if (target != null) {
          unawaited(engine.seek(Duration(milliseconds: target)));
        }
      case SkipActionKind.advanceToNextEpisode:
        unawaited(engine.pause());
        _onAdvanceToNextEpisode?.call();
      case SkipActionKind.stopAtOutro:
        unawaited(engine.pause());
    }

    state = state.copyWith(
      playback: next,
      activeCueIndex: resolvedIdx,
      isSingleLoopEnabled: completedSingleLoop ? false : null,
      cueLoopMode: completedSingleLoop ? PlayerCueLoopMode.off : null,
    );
    if (next.isPlaying && _inFlightExit == null) {
      _hasExited = false;
    }
    final settled = _isPlaybackSettled(next);
    if (settled) _playbackSettled = true;
    final openReady = _initialOpenSucceeded ||
        next.duration > Duration.zero ||
        next.isPlaying;
    if (settled &&
        openReady &&
        next.errorMessage == null &&
        !state.isClipperExpanded) {
      _queuePlaybackPosition(next, immediate: !next.isPlaying);
    }
  }

  static int _cueIndexAtPosition(List<PlayerCueItem> cues, int posMs) =>
      resolvePlayerCueIndexAtPosition(cues, posMs);

  Future<void> togglePlayPause() async {
    _hasExited = false;
    if (state.isClipperExpanded) {
      if (state.playback.isPlaying) {
        await engine.pause();
      } else {
        await _playClipPreview();
      }
    } else if (state.playback.isPlaying) {
      await engine.pause();
    } else {
      await engine.play();
    }
    if (!_disposed) {
      final latest = engine.currentState;
      final sameSource = latest.sourceUri == null ||
          latest.sourceUri == state.launchRequest.playableUri;
      if (sameSource && latest.isPlaying != state.playback.isPlaying) {
        _onPlaybackState(latest);
      }
    }
  }

  /// Plays the clipper preview once: from the clip's first frame until the
  /// out point, then pauses. Never leaks playback past the clip boundary.
  Future<void> _playClipPreview() async {
    final start = state.clipStartMs;
    final end = state.clipEndMs;
    final pos = state.playback.position.inMilliseconds;
    if (start != null && (pos < start || (end != null && pos >= end - 25))) {
      await engine.seek(Duration(milliseconds: start));
    }
    await engine.play();
  }

  /// Updates the clip selection range driving the player's clip-relative
  /// duration/progress. Called by the clipper panel when handles move.
  void updateClipSelection(int startMs, int endMs) {
    if (!state.isClipperExpanded) return;
    if (endMs <= startMs) return;
    if (state.clipStartMs == startMs && state.clipEndMs == endMs) return;
    state = state.copyWith(clipStartMs: startMs, clipEndMs: endMs);
  }

  int _previewSeekSeq = 0;

  /// Scrubs the preview to an absolute media time inside the clip (no play).
  /// Uses a latest-wins sequence guard so rapid handle reversals never let a
  /// stale pause/seek overwrite a newer handle position (#341).
  Future<Result<void, EchoError>> previewClipSeek(int positionMs) async {
    if (_disposed || !state.isClipperExpanded) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'clipper preview seek ignored while inactive',
        ),
      );
    }
    final seq = ++_previewSeekSeq;
    if (state.playback.isPlaying) {
      final pauseRes = await engine.pause();
      if (_disposed || !state.isClipperExpanded || seq != _previewSeekSeq) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: 'clipper preview seek superseded',
          ),
        );
      }
      if (pauseRes.isErr) {
        return pauseRes;
      }
    }
    final seekRes = await engine.seek(Duration(milliseconds: positionMs));
    if (_disposed || !state.isClipperExpanded || seq != _previewSeekSeq) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'clipper preview seek superseded',
        ),
      );
    }
    return seekRes;
  }

  bool get _hasActiveShadowComparison {
    final target = _shadowingEngine?.state.comparisonTarget;
    return (target != null && target != ShadowComparisonTarget.none) ||
        _shadowCompareDone != null ||
        _selfCompareDone != null;
  }

  Future<void> jumpToCue(int index) async {
    final cues = state.launchRequest.cues;
    if (cues.isEmpty) return;
    _hasExited = false;
    _playbackSettled = true;
    if (_hasActiveShadowComparison) {
      await _cancelShadowComparison(pause: false);
      if (_disposed) return;
    }
    final clamped = index.clamp(0, cues.length - 1);
    final cue = cues[clamped];
    final curDur = math.max(0, cue.endMs - cue.startMs);
    final prevDur = clamped > 0
        ? math.max(0, cues[clamped - 1].endMs - cues[clamped - 1].startMs)
        : _seekBoundaryRoundingToleranceMs;
    final boundedTol = math.min(
      _seekBoundaryRoundingToleranceMs,
      math.min(math.max(1, prevDur ~/ 4), math.max(1, curDur ~/ 2)),
    );
    final pinGen = ++_pinnedJumpGeneration;
    _pinnedJumpStaleGraceTimer?.cancel();
    _pinnedJumpStaleGraceTimer = null;
    _pinnedJumpCueIndex = clamped;
    _pinnedJumpStartMs = cue.startMs;
    _pinnedJumpEndMs = cue.endMs;
    _pinnedJumpToleranceMs = boundedTol;
    _pinnedJumpSeekInFlight = true;
    _pinnedJumpInStaleGrace = true;

    state = state.copyWith(activeCueIndex: clamped);
    _prioritizeBlindGlossSeek(clamped);
    await engine.seek(Duration(milliseconds: cue.startMs));
    if (_disposed || pinGen != _pinnedJumpGeneration) return;
    if (_pinnedJumpCueIndex != null) {
      _pinnedJumpSeekInFlight = false;
      final graceMs = math.min(_jumpPinMaxStaleGraceMs, math.max(20, curDur));
      _pinnedJumpStaleGraceTimer = Timer(
        Duration(milliseconds: graceMs),
        () {
          if (pinGen == _pinnedJumpGeneration) {
            _pinnedJumpInStaleGrace = false;
            _pinnedJumpStaleGraceTimer = null;
          }
        },
      );
    }
    if (state.cueLoopMode != PlayerCueLoopMode.off) {
      await engine.setAbLoop(
        Duration(milliseconds: cue.startMs),
        Duration(milliseconds: cue.endMs),
      );
    }
  }

  /// Seeks to [cue]'s start timestamp and starts playback immediately (#137).
  Future<void> playCueFromStart(PlayerCueItem cue) async {
    final cues = state.launchRequest.cues;
    _hasExited = false;
    _playbackSettled = true;
    final matchedIdx = cues.indexWhere(
      (c) => c.index == cue.index && c.startMs == cue.startMs,
    );
    if (matchedIdx >= 0) {
      await jumpToCue(matchedIdx);
    } else {
      await engine.seek(Duration(milliseconds: cue.startMs));
      if (state.cueLoopMode != PlayerCueLoopMode.off) {
        await engine.setAbLoop(
          Duration(milliseconds: cue.startMs),
          Duration(milliseconds: cue.endMs),
        );
      }
    }
    await engine.play();
  }

  /// Seeks without changing cue selection through an implicit cue jump.
  /// Playback ticks will resolve the cue from the resulting position.
  Future<void> seekToPosition(Duration position) async {
    _hasExited = false;
    _playbackSettled = true;
    _invalidatePinnedJump();
    final targetMs = math.max(0, position.inMilliseconds);
    _skipStateMachine.onUserSeek(
      targetPositionMs: targetMs,
      config: state.skipConfig,
      totalDurationMs: state.playback.duration.inMilliseconds,
    );
    final cues = state.launchRequest.cues;
    if (cues.isNotEmpty) {
      _prioritizeBlindGlossSeek(resolvePlayerCueIndexAtPosition(cues, targetMs));
    }
    await engine.seek(position);
  }

  Future<void> stepCue(int delta) async {
    await jumpToCue(state.activeCueIndex + delta);
  }

  Future<void> toggleSingleCueLoop() async {
    final cue = state.activeCue;
    if (cue == null) return;
    switch (state.cueLoopMode) {
      case PlayerCueLoopMode.off:
        final res = await engine.setAbLoop(
          Duration(milliseconds: cue.startMs),
          Duration(milliseconds: cue.endMs),
        );
        if (res.isOk) {
          state = state.copyWith(
            isSingleLoopEnabled: true,
            cueLoopMode: PlayerCueLoopMode.once,
          );
        }
      case PlayerCueLoopMode.once:
        state = state.copyWith(
          isSingleLoopEnabled: true,
          cueLoopMode: PlayerCueLoopMode.infinite,
        );
      case PlayerCueLoopMode.infinite:
        await engine.clearAbLoop();
        state = state.copyWith(
          isSingleLoopEnabled: false,
          cueLoopMode: PlayerCueLoopMode.off,
        );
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
    if (!state.isClipperExpanded) {
      _clipperEntrySnapshot = (
        position: engine.currentState.position,
        isPlaying: engine.currentState.isPlaying,
      );
      // Clipper preview is a separate transport mode. Start it paused at the
      // active cue's first frame; closing restores the exact entry position
      // and playing state instead of leaking the preview seek into playback.
      unawaited(engine.pause());
      final cue = state.activeCue;
      if (cue != null) {
        unawaited(engine.seek(Duration(milliseconds: cue.startMs)));
      }
      state = state.copyWith(
        isClipperExpanded: true,
        clipStartMs: cue?.startMs,
        clipEndMs: cue?.endMs,
      );
      return;
    }

    final snapshot = _clipperEntrySnapshot;
    _clipperEntrySnapshot = null;
    // A clipper audition must never leak its loop into the player after close.
    unawaited(engine.clearAbLoop());
    state = state.copyWith(
      isSingleLoopEnabled: false,
      cueLoopMode: PlayerCueLoopMode.off,
      isClipperExpanded: false,
      clearClipRange: true,
    );
    if (snapshot != null) {
      unawaited(_restoreClipperEntry(snapshot));
    }
  }

  Future<void> _restoreClipperEntry(
    ({Duration position, bool isPlaying}) snapshot,
  ) async {
    // Let the panel's unmount cleanup finish clearing audition state first.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (_disposed) return;
    _playbackSettled = true;
    await engine.clearAbLoop();
    await engine.seek(snapshot.position);
    if (snapshot.isPlaying) {
      await engine.play();
    } else {
      await engine.pause();
    }
  }

  void toggleShadowingExpanded() {
    state = state.copyWith(isShadowingExpanded: !state.isShadowingExpanded);
  }

  bool _isShadowGenerationCurrent(int generation) =>
      !_disposed && generation == _shadowGeneration;

  Future<void> playWavBytes(
    Uint8List bytes, {
    double speed = 1.0,
  }) async {
    final playBytes = _playAudioBytes;
    if (playBytes == null || _disposed) return;
    await playBytes(bytes, speed);
  }

  static bool _hasAudiblePcmSignal(RecordedTake take) {
    for (final sample in take.pcm16Samples) {
      if (sample != 0) return true;
    }
    return false;
  }

  Future<void> _autoCompareTake({
    required int startMs,
    required int endMs,
    required RecordedTake take,
    required int generation,
    int? lockedCueIndex,
  }) async {
    if (!_isShadowGenerationCurrent(generation)) return;
    if (lockedCueIndex != null) {
      _shadowLockedCueIndex = lockedCueIndex;
    }

    final safeDuration = math.max(0, endMs - startMs);
    Completer<void>? done;
    StreamSubscription<MediaPlaybackState>? compareSub;
    Timer? timer;
    Timer? settleTimer;
    Timer? minElapsedTimer;

    try {
      if (safeDuration > 0) {
        _shadowingEngine?.playOriginal(lockedCueIndex ?? state.activeCueIndex);
        await engine.clearAbLoop();
        if (!_isShadowGenerationCurrent(generation)) return;
        // Seek BEFORE attaching the listener so stale pre-seek positions
        // (>= endMs) do not finish original playback in 0ms.
        await engine.seek(Duration(milliseconds: startMs));
        if (!_isShadowGenerationCurrent(generation)) return;

        done = Completer<void>();
        _shadowCompareDone = done;
        final activeDone = done;

        final rawRate = engine.currentState.rate;
        final effectiveRate = (rawRate.isFinite && rawRate > 0 ? rawRate : 1.0)
            .clamp(IMediaEngine.minRate, IMediaEngine.maxRate);
        final expectedWallMs =
            math.max(1, (safeDuration / effectiveRate).ceil());
        final fallbackTimeoutMs = expectedWallMs + 600;
        final minElapsedMs = math.min(
          expectedWallMs,
          math.max(200, expectedWallMs ~/ 2),
        );
        final postSeekSettleMs = math.min(80, expectedWallMs ~/ 2);
        final maxEarlyAdvanceMs =
            (postSeekSettleMs * effectiveRate).ceil() + 300;
        const staleJumpOvershootMs = 400;

        var sawPlayingInCue = false;
        var sawPlayingAdvanceInCue = false;
        var postSeekSettleDone = postSeekSettleMs <= 0;
        var minElapsedDone = false;

        if (!postSeekSettleDone) {
          settleTimer = Timer(
            Duration(milliseconds: postSeekSettleMs),
            () {
              postSeekSettleDone = true;
            },
          );
          _shadowCompareSettleTimer = settleTimer;
        }
        minElapsedTimer = Timer(
          Duration(milliseconds: minElapsedMs),
          () {
            minElapsedDone = true;
          },
        );
        _shadowCompareMinElapsedTimer = minElapsedTimer;

        compareSub = engine.stateStream.listen((next) {
          if (!next.isPlaying) return;
          final posMs = next.position.inMilliseconds;
          if (posMs < endMs) {
            if (posMs >= math.max(0, startMs - _seekBoundaryRoundingToleranceMs)) {
              sawPlayingInCue = true;
              if (posMs > startMs &&
                  (postSeekSettleDone ||
                      (posMs - startMs) <= maxEarlyAdvanceMs)) {
                sawPlayingAdvanceInCue = true;
              }
            }
            return;
          }
          final withinEndOvershoot = (posMs - endMs) <= staleJumpOvershootMs;
          final reachedEnd = sawPlayingAdvanceInCue ||
              minElapsedDone ||
              (sawPlayingInCue && postSeekSettleDone && withinEndOvershoot);
          if (reachedEnd && !activeDone.isCompleted) {
            activeDone.complete();
          }
        });
        _shadowCompareSub = compareSub;
        timer = Timer(
          Duration(milliseconds: fallbackTimeoutMs),
          () {
            if (!activeDone.isCompleted) activeDone.complete();
          },
        );
        _shadowCompareTimer = timer;

        await engine.play();
        await activeDone.future;
        if (!_isShadowGenerationCurrent(generation)) return;
        await engine.pause();
        await engine.seek(Duration(milliseconds: startMs));
        if (!_isShadowGenerationCurrent(generation)) return;
      }

      final playBytes = _playAudioBytes;
      if (playBytes == null && take.pcm16Samples.isEmpty) return;
      _shadowingEngine
          ?.playSelfRecording(lockedCueIndex ?? state.activeCueIndex);
      final normalized = PcmLoudnessNormalizer.normalizeForPlayback(
        take.pcm16Samples,
        sampleRateHz: take.sampleRateHz,
      );
      final wav = PcmWavEncoder.encodePcm16MonoWav(
        normalized.samples,
        sampleRateHz: take.sampleRateHz,
        leadingSilenceMs: _shadowWavLeadingSilenceMs,
        trailingSilenceMs: _shadowWavTrailingSilenceMs,
      );
      await playWavBytes(wav, speed: 1.0);
      if (!_isShadowGenerationCurrent(generation)) return;

      final baseMs =
          take.durationMs > 0 ? take.durationMs.clamp(250, 30000) : 400;
      final selfWaitMs = baseMs +
          _shadowWavLeadingSilenceMs +
          _shadowWavTrailingSilenceMs +
          250;
      final selfDone = Completer<void>();
      _selfCompareDone = selfDone;
      final selfTimer = Timer(Duration(milliseconds: selfWaitMs), () {
        if (!selfDone.isCompleted) selfDone.complete();
      });
      _selfCompareTimer = selfTimer;
      await selfDone.future;
      if (_isShadowGenerationCurrent(generation)) {
        _shadowingEngine?.stopComparison();
        if (lockedCueIndex != null && state.launchRequest.cues.isNotEmpty) {
          state = state.copyWith(
            activeCueIndex:
                lockedCueIndex.clamp(0, state.launchRequest.cues.length - 1),
          );
        }
        _shadowLockedCueIndex = null;
      }
    } finally {
      timer?.cancel();
      settleTimer?.cancel();
      minElapsedTimer?.cancel();
      if (compareSub != null) {
        unawaited(compareSub.cancel());
      }
      if (identical(_shadowCompareSub, compareSub)) {
        _shadowCompareSub = null;
      }
      if (identical(_shadowCompareTimer, timer)) {
        _shadowCompareTimer = null;
      }
      if (identical(_shadowCompareSettleTimer, settleTimer)) {
        _shadowCompareSettleTimer = null;
      }
      if (identical(_shadowCompareMinElapsedTimer, minElapsedTimer)) {
        _shadowCompareMinElapsedTimer = null;
      }
      if (identical(_shadowCompareDone, done)) {
        _shadowCompareDone = null;
      }
      _selfCompareTimer?.cancel();
      _selfCompareTimer = null;
      _selfCompareDone = null;
      if (_isShadowGenerationCurrent(generation) &&
          _shadowingEngine?.state.comparisonTarget ==
              ShadowComparisonTarget.none) {
        _shadowLockedCueIndex = null;
      }
    }
  }

  Future<void> toggleShadowRecording() async {
    final shadow = _shadowingEngine;
    if (shadow == null || _disposed || _shadowBusy) return;

    // Tapping during auto-compare playback stops comparison immediately
    // instead of starting a new recording.
    if (shadow.state.comparisonTarget != ShadowComparisonTarget.none) {
      await _cancelShadowComparison(pause: true);
      return;
    }

    _shadowBusy = true;
    int? compareStartMs;
    int? compareEndMs;
    RecordedTake? compareTake;
    int? compareGeneration;
    int? compareLockedCueIndex;

    try {
      if (shadow.state.isRecording) {
        final cues = state.launchRequest.cues;
        final lockedIdx = cues.isEmpty
            ? null
            : (_shadowLockedCueIndex ?? state.activeCueIndex)
                .clamp(0, cues.length - 1);
        final cue = lockedIdx != null ? cues[lockedIdx] : state.activeCue;
        final generation = ++_shadowGeneration;
        final stopResult = await shadow.stopRecording();
        if (_isShadowGenerationCurrent(generation) && stopResult.isErr) {
          _shadowLockedCueIndex = null;
          state = state.copyWith(shadowingState: shadow.state);
        } else if (_isShadowGenerationCurrent(generation)) {
          final take = stopResult.valueOrNull;
          if (take != null && !_hasAudiblePcmSignal(take)) {
            _shadowLockedCueIndex = null;
            shadow.reportError('未检测到有效录音，请检查麦克风或输入设备设置');
            state = state.copyWith(shadowingState: shadow.state);
          } else if (take != null && _readShadowAutoCompare()) {
            if (cue != null) {
              compareStartMs = cue.startMs;
              compareEndMs = cue.endMs;
            } else {
              // Unsubtitled media fallback: replay a recent window ending at
              // the position where recording started, so auto-compare still runs.
              final windowMs = take.durationMs.clamp(2500, 12000).toInt();
              final totalMs = state.playback.duration.inMilliseconds;
              final endMs = _shadowRecordOriginMs > 1500
                  ? _shadowRecordOriginMs
                  : (totalMs > 0 ? math.min(totalMs, windowMs) : 0);
              compareStartMs = math.max(0, endMs - windowMs);
              compareEndMs = endMs;
            }
            compareTake = take;
            compareGeneration = generation;
            compareLockedCueIndex = lockedIdx;
          } else {
            _shadowLockedCueIndex = null;
          }
        }
      } else {
        // A new tap starts a clean take at the current position.
        await _cancelShadowComparison(pause: false);
        final generation = ++_shadowGeneration;
        _shadowRecordOriginMs = engine.currentState.position.inMilliseconds;
        _shadowLockedCueIndex =
            state.launchRequest.cues.isEmpty ? null : state.activeCueIndex;
        if (state.playback.isPlaying) {
          await engine.pause();
        }
        shadow.selectCue(state.activeCueIndex);
        final startResult = await shadow.startRecording(
          cueIndex: state.activeCueIndex,
        );
        if (startResult.isErr) {
          _shadowLockedCueIndex = null;
          if (!_disposed) {
            state = state.copyWith(shadowingState: shadow.state);
          }
        } else if (!_isShadowGenerationCurrent(generation) &&
            startResult.isOk) {
          unawaited(shadow.stopRecording());
        }
      }
    } finally {
      _shadowBusy = false;
    }

    // Run auto-compare AFTER releasing `_shadowBusy` so tapping the button
    // mid-comparison stops playback immediately instead of being ignored.
    if (compareTake != null &&
        compareStartMs != null &&
        compareEndMs != null &&
        compareGeneration != null) {
      unawaited(
        _autoCompareTake(
          startMs: compareStartMs,
          endMs: compareEndMs,
          take: compareTake,
          generation: compareGeneration,
          lockedCueIndex: compareLockedCueIndex,
        ),
      );
    }
  }

  Future<void> _cancelShadowComparison({required bool pause}) async {
    ++_shadowGeneration;
    final lockedIdx = _shadowLockedCueIndex;
    if (pause) {
      unawaited(engine.pause());
      unawaited(engine.clearAbLoop());
    }
    unawaited(_stopAudioBytes?.call());
    final compareSub = _shadowCompareSub;
    _shadowCompareSub = null;
    final compareTimer = _shadowCompareTimer;
    _shadowCompareTimer = null;
    compareTimer?.cancel();
    final settleTimer = _shadowCompareSettleTimer;
    _shadowCompareSettleTimer = null;
    settleTimer?.cancel();
    final minElapsedTimer = _shadowCompareMinElapsedTimer;
    _shadowCompareMinElapsedTimer = null;
    minElapsedTimer?.cancel();
    final done = _shadowCompareDone;
    _shadowCompareDone = null;
    if (done != null && !done.isCompleted) done.complete();
    final selfTimer = _selfCompareTimer;
    _selfCompareTimer = null;
    selfTimer?.cancel();
    final selfDone = _selfCompareDone;
    _selfCompareDone = null;
    if (selfDone != null && !selfDone.isCompleted) selfDone.complete();
    unawaited(compareSub?.cancel());
    unawaited(engine.clearAbLoop());
    _shadowingEngine?.stopComparison();
    if (pause) {
      await engine.pause();
      final cues = state.launchRequest.cues;
      if (lockedIdx != null && cues.isNotEmpty) {
        final clamped = lockedIdx.clamp(0, cues.length - 1);
        await engine.seek(Duration(milliseconds: cues[clamped].startMs));
        if (!_disposed) {
          state = state.copyWith(activeCueIndex: clamped);
        }
      }
    }
    _shadowLockedCueIndex = null;
  }

  /// Cleans up all player-owned transport state before the shell is closed.
  ///
  /// Single-flight and idempotent: concurrent callers share the in-flight
  /// cleanup, and repeat calls after completion return the settled persistence
  /// queue without issuing extra transport or storage work.
  Future<void> handleExitPlayer() {
    if (_disposed || _hasExited) return _persistQueue;
    final inFlight = _inFlightExit;
    if (inFlight != null) return inFlight;
    final future = _runExitPlayer();
    _inFlightExit = future;
    return future;
  }

  Future<void> _runExitPlayer() async {
    try {
      if (_disposed) return;
      _progressPersistTimer?.cancel();
      _progressPersistTimer = null;
      _captureCurrentTransportPositionIfEligible();
      final pauseOnClose =
          _currentExitBehavior() == PlayerExitBehavior.pauseAndClose;
      // Issue a single pause command (avoid queueing duplicate lock
      // round-trips inside media_kit's NativePlayer.lock).
      final Future<Result<void, EchoError>>? pauseFuture =
          pauseOnClose ? engine.pause() : null;
      await _cancelShadowComparison(pause: false);
      if (_shadowingEngine?.state.isRecording ?? false) {
        await _shadowingEngine!.stopRecording();
      }
      if (!_disposed && state.isSingleLoopEnabled) {
        state = state.copyWith(isSingleLoopEnabled: false);
      }
      if (pauseFuture != null) {
        await pauseFuture;
      }
      if (_disposed) {
        await _flushPlaybackPosition();
      } else {
        await flushPlaybackPositionNow();
      }
      _hasExited = true;
    } finally {
      _inFlightExit = null;
    }
  }

  Future<void> playOriginalForShadowComparison() async {
    final cue = state.activeCue;
    if (cue == null) return;
    _shadowingEngine?.playOriginal(state.activeCueIndex);
    await engine.seek(Duration(milliseconds: cue.startMs));
    await engine.play();
  }

  Future<void> playSelfRecordingForShadowComparison() async {
    final shadow = _shadowingEngine;
    if (shadow == null || _disposed) return;
    final cueIdx = state.activeCueIndex;
    final take = shadow.state.takeForCue(cueIdx);
    if (take == null) return;
    final cues = state.launchRequest.cues;
    final lockedIdx = cues.isEmpty ? null : cueIdx.clamp(0, cues.length - 1);

    await _cancelShadowComparison(pause: false);
    final generation = ++_shadowGeneration;
    _shadowLockedCueIndex = lockedIdx;
    if (state.playback.isPlaying) {
      await engine.pause();
    }
    if (!_isShadowGenerationCurrent(generation)) return;

    shadow.playSelfRecording(lockedIdx ?? cueIdx);
    final normalized = PcmLoudnessNormalizer.normalizeForPlayback(
      take.pcm16Samples,
      sampleRateHz: take.sampleRateHz,
    );
    final wav = PcmWavEncoder.encodePcm16MonoWav(
      normalized.samples,
      sampleRateHz: take.sampleRateHz,
      leadingSilenceMs: _shadowWavLeadingSilenceMs,
      trailingSilenceMs: _shadowWavTrailingSilenceMs,
    );
    await playWavBytes(wav, speed: 1.0);
    if (!_isShadowGenerationCurrent(generation)) return;

    final baseMs =
        take.durationMs > 0 ? take.durationMs.clamp(250, 30000) : 400;
    final selfWaitMs =
        baseMs + _shadowWavLeadingSilenceMs + _shadowWavTrailingSilenceMs + 250;
    final selfDone = Completer<void>();
    _selfCompareDone = selfDone;
    final selfTimer = Timer(Duration(milliseconds: selfWaitMs), () {
      if (!selfDone.isCompleted) selfDone.complete();
    });
    _selfCompareTimer = selfTimer;
    try {
      await selfDone.future;
      if (_isShadowGenerationCurrent(generation)) {
        shadow.stopComparison();
        if (lockedIdx != null && state.launchRequest.cues.isNotEmpty) {
          state = state.copyWith(
            activeCueIndex:
                lockedIdx.clamp(0, state.launchRequest.cues.length - 1),
          );
        }
        _shadowLockedCueIndex = null;
      }
    } finally {
      if (identical(_selfCompareTimer, selfTimer)) {
        selfTimer.cancel();
        _selfCompareTimer = null;
      }
      if (identical(_selfCompareDone, selfDone)) {
        _selfCompareDone = null;
      }
      if (_isShadowGenerationCurrent(generation) &&
          shadow.state.comparisonTarget == ShadowComparisonTarget.none) {
        _shadowLockedCueIndex = null;
      }
    }
  }

  Future<void> resumeAfterEchoPause() async {
    _shadowingEngine?.resumeAfterEcho();
    await engine.play();
  }

  Future<void> selectWord(String word) async {
    if (_readAutoPauseOnWordTap()) {
      await engine.pause();
    }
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

  PreAnalysisTrackInput? _buildPreAnalysisTrack(SubtitleRevision revision) {
    final cues = state.launchRequest.cues;
    if (cues.isEmpty) return null;
    final userLevel = _readBlindGlossUserLevel?.call();
    if (userLevel == null) return null;
    return PreAnalysisTrackInput(
      subtitleRevision: revision,
      userLevel: userLevel,
      cues: cues
          .map(
            (c) => PreAnalysisCueInput(
              cueId: formatBlindGlossCueId(c.index),
              cueIndex: c.index,
              text: c.text,
            ),
          )
          .toList(growable: false),
    );
  }

  SubtitleRevision? _resolveActiveGlossRevision() {
    if (_blindGlossPreAnalyzer == null ||
        _readStudyLanguage == null ||
        _readGlossLanguage == null ||
        _readBlindGlossPackAvailability == null) {
      return null;
    }
    return resolvePlayerSubtitleRevision(
      request: state.launchRequest,
      studyLanguage: _readStudyLanguage(),
      glossLanguage: _readGlossLanguage(),
      packAvailability: _readBlindGlossPackAvailability(),
    );
  }

  void _attachGlossHandle(TaskHandle<PreAnalysisRunSummary> handle) {
    final runSeq = ++_glossRunSeq;
    unawaited(_glossProgressSub?.cancel());
    _glossProgressSub = handle.progress.listen((_) {
      if (_disposed || runSeq != _glossRunSeq) return;
      _onCueGlossSnapshotUpdated?.call();
    });
    unawaited(
      handle.result.then((res) {
        if (_disposed || runSeq != _glossRunSeq) return;
        if (res.isErr) {
          final err = res.errorOrNull!;
          _blindGlossPreAnalyzer?.onWarning?.call(
            'Blind gloss pre-analysis failed: ${err.message}',
            err,
          );
        }
        _onCueGlossSnapshotUpdated?.call();
      }),
    );
    _onCueGlossSnapshotUpdated?.call();
  }

  /// Synchronizes background blind-gloss pre-analysis with the live 6-tuple
  /// [SubtitleRevision], immediately cancelling and blanking stale revisions.
  void syncBlindGlossPreAnalysis({bool forceRestart = false}) {
    final analyzer = _blindGlossPreAnalyzer;
    if (analyzer == null || _disposed) return;

    final nextRev = _resolveActiveGlossRevision();
    if (nextRev == null) {
      final prevRev = _activeGlossRevision;
      _activeGlossRevision = null;
      _glossRunSeq++;
      unawaited(_glossProgressSub?.cancel());
      _glossProgressSub = null;
      if (prevRev != null && analyzer.activeRevision == prevRev) {
        unawaited(analyzer.invalidateRevision(revision: prevRev, purgeCache: false));
      }
      _onCueGlossSnapshotUpdated?.call();
      return;
    }

    if (!forceRestart && _activeGlossRevision == nextRev) return;
    _activeGlossRevision = nextRev;
    final track = _buildPreAnalysisTrack(nextRev);
    if (track == null) {
      _glossRunSeq++;
      unawaited(_glossProgressSub?.cancel());
      _glossProgressSub = null;
      _onCueGlossSnapshotUpdated?.call();
      return;
    }
    _attachGlossHandle(analyzer.startFullTrack(track));
  }

  void _prioritizeBlindGlossSeek(int cueIndex) {
    final analyzer = _blindGlossPreAnalyzer;
    if (analyzer == null || _disposed) return;
    final rev = _resolveActiveGlossRevision();
    if (rev == null) {
      syncBlindGlossPreAnalysis();
      return;
    }
    _activeGlossRevision = rev;
    final track = _buildPreAnalysisTrack(rev);
    if (track == null) return;
    _attachGlossHandle(
      analyzer.prioritizeSeek(
        track,
        currentCueIndex: cueIndex,
      ),
    );
  }

  void updateCues(PlayerLaunchRequest updatedRequest) {
    _invalidatePinnedJump();
    state = state.copyWith(
      launchRequest: updatedRequest,
      activeCueIndex: _cueIndexAtPosition(
        updatedRequest.cues,
        state.playback.position.inMilliseconds,
      ),
    );
    syncBlindGlossPreAnalysis();
  }

  @override
  void dispose() {
    if (!_hasExited && _inFlightExit == null) {
      _captureCurrentTransportPositionIfEligible();
      unawaited(_flushPlaybackPosition());
    }
    _progressPersistTimer?.cancel();
    _progressPersistTimer = null;
    _disposed = true;
    ++_glossRunSeq;
    unawaited(_glossProgressSub?.cancel());
    _glossProgressSub = null;
    final ownedRev = _activeGlossRevision;
    _activeGlossRevision = null;
    if (ownedRev != null && _blindGlossPreAnalyzer?.activeRevision == ownedRev) {
      unawaited(_blindGlossPreAnalyzer!.cancel('player_disposed'));
    }
    ++_shadowGeneration;
    _invalidatePinnedJump();
    unawaited(_shadowCompareSub?.cancel());
    _shadowCompareTimer?.cancel();
    _shadowCompareSettleTimer?.cancel();
    _shadowCompareMinElapsedTimer?.cancel();
    _selfCompareTimer?.cancel();
    final done = _shadowCompareDone;
    if (done != null && !done.isCompleted) done.complete();
    final selfDone = _selfCompareDone;
    if (selfDone != null && !selfDone.isCompleted) selfDone.complete();
    if (_shadowingEngine?.state.isRecording ?? false) {
      unawaited(_shadowingEngine!.stopRecording());
    }
    unawaited(_audioTrackSub?.cancel());
    unawaited(_audioTrackController.dispose());
    if (_emittedActiveAudioConfig) {
      _onClearActiveAudioTrackConfig?.call();
    }
    unawaited(_shadowSub?.cancel());
    unawaited(_stateSub?.cancel());
    final activeEngineUri = engine.currentState.sourceUri;
    final stillLatestOwner = _latestEngineOwnerToken[engine] == _controllerToken;
    final uriMatches = activeEngineUri == null ||
        activeEngineUri == state.launchRequest.playableUri;
    if (!_hasExited &&
        _inFlightExit == null &&
        stillLatestOwner &&
        uriMatches &&
        _currentExitBehavior() == PlayerExitBehavior.pauseAndClose) {
      // Never await transport cleanup from StateNotifier.dispose().
      unawaited(engine.clearAbLoop());
      unawaited(engine.pause());
    }
    super.dispose();
  }
}

final intensivePlayerControllerProvider = StateNotifierProvider.autoDispose
    .family<IntensivePlayerController, PlayerUiState, PlayerLaunchRequest>(
  (ref, request) {
    final engine = ref.watch(playerMediaEngineProvider);
    final shadowing = ref.watch(shadowingEngineProvider);
    var activeLibraryId = ref.read(playerActiveLibraryIdProvider);
    AudioTrackConfig? lastEmittedByThisController;
    final activeTrackNotifier =
        ref.read(playerActiveAudioTrackConfigProvider.notifier);
    final glossTickNotifier =
        ref.read(playerCueGlossSnapshotTickProvider.notifier);
    var glossTickScheduled = false;
    void scheduleGlossTick() {
      if (glossTickScheduled) return;
      glossTickScheduled = true;
      scheduleMicrotask(() {
        glossTickScheduled = false;
        if (!glossTickNotifier.mounted) return;
        glossTickNotifier.state++;
      });
    }
    final controller = IntensivePlayerController(
      engine: engine,
      request: request,
      shadowingEngine: shadowing,
      metadataWriter: ref.watch(playerMediaMetadataWritePortProvider),
      exitBehavior: ref.read(playerExitBehaviorProvider),
      playAudioBytes: ref.read(playerPlayAudioBytesProvider),
      stopAudioBytes: ref.read(playerStopAudioBytesProvider),
      readShadowAutoCompare: () => ref.read(playerShadowAutoCompareProvider),
      readAutoPauseOnWordTap: () => ref.read(playerAutoPauseOnWordTapProvider),
      trackAndSkipPersistence: ref.read(playerTrackAndSkipPersistenceProvider),
      playbackTransport: ref.read(playerPlaybackTransportProvider),
      blindGlossPreAnalyzer: ref.watch(playerBlindGlossPreAnalyzerProvider),
      readStudyLanguage: () => activeLibraryId,
      readGlossLanguage: () => ref.read(playerBlindGlossGlossLanguageProvider),
      readBlindGlossPackAvailability: () =>
          ref.read(playerBlindGlossPackAvailabilityProvider),
      readBlindGlossUserLevel: () =>
          ObjectiveCefrLevel.tryParse(ref.read(activeCefrLevelProvider).label),
      onCueGlossSnapshotUpdated: scheduleGlossTick,
      onActiveAudioTrackConfigChanged: (cfg) {
        if (!activeTrackNotifier.mounted) return;
        lastEmittedByThisController = cfg;
        activeTrackNotifier.state = cfg;
      },
      onClearActiveAudioTrackConfig: () {
        if (!activeTrackNotifier.mounted) return;
        if (identical(activeTrackNotifier.state, lastEmittedByThisController)) {
          activeTrackNotifier.state = null;
        }
      },
    );
    ref.listen<PlayerExitBehavior>(playerExitBehaviorProvider, (_, next) {
      controller.setExitBehavior(next);
    });
    ref.listen<StudyLibraryId>(playerActiveLibraryIdProvider, (_, next) {
      activeLibraryId = next;
      controller.notifyStudyLibraryChanged(next);
      controller.syncBlindGlossPreAnalysis();
    });
    ref.listen<LanguageTag?>(playerBlindGlossGlossLanguageProvider, (_, __) {
      controller.syncBlindGlossPreAnalysis();
    });
    ref.listen<LanguageResourcePackAvailability>(
      playerBlindGlossPackAvailabilityProvider,
      (_, __) {
        controller.syncBlindGlossPreAnalysis();
      },
    );
    ref.listen<CefrLevel>(activeCefrLevelProvider, (prev, next) {
      if (prev != next) {
        controller.syncBlindGlossPreAnalysis(forceRestart: true);
      }
    });
    return controller;
  },
);

/// Carries an aligned subtitle track update from a modal sheet that outlived a
/// proxy-rebind remount of [IntensivePlayerView], so the newly mounted player
/// reloads its authoritative `#153` subtitle snapshot without re-opening media.
final playerExternalTrackUpdateProvider = StateProvider<
    ({String mediaId, AlignedSubtitleTrack track, int seq})?>(
  (_) => null,
);
