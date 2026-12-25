import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'player_models.dart';

/// Computes the deterministic SHA-256 effective primary subtitle digest for
/// [snapshot] without exposing `engine_subtitle` directly to UI widgets.
String? computePlayerEffectiveSubtitleDigest(
  EffectiveSubtitleSnapshot snapshot,
) =>
    computeEffectiveSubtitleDigest(snapshot);

/// Segments aligned cues and evaluates primary-subtitle match status without
/// exposing `engine_subtitle` directly to UI widgets.
({
  List<PlayerCueItem> cues,
  SubtitleLanguageMatchStatus matchStatus,
}) segmentAndMatchAlignedTrack({
  required AlignedSubtitleTrack aligned,
  required StudyLibraryId libraryId,
  required String cefrLevel,
}) {
  final segmented = SubtitleSegmenter.segment(
    aligned.cues,
    cefrLevel: cefrLevel,
  );
  final matchStatus = evaluateSubtitleLanguageMatch(
    libraryId: libraryId,
    primaryLanguageCode: aligned.primaryLanguageCode,
  );
  return (
    cues: segmented
        .map(
          (c) => PlayerCueItem(
            index: c.index,
            startMs: c.startMs,
            endMs: c.endMs,
            text: c.text,
            translation: c.translation,
          ),
        )
        .toList(growable: false),
    matchStatus: matchStatus,
  );
}

/// Decodes, parses, normalizes, and checks whether [bytes] represent a trusted
/// bilingual subtitle file without importing `engine_subtitle` in UI code.
Result<({bool isBilingualDetected, int cueCount}), EchoError>
    inspectLocalSubtitleFile({
  required Uint8List bytes,
  required String fileName,
}) {
  final decoded = EncodingDetector.detectAndDecode(bytes);
  if (decoded.isErr) {
    return Err<({bool isBilingualDetected, int cueCount}), EchoError>(
      decoded.errorOrNull!,
    );
  }
  final parsed = FormatParser.parse(
    rawText: decoded.valueOrNull!.text,
    fileName: fileName,
    rawBytes: bytes,
  );
  if (parsed.isErr) {
    return Err<({bool isBilingualDetected, int cueCount}), EchoError>(
      parsed.errorOrNull!,
    );
  }
  final normalized = SubtitleNormalizer.normalize(parsed.valueOrNull!);
  final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
  return Ok<({bool isBilingualDetected, int cueCount}), EchoError>((
    isBilingualDetected: split.isBilingualDetected,
    cueCount: normalized.length,
  ));
}

/// UI-safe extracted subtitle archive entry decoupled from `engine_subtitle`.
final class PlayerExtractedSubtitleEntry {
  const PlayerExtractedSubtitleEntry({
    required this.fileName,
    required this.format,
    required this.bytes,
    this.score = 0,
    this.isRecommended = false,
  });

  final String fileName;
  final String format;
  final Uint8List bytes;
  final int score;
  final bool isRecommended;
}

/// Extracts and ranks subtitle archive entries via `engine_subtitle`.
Future<Result<List<PlayerExtractedSubtitleEntry>, EchoError>>
    extractPlayerSubtitleArchive({
  required Uint8List bytes,
  required String fileName,
  String? preferredLanguage,
  int? season,
  int? episode,
  CancelToken? cancelToken,
}) async {
  final res = await SubtitleArchiveExtractor.extract(
    bytes: bytes,
    fileName: fileName,
    preferredLanguage: preferredLanguage,
    season: season,
    episode: episode,
    cancelToken: cancelToken,
  );
  return res.map(
    (entries) => entries
        .map(
          (e) => PlayerExtractedSubtitleEntry(
            fileName: e.fileName,
            format: e.format,
            bytes: e.bytes,
            score: e.score,
            isRecommended: e.isRecommended,
          ),
        )
        .toList(growable: false),
  );
}

/// Decodes subtitle bytes to text strictly inside `application/`.
Result<String, EchoError> decodeSubtitleBytesPreview(Uint8List bytes) =>
    EncodingDetector.detectAndDecode(bytes).map((d) => d.text);

/// Pure-Dart clip cue span exposed to `MagneticClipperPanel` without leaking
/// `engine_media` types into `ui/`.
final class PlayerCueTimeSpan {
  const PlayerCueTimeSpan({
    required this.startMs,
    required this.endMs,
    this.label = '',
  });

  final int startMs;
  final int endMs;
  final String label;
}

/// Pure-Dart clip selection range exposed to `MagneticClipperPanel`.
final class PlayerClipSelection {
  const PlayerClipSelection({
    required this.startMs,
    required this.endMs,
  });

  final int startMs;
  final int endMs;

  int get durationMs => endMs - startMs;
}

/// Pure-Dart clip timeline facade wrapping [ClipTimelineStrategy] and
/// [FrameThumbnailPort] so `MagneticClipperPanel` never imports `engine_media`
/// or `engine_playback` (and respects strategy-provided `minSpanMs`).
final class PlayerClipTimelineFacade {
  const PlayerClipTimelineFacade({
    required this.strategy,
    this.thumbnailPort,
  });

  final ClipTimelineStrategy strategy;
  final FrameThumbnailPort? thumbnailPort;

  int get minSpanMs => strategy.minSpanMs;
  int get defaultToleranceMs => strategy.defaultToleranceMs;
  bool get hasThumbnailPort => thumbnailPort != null;

  int snapPosition(
    int rawMs, {
    required List<PlayerCueTimeSpan> cues,
    int? toleranceMs,
  }) =>
      strategy.snapPosition(
        rawMs,
        cues: cues
            .map((c) => CueTimeSpan(startMs: c.startMs, endMs: c.endMs, label: c.label))
            .toList(growable: false),
        toleranceMs: toleranceMs,
      );

  PlayerClipSelection adjustStart({
    required PlayerClipSelection current,
    required int rawStartMs,
    required int durationMs,
    required List<PlayerCueTimeSpan> cues,
    int? toleranceMs,
    int? maxSpanMs,
  }) {
    final res = strategy.adjustStart(
      current: ClipSelection(startMs: current.startMs, endMs: current.endMs),
      rawStartMs: rawStartMs,
      durationMs: durationMs,
      cues: cues
          .map((c) => CueTimeSpan(startMs: c.startMs, endMs: c.endMs, label: c.label))
          .toList(growable: false),
      toleranceMs: toleranceMs,
      maxSpanMs: maxSpanMs,
    );
    return PlayerClipSelection(startMs: res.startMs, endMs: res.endMs);
  }

  PlayerClipSelection adjustEnd({
    required PlayerClipSelection current,
    required int rawEndMs,
    required int durationMs,
    required List<PlayerCueTimeSpan> cues,
    int? toleranceMs,
    int? maxSpanMs,
  }) {
    final res = strategy.adjustEnd(
      current: ClipSelection(startMs: current.startMs, endMs: current.endMs),
      rawEndMs: rawEndMs,
      durationMs: durationMs,
      cues: cues
          .map((c) => CueTimeSpan(startMs: c.startMs, endMs: c.endMs, label: c.label))
          .toList(growable: false),
      toleranceMs: toleranceMs,
      maxSpanMs: maxSpanMs,
    );
    return PlayerClipSelection(startMs: res.startMs, endMs: res.endMs);
  }

  PlayerClipSelection panSelection({
    required PlayerClipSelection current,
    required int deltaMs,
    required int durationMs,
  }) {
    final res = strategy.panSelection(
      current: ClipSelection(startMs: current.startMs, endMs: current.endMs),
      deltaMs: deltaMs,
      durationMs: durationMs,
    );
    return PlayerClipSelection(startMs: res.startMs, endMs: res.endMs);
  }

  int deepestZoomSpanMs({
    required int durationMs,
    required int maxClipDurationMs,
  }) =>
      strategy.deepestZoomSpanMs(
        durationMs: durationMs,
        maxClipDurationMs: maxClipDurationMs,
      );

  int spanForZoomProgress({
    required int durationMs,
    required int maxClipDurationMs,
    required double progress,
  }) =>
      strategy.spanForZoomProgress(
        durationMs: durationMs,
        maxClipDurationMs: maxClipDurationMs,
        progress: progress,
      );

  double zoomProgressForSpan({
    required int durationMs,
    required int maxClipDurationMs,
    required int spanMs,
  }) =>
      strategy.zoomProgressForSpan(
        durationMs: durationMs,
        maxClipDurationMs: maxClipDurationMs,
        spanMs: spanMs,
      );

  List<int> computeThumbnailSampleTimes({
    required int viewStartMs,
    required int viewEndMs,
    required int totalDurationMs,
    int? prioritySampleMs,
    int sampleCount = 12,
  }) =>
      strategy.computeThumbnailSampleTimes(
        viewStartMs: viewStartMs,
        viewEndMs: viewEndMs,
        totalDurationMs: totalDurationMs,
        prioritySampleMs: prioritySampleMs,
        sampleCount: sampleCount,
      );

  Future<Result<Uint8List, EchoError>> captureThumbnail({
    required MediaSourceHandle source,
    required Duration position,
    required int maxWidth,
    CancelToken? cancelToken,
  }) async {
    final port = thumbnailPort;
    if (port == null) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '抽帧适配器不可用',
        ),
      );
    }
    return port.captureThumbnail(
      FrameThumbnailRequest(
        source: source,
        position: position,
        maxWidth: maxWidth,
      ),
      cancelToken: cancelToken,
    );
  }
}

/// Pure-Dart read-only playback state snapshot exposed to player UI widgets.
final class PlayerEngineSnapshot {
  const PlayerEngineSnapshot({
    required this.position,
    required this.duration,
    required this.isPlaying,
    required this.rate,
    this.activeAudioTrackId,
    this.errorMessage,
  });

  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final double rate;
  final String? activeAudioTrackId;
  final String? errorMessage;

  factory PlayerEngineSnapshot.fromMediaState(MediaPlaybackState state) =>
      PlayerEngineSnapshot(
        position: state.position,
        duration: state.duration,
        isPlaying: state.isPlaying,
        rate: state.rate,
        activeAudioTrackId: state.activeAudioTrackId,
        errorMessage: state.errorMessage,
      );
}

/// Pure-Dart playback control facade wrapping [IMediaEngine] so clipper UI
/// widgets never import `engine_media` types.
final class PlayerPlaybackControlsFacade {
  const PlayerPlaybackControlsFacade(this._engine);

  final IMediaEngine _engine;

  PlayerEngineSnapshot get currentState =>
      PlayerEngineSnapshot.fromMediaState(_engine.currentState);

  Stream<PlayerEngineSnapshot> get stateStream =>
      _engine.stateStream.map(PlayerEngineSnapshot.fromMediaState);

  Future<Result<Uint8List?, EchoError>> captureCurrentFrameJpeg({
    int maxWidth = 96,
  }) async {
    final res = await _engine.captureCurrentFrame(maxWidth: maxWidth);
    return res.map((frame) => frame.jpegBytes);
  }

  Future<void> play() => _engine.play();
  Future<void> pause() => _engine.pause();
  Future<void> seek(Duration position) => _engine.seek(position);
  Future<void> clearAbLoop() => _engine.clearAbLoop();
}

/// Pure-Dart shadowing take summary exposed to `ShadowingStudioPanel`.
final class PlayerShadowTakeView {
  const PlayerShadowTakeView({
    required this.durationMs,
    required this.waveformBars,
  });

  final int durationMs;
  final List<double> waveformBars;
}

/// Pure-Dart shadowing session snapshot exposed to `ShadowingStudioPanel`.
final class PlayerShadowViewState {
  const PlayerShadowViewState({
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
  final Map<int, PlayerShadowTakeView> recordedTakes;
  final ShadowingConfig config;
  final String? lastErrorMessage;
  final bool hasPermissionError;

  PlayerShadowTakeView? takeForCue(int cueIndex) => recordedTakes[cueIndex];

  factory PlayerShadowViewState.fromEngineState(ShadowingSessionState s) =>
      PlayerShadowViewState(
        isRecording: s.isRecording,
        isWaitingForEcho: s.isWaitingForEcho,
        comparisonTarget: s.comparisonTarget,
        activeCueIndex: s.activeCueIndex,
        currentCueRepeatIteration: s.currentCueRepeatIteration,
        routeState: s.routeState,
        liveBars: s.liveBars,
        recordedTakes: <int, PlayerShadowTakeView>{
          for (final entry in s.recordedTakes.entries)
            entry.key: PlayerShadowTakeView(
              durationMs: entry.value.durationMs,
              waveformBars: entry.value.waveformBars,
            ),
        },
        config: s.config,
        lastErrorMessage: s.lastErrorMessage,
        hasPermissionError: s.hasPermissionError,
      );
}

/// Pure-Dart shadowing control facade wrapping [ShadowingEngine] so UI widgets
/// never import `engine_audio_shadow`.
final class PlayerShadowFacade {
  const PlayerShadowFacade(this._engine);

  final ShadowingEngine _engine;

  PlayerShadowViewState get state =>
      PlayerShadowViewState.fromEngineState(_engine.state);

  Stream<PlayerShadowViewState> get stateStream =>
      _engine.stateStream.map(PlayerShadowViewState.fromEngineState);

  void selectCue(int cueIndex) => _engine.selectCue(cueIndex);
  Future<void> startRecording({required int cueIndex}) =>
      _engine.startRecording(cueIndex: cueIndex);
  Future<void> stopRecording() => _engine.stopRecording();
  void playOriginal(int cueIndex) => _engine.playOriginal(cueIndex);
  void playSelfRecording(int cueIndex) => _engine.playSelfRecording(cueIndex);
  void resumeAfterEcho() => _engine.resumeAfterEcho();
  void updateConfig(ShadowingConfig config) => _engine.updateConfig(config);
}

/// Convenience helper returning a `Stream<PlayerEngineSnapshot>` for clipper
/// widgets without leaking `MediaPlaybackState` directly into `ui/`.
Stream<PlayerEngineSnapshot> watchEngineSnapshots(IMediaEngine engine) =>
    engine.stateStream.map(PlayerEngineSnapshot.fromMediaState);
