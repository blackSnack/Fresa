import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'audio_route_models.dart';
import 'pcm_waveform_analyzer.dart';
import 'shadow_recorder_contract.dart';

/// Active comparison playback target in the Shadowing Studio.
enum ShadowComparisonTarget {
  none,
  originalCue,
  selfRecording,
}

/// Action directive emitted by [ShadowingEngine.evaluatePositionTick] for the player.
enum ShadowPlaybackDirectiveKind {
  none,
  seekAndPlay,
  pauseForEcho,
  skipSilenceTo,
}

final class ShadowPlaybackDirective {
  const ShadowPlaybackDirective({
    required this.kind,
    this.targetPositionMs,
  });

  static const ShadowPlaybackDirective none = ShadowPlaybackDirective(
    kind: ShadowPlaybackDirectiveKind.none,
  );

  final ShadowPlaybackDirectiveKind kind;
  final int? targetPositionMs;
}

/// Minimal subtitle cue time span passed from the player into [ShadowingEngine].
final class ShadowingCueSpan {
  const ShadowingCueSpan({
    required this.index,
    required this.startMs,
    required this.endMs,
    this.originalEnvelope = const <double>[],
  });

  final int index;
  final int startMs;
  final int endMs;
  final List<double> originalEnvelope;
}

/// Configurable Echo Shadowing Studio parameters.
final class ShadowingConfig {
  const ShadowingConfig({
    this.repeatCount = 1,
    this.echoAutoPause = false,
    this.echoPauseDurationMs = 2500,
    this.skipSilence = false,
    this.minSilenceGapMs = 1500,
    this.antiHfpEnabled = true,
    this.preferredInputDeviceId,
    this.preferredOutputDeviceId,
  });

  final int repeatCount;
  final bool echoAutoPause;
  final int echoPauseDurationMs;
  final bool skipSilence;
  final int minSilenceGapMs;
  final bool antiHfpEnabled;
  final String? preferredInputDeviceId;
  final String? preferredOutputDeviceId;

  ShadowingConfig copyWith({
    int? repeatCount,
    bool? echoAutoPause,
    int? echoPauseDurationMs,
    bool? skipSilence,
    int? minSilenceGapMs,
    bool? antiHfpEnabled,
    String? preferredInputDeviceId,
    String? preferredOutputDeviceId,
  }) {
    return ShadowingConfig(
      repeatCount: repeatCount ?? this.repeatCount,
      echoAutoPause: echoAutoPause ?? this.echoAutoPause,
      echoPauseDurationMs: echoPauseDurationMs ?? this.echoPauseDurationMs,
      skipSilence: skipSilence ?? this.skipSilence,
      minSilenceGapMs: minSilenceGapMs ?? this.minSilenceGapMs,
      antiHfpEnabled: antiHfpEnabled ?? this.antiHfpEnabled,
      preferredInputDeviceId:
          preferredInputDeviceId ?? this.preferredInputDeviceId,
      preferredOutputDeviceId:
          preferredOutputDeviceId ?? this.preferredOutputDeviceId,
    );
  }
}

/// Immutable state snapshot emitted by [ShadowingEngine].
final class ShadowingSessionState {
  const ShadowingSessionState({
    this.isRecording = false,
    this.isWaitingForEcho = false,
    this.comparisonTarget = ShadowComparisonTarget.none,
    this.activeCueIndex = 0,
    this.currentCueRepeatIteration = 1,
    this.routeState = AudioRouteState.defaultPlayback,
    this.liveBars = const <double>[],
    this.recordedTakes = const <int, RecordedTake>{},
    this.config = const ShadowingConfig(),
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
  final Map<int, RecordedTake> recordedTakes;
  final ShadowingConfig config;
  final String? lastErrorMessage;
  final bool hasPermissionError;

  RecordedTake? takeForCue(int cueIndex) => recordedTakes[cueIndex];

  ShadowingSessionState copyWith({
    bool? isRecording,
    bool? isWaitingForEcho,
    ShadowComparisonTarget? comparisonTarget,
    int? activeCueIndex,
    int? currentCueRepeatIteration,
    AudioRouteState? routeState,
    List<double>? liveBars,
    Map<int, RecordedTake>? recordedTakes,
    ShadowingConfig? config,
    String? lastErrorMessage,
    bool clearError = false,
    bool? hasPermissionError,
  }) {
    return ShadowingSessionState(
      isRecording: isRecording ?? this.isRecording,
      isWaitingForEcho: isWaitingForEcho ?? this.isWaitingForEcho,
      comparisonTarget: comparisonTarget ?? this.comparisonTarget,
      activeCueIndex: activeCueIndex ?? this.activeCueIndex,
      currentCueRepeatIteration:
          currentCueRepeatIteration ?? this.currentCueRepeatIteration,
      routeState: routeState ?? this.routeState,
      liveBars: liveBars ?? this.liveBars,
      recordedTakes: recordedTakes ?? this.recordedTakes,
      config: config ?? this.config,
      lastErrorMessage:
          clearError ? null : (lastErrorMessage ?? this.lastErrorMessage),
      hasPermissionError: hasPermissionError ?? this.hasPermissionError,
    );
  }
}

/// Pure-Dart Anti-HFP Echo Shadowing coordinator managing recording lifecycle,
/// repeat `N` counting, echo auto-pause, and inter-cue silence skipping.
final class ShadowingEngine {
  ShadowingEngine({
    required AudioSessionPlatformBridge audioSessionBridge,
    required ShadowAudioRecorder recorder,
    ShadowingConfig config = const ShadowingConfig(),
    void Function(ShadowingSessionState)? onStateChanged,
  })  : _audioSessionBridge = audioSessionBridge,
        _recorder = recorder,
        _onStateChanged = onStateChanged,
        _state = ShadowingSessionState(config: config) {
    _pcmSub = _recorder.pcmChunkStream.listen(_onPcmChunk);
  }

  final AudioSessionPlatformBridge _audioSessionBridge;
  final ShadowAudioRecorder _recorder;
  final void Function(ShadowingSessionState)? _onStateChanged;
  final LiveWaveformBuffer _liveBuffer = LiveWaveformBuffer(capacity: 32);
  final StreamController<ShadowingSessionState> _stateController =
      StreamController<ShadowingSessionState>.broadcast();

  StreamSubscription<Int16List>? _pcmSub;
  ShadowingSessionState _state;
  bool _cueBoundaryHandled = false;

  ShadowingSessionState get state => _state;
  Stream<ShadowingSessionState> get stateStream => _stateController.stream;

  void _emit(ShadowingSessionState next) {
    _state = next;
    _onStateChanged?.call(next);
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void _onPcmChunk(Int16List samples) {
    if (!_state.isRecording) return;
    _liveBuffer.pushPcmChunk(samples);
    _emit(_state.copyWith(liveBars: _liveBuffer.bars));
  }

  void updateConfig(ShadowingConfig next) {
    _cueBoundaryHandled = false;
    _emit(
      _state.copyWith(
        config: next,
        currentCueRepeatIteration:
            _state.currentCueRepeatIteration.clamp(1, next.repeatCount),
      ),
    );
  }

  void selectCue(int cueIndex) {
    if (_state.activeCueIndex == cueIndex) return;
    _cueBoundaryHandled = false;
    _emit(
      _state.copyWith(
        activeCueIndex: cueIndex,
        currentCueRepeatIteration: 1,
        isWaitingForEcho: false,
      ),
    );
  }

  Future<Result<void, EchoError>> startRecording({
    required int cueIndex,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '录音已取消'),
      );
    }

    final permRes = await _audioSessionBridge.ensureMicrophonePermission();
    if (permRes.isErr) {
      _emit(
        _state.copyWith(
          hasPermissionError: true,
          lastErrorMessage: permRes.errorOrNull!.message,
        ),
      );
      return Err<void, EchoError>(permRes.errorOrNull!);
    }
    if (permRes.valueOrNull != true) {
      const err = EchoError(
        code: EchoErrorCode.authFailed,
        message: '请在系统设置中授权麦克风权限以使用跟读录音',
      );
      _emit(
        _state.copyWith(
          hasPermissionError: true,
          lastErrorMessage: err.message,
        ),
      );
      return const Err<void, EchoError>(err);
    }

    final routeRes = _state.config.antiHfpEnabled
        ? await _audioSessionBridge.enterShadowingAntiHfp(
            preferredInputId: _state.config.preferredInputDeviceId,
            preferredOutputId: _state.config.preferredOutputDeviceId,
          )
        : await _audioSessionBridge.configurePlaybackA2dp();
    final nextRoute = routeRes.fold(
      onOk: (r) => r,
      onErr: (_) => _state.routeState,
    );

    _liveBuffer.clear();
    final recRes = await _recorder.startRecording(
      inputDeviceId: nextRoute.inputDeviceId,
      cancelToken: cancelToken,
    );
    if (recRes.isErr) {
      await _audioSessionBridge.exitShadowingToPlayback();
      _emit(
        _state.copyWith(
          hasPermissionError: false,
          lastErrorMessage: recRes.errorOrNull!.message,
        ),
      );
      return recRes;
    }

    _emit(
      _state.copyWith(
        activeCueIndex: cueIndex,
        isRecording: true,
        isWaitingForEcho: false,
        comparisonTarget: ShadowComparisonTarget.none,
        routeState: nextRoute,
        liveBars: const <double>[],
        hasPermissionError: false,
        clearError: true,
      ),
    );
    return const Ok<void, EchoError>(null);
  }

  Future<Result<RecordedTake, EchoError>> stopRecording() async {
    final cueIdx = _state.activeCueIndex;
    final recRes = await _recorder.stopRecording(cueIndex: cueIdx);
    final routeRes = await _audioSessionBridge.exitShadowingToPlayback();
    final nextRoute = routeRes.fold(
      onOk: (r) => r,
      onErr: (_) => _state.routeState,
    );

    return recRes.fold(
      onErr: (err) {
        _emit(
          _state.copyWith(
            isRecording: false,
            routeState: nextRoute,
            lastErrorMessage: err.message,
          ),
        );
        return Err<RecordedTake, EchoError>(err);
      },
      onOk: (take) {
        final nextTakes = Map<int, RecordedTake>.from(_state.recordedTakes)
          ..[cueIdx] = take;
        _emit(
          _state.copyWith(
            isRecording: false,
            routeState: nextRoute,
            liveBars: take.waveformBars,
            recordedTakes: Map<int, RecordedTake>.unmodifiable(nextTakes),
            clearError: true,
          ),
        );
        return Ok<RecordedTake, EchoError>(take);
      },
    );
  }

  void playOriginal(int cueIndex) {
    _emit(
      _state.copyWith(
        activeCueIndex: cueIndex,
        comparisonTarget: ShadowComparisonTarget.originalCue,
      ),
    );
  }

  void playSelfRecording(int cueIndex) {
    _emit(
      _state.copyWith(
        activeCueIndex: cueIndex,
        comparisonTarget: ShadowComparisonTarget.selfRecording,
      ),
    );
  }

  void stopComparison() {
    _emit(_state.copyWith(comparisonTarget: ShadowComparisonTarget.none));
  }

  /// Emits a user-visible error message through the session state stream so
  /// downstream listeners stay synchronized with earlier `stopRecording` emits.
  void reportError(String message) {
    _emit(_state.copyWith(lastErrorMessage: message));
  }

  void resumeAfterEcho() {
    _cueBoundaryHandled = true;
    _emit(
      _state.copyWith(
        isWaitingForEcho: false,
        currentCueRepeatIteration: 1,
      ),
    );
  }

  /// Evaluates current player playback position against repeat-N, echo auto-pause,
  /// and silence-skip rules. Pure deterministic math safe inside 30ms ticks.
  ShadowPlaybackDirective evaluatePositionTick({
    required int positionMs,
    required List<ShadowingCueSpan> cues,
    required int activeCueIndex,
    required bool isPlaying,
  }) {
    if (!isPlaying || _state.isRecording || cues.isEmpty) {
      return ShadowPlaybackDirective.none;
    }

    if (activeCueIndex != _state.activeCueIndex) {
      selectCue(activeCueIndex);
    }

    final clampedIdx = activeCueIndex.clamp(0, cues.length - 1);
    final activeCue = cues[clampedIdx];
    final nearCueEnd = positionMs >= activeCue.endMs;

    if (!nearCueEnd) {
      _cueBoundaryHandled = false;
    } else if (!_cueBoundaryHandled) {
      if (_state.currentCueRepeatIteration < _state.config.repeatCount) {
        _cueBoundaryHandled = true;
        _emit(
          _state.copyWith(
            currentCueRepeatIteration: _state.currentCueRepeatIteration + 1,
          ),
        );
        return ShadowPlaybackDirective(
          kind: ShadowPlaybackDirectiveKind.seekAndPlay,
          targetPositionMs: activeCue.startMs,
        );
      }

      if (_state.config.echoAutoPause && !_state.isWaitingForEcho) {
        _cueBoundaryHandled = true;
        _emit(_state.copyWith(isWaitingForEcho: true));
        return const ShadowPlaybackDirective(
          kind: ShadowPlaybackDirectiveKind.pauseForEcho,
        );
      }
    }

    if (_state.config.skipSilence) {
      final rawCues = cues
          .map((c) => (startMs: c.startMs, endMs: c.endMs))
          .toList(growable: false);
      final skipTarget = SilenceDetector.nextSkipTargetMs(
        positionMs,
        rawCues,
        minGapMs: _state.config.minSilenceGapMs,
      );
      if (skipTarget != null) {
        return ShadowPlaybackDirective(
          kind: ShadowPlaybackDirectiveKind.skipSilenceTo,
          targetPositionMs: skipTarget,
        );
      }
    }

    return ShadowPlaybackDirective.none;
  }

  Future<void> dispose() async {
    await _pcmSub?.cancel();
    await _stateController.close();
  }
}
