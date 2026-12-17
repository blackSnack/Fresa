import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Stock prebuilt `media_kit` implementation of [IMediaEngine] for Stage 1.
final class MediaKitEngineAdapter implements IMediaEngine {
  MediaKitEngineAdapter({
    Player? player,
    Duration throttleInterval = const Duration(milliseconds: 30),
  })  : _player = player ?? Player(),
        _throttler = PositionThrottler(interval: throttleInterval) {
    _videoController = VideoController(_player);
    _subs.addAll(<StreamSubscription<dynamic>>[
      _player.stream.playing.listen((playing) {
        _emitState(_state.copyWith(isPlaying: playing));
      }),
      _player.stream.duration.listen((dur) {
        _emitState(_state.copyWith(duration: dur));
      }),
      _player.stream.rate.listen((rate) {
        _emitState(_state.copyWith(rate: rate));
      }),
      _player.stream.tracks.listen((tracks) {
        // Echo renders parsed subtitle cues in its own card. Keep media_kit's
        // native subtitle output disabled even when an embedded track is
        // auto-selected by mpv after the media opens.
        unawaited(_disableEmbeddedSubtitles());
        final mapped = tracks.audio
            .where((a) => a.id != 'auto' && a.id != 'no')
            .map(
              (a) => AudioTrackInfo(
                id: a.id,
                title: a.title ?? a.language ?? 'Track ${a.id}',
                languageCode: a.language,
              ),
            )
            .toList(growable: false);
        _emitState(
          _state.copyWith(
            audioTracks: mapped,
            activeAudioTrackId: _player.state.track.audio.id,
          ),
        );
      }),
      _player.stream.position.listen(_onRawPosition),
    ]);
  }

  final Player _player;
  late final VideoController _videoController;
  final PositionThrottler _throttler;
  final AbLoopController _loopController = AbLoopController();
  final List<StreamSubscription<dynamic>> _subs =
      <StreamSubscription<dynamic>>[];

  final StreamController<MediaPlaybackState> _stateController =
      StreamController<MediaPlaybackState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  MediaPlaybackState _state = const MediaPlaybackState();
  bool _isRewindingLoop = false;

  Future<void> _disableEmbeddedSubtitles() async {
    if (_player.state.track.subtitle.id == 'no') return;
    try {
      await _player.setSubtitleTrack(SubtitleTrack.no());
    } catch (_) {
      // Some media backends expose no subtitle track at all. The Flutter video
      // surface is still configured with visible=false below, so this native
      // safeguard remains best-effort.
    }
  }

  VideoController get videoController => _videoController;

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
    try {
      await _player.open(
        Media(
          uri,
          httpHeaders: httpHeaders,
          start: initialPosition > Duration.zero ? initialPosition : null,
        ),
        play: false,
      );
      await _disableEmbeddedSubtitles();
      _throttler.shouldEmit(force: true);
      _emitState(
        _state.copyWith(
          sourceUri: uri,
          position: initialPosition,
          isPlaying: false,
        ),
        emitPosition: true,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to open media: $uri',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> play() async {
    try {
      await _player.play();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Playback start failed',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    try {
      await _player.pause();
      _throttler.shouldEmit(force: true);
      _emitState(_state.copyWith(isPlaying: false), emitPosition: true);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Playback pause failed',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    try {
      final safePos = position < Duration.zero ? Duration.zero : position;
      await _player.seek(safePos);
      _throttler.shouldEmit(force: true);
      _emitState(_state.copyWith(position: safePos), emitPosition: true);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Seek failed',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async {
    if (rate < IMediaEngine.minRate || rate > IMediaEngine.maxRate) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Rate must be in [0.6, 1.6]',
        ),
      );
    }
    try {
      await _player.setPitch(1.0);
      await _player.setRate(rate);
      _emitState(_state.copyWith(rate: rate));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Failed to set playback rate',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) async {
    try {
      final match = _player.state.tracks.audio.cast<AudioTrack?>().firstWhere(
            (t) => t?.id == trackId,
            orElse: () => null,
          );
      if (match == null) {
        return Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Audio track not found: $trackId',
          ),
        );
      }
      await _player.setAudioTrack(match);
      _emitState(_state.copyWith(activeAudioTrackId: trackId));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Failed to select audio track',
          cause: e,
        ),
      );
    }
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

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async {
    try {
      final bytes = await _player.screenshot(format: 'image/jpeg');
      if (bytes == null || bytes.isEmpty) {
        return const Err<CapturedFrame, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'Empty screenshot frame',
          ),
        );
      }
      final w = _player.state.width ?? maxWidth;
      final h = _player.state.height ?? (w * 9 / 16).round();
      return Ok<CapturedFrame, EchoError>(
        CapturedFrame(
          width: w,
          height: h,
          jpegBytes: Uint8List.fromList(bytes),
        ),
      );
    } catch (e) {
      return Err<CapturedFrame, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Frame capture failed',
          cause: e,
        ),
      );
    }
  }

  void _onRawPosition(Duration pos) {
    final rewindTarget = _loopController.evaluatePosition(pos);
    if (rewindTarget != null && !_isRewindingLoop) {
      _isRewindingLoop = true;
      unawaited(
        _player.seek(rewindTarget).whenComplete(() {
          _isRewindingLoop = false;
        }),
      );
    }
    if (_throttler.shouldEmit()) {
      _emitState(_state.copyWith(position: pos), emitPosition: true);
    }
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
    for (final s in _subs) {
      await s.cancel();
    }
    await _stateController.close();
    await _positionController.close();
    await _player.dispose();
  }
}
