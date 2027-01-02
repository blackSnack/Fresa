import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'media_kit_frame_thumbnail_adapter.dart';
import 'media_kit_render_surface.dart';
import 'mpv_audio_filter_builder.dart';

/// Stock prebuilt `media_kit` implementation of [PlaybackTransportPort], migrated
/// from `feature_player` into `adapter_media` (ADR-0007, #124 §1).
final class MediaKitEngineAdapter implements PlaybackTransportPort {
  MediaKitEngineAdapter({
    Player? player,
    VideoController? videoController,
    FrameThumbnailPort? thumbnailPort,
    Duration throttleInterval = const Duration(milliseconds: 30),
    Duration loadWatchdogDelay = const Duration(seconds: 20),
    this.onRecoverableLog,
    this.onDiagnostic,
    @visibleForTesting
    Future<void> Function(int? width, int? height)?
        setNativeOutputSizeOverride,
    @visibleForTesting Future<void> Function()? redrawPausedFrameOverride,
  })  : _player = player ?? Player(),
        _throttler = PositionThrottler(interval: throttleInterval),
        _loadWatchdogDelay = loadWatchdogDelay,
        _setNativeOutputSizeOverride = setNativeOutputSizeOverride,
        _redrawPausedFrameOverride = redrawPausedFrameOverride,
        _ownsThumbnailPort = thumbnailPort == null,
        _thumbnailPort = thumbnailPort ?? MediaKitFrameThumbnailAdapter() {
    _renderSurface = MediaKitVideoRenderSurface(
      videoController: videoController ?? VideoController(_player),
      onLifecycleResumed: _reconcileNativeState,
    );
    if (videoController == null) {
      // VideoController defers native texture creation to addPostFrameCallback;
      // nudge the scheduler so headless/cold-restart roots never deadlock
      // Player.dispose() waiting on waitForVideoControllerInitializationIfAttached.
      try {
        WidgetsBinding.instance.ensureVisualUpdate();
      } catch (_) {}
    }
    _subs.addAll(<StreamSubscription<dynamic>>[
      _player.stream.playing.listen((playing) {
        if (_isOpening) return;
        _emitState(_state.copyWith(isPlaying: playing));
      }),
      _player.stream.duration.listen((dur) {
        if (_isOpening) return;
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
        if (_isOpening || _openFailed) return;
        final mapped = _mapAudioTracks(tracks);
        final activeId = _resolveActiveTrackId(mapped);
        _emitState(
          _state.copyWith(
            audioTracks: mapped,
            activeAudioTrackId: activeId,
            clearActiveAudioTrackId: activeId == null,
          ),
        );
      }),
      _player.stream.position.listen(_onRawPosition),
      _player.stream.videoParams.listen((params) {
        if (resolveDisplaySize(params) != null ||
            resolveAspectRatio(params) != null) {
          _receivedVideoParamsForOpen = true;
        }
        _onVideoParams(params);
      }),
      _player.stream.log.listen(_onPlayerLog),
    ]);
    try {
      _subs.add(
        _player.stream.completed.listen((completed) {
          if (_isOpening || !completed) return;
          if (_state.isPlaying) {
            _emitState(_state.copyWith(isPlaying: false));
          }
        }),
      );
    } catch (_) {
      // Minimal test doubles may omit PlayerStream.completed.
    }
    try {
      _renderSurface.videoController.rect.addListener(_onNativeRectChanged);
      _rectListenerAttached = true;
    } catch (_) {
      // Test doubles may omit VideoController.rect.
    }
  }

  static const MethodChannel _videoOutputChannel =
      MethodChannel('com.alexmercerind/media_kit_video');

  static bool _swapsDisplayAxes(int? rotateDegrees) {
    if (rotateDegrees == null) return false;
    return (rotateDegrees % 180).abs() == 90;
  }

  /// Resolves display `(width, height)` in pixels accounting for anamorphic
  /// `dw`/`dh` (falling back to `w`/`h`) and display rotation (`±90°`/`±270°`).
  /// Treats `rotate == null` as `0°` (avoiding `media_kit_video`'s swap bug).
  @visibleForTesting
  static ({int width, int height})? resolveDisplaySize(VideoParams params) {
    final int rawW;
    final int rawH;
    if ((params.dw ?? 0) > 0 && (params.dh ?? 0) > 0) {
      rawW = params.dw!;
      rawH = params.dh!;
    } else if ((params.w ?? 0) > 0 && (params.h ?? 0) > 0) {
      rawW = params.w!;
      rawH = params.h!;
    } else {
      return null;
    }
    if (_swapsDisplayAxes(params.rotate)) {
      return (width: rawH, height: rawW);
    }
    return (width: rawW, height: rawH);
  }

  /// Resolves display aspect ratio (`width / height`) accounting for
  /// `params.aspect`, `dw/dh` (anamorphic SAR), `w/h`, and `rotate`
  /// (`±90°`/`±270°` swap as reported by libmpv for rotated vertical videos).
  @visibleForTesting
  static double? resolveAspectRatio(VideoParams params) {
    final swap = _swapsDisplayAxes(params.rotate);
    final direct = params.aspect;
    if (direct != null && direct.isFinite && direct > 0) {
      return swap ? (1.0 / direct) : direct;
    }
    final size = resolveDisplaySize(params);
    if (size != null) {
      return size.width / size.height;
    }
    return null;
  }

  Future<void> _setNativeOutputSize(int? width, int? height) async {
    if (_disposed) return;
    final override = _setNativeOutputSizeOverride;
    if (override != null) {
      await override(width, height);
      return;
    }
    try {
      final handle = await _player.handle;
      await _videoOutputChannel.invokeMethod<void>(
        'VideoOutputManager.SetSize',
        <String, String>{
          'handle': handle.toString(),
          'width': width?.toString() ?? 'null',
          'height': height?.toString() ?? 'null',
        },
      );
    } catch (_) {
      // Platforms/tests without the native media_kit_video channel.
    }
  }

  Future<void> _redrawPausedFrame() async {
    if (_disposed) return;
    final override = _redrawPausedFrameOverride;
    if (override != null) {
      await override();
      return;
    }
    try {
      await (_player.platform as dynamic).command(
        const <String>['seek', '0', 'relative+exact'],
      );
    } catch (_) {
      // Platforms without a native command bridge (tests/web).
    }
  }

  void _onVideoParams(VideoParams params) {
    final aspect = resolveAspectRatio(params);
    final displaySize = resolveDisplaySize(params);
    if (displaySize != null && _lastSyncedOutputSize != displaySize) {
      _lastSyncedOutputSize = displaySize;
      // Override media_kit_video's NativeVideoController listener, which
      // erroneously swaps dw/dh when params.rotate is null and can retain a
      // stale size from the previously opened video.
      unawaited(_setNativeOutputSize(displaySize.width, displaySize.height));
    }
    if (aspect == null) return;
    final current = _state.videoAspectRatio;
    if (!_emittedFirstVideoForOpen) {
      _emittedFirstVideoForOpen = true;
      _emitDiag(
        'mpv_first_video aspect=${aspect.toStringAsFixed(3)} '
        'w=${params.w ?? 0} h=${params.h ?? 0} '
        'rotate=${params.rotate ?? 0}',
      );
    }
    if (current == null || (current - aspect).abs() > 0.005) {
      _emitState(_state.copyWith(videoAspectRatio: aspect));
    }
    _maybeRedrawPausedFrameForMismatch();
  }

  void _onNativeRectChanged() {
    _maybeRedrawPausedFrameForMismatch();
  }

  void _maybeRedrawPausedFrameForMismatch() {
    if (_disposed ||
        _isOpening ||
        _state.isPlaying ||
        _pausedRedrawInFlight ||
        _pausedRedrawCountForOpen >= 2) {
      return;
    }
    final Rect? rect;
    try {
      rect = _renderSurface.videoController.rect.value;
    } catch (_) {
      return;
    }
    final aspect = _state.videoAspectRatio;
    if (rect == null ||
        rect.width <= 1.0 ||
        rect.height <= 1.0 ||
        aspect == null ||
        !aspect.isFinite ||
        aspect <= 0) {
      return;
    }
    final rectAspect = rect.width / rect.height;
    final relError = (rectAspect - aspect).abs() / aspect;
    if (relError <= 0.02) return;

    final openGen = _openGeneration;
    final targetSize = _lastSyncedOutputSize;
    _pausedRedrawCountForOpen++;
    _pausedRedrawInFlight = true;
    unawaited(() async {
      try {
        if (targetSize != null) {
          await _setNativeOutputSize(targetSize.width, targetSize.height);
        }
        if (_disposed ||
            _isOpening ||
            _state.isPlaying ||
            openGen != _openGeneration) {
          return;
        }
        await _redrawPausedFrame();
      } finally {
        _pausedRedrawInFlight = false;
      }
    }());
  }

  final Player _player;
  late final MediaKitVideoRenderSurface _renderSurface;
  final PositionThrottler _throttler;
  final Duration _loadWatchdogDelay;
  final Future<void> Function(int? width, int? height)?
      _setNativeOutputSizeOverride;
  final Future<void> Function()? _redrawPausedFrameOverride;
  final void Function(PlayerLog log)? onRecoverableLog;
  final void Function(String event)? onDiagnostic;
  final AbLoopController _loopController = AbLoopController();
  final bool _ownsThumbnailPort;
  final FrameThumbnailPort _thumbnailPort;
  final List<StreamSubscription<dynamic>> _subs =
      <StreamSubscription<dynamic>>[];

  final StreamController<PlaybackTransportState> _stateController =
      StreamController<PlaybackTransportState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  PlaybackTransportState _state = const PlaybackTransportState();
  bool _isRewindingLoop = false;
  bool _isOpening = false;
  bool _openFailed = false;
  bool _disposed = false;
  Future<void>? _disposeFuture;
  int _openGeneration = 0;
  String? _lastErrorText;
  bool _hasMidPlaybackLoopbackError = false;
  bool _emittedFirstVideoForOpen = false;
  bool _rectListenerAttached = false;
  bool _pausedRedrawInFlight = false;
  int _pausedRedrawCountForOpen = 0;
  bool _receivedVideoParamsForOpen = false;
  VideoParams? _videoParamsBeforeOpen;
  ({int width, int height})? _lastSyncedOutputSize;
  Timer? _loadWatchdog;

  void _emitDiag(String event) {
    final cb = onDiagnostic;
    if (cb == null) return;
    try {
      cb(event);
    } catch (_) {}
  }

  static String _describeUriSanitized(String uri) {
    final parsed = Uri.tryParse(uri);
    if (parsed != null &&
        parsed.scheme == 'http' &&
        parsed.host == '127.0.0.1') {
      final entry = parsed.pathSegments.length >= 2 ? parsed.pathSegments[1] : '-';
      return 'loopbackPort=${parsed.port} entry=$entry';
    }
    return 'loopbackPort=- entry=-';
  }

  static const Result<void, EchoError> _cancelledOpenResult =
      Err<void, EchoError>(
    EchoError(
      code: EchoErrorCode.cancelled,
      message: '媒体正在切换，已取消旧请求',
    ),
  );

  String? _resolveActiveTrackId(List<PlaybackAudioTrack> mapped) {
    final raw = _player.state.track.audio.id;
    return mapped.any((t) => t.id == raw) ? raw : null;
  }

  static List<PlaybackAudioTrack> _mapAudioTracks(Tracks tracks) {
    return tracks.audio
        .where((a) => a.id != 'auto' && a.id != 'no')
        .map(
          (a) => PlaybackAudioTrack(
            id: a.id,
            title: a.title ?? a.language ?? 'Track ${a.id}',
            languageCode: a.language,
          ),
        )
        .toList(growable: false);
  }

  static final RegExp _recoverableVideotoolboxFallbackPattern = RegExp(
    r'^[a-z0-9_]+:\s+failed setup for format videotoolbox_vld:\s+hwaccel initialisation returned error\.?$',
  );

  /// Returns `true` only for verified non-fatal libmpv fallback logs:
  /// 1. Disk-cache fallback (`Failed to create file cache.`) on iOS sandbox
  ///    when mpv falls back to in-memory demuxer caching (#129).
  /// 2. Exact VideoToolbox hardware-decode fallback (`ffmpeg/video`:
  ///    `<codec>: Failed setup for format videotoolbox_vld: hwaccel initialisation returned error.`)
  ///    when mpv immediately falls back to software decoding; surfacing it at
  ///    `duration == 0` cancels the load watchdog and causes `autoPlayOnOpen`
  ///    to skip `engine.play()` (#353).
  ///
  /// Real playback, network, software-decoder, container, file, and
  /// audio-device errors always return `false`.
  static bool isRecoverableMpvErrorLog(PlayerLog log) {
    final normalized = log.text.trim().toLowerCase();
    if (normalized == 'failed to create file cache' ||
        normalized == 'failed to create file cache.') {
      return true;
    }
    if (log.prefix.trim().toLowerCase() == 'ffmpeg/video' &&
        _recoverableVideotoolboxFallbackPattern.hasMatch(normalized)) {
      return true;
    }
    return false;
  }

  @override
  MediaKitVideoRenderSurface get renderSurface => _renderSurface;

  VideoController get videoController => _renderSurface.videoController;

  @override
  PlaybackTransportState get currentState => _state;

  @override
  Stream<PlaybackTransportState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  /// Surfaces libmpv errors (tcp/file/demuxer/decoder/video-output) to the UI,
  /// routing known recoverable disk-cache fallback warnings to diagnostics
  /// instead of sticking an error banner or cancelling the load watchdog (#129).
  void _onPlayerLog(PlayerLog log) {
    if (_isOpening) return;
    if (log.level != 'error') return;
    if (isRecoverableMpvErrorLog(log)) {
      final cb = onRecoverableLog;
      if (cb != null) {
        try {
          cb(log);
        } catch (_) {}
      }
      return;
    }
    _reportError(log.text.trim());
  }

  static final RegExp _loopbackPortPattern = RegExp(r'127\.0\.0\.1:(\d+)');

  static int? _extractLoopbackPortFromUri(String? rawUri) {
    if (rawUri == null || rawUri.isEmpty) return null;
    final parsed = Uri.tryParse(rawUri);
    if (parsed == null || parsed.scheme != 'http' || parsed.host != '127.0.0.1') {
      return null;
    }
    return parsed.port;
  }

  bool _isStaleLoopbackPortError(String text) {
    final activePort = _extractLoopbackPortFromUri(_state.source?.uri);
    if (activePort == null) return false;
    final match = _loopbackPortPattern.firstMatch(text);
    if (match == null) return false;
    final errPort = int.tryParse(match.group(1)!);
    return errPort != null && errPort != activePort;
  }

  bool _isLoopbackConnectivityError(String text) {
    final lower = text.toLowerCase();
    final activeUri = _state.source?.uri.toLowerCase() ?? '';
    final isLoopbackContext =
        lower.contains('127.0.0.1') || activeUri.startsWith('http://127.0.0.1:');
    if (!isLoopbackContext) return false;
    return lower.contains('connection refused') ||
        lower.contains('failed to open') ||
        lower.contains('broken pipe') ||
        lower.contains('connection reset');
  }

  void _reportError(String text) {
    if (text.isEmpty || text == _lastErrorText) return;
    // Ignore asynchronous libmpv error logs emitted for a superseded loopback
    // port after the engine already opened a freshly rebound proxy URI (#128).
    if (_isStaleLoopbackPortError(text)) {
      final errPort = _loopbackPortPattern.firstMatch(text)?.group(1) ?? '-';
      final activePort = _extractLoopbackPortFromUri(_state.source?.uri);
      _emitDiag(
        'mpv_stale_loopback_error_ignored errPort=$errPort '
        'activePort=${activePort ?? '-'}',
      );
      return;
    }
    final isMidPlaybackLoopback =
        _state.duration > Duration.zero && _isLoopbackConnectivityError(text);
    if (_state.duration > Duration.zero && !isMidPlaybackLoopback) {
      return;
    }
    _lastErrorText = text;
    if (isMidPlaybackLoopback) {
      _hasMidPlaybackLoopbackError = true;
    }
    _emitDiag(
      'mpv_error durationMs=${_state.duration.inMilliseconds} '
      'posMs=${_state.position.inMilliseconds} '
      'midPlaybackLoopback=$isMidPlaybackLoopback msg=$text',
    );
    _loadWatchdog?.cancel();
    _emitState(_state.copyWith(errorMessage: text));
  }

  Future<void> _setMpvProperty(String name, String value) async {
    if (_disposed) return;
    try {
      await (_player.platform as dynamic).setProperty(name, value);
    } catch (_) {
      // Platforms without a native property bridge (tests/web).
    }
  }

  Future<void> _configureNativePlayback() async {
    await _setMpvProperty('cache-on-disk', 'no');
    // Override media_kit's hardcoded 5-second network-timeout so SMB Wi-Fi
    // header/cue seeks over the loopback proxy do not abort prematurely.
    await _setMpvProperty('network-timeout', '20');
  }

  Future<void> _applyNativeAudioProperties({
    required int delayMs,
    required int gainDb,
    required bool preventClipping,
  }) async {
    final delaySec = MpvAudioFilterBuilder.buildAudioDelaySeconds(delayMs);
    final afChain = MpvAudioFilterBuilder.buildAudioFilterChain(
      gainDb: gainDb,
      preventClipping: preventClipping,
    );
    final volumePercent =
        MpvAudioFilterBuilder.buildPlaybackVolumePercent(gainDb);
    await _setMpvProperty('audio-delay', delaySec);
    await _setMpvProperty('af', afChain);
    await _setMpvProperty(
      'volume-max',
      MpvAudioFilterBuilder.playbackVolumeMax,
    );
    await _setMpvProperty('volume', volumePercent);
  }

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

  Future<void> _disableEmbeddedSubtitles() async {
    if (_player.state.track.subtitle.id == 'no') return;
    try {
      await _player.setSubtitleTrack(SubtitleTrack.no());
    } catch (_) {}
  }

  @override
  Future<Result<void, EchoError>> open(
    MediaSourceHandle source, {
    Duration initialPosition = Duration.zero,
  }) async {
    final openGen = ++_openGeneration;
    _isOpening = true;
    _openFailed = false;
    _loopController.clearLoop();
    _loadWatchdog?.cancel();
    _lastErrorText = null;
    _hasMidPlaybackLoopbackError = false;
    _emittedFirstVideoForOpen = false;
    _pausedRedrawInFlight = false;
    _pausedRedrawCountForOpen = 0;
    _receivedVideoParamsForOpen = false;
    _videoParamsBeforeOpen = _player.state.videoParams;
    _lastSyncedOutputSize = null;
    _emitDiag(
      'mpv_open_start gen=$openGen scheme=${source.scheme.name} '
      '${_describeUriSanitized(source.uri)} initPosMs=${initialPosition.inMilliseconds}',
    );
    _throttler.shouldEmit(force: true);
    _emitState(
      _state.copyWith(
        source: source,
        position: initialPosition,
        duration: Duration.zero,
        isPlaying: false,
        audioTracks: const <PlaybackAudioTrack>[],
        clearActiveAudioTrackId: true,
        clearActiveTrackConfig: true,
        clearAbLoop: true,
        clearErrorMessage: true,
        clearVideoAspectRatio: true,
      ),
      emitPosition: true,
    );
    try {
      await _configureNativePlayback();
      if (openGen != _openGeneration) return _cancelledOpenResult;
      await _applyNativeAudioProperties(
        delayMs: 0,
        gainDb: 0,
        preventClipping: true,
      );
      if (openGen != _openGeneration) return _cancelledOpenResult;
      // Clear any fixed pixel size retained by media_kit_video's VideoOutput
      // from the previously opened media BEFORE frame #0 is decoded; passing
      // 'null' directly also bypasses NativeVideoController.setSize()'s bug
      // that re-sends stale videoParamsWidth/Height.
      await _setNativeOutputSize(null, null);
      if (openGen != _openGeneration) return _cancelledOpenResult;
      // media_kit resets PlayerState inside stop(open: true) before open() returns.
      await _player.open(
        Media(
          source.uri,
          httpHeaders: source.httpHeaders.isEmpty ? null : source.httpHeaders,
          start: initialPosition > Duration.zero ? initialPosition : null,
        ),
        play: false,
      );
      if (openGen != _openGeneration) return _cancelledOpenResult;
      await _disableEmbeddedSubtitles();
      if (openGen != _openGeneration) return _cancelledOpenResult;
      _isOpening = false;
      _throttler.shouldEmit(force: true);
      final mapped = _mapAudioTracks(_player.state.tracks);
      final activeId = _resolveActiveTrackId(mapped);
      _emitState(
        _state.copyWith(
          source: source,
          position: initialPosition,
          duration: _player.state.duration,
          isPlaying: false,
          audioTracks: mapped,
          activeAudioTrackId: activeId,
          clearActiveAudioTrackId: activeId == null,
          clearActiveTrackConfig: true,
          clearAbLoop: true,
          clearErrorMessage: true,
        ),
        emitPosition: true,
      );
      _armLoadWatchdog(source.uri);
      // Only adopt player.state.videoParams if it genuinely changed during
      // open() (avoiding stale previous-media params since media_kit resets
      // the stream without clearing state.videoParams).
      final postOpenParams = _player.state.videoParams;
      if (!_receivedVideoParamsForOpen &&
          postOpenParams != _videoParamsBeforeOpen) {
        _receivedVideoParamsForOpen = true;
        _onVideoParams(postOpenParams);
      }
      _emitDiag(
        'mpv_open_done gen=$openGen ok=true '
        'durationMs=${_player.state.duration.inMilliseconds} '
        'audioTracks=${mapped.length}',
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      if (openGen != _openGeneration) return _cancelledOpenResult;
      _isOpening = false;
      _openFailed = true;
      _emitDiag('mpv_open_done gen=$openGen ok=false err=${e.runtimeType}');
      _reportError('打开媒体失败：$e');
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to open media: ${source.uri}',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> play() async {
    try {
      await _player.play();
      if (!_disposed && !_isOpening) {
        final livePlaying = _player.state.playing;
        if (livePlaying != _state.isPlaying) {
          _throttler.shouldEmit(force: true);
          _emitState(_state.copyWith(isPlaying: livePlaying), emitPosition: true);
        }
      }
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
    if (rate < PlaybackTransportPort.minRate ||
        rate > PlaybackTransportPort.maxRate) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Rate must be in [0.5, 2.0]',
        ),
      );
    }
    try {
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
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async {
    try {
      if ((deviceId == null || deviceId.isEmpty) &&
          (deviceName == null || deviceName.isEmpty)) {
        await _player.setAudioDevice(AudioDevice.auto());
        _emitState(_state.copyWith(clearPreferredOutputDeviceId: true));
        return const Ok<void, EchoError>(null);
      }
      final devices = _player.state.audioDevices;
      AudioDevice? match;
      if (deviceId != null && deviceId.isNotEmpty) {
        for (final d in devices) {
          if (d.name == deviceId || d.name.contains(deviceId)) {
            match = d;
            break;
          }
        }
      }
      if (match == null && deviceName != null && deviceName.isNotEmpty) {
        final lowerTarget = deviceName.toLowerCase();
        for (final d in devices) {
          final lowerDesc = d.description.toLowerCase();
          if (lowerDesc == lowerTarget ||
              lowerDesc.contains(lowerTarget) ||
              lowerTarget.contains(lowerDesc)) {
            match = d;
            break;
          }
        }
      }
      if (match == null) {
        return Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: 'Audio output device not found: ${deviceName ?? deviceId}',
          ),
        );
      }
      await _player.setAudioDevice(match);
      _emitState(_state.copyWith(preferredOutputDeviceId: match.name));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Failed to switch audio output device',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(
    String trackId, {
    AudioTrackConfig? config,
  }) async {
    final openGen = _openGeneration;
    if (_isOpening || _openFailed) return _cancelledOpenResult;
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
      if (config != null && config.trackId != trackId) {
        return Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message:
                'Track config id "${config.trackId}" does not match "$trackId"',
          ),
        );
      }
      await _player.setAudioTrack(match);
      if (openGen != _openGeneration || _isOpening || _openFailed) {
        return _cancelledOpenResult;
      }
      if (config != null) {
        final cfgRes = await applyAudioTrackConfig(config);
        if (cfgRes.isErr) return cfgRes;
      }
      if (openGen != _openGeneration || _isOpening || _openFailed) {
        return _cancelledOpenResult;
      }
      _emitState(
        _state.copyWith(
          activeAudioTrackId: trackId,
          activeTrackConfig: config,
        ),
      );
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
  Future<Result<void, EchoError>> applyAudioTrackConfig(
    AudioTrackConfig config, {
    bool preventClipping = true,
  }) async {
    final openGen = _openGeneration;
    if (_isOpening || _openFailed) return _cancelledOpenResult;
    try {
      final match = _player.state.tracks.audio.cast<AudioTrack?>().firstWhere(
            (t) => t?.id == config.trackId,
            orElse: () => null,
          );
      if (match == null) {
        return Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Audio track not found: ${config.trackId}',
          ),
        );
      }
      if (_player.state.track.audio.id != config.trackId) {
        await _player.setAudioTrack(match);
        if (openGen != _openGeneration || _isOpening || _openFailed) {
          return _cancelledOpenResult;
        }
      }
      await _applyNativeAudioProperties(
        delayMs: config.delayMs,
        gainDb: config.gainDb,
        preventClipping: preventClipping,
      );
      if (openGen != _openGeneration || _isOpening || _openFailed) {
        return _cancelledOpenResult;
      }
      _emitState(
        _state.copyWith(
          activeAudioTrackId: config.trackId,
          activeTrackConfig: config,
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Failed to apply audio track configuration',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async {
    final res = _loopController.setLoop(start, end);
    return res.fold(
      onOk: (range) {
        _emitState(
          _state.copyWith(
            abLoop: PlaybackAbLoop(start: range.start, end: range.end),
          ),
        );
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

  /// Captures a frame from the currently active [MediaSourceHandle] (including
  /// WebDAV `httpHeaders`) through the isolated [FrameThumbnailPort] pool.
  Future<Uint8List?> captureFrameAt(
    Duration position, {
    int maxWidth = 96,
  }) async {
    final source = _state.source;
    if (source == null) return null;
    final res = await _thumbnailPort.captureThumbnail(
      FrameThumbnailRequest(
        source: source,
        position: position,
        maxWidth: maxWidth,
      ),
    );
    return res.valueOrNull;
  }

  @override
  Future<Result<CapturedVideoFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async {
    final wasPlaying = _player.state.playing;
    try {
      Uint8List? bytes = await _player.screenshot(format: 'image/jpeg');
      if (!_isValidJpeg(bytes) && !wasPlaying) {
        await _player.play();
        const delaysMs = <int>[120, 160, 200, 240, 260];
        for (final delayMs in delaysMs) {
          await Future<void>.delayed(Duration(milliseconds: delayMs));
          bytes = await _player.screenshot(format: 'image/jpeg');
          if (_isValidJpeg(bytes)) break;
        }
      }
      if (!_isValidJpeg(bytes)) {
        return const Err<CapturedVideoFrame, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'Empty screenshot frame',
          ),
        );
      }
      final validBytes = bytes!;
      final w = _player.state.width ?? maxWidth;
      final h = _player.state.height ?? (w * 9 / 16).round();
      return Ok<CapturedVideoFrame, EchoError>(
        CapturedVideoFrame(
          width: w,
          height: h,
          jpegBytes: Uint8List.fromList(validBytes),
        ),
      );
    } catch (e) {
      return Err<CapturedVideoFrame, EchoError>(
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

  /// Reconciles adapter state against live `media_kit` player state on app
  /// foreground resume without altering play/pause policy (#353).
  void _reconcileNativeState() {
    if (_disposed || _isOpening) return;
    final nativeState = _player.state;
    final livePlaying = nativeState.playing;
    final livePos = nativeState.position;
    final liveDur = nativeState.duration;
    final changedPlaying = livePlaying != _state.isPlaying;
    final changedPos = livePos != _state.position &&
        (livePos > Duration.zero || _state.duration == Duration.zero);
    final changedDur = liveDur > Duration.zero && liveDur != _state.duration;
    if (changedPlaying || changedPos || changedDur) {
      _throttler.shouldEmit(force: true);
      _emitState(
        _state.copyWith(
          isPlaying: livePlaying,
          position: changedPos ? livePos : null,
          duration: changedDur ? liveDur : null,
        ),
        emitPosition: changedPos || changedPlaying,
      );
    }
  }

  void _onRawPosition(Duration pos) {
    if (_isOpening) return;
    if (pos > Duration.zero &&
        _state.errorMessage != null &&
        !_hasMidPlaybackLoopbackError) {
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
    final livePlaying = _player.state.playing;
    final playingDiverged = livePlaying != _state.isPlaying;
    if (playingDiverged || _throttler.shouldEmit()) {
      if (playingDiverged) {
        _throttler.shouldEmit(force: true);
      }
      _emitState(
        _state.copyWith(position: pos, isPlaying: livePlaying),
        emitPosition: true,
      );
    }
  }

  void _emitState(PlaybackTransportState next, {bool emitPosition = false}) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(_state);
    }
    if (emitPosition && !_positionController.isClosed) {
      _positionController.add(_state.position);
    }
  }

  @override
  Future<void> dispose() {
    final existing = _disposeFuture;
    if (existing != null) return existing;
    _disposed = true;
    final future = _performDispose();
    _disposeFuture = future;
    return future;
  }

  Future<void> _performDispose() async {
    ++_openGeneration;
    _isOpening = false;
    _loadWatchdog?.cancel();
    if (_rectListenerAttached) {
      _rectListenerAttached = false;
      try {
        _renderSurface.videoController.rect
            .removeListener(_onNativeRectChanged);
      } catch (_) {}
    }
    _renderSurface.dispose();
    for (final s in _subs) {
      await s.cancel();
    }
    await _stateController.close();
    await _positionController.close();
    // Pause and stop libmpv before tearing down VideoController / TextureSW so
    // software-VO workers finish any in-flight render callback before native
    // mpv_render_context_free runs on the platform main thread (#131).
    try {
      await _player.pause().timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    try {
      await _player.stop().timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 40));
    try {
      WidgetsBinding.instance.ensureVisualUpdate();
    } catch (_) {}
    try {
      await _player.dispose().timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (_ownsThumbnailPort) {
      await _thumbnailPort.dispose();
    }
  }
}

/// Thin bridge adapting any [PlaybackTransportPort] to the legacy [IMediaEngine]
/// interface so existing player controllers and tests keep identical semantics
/// while the render surface remains opaque.
final class TransportMediaEngineBridge implements IMediaEngine {
  TransportMediaEngineBridge(this.transport) {
    _stateSub = transport.stateStream.listen((next) {
      if (!_stateController.isClosed) {
        _stateController.add(_mapState(next));
      }
    });
    _posSub = transport.positionStream.listen((pos) {
      if (!_positionController.isClosed) {
        _positionController.add(pos);
      }
    });
  }

  final PlaybackTransportPort transport;
  final StreamController<MediaPlaybackState> _stateController =
      StreamController<MediaPlaybackState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  StreamSubscription<PlaybackTransportState>? _stateSub;
  StreamSubscription<Duration>? _posSub;

  static MediaPlaybackState _mapState(PlaybackTransportState s) {
    return MediaPlaybackState(
      sourceUri: s.source?.uri,
      isPlaying: s.isPlaying,
      position: s.position,
      duration: s.duration,
      rate: s.rate,
      audioTracks: s.audioTracks
          .map(
            (t) => AudioTrackInfo(
              id: t.id,
              title: t.title,
              languageCode: t.languageCode,
            ),
          )
          .toList(growable: false),
      activeAudioTrackId: s.activeAudioTrackId,
      abLoop: s.abLoop == null
          ? null
          : AbLoopRange(start: s.abLoop!.start, end: s.abLoop!.end),
      errorMessage: s.errorMessage,
      videoAspectRatio: s.videoAspectRatio,
    );
  }

  @override
  MediaPlaybackState get currentState => _mapState(transport.currentState);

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
    final handleRes = MediaSourceHandle.create(
      uri: uri,
      scheme: MpvAudioFilterBuilder.inferScheme(uri),
      httpHeaders: httpHeaders ?? const <String, String>{},
    );
    if (handleRes.isErr) {
      return Err<void, EchoError>(handleRes.errorOrNull!);
    }
    return transport.open(
      handleRes.valueOrNull!,
      initialPosition: initialPosition,
    );
  }

  @override
  Future<Result<void, EchoError>> play() => transport.play();

  @override
  Future<Result<void, EchoError>> pause() => transport.pause();

  @override
  Future<Result<void, EchoError>> seek(Duration position) =>
      transport.seek(position);

  @override
  Future<Result<void, EchoError>> setRate(double rate) =>
      transport.setRate(rate);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) =>
      transport.selectAudioTrack(trackId);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) =>
      transport.setAbLoop(start, end);

  @override
  Future<Result<void, EchoError>> clearAbLoop() => transport.clearAbLoop();

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async {
    final res = await transport.captureCurrentFrame(maxWidth: maxWidth);
    return res.fold(
      onOk: (frame) => Ok<CapturedFrame, EchoError>(
        CapturedFrame(
          width: frame.width,
          height: frame.height,
          jpegBytes: frame.jpegBytes,
        ),
      ),
      onErr: (err) => Err<CapturedFrame, EchoError>(err),
    );
  }

  @override
  Future<void> dispose() async {
    await _stateSub?.cancel();
    await _posSub?.cancel();
    await _stateController.close();
    await _positionController.close();
  }
}
