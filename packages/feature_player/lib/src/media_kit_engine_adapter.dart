import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Stock prebuilt `media_kit` implementation of [IMediaEngine] for Stage 1.
final class MediaKitEngineAdapter implements IMediaEngine {
  MediaKitEngineAdapter({
    Player? player,
    VideoController? videoController,
    Duration throttleInterval = const Duration(milliseconds: 30),
  })  : _player = player ?? Player(),
        _throttler = PositionThrottler(interval: throttleInterval) {
    _videoController = videoController ?? VideoController(_player);
    _subs.addAll(<StreamSubscription<dynamic>>[
      _player.stream.playing.listen((playing) {
        _emitState(_state.copyWith(isPlaying: playing));
      }),
      _player.stream.duration.listen((dur) {
        if (dur > Duration.zero) {
          _loadWatchdog?.cancel();
          _lastErrorText = null;
        }
        _emitState(
          _state.copyWith(
            duration: dur,
            clearErrorMessage: dur > Duration.zero,
          ),
        );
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
      // `Player.open` resolves as soon as mpv accepts the loadlist command, so
      // an unreachable URL or a rejected codec only shows up on the log stream.
      // Without this the transport silently froze at 00:00 with no diagnostics.
      _player.stream.log.listen(_onPlayerLog),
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
  String? _lastErrorText;
  Timer? _loadWatchdog;

  static const Duration _loadWatchdogDelay = Duration(seconds: 10);

  /// Surfaces libmpv errors (tcp/file/demuxer/decoder/video-output) to the UI.
  void _onPlayerLog(PlayerLog log) {
    if (log.level != 'error') return;
    _reportError(log.text.trim());
  }

  void _reportError(String text) {
    if (text.isEmpty || text == _lastErrorText) return;
    // mpv keeps logging recoverable errors after a stream is already loaded
    // (e.g. "Failed to create file cache."). Once duration is known the media
    // is playable, so those must never stick to the UI.
    if (_state.duration > Duration.zero) return;
    _lastErrorText = text;
    _loadWatchdog?.cancel();
    _emitState(_state.copyWith(errorMessage: text));
  }

  /// media_kit hard-codes `cache-on-disk=yes`, which cannot create its spill
  /// file inside the iOS app sandbox ("Failed to create file cache."). The
  /// 32 MB in-memory demuxer cache is sufficient for our loopback proxy.
  Future<void> _configureNativePlayback() async {
    try {
      await (_player.platform as dynamic).setProperty('cache-on-disk', 'no');
    } catch (_) {
      // Platforms without a native property bridge (tests/web): nothing to do.
    }
  }

  /// Network sources can stay at duration 0 when mpv gives up quietly. Report
  /// that state instead of leaving the user on a frozen 00:00 transport.
  void _armLoadWatchdog(String uri) {
    _loadWatchdog?.cancel();
    if (!uri.startsWith('http://') && !uri.startsWith('https://')) return;
    _loadWatchdog = Timer(_loadWatchdogDelay, () {
      if (_state.duration > Duration.zero || _state.errorMessage != null) {
        return;
      }
      _emitState(
        _state.copyWith(
          errorMessage: '媒体加载超时：已连接串流地址但未能读取到视频数据',
        ),
      );
    });
  }

  // Dedicated muted, headless worker pool used only to grab timeline
  // thumbnails at arbitrary timestamps without seeking or pausing the live
  // player. Up to three isolated players drain the queue in parallel instead
  // of serialising every seek/screenshot behind one mpv instance.
  static const int _thumbnailWorkerCount = 3;
  static const int _thumbnailCacheLimit = 480;
  final List<_ThumbnailWorker> _thumbWorkers = <_ThumbnailWorker>[];
  final List<_ThumbnailWorker> _idleThumbWorkers = <_ThumbnailWorker>[];
  final List<Completer<_ThumbnailWorker>> _thumbWorkerWaiters =
      <Completer<_ThumbnailWorker>>[];
  final LinkedHashMap<String, Uint8List> _thumbCache =
      LinkedHashMap<String, Uint8List>();
  String? _thumbUri;
  int _thumbWidth = 96;

  void _disposeThumbWorkers() {
    for (final worker in _thumbWorkers) {
      unawaited(worker.dispose());
    }
    _thumbWorkers.clear();
    _idleThumbWorkers.clear();
    for (final waiter in _thumbWorkerWaiters) {
      if (!waiter.isCompleted) {
        waiter.completeError(StateError('thumbnail workers disposed'));
      }
    }
    _thumbWorkerWaiters.clear();
    _thumbUri = null;
  }

  Future<_ThumbnailWorker> _acquireThumbWorker(String uri, int maxWidth) async {
    if (_thumbUri != uri || _thumbWidth != maxWidth) {
      _disposeThumbWorkers();
      _thumbUri = uri;
      _thumbWidth = maxWidth;
      _thumbCache.clear();
    }
    if (_idleThumbWorkers.isNotEmpty) {
      return _idleThumbWorkers.removeLast();
    }
    if (_thumbWorkers.length < _thumbnailWorkerCount) {
      final worker = _ThumbnailWorker(uri, maxWidth);
      _thumbWorkers.add(worker);
      return worker;
    }
    final waiter = Completer<_ThumbnailWorker>();
    _thumbWorkerWaiters.add(waiter);
    return waiter.future;
  }

  void _releaseThumbWorker(_ThumbnailWorker worker) {
    if (!_thumbWorkers.contains(worker)) return;
    if (_thumbWorkerWaiters.isNotEmpty) {
      final waiter = _thumbWorkerWaiters.removeAt(0);
      if (!waiter.isCompleted) waiter.complete(worker);
      return;
    }
    _idleThumbWorkers.add(worker);
  }

  /// Captures a raw frame from the current source at [position] using an
  /// isolated muted player pool. Returns `null` when extraction is unavailable.
  Future<Uint8List?> captureFrameAt(
    Duration position, {
    int maxWidth = 96,
  }) async {
    final uri = _state.sourceUri;
    if (uri == null || uri.isEmpty) return null;
    final key = '$uri@${position.inMilliseconds}@$maxWidth';
    final cached = _thumbCache.remove(key);
    if (cached != null) {
      _thumbCache[key] = cached;
      return cached;
    }
    _ThumbnailWorker? worker;
    try {
      worker = await _acquireThumbWorker(uri, maxWidth);
      final bytes = await worker.capture(position);
      if (bytes == null || bytes.isEmpty) return null;
      _thumbCache[key] = bytes;
      while (_thumbCache.length > _thumbnailCacheLimit) {
        _thumbCache.remove(_thumbCache.keys.first);
      }
      return bytes;
    } catch (_) {
      // Do not negative-cache transient failures; the panel retries with
      // backoff and a later capture must be able to recover.
      return null;
    } finally {
      if (worker != null) _releaseThumbWorker(worker);
    }
  }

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
    _loadWatchdog?.cancel();
    try {
      await _configureNativePlayback();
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
      _lastErrorText = null;
      _emitState(
        _state.copyWith(
          sourceUri: uri,
          position: initialPosition,
          duration: _player.state.duration,
          isPlaying: false,
          clearErrorMessage: true,
        ),
        emitPosition: true,
      );
      _armLoadWatchdog(uri);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      _reportError('打开媒体失败：$e');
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
          message: 'Rate must be in [0.5, 2.0]',
        ),
      );
    }
    try {
      // Do NOT call setPitch(): media_kit's Player defaults to
      // PlayerConfiguration.pitch = false, so setPitch throws an
      // ArgumentError that used to silently abort setRate. With pitch
      // shifting disabled mpv keeps audio-pitch-correction enabled by
      // default, so setRate alone preserves pitch while changing speed.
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

  /// Switches `libmpv` audio output device on desktop safely.
  Future<void> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async {
    try {
      if (deviceId == null || deviceId.isEmpty) {
        await _player.setAudioDevice(AudioDevice.auto());
        return;
      }
      final devices = _player.state.audioDevices;
      AudioDevice? match;
      for (final d in devices) {
        if (d.name == deviceId || d.name.contains(deviceId)) {
          match = d;
          break;
        }
      }
      if (match == null && deviceName != null && deviceName.isNotEmpty) {
        final lowerTarget = deviceName.toLowerCase();
        for (final d in devices) {
          if (d.description.toLowerCase() == lowerTarget ||
              d.description.toLowerCase().contains(lowerTarget) ||
              lowerTarget.contains(d.description.toLowerCase())) {
            match = d;
            break;
          }
        }
      }
      if (match != null) {
        await _player.setAudioDevice(match);
      }
    } catch (_) {
      // Device switching is best-effort when running headless or if endpoint
      // identifiers differ across audio drivers.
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

  /// Creates an isolated muted software-VO mpv instance tailored for headless
  /// metadata and cover thumbnail probing without stealing audio or GPU state.
  factory MediaKitEngineAdapter.forMetadataProbe({
    int maxThumbnailWidth = 720,
    Duration throttleInterval = const Duration(milliseconds: 30),
  }) {
    final safeWidth = maxThumbnailWidth.clamp(160, 1280).toInt();
    final safeHeight = (safeWidth * 9 / 16).round();
    final player = Player(
      configuration: const PlayerConfiguration(
        title: 'Fresa Metadata Probe',
        muted: true,
        libass: false,
      ),
    );
    final controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        width: safeWidth,
        height: safeHeight,
        enableHardwareAcceleration: false,
      ),
    );
    return MediaKitEngineAdapter(
      player: player,
      videoController: controller,
      throttleInterval: throttleInterval,
    );
  }

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async {
    final wasPlaying = _player.state.playing;
    try {
      Uint8List? bytes = await _player.screenshot(format: 'image/jpeg');
      if (!_isValidJpeg(bytes) && !wasPlaying) {
        // Headless paused mpv surfaces often have no rendered frame yet.
        // Briefly resume playback so the software VO presents a real frame.
        await _player.play();
        const delaysMs = <int>[120, 160, 200, 240, 260];
        for (final delayMs in delaysMs) {
          await Future<void>.delayed(Duration(milliseconds: delayMs));
          bytes = await _player.screenshot(format: 'image/jpeg');
          if (_isValidJpeg(bytes)) break;
        }
      }
      if (!_isValidJpeg(bytes)) {
        return const Err<CapturedFrame, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'Empty screenshot frame',
          ),
        );
      }
      final validBytes = bytes!;
      final w = _player.state.width ?? maxWidth;
      final h = _player.state.height ?? (w * 9 / 16).round();
      return Ok<CapturedFrame, EchoError>(
        CapturedFrame(
          width: w,
          height: h,
          jpegBytes: Uint8List.fromList(validBytes),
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
    } finally {
      if (!wasPlaying && _player.state.playing) {
        try {
          await _player.pause();
        } catch (_) {}
      }
    }
  }

  static bool _isValidJpeg(Uint8List? bytes) {
    return bytes != null &&
        bytes.length >= 4 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8;
  }

  void _onRawPosition(Duration pos) {
    if (pos > Duration.zero && _state.errorMessage != null) {
      _lastErrorText = null;
      _emitState(_state.copyWith(clearErrorMessage: true));
    }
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
    _loadWatchdog?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await _stateController.close();
    await _positionController.close();
    await _player.dispose();
    _disposeThumbWorkers();
    _thumbCache.clear();
  }
}

/// One isolated muted mpv instance dedicated to timeline thumbnails.
final class _ThumbnailWorker {
  _ThumbnailWorker(this.uri, this.width)
      : player = Player(
          configuration: const PlayerConfiguration(
            title: 'Fresa Timeline Thumbnails',
            muted: true,
            libass: false,
          ),
        ) {
    VideoController(
      player,
      configuration: VideoControllerConfiguration(
        width: width,
        height: (width * 9 / 16).round(),
        enableHardwareAcceleration: false,
      ),
    );
  }

  final String uri;
  final int width;
  final Player player;
  Future<void>? _opening;
  bool _opened = false;

  Future<void> _ensureOpened() {
    if (_opened) return Future<void>.value();
    final existing = _opening;
    if (existing != null) return existing;
    final future = () async {
      // Subscribe BEFORE open() so a duration event emitted while open() is
      // still running is never missed. Previously we awaited open() first and
      // then waited for the next duration event, which always fell through to
      // the 4 s timeout before the very first thumbnail could be captured.
      final durationReady = Completer<void>();
      final durationSub = player.stream.duration.listen((duration) {
        if (duration > Duration.zero && !durationReady.isCompleted) {
          durationReady.complete();
        }
      });
      try {
        // Same sandbox constraint as the main player: no disk cache file.
        await (player.platform as dynamic).setProperty('cache-on-disk', 'no');
      } catch (_) {
        // The web/fake platform has no native property bridge.
      }
      try {
        // Open paused; capture() briefly plays so mpv renders frames into the
        // video output (a paused vo makes `screenshot-raw` block ~1.2 s per
        // frame waiting for a fresh frame).
        await player.open(Media(uri), play: false);
        // Timeline tiles do not need sample-accurate seeks. Ask native mpv to
        // land on the nearest keyframe so worker captures do not repeatedly // decode from the previous keyframe to an exact millisecond.
        try {
          await (player.platform as dynamic).setProperty('hr-seek', 'no');
        } catch (_) {
          // The web/fake platform has no native property bridge; the regular
          // seek path remains correct there.
        }
        if (player.state.duration <= Duration.zero &&
            !durationReady.isCompleted) {
          await durationReady.future.timeout(const Duration(seconds: 2));
        }
      } catch (_) {
        // A container without duration metadata can still seek/capture.
      } finally {
        await durationSub.cancel();
      }
      _opened = true;
    }();
    _opening = future;
    return future;
  }

  /// Opens the worker early (used to hide mpv's cold-start latency behind
  /// normal playback so the clipper's very first frame appears instantly).
  Future<void> warmUp() => _ensureOpened();

  Future<Uint8List?> capture(Duration position) async {
    await _ensureOpened();
    final wasPlaying = player.state.playing;
    if (!wasPlaying) await player.play();
    await player.seek(position);
    // Let the playing video output present at least one frame after seek.
    await Future<void>.delayed(const Duration(milliseconds: 24));
    Uint8List? bytes;
    try {
      // Ask media_kit to encode in its compute isolate. Keeping JPEG encoding
      // off the Flutter UI isolate avoids raw BGRA walks and PNG conversion
      // blocking timeline zoom and the main video surface.
      bytes = await player.screenshot(format: 'image/jpeg');
    } finally {
      if (!wasPlaying) await player.pause();
    }
    if (bytes == null || bytes.isEmpty) return null;
    return bytes;
  }

  Future<void> dispose() async {
    try {
      await player.dispose();
    } catch (_) {}
  }
}
