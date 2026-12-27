import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';

/// Playback lifecycle for isolated single-cue original audio audition (#270).
enum CueAudioPlaybackStatus {
  idle,
  loading,
  playing,
  paused,
  completed,
  error,
}

/// Immutable snapshot driving cue-play buttons and shadowing original-compare UI.
@immutable
final class CueAudioPlaybackState {
  const CueAudioPlaybackState({
    this.status = CueAudioPlaybackStatus.idle,
    this.cueIndex,
    this.startMs,
    this.endMs,
    this.errorMessage,
  });

  final CueAudioPlaybackStatus status;
  final int? cueIndex;
  final int? startMs;
  final int? endMs;
  final String? errorMessage;

  bool get isIdle => status == CueAudioPlaybackStatus.idle;
  bool get isLoading => status == CueAudioPlaybackStatus.loading;
  bool get isPlaying => status == CueAudioPlaybackStatus.playing;
  bool get isPaused => status == CueAudioPlaybackStatus.paused;
  bool get isCompleted => status == CueAudioPlaybackStatus.completed;
  bool get hasError => status == CueAudioPlaybackStatus.error;

  CueAudioPlaybackState copyWith({
    CueAudioPlaybackStatus? status,
    int? cueIndex,
    int? startMs,
    int? endMs,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CueAudioPlaybackState(
      status: status ?? this.status,
      cueIndex: cueIndex ?? this.cueIndex,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Metadata identifying the exact original audio slice for a subtitle cue.
@immutable
final class CueAudioTarget {
  const CueAudioTarget({
    required this.mediaId,
    required this.sourceScheme,
    required this.sourceUri,
    required this.cueIndex,
    required this.startMs,
    required this.endMs,
    this.httpHeaders,
    this.audioTrackConfig,
  });

  final String mediaId;
  final String sourceScheme;
  final String sourceUri;
  final int cueIndex;
  final int startMs;
  final int endMs;
  final Map<String, String>? httpHeaders;
  final AudioTrackConfig? audioTrackConfig;

  String get cacheKey =>
      '$mediaId|$sourceScheme|$sourceUri|$startMs|$endMs|'
      '${audioTrackConfig?.trackId ?? ''}|'
      '${audioTrackConfig?.delayMs ?? 0}|'
      '${audioTrackConfig?.gainDb ?? 0}';

  bool matchesCue(CueAudioTarget other) => cacheKey == other.cacheKey;
}

/// Pure-Dart isolated single-cue original audio controller (#270).
///
/// Extracts ONLY `[cue.startMs, cue.endMs]` through [AudioExtractionPort] and
/// plays it on the dedicated isolated byte player (e.g. `CasAudioBytesPlayer`
/// backed by `AudioFocusChannel.casPlayback`).
///
/// Guarantee: NEVER calls `IMediaEngine.seek`, `play`, or modifies the main
/// player position/state.
final class CueAudioPlaybackController
    extends StateNotifier<CueAudioPlaybackState> {
  CueAudioPlaybackController({
    AudioExtractionPort? audioExtractionPort,
    Future<void> Function(Uint8List bytes, double speed)? playAudioBytes,
    Future<Result<void, EchoError>> Function(Uint8List bytes, double speed)?
        playAudioBytesWithResult,
    Future<void> Function()? pauseAudioBytes,
    Future<void> Function()? resumeAudioBytes,
    Future<void> Function()? stopAudioBytes,
    Stream<bool>? completedStream,
    void Function()? onBeforeStartAudio,
  })  : _audioExtractionPort = audioExtractionPort,
        _playAudioBytes = playAudioBytes,
        _playAudioBytesWithResult = playAudioBytesWithResult,
        _pauseAudioBytes = pauseAudioBytes,
        _resumeAudioBytes = resumeAudioBytes,
        _stopAudioBytes = stopAudioBytes,
        _completedStream = completedStream,
        _onBeforeStartAudio = onBeforeStartAudio,
        super(const CueAudioPlaybackState()) {
    _completedSub = _completedStream?.listen((completed) {
      if (!completed || !_acceptingCompletion || !mounted) return;
      _acceptingCompletion = false;
      if (_awaitingStartGeneration == _generation) {
        _completedDuringStart = true;
      }
      state = state.copyWith(
        status: CueAudioPlaybackStatus.completed,
        clearError: true,
      );
    });
  }

  final AudioExtractionPort? _audioExtractionPort;
  final Future<void> Function(Uint8List bytes, double speed)? _playAudioBytes;
  final Future<Result<void, EchoError>> Function(Uint8List bytes, double speed)?
      _playAudioBytesWithResult;
  final Future<void> Function()? _pauseAudioBytes;
  final Future<void> Function()? _resumeAudioBytes;
  final Future<void> Function()? _stopAudioBytes;
  final Stream<bool>? _completedStream;
  final void Function()? _onBeforeStartAudio;

  StreamSubscription<bool>? _completedSub;
  CancelToken? _activeCancelToken;
  String? _activeKey;
  Uint8List? _cachedBytes;
  String? _cachedKey;
  int _generation = 0;
  int? _awaitingStartGeneration;
  bool _completedDuringStart = false;
  bool _acceptingCompletion = false;
  bool _disposed = false;

  /// Toggles isolated playback for [target]:
  /// - playing → pause (keeping position when pause hook is available)
  /// - paused → resume (or replay from start if no resume hook exists)
  /// - idle / completed / error → extract (or reuse cache) and play from start
  Future<void> toggle(CueAudioTarget target) async {
    if (_disposed) return;

    final isSameTarget = _activeKey == target.cacheKey;
    if (isSameTarget && state.isPlaying) {
      await pause();
      return;
    }
    if (isSameTarget && state.isPaused) {
      await resume(target);
      return;
    }
    if (isSameTarget && state.isLoading) {
      await stop();
      return;
    }
    await playFromStart(target);
  }

  Future<void> playFromStart(CueAudioTarget target) async {
    if (_disposed) return;

    final playBytesWithResult = _playAudioBytesWithResult;
    final playBytes = _playAudioBytes;
    if (playBytesWithResult == null && playBytes == null) {
      state = CueAudioPlaybackState(
        status: CueAudioPlaybackStatus.error,
        cueIndex: target.cueIndex,
        startMs: target.startMs,
        endMs: target.endMs,
        errorMessage: '当前环境未挂载独立音频播放器，无法单独试听当前句',
      );
      return;
    }

    if (target.endMs <= target.startMs) {
      state = CueAudioPlaybackState(
        status: CueAudioPlaybackStatus.error,
        cueIndex: target.cueIndex,
        startMs: target.startMs,
        endMs: target.endMs,
        errorMessage: '当前句时间区间无效，无法播放原声',
      );
      return;
    }

    _onBeforeStartAudio?.call();
    _cancelInFlight();
    final gen = ++_generation;
    _activeKey = target.cacheKey;
    _acceptingCompletion = false;
    _awaitingStartGeneration = null;
    _completedDuringStart = false;

    final Uint8List audioBytes;
    if (_cachedKey == target.cacheKey && _cachedBytes != null) {
      audioBytes = _cachedBytes!;
    } else {
      final extractor = _audioExtractionPort;
      if (extractor == null) {
        state = CueAudioPlaybackState(
          status: CueAudioPlaybackStatus.error,
          cueIndex: target.cueIndex,
          startMs: target.startMs,
          endMs: target.endMs,
          errorMessage: '当前环境未挂载原声音频提取能力，无法单独试听当前句',
        );
        return;
      }

      state = CueAudioPlaybackState(
        status: CueAudioPlaybackStatus.loading,
        cueIndex: target.cueIndex,
        startMs: target.startMs,
        endMs: target.endMs,
      );

      final cancelToken = CancelToken();
      _activeCancelToken = cancelToken;

      final scheme = MediaSourceScheme.tryParse(target.sourceScheme) ??
          (target.sourceUri.startsWith('http://') ||
                  target.sourceUri.startsWith('https://')
              ? MediaSourceScheme.stream
              : MediaSourceScheme.local);
      final extractRes = await extractor.extractClip(
        AudioExtractionRequest(
          source: MediaSourceHandle(
            uri: target.sourceUri,
            scheme: scheme,
            httpHeaders: target.httpHeaders ?? const <String, String>{},
          ),
          startMs: target.startMs,
          endMs: target.endMs,
          audioTrackId: target.audioTrackConfig?.trackId,
          delayMs: target.audioTrackConfig?.delayMs ?? 0,
          gainDb: target.audioTrackConfig?.gainDb ?? 0,
        ),
        cancelToken: cancelToken,
      );

      if (_disposed || gen != _generation) return;
      _activeCancelToken = null;

      if (extractRes.isErr) {
        final err = extractRes.errorOrNull!;
        if (err.code == EchoErrorCode.cancelled) {
          state = CueAudioPlaybackState(
            status: CueAudioPlaybackStatus.idle,
            cueIndex: target.cueIndex,
            startMs: target.startMs,
            endMs: target.endMs,
          );
          return;
        }
        state = CueAudioPlaybackState(
          status: CueAudioPlaybackStatus.error,
          cueIndex: target.cueIndex,
          startMs: target.startMs,
          endMs: target.endMs,
          errorMessage: err.message,
        );
        return;
      }

      final extracted = extractRes.valueOrNull!.m4aBytes;
      if (extracted.isEmpty) {
        state = CueAudioPlaybackState(
          status: CueAudioPlaybackStatus.error,
          cueIndex: target.cueIndex,
          startMs: target.startMs,
          endMs: target.endMs,
          errorMessage: '未获取到当前句原声音频数据',
        );
        return;
      }

      _cachedKey = target.cacheKey;
      _cachedBytes = extracted;
      audioBytes = extracted;
    }

    if (_disposed || gen != _generation) return;

    // Open completion acceptance BEFORE awaiting play start so very short
    // clips or synchronous backends cannot lose an early completion event.
    _awaitingStartGeneration = gen;
    _completedDuringStart = false;
    _acceptingCompletion = true;

    Result<void, EchoError> startResult = const Ok<void, EchoError>(null);
    try {
      if (playBytesWithResult != null) {
        startResult = await playBytesWithResult(audioBytes, 1.0);
      } else {
        await playBytes!(audioBytes, 1.0);
      }
    } catch (e) {
      if (_disposed || gen != _generation) return;
      _awaitingStartGeneration = null;
      _completedDuringStart = false;
      _acceptingCompletion = false;
      state = CueAudioPlaybackState(
        status: CueAudioPlaybackStatus.error,
        cueIndex: target.cueIndex,
        startMs: target.startMs,
        endMs: target.endMs,
        errorMessage: '播放当前句原声失败：$e',
      );
      return;
    }

    if (_disposed || gen != _generation) return;
    final completedEarly = _completedDuringStart;
    _awaitingStartGeneration = null;
    _completedDuringStart = false;

    if (startResult.isErr) {
      _acceptingCompletion = false;
      final err = startResult.errorOrNull!;
      if (err.code == EchoErrorCode.cancelled) {
        state = CueAudioPlaybackState(
          status: CueAudioPlaybackStatus.idle,
          cueIndex: target.cueIndex,
          startMs: target.startMs,
          endMs: target.endMs,
        );
        return;
      }
      state = CueAudioPlaybackState(
        status: CueAudioPlaybackStatus.error,
        cueIndex: target.cueIndex,
        startMs: target.startMs,
        endMs: target.endMs,
        errorMessage: err.message,
      );
      return;
    }

    if (completedEarly) {
      _acceptingCompletion = false;
      state = CueAudioPlaybackState(
        status: CueAudioPlaybackStatus.completed,
        cueIndex: target.cueIndex,
        startMs: target.startMs,
        endMs: target.endMs,
      );
      return;
    }

    state = CueAudioPlaybackState(
      status: CueAudioPlaybackStatus.playing,
      cueIndex: target.cueIndex,
      startMs: target.startMs,
      endMs: target.endMs,
    );
  }

  Future<void> pause() async {
    if (_disposed || !state.isPlaying) return;
    final gen = ++_generation;
    _awaitingStartGeneration = null;
    _completedDuringStart = false;
    _acceptingCompletion = false;
    final pauseFn = _pauseAudioBytes;
    try {
      if (pauseFn != null) {
        await pauseFn();
      } else {
        await _stopAudioBytes?.call();
      }
    } catch (_) {
      // Keep UI consistent with paused intent even if backend was already idle.
    }
    if (_disposed || gen != _generation) return;
    state = state.copyWith(
      status: CueAudioPlaybackStatus.paused,
      clearError: true,
    );
  }

  Future<void> resume(CueAudioTarget target) async {
    if (_disposed) return;
    if (_activeKey != target.cacheKey) {
      await playFromStart(target);
      return;
    }
    final resumeFn = _resumeAudioBytes;
    if (resumeFn == null || _pauseAudioBytes == null) {
      await playFromStart(target);
      return;
    }
    _onBeforeStartAudio?.call();
    final gen = ++_generation;
    _awaitingStartGeneration = gen;
    _completedDuringStart = false;
    _acceptingCompletion = true;
    try {
      await resumeFn();
    } catch (e) {
      if (_disposed || gen != _generation) return;
      _awaitingStartGeneration = null;
      _completedDuringStart = false;
      _acceptingCompletion = false;
      state = state.copyWith(
        status: CueAudioPlaybackStatus.error,
        errorMessage: '恢复播放当前句原声失败：$e',
      );
      return;
    }
    if (_disposed || gen != _generation) return;
    final completedEarly = _completedDuringStart;
    _awaitingStartGeneration = null;
    _completedDuringStart = false;
    if (completedEarly) {
      _acceptingCompletion = false;
      state = state.copyWith(
        status: CueAudioPlaybackStatus.completed,
        clearError: true,
      );
      return;
    }
    state = state.copyWith(
      status: CueAudioPlaybackStatus.playing,
      clearError: true,
    );
  }

  Future<void> stop() async {
    _cancelInFlight();
    final gen = ++_generation;
    _awaitingStartGeneration = null;
    _completedDuringStart = false;
    _acceptingCompletion = false;
    final wasActive = state.isLoading || state.isPlaying || state.isPaused;
    if (wasActive) {
      try {
        await _stopAudioBytes?.call();
      } catch (_) {}
    }
    if (_disposed || gen != _generation) return;
    state = CueAudioPlaybackState(
      status: CueAudioPlaybackStatus.idle,
      cueIndex: state.cueIndex,
      startMs: state.startMs,
      endMs: state.endMs,
    );
  }

  /// Stops active playback & invalidates cached bytes when switching cue/media.
  Future<void> switchTarget(CueAudioTarget target) async {
    if (_activeKey == target.cacheKey) return;
    await stop();
    _activeKey = target.cacheKey;
  }

  void _cancelInFlight() {
    final token = _activeCancelToken;
    _activeCancelToken = null;
    token?.cancel();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelInFlight();
    ++_generation;
    _acceptingCompletion = false;
    unawaited(_completedSub?.cancel());
    _completedSub = null;
    if (state.isPlaying || state.isPaused || state.isLoading) {
      unawaited(_stopAudioBytes?.call());
    }
    super.dispose();
  }
}
