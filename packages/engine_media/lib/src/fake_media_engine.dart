import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'ab_loop_controller.dart';
import 'media_engine.dart';
import 'media_models.dart';

/// Deterministic in-memory [IMediaEngine] test double supporting manual clock advancement.
final class FakeMediaEngine implements IMediaEngine {
  FakeMediaEngine({
    Duration duration = const Duration(seconds: 30),
    List<AudioTrackInfo> availableTracks = const <AudioTrackInfo>[
      AudioTrackInfo(id: 'default', title: 'English', languageCode: 'en'),
    ],
    double? videoAspectRatio,
  }) : _state = MediaPlaybackState(
          duration: duration,
          audioTracks: availableTracks,
          activeAudioTrackId:
              availableTracks.isNotEmpty ? availableTracks.first.id : null,
          videoAspectRatio: videoAspectRatio,
        );

  final StreamController<MediaPlaybackState> _stateController =
      StreamController<MediaPlaybackState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final AbLoopController _loopController = AbLoopController();

  MediaPlaybackState _state;
  Map<String, String>? _lastHttpHeaders;

  /// Captures the most recent `httpHeaders` passed into [open] for tests.
  Map<String, String>? get lastHttpHeaders => _lastHttpHeaders;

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
    if (uri.trim().isEmpty) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Media URI cannot be empty',
        ),
      );
    }
    _lastHttpHeaders = httpHeaders == null
        ? null
        : Map<String, String>.unmodifiable(httpHeaders);
    _emitState(
      _state.copyWith(
        sourceUri: uri,
        position: initialPosition,
        isPlaying: false,
      ),
      emitPosition: true,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> play() async {
    _emitState(_state.copyWith(isPlaying: true));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    _emitState(_state.copyWith(isPlaying: false), emitPosition: true);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    final clamped = position < Duration.zero
        ? Duration.zero
        : (position > _state.duration ? _state.duration : position);
    _emitState(_state.copyWith(position: clamped), emitPosition: true);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async {
    if (rate < IMediaEngine.minRate || rate > IMediaEngine.maxRate) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Playback rate must be between 0.5 and 2.0',
        ),
      );
    }
    _emitState(_state.copyWith(rate: rate));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) async {
    final exists = _state.audioTracks.any((t) => t.id == trackId);
    if (!exists) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Unknown audio track: $trackId',
        ),
      );
    }
    _emitState(_state.copyWith(activeAudioTrackId: trackId));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setAbLoop(
      Duration start, Duration end) async {
    final res = _loopController.setLoop(start, end);
    return res.fold(
      onOk: (range) {
        _emitState(_state.copyWith(abLoop: range));
        return const Ok<void, EchoError>(null);
      },
      onErr: (err) => Err<void, EchoError>(err),
    );
  }

  @override
  Future<Result<void, EchoError>> clearAbLoop() async {
    _loopController.clearLoop();
    _emitState(_state.copyWith(clearAbLoop: true));
    return const Ok<void, EchoError>(null);
  }

  /// Emits a simulated natural display aspect ratio update for layout tests.
  void setVideoAspectRatio(double? ratio) {
    _emitState(
      ratio == null
          ? _state.copyWith(clearVideoAspectRatio: true)
          : _state.copyWith(videoAspectRatio: ratio),
    );
  }

  /// Advances simulated playback position and applies A-B loop evaluation.
  void advance(Duration delta) {
    var next = _state.position + delta;
    if (next > _state.duration) {
      next = _state.duration;
    }
    final rewindTarget = _loopController.evaluatePosition(next);
    if (rewindTarget != null) {
      next = rewindTarget;
    }
    _emitState(_state.copyWith(position: next), emitPosition: true);
  }

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async {
    final safeWidth = maxWidth <= 0 ? 720 : maxWidth;
    final height = (safeWidth * 9 / 16).round();
    return Ok<CapturedFrame, EchoError>(
      CapturedFrame(
        width: safeWidth,
        height: height,
        jpegBytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]),
      ),
    );
  }

  void _emitState(MediaPlaybackState next, {bool emitPosition = false}) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(_state);
    }
    if (emitPosition && !_positionController.isClosed) {
      _positionController.add(_state.position);
    }
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _positionController.close();
  }
}
