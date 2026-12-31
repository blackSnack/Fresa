import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'mpv_audio_filter_builder.dart';

/// Internal seam over an isolated headless player used by
/// [MediaKitFrameThumbnailAdapter] so pool caching and `httpHeaders`
/// propagation can be unit-tested without spinning up native libmpv windows.
abstract interface class HeadlessMediaWorkerBackend {
  String? get lastError;
  Future<void> open(
    MediaSourceHandle source, {
    bool preciseSeek = false,
  });
  Future<Duration> waitForDuration(Duration timeout);
  Future<void> seek(Duration position);
  Future<Uint8List?> screenshotJpeg({
    bool waitForSeekFlush = false,
    CancelToken? cancelToken,
  });
  Future<List<PlaybackAudioTrack>> listAudioTracks();
  Future<void> dispose();
}

typedef HeadlessMediaWorkerFactory = HeadlessMediaWorkerBackend Function({
  required int maxWidth,
});

/// Callback inspecting a decoded JPEG frame to detect solid-black / blank
/// frames during cover extraction.
typedef BlankFrameDetector = Future<bool> Function(Uint8List jpegBytes);

const List<Duration> _kPostSeekScreenshotRetryDelays = <Duration>[
  Duration(milliseconds: 120),
  Duration(milliseconds: 160),
  Duration(milliseconds: 200),
  Duration(milliseconds: 240),
  Duration(milliseconds: 260),
];

const List<Duration> _kRemotePostSeekScreenshotRetryDelays = <Duration>[
  Duration(milliseconds: 150),
  Duration(milliseconds: 220),
  Duration(milliseconds: 300),
  Duration(milliseconds: 400),
  Duration(milliseconds: 500),
  Duration(milliseconds: 650),
];

final List<Duration> _kDefaultScreenshotRetryDelays = <Duration>[
  const Duration(milliseconds: 24),
  ..._kPostSeekScreenshotRetryDelays,
];

bool _isHttpUri(String uri) {
  final lower = uri.trim().toLowerCase();
  return lower.startsWith('http://') || lower.startsWith('https://');
}

bool _isJpegHeaderValid(Uint8List? bytes) {
  return bytes != null &&
      bytes.length >= 4 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8;
}

/// Captures a valid JPEG frame with bounded backoff retries, briefly resuming
/// paused software-VO instances so libmpv presents a decoded frame.
@visibleForTesting
Future<Uint8List?> captureJpegWithRetry({
  required bool Function() isPlaying,
  required Future<void> Function() play,
  required Future<void> Function() pause,
  required Future<Uint8List?> Function() takeScreenshot,
  List<Duration>? delays,
  CancelToken? cancelToken,
}) async {
  final effectiveDelays = delays ?? _kDefaultScreenshotRetryDelays;
  if (cancelToken?.isCancelled ?? false) return null;
  final wasPlaying = isPlaying();
  if (!wasPlaying) {
    await play();
  }
  try {
    for (final delay in effectiveDelays) {
      if (cancelToken?.isCancelled ?? false) return null;
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
      if (cancelToken?.isCancelled ?? false) return null;
      final bytes = await takeScreenshot();
      if (_isJpegHeaderValid(bytes)) {
        return Uint8List.fromList(bytes!);
      }
    }
    return null;
  } finally {
    if (!wasPlaying && isPlaying()) {
      try {
        await pause();
      } catch (_) {}
    }
  }
}

Future<bool> _defaultBlankFrameDetector(Uint8List jpegBytes) async {
  ui.Codec? codec;
  ui.FrameInfo? frame;
  try {
    codec = await ui.instantiateImageCodec(
      jpegBytes,
      targetWidth: 32,
      targetHeight: 18,
    );
    frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    if (data == null || data.lengthInBytes < 4) return false;
    final bytes = data.buffer.asUint8List();
    var maxLuma = 0.0;
    var minLuma = 255.0;
    for (var i = 0; i + 3 < bytes.length; i += 4) {
      final luma =
          0.2126 * bytes[i] + 0.7152 * bytes[i + 1] + 0.0722 * bytes[i + 2];
      if (luma > maxLuma) maxLuma = luma;
      if (luma < minLuma) minLuma = luma;
    }
    // Reject only near-uniform solid black/very dark fade-ins; dark scenes
    // with visible subjects have contrast well above this threshold.
    return maxLuma <= 18.0 && (maxLuma - minLuma) <= 8.0;
  } catch (_) {
    return false;
  } finally {
    frame?.image.dispose();
    codec?.dispose();
  }
}

/// Real `media_kit` headless worker preserving `MediaSourceHandle.httpHeaders`.
final class _MediaKitHeadlessWorkerBackend
    implements HeadlessMediaWorkerBackend {
  _MediaKitHeadlessWorkerBackend({required int maxWidth})
      : player = Player(
          configuration: const PlayerConfiguration(
            title: 'Fresa Timeline Thumbnails',
            muted: true,
            libass: false,
            // Cap headless thumbnail/probe demuxer buffer to 4 MiB (down from
            // media_kit's 32 MiB default) so large 4K/high-bitrate probes
            // never pin 64+ MiB of extra RAM alongside the main player (#334).
            bufferSize: 4 * 1024 * 1024,
          ),
        ) {
    final safeWidth = maxWidth.clamp(64, 1280).toInt();
    _videoController = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        width: safeWidth,
        height: (safeWidth * 9 / 16).round(),
        enableHardwareAcceleration: false,
      ),
    );
    // VideoController defers native texture creation to addPostFrameCallback;
    // nudge the scheduler so headless probes never stall when UI is idle.
    try {
      WidgetsBinding.instance.ensureVisualUpdate();
    } catch (_) {}
    _logSub = player.stream.log.listen((log) {
      if (log.level == 'error' || log.level == 'fatal') {
        final msg = log.text.trim();
        if (msg.isNotEmpty) {
          _lastError = msg;
        }
      }
    });
  }

  final Player player;
  late final VideoController _videoController;
  late final StreamSubscription<PlayerLog> _logSub;
  String? _lastError;
  bool _openedRemoteSource = false;

  @override
  String? get lastError => _lastError;

  @override
  Future<void> open(
    MediaSourceHandle source, {
    bool preciseSeek = false,
  }) async {
    _openedRemoteSource = _isHttpUri(source.uri);
    final durationReady = Completer<void>();
    final durationSub = player.stream.duration.listen((duration) {
      if (duration > Duration.zero && !durationReady.isCompleted) {
        durationReady.complete();
      }
    });
    try {
      await (player.platform as dynamic).setProperty('cache-on-disk', 'no');
      await (player.platform as dynamic)
          .setProperty('demuxer-max-back-bytes', '1048576');
      await (player.platform as dynamic).setProperty('vd-lavc-threads', '2');
    } catch (_) {
      // No native property bridge in test/web backends.
    }
    try {
      final headers =
          source.httpHeaders.isEmpty ? null : source.httpHeaders;
      await player.open(
        Media(source.uri, httpHeaders: headers),
        play: false,
      );
      try {
        await (player.platform as dynamic).setProperty(
          'hr-seek',
          preciseSeek ? 'yes' : 'no',
        );
      } catch (_) {}
      if (player.state.duration <= Duration.zero &&
          !durationReady.isCompleted) {
        await durationReady.future.timeout(const Duration(seconds: 2));
      }
    } catch (e) {
      _lastError ??= e.toString();
    } finally {
      await durationSub.cancel();
    }
  }

  @override
  Future<Duration> waitForDuration(Duration timeout) async {
    if (player.state.duration > Duration.zero) return player.state.duration;
    try {
      return await player.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(timeout);
    } on TimeoutException {
      return Duration.zero;
    }
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<Uint8List?> screenshotJpeg({
    bool waitForSeekFlush = false,
    CancelToken? cancelToken,
  }) {
    final retryDelays = waitForSeekFlush
        ? (_openedRemoteSource
            ? _kRemotePostSeekScreenshotRetryDelays
            : _kPostSeekScreenshotRetryDelays)
        : (_openedRemoteSource
            ? <Duration>[
                const Duration(milliseconds: 60),
                ..._kRemotePostSeekScreenshotRetryDelays,
              ]
            : _kDefaultScreenshotRetryDelays);
    return captureJpegWithRetry(
      isPlaying: () => player.state.playing,
      play: player.play,
      pause: player.pause,
      takeScreenshot: () => player.screenshot(format: 'image/jpeg'),
      delays: retryDelays,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<List<PlaybackAudioTrack>> listAudioTracks() async {
    return player.state.tracks.audio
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

  @override
  Future<void> dispose() async {
    _videoController.id.value;
    await _logSub.cancel();
    // Pause and stop libmpv before tearing down VideoController / TextureSW so
    // background software-VO workers finish any in-flight render callback
    // before mpv_render_context_free runs on the platform main thread (#131).
    try {
      await player.pause().timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    try {
      await player.stop().timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 40));
    try {
      await player.dispose();
    } catch (_) {}
  }
}

final class _PooledWorker {
  _PooledWorker(this.backend, this.poolKey);

  final HeadlessMediaWorkerBackend backend;
  final String poolKey;
  Future<void>? _opening;
  String? _openingSourceKey;
  String? _openedSourceKey;
  bool retired = false;

  Future<void> ensureOpened(MediaSourceHandle source, String sourceKey) {
    if (_openedSourceKey == sourceKey) return Future<void>.value();
    if (_openingSourceKey == sourceKey && _opening != null) {
      return _opening!;
    }
    final previousOpening = _opening;
    _openingSourceKey = sourceKey;
    final future = () async {
      if (previousOpening != null) {
        try {
          await previousOpening;
        } catch (_) {}
      }
      await backend.open(source);
      _openedSourceKey = sourceKey;
    }();
    _opening = future;
    future.whenComplete(() {
      if (identical(_opening, future)) {
        _opening = null;
        _openingSourceKey = null;
      }
    });
    return future;
  }
}

/// Isolated headless `media_kit` implementation of [FrameThumbnailPort].
///
/// Always forwards [MediaSourceHandle.httpHeaders] to both thumbnail workers
/// and metadata probes, fixing WebDAV auth header loss.
final class MediaKitFrameThumbnailAdapter implements FrameThumbnailPort {
  MediaKitFrameThumbnailAdapter({
    int workerCount = 3,
    int cacheLimit = 480,
    Duration probeTimeout = const Duration(seconds: 8),
    HeadlessMediaWorkerFactory? workerFactory,
    BlankFrameDetector? blankFrameDetector,
  })  : _workerCount = workerCount.clamp(1, 8).toInt(),
        _cacheLimit = cacheLimit.clamp(16, 2000).toInt(),
        _probeTimeout = probeTimeout,
        _workerFactory = workerFactory ??
            (({required int maxWidth}) =>
                _MediaKitHeadlessWorkerBackend(maxWidth: maxWidth)),
        _blankFrameDetector = blankFrameDetector ?? _defaultBlankFrameDetector;

  final int _workerCount;
  final int _cacheLimit;
  final Duration _probeTimeout;
  final HeadlessMediaWorkerFactory _workerFactory;
  final BlankFrameDetector _blankFrameDetector;

  final List<_PooledWorker> _workers = <_PooledWorker>[];
  final List<_PooledWorker> _idleWorkers = <_PooledWorker>[];
  final List<Completer<_PooledWorker>> _waiters =
      <Completer<_PooledWorker>>[];
  final LinkedHashMap<String, Uint8List> _cache =
      LinkedHashMap<String, Uint8List>();

  String? _activePoolKey;
  bool _disposed = false;
  Future<void> _disposeTail = Future<void>.value();

  /// Pool identity scoped to credential/header digest and texture width.
  ///
  /// Switching media URIs that share identical headers reuses existing headless
  /// `VideoController` workers via `open(newSource)` instead of churning
  /// native software textures on the platform main thread, while any header
  /// digest change still retires the pool for strict credential isolation.
  static String _poolKey(MediaSourceHandle source, int maxWidth) {
    final headersDigest =
        MpvAudioFilterBuilder.canonicalHeadersDigest(source.httpHeaders);
    return '$headersDigest|$maxWidth';
  }

  static String _sourceKey(MediaSourceHandle source, int maxWidth) {
    final headersDigest =
        MpvAudioFilterBuilder.canonicalHeadersDigest(source.httpHeaders);
    return '${source.uri}|$headersDigest|$maxWidth';
  }

  static String _frameKey(FrameThumbnailRequest request) =>
      '${_sourceKey(request.source, request.maxWidth)}@${request.position.inMilliseconds}';

  /// Serializes native worker teardown so multiple `VideoOutputManager.Dispose`
  /// calls never contend concurrently on the iOS/Darwin main thread (#131).
  void _enqueueWorkerDispose(HeadlessMediaWorkerBackend backend) {
    _disposeTail = _disposeTail.then((_) async {
      try {
        await backend.dispose();
      } catch (_) {}
    });
    unawaited(_disposeTail);
  }

  void _retirePoolForNewKey() {
    for (final worker in _idleWorkers) {
      _workers.remove(worker);
      _enqueueWorkerDispose(worker.backend);
    }
    _idleWorkers.clear();
    // Mark in-flight workers retired so they dispose cleanly on release
    // instead of aborting concurrent requests using a different auth header.
    for (final worker in _workers) {
      worker.retired = true;
    }
    for (final waiter in _waiters) {
      if (!waiter.isCompleted) {
        waiter.completeError(StateError('thumbnail pool switched source'));
      }
    }
    _waiters.clear();
    _activePoolKey = null;
  }

  void _disposePool() {
    for (final worker in _workers) {
      worker.retired = true;
      _enqueueWorkerDispose(worker.backend);
    }
    _workers.clear();
    _idleWorkers.clear();
    for (final waiter in _waiters) {
      if (!waiter.isCompleted) {
        waiter.completeError(StateError('thumbnail workers disposed'));
      }
    }
    _waiters.clear();
    _activePoolKey = null;
  }

  Future<_PooledWorker> _acquireWorker(
    MediaSourceHandle source,
    int maxWidth,
  ) async {
    final poolKey = _poolKey(source, maxWidth);
    if (_activePoolKey != poolKey) {
      _retirePoolForNewKey();
      _activePoolKey = poolKey;
      _cache.clear();
    }
    if (_idleWorkers.isNotEmpty) {
      return _idleWorkers.removeLast();
    }
    final activeForKey =
        _workers.where((w) => !w.retired && w.poolKey == poolKey).length;
    if (activeForKey < _workerCount) {
      final worker =
          _PooledWorker(_workerFactory(maxWidth: maxWidth), poolKey);
      _workers.add(worker);
      return worker;
    }
    final waiter = Completer<_PooledWorker>();
    _waiters.add(waiter);
    return waiter.future;
  }

  void _releaseWorker(_PooledWorker worker) {
    if (!_workers.contains(worker)) return;
    if (worker.retired) {
      _workers.remove(worker);
      _enqueueWorkerDispose(worker.backend);
      return;
    }
    if (_waiters.isNotEmpty) {
      final waiter = _waiters.removeAt(0);
      if (!waiter.isCompleted) {
        waiter.complete(worker);
        return;
      }
    }
    _idleWorkers.add(worker);
  }

  static List<int> _candidateOffsetsMs(int durationMs) {
    if (durationMs <= 0) return const <int>[0];
    final maxSeek = (durationMs - 200).clamp(0, durationMs);
    final primary = durationMs >= 6000
        ? 3000
        : (durationMs >= 1000 ? durationMs ~/ 3 : 0);
    final raw = <int>[
      primary,
      (durationMs * 0.10).round(),
      (durationMs * 0.25).round(),
      (durationMs * 0.50).round(),
    ];
    final deduped = <int>[];
    for (final ms in raw) {
      final clamped = ms.clamp(0, maxSeek);
      if (!deduped.contains(clamped)) {
        deduped.add(clamped);
      }
      if (deduped.length >= 4) break;
    }
    return deduped;
  }

  @override
  Future<Result<Uint8List, EchoError>> captureThumbnail(
    FrameThumbnailRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (_disposed) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Frame thumbnail adapter has been disposed',
        ),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '缩略图抽帧已取消'),
      );
    }
    if (request.maxWidth <= 0) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'maxWidth must be positive',
        ),
      );
    }

    final key = _frameKey(request);
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return Ok<Uint8List, EchoError>(Uint8List.fromList(cached));
    }

    _PooledWorker? worker;
    try {
      worker = await _acquireWorker(request.source, request.maxWidth);
      if (cancelToken?.isCancelled ?? false) {
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '缩略图抽帧已取消'),
        );
      }
      final sourceKey = _sourceKey(request.source, request.maxWidth);
      await worker.ensureOpened(request.source, sourceKey);
      if (cancelToken?.isCancelled ?? false) {
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '缩略图抽帧已取消'),
        );
      }
      await worker.backend.seek(request.position);
      final bytes = await worker.backend.screenshotJpeg(
        waitForSeekFlush: request.position > Duration.zero,
        cancelToken: cancelToken,
      );
      if (cancelToken?.isCancelled ?? false) {
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '缩略图抽帧已取消'),
        );
      }
      if (!_isJpegHeaderValid(bytes)) {
        final detail = worker.backend.lastError;
        return Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: detail == null
                ? 'Empty thumbnail frame'
                : 'Empty thumbnail frame: $detail',
          ),
        );
      }
      final valid = Uint8List.fromList(bytes!);
      _cache[key] = valid;
      while (_cache.length > _cacheLimit) {
        _cache.remove(_cache.keys.first);
      }
      return Ok<Uint8List, EchoError>(Uint8List.fromList(valid));
    } catch (e) {
      return Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Frame thumbnail extraction failed',
          cause: e,
        ),
      );
    } finally {
      if (worker != null) _releaseWorker(worker);
    }
  }

  @override
  Future<Result<MediaProbeResult, EchoError>> probeMedia(
    MediaSourceHandle source, {
    required String mediaType,
    int maxThumbnailWidth = 720,
    bool captureFrame = true,
    CancelToken? cancelToken,
  }) async {
    if (_disposed) {
      return const Err<MediaProbeResult, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Frame thumbnail adapter has been disposed',
        ),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<MediaProbeResult, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '媒体探测已取消'),
      );
    }

    final isRemote = _isHttpUri(source.uri);
    final shouldCaptureFrame = mediaType == 'video' && captureFrame;
    final worker = _workerFactory(maxWidth: maxThumbnailWidth.clamp(160, 1280));
    try {
      // Keep precise hr-seek for local video cover extraction, but use fast
      // keyframe seeking on remote SMB/HTTP streams and duration-only probes.
      await worker.open(
        source,
        preciseSeek: shouldCaptureFrame && !isRemote,
      );
      if (cancelToken?.isCancelled ?? false) {
        return const Err<MediaProbeResult, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '媒体探测已取消'),
        );
      }
      final effectiveTimeout = isRemote && _probeTimeout < const Duration(seconds: 12)
          ? const Duration(seconds: 12)
          : _probeTimeout;
      final duration = await worker.waitForDuration(effectiveTimeout);
      if (duration <= Duration.zero) {
        final detail = worker.lastError;
        return Err<MediaProbeResult, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: detail == null
                ? 'Media duration is unavailable'
                : 'Media duration is unavailable: $detail',
          ),
        );
      }
      final durationMs = duration.inMilliseconds.clamp(0, 0x7fffffff).toInt();
      Uint8List? selectedFrame;
      String? failureReason;
      if (shouldCaptureFrame) {
        Uint8List? fallbackValidFrame;
        final candidates = _candidateOffsetsMs(durationMs);
        for (var i = 0; i < candidates.length; i++) {
          final offsetMs = candidates[i];
          if (cancelToken?.isCancelled ?? false) {
            return const Err<MediaProbeResult, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: '媒体探测已取消'),
            );
          }
          if (offsetMs > 0) {
            await worker.seek(Duration(milliseconds: offsetMs));
          }
          final bytes = await worker.screenshotJpeg(
            waitForSeekFlush: offsetMs > 0 || i > 0,
            cancelToken: cancelToken,
          );
          if (!_isJpegHeaderValid(bytes)) continue;
          final copy = Uint8List.fromList(bytes!);
          fallbackValidFrame ??= copy;
          final isBlank = await _blankFrameDetector(copy);
          if (!isBlank) {
            selectedFrame = copy;
            break;
          }
        }
        selectedFrame ??= fallbackValidFrame;
        if (selectedFrame == null) {
          final detail = worker.lastError;
          failureReason = detail == null
              ? 'empty_frame_after_retries'
              : 'empty_frame_after_retries: $detail';
        }
      }
      if (cancelToken?.isCancelled ?? false) {
        return const Err<MediaProbeResult, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '媒体探测已取消'),
        );
      }
      final tracks = await worker.listAudioTracks();
      return Ok<MediaProbeResult, EchoError>(
        MediaProbeResult(
          durationMs: durationMs,
          firstFrameJpeg: selectedFrame,
          audioTracks: tracks,
          thumbnailFailureReason: failureReason,
        ),
      );
    } catch (e) {
      return Err<MediaProbeResult, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Media metadata could not be read',
          cause: e,
        ),
      );
    } finally {
      await worker.dispose();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      await _disposeTail;
      return;
    }
    _disposed = true;
    _disposePool();
    _cache.clear();
    await _disposeTail;
  }
}

/// Bridges [FrameThumbnailPort] to the legacy [MediaMetadataProbe] contract
/// used by `feature_import` and library metadata backfilling.
final class FrameThumbnailMetadataProbe implements MediaMetadataProbe {
  const FrameThumbnailMetadataProbe({
    required this.thumbnailPort,
    this.maxThumbnailWidth = 720,
  });

  final FrameThumbnailPort thumbnailPort;
  final int maxThumbnailWidth;

  @override
  Future<Result<MediaMetadata, EchoError>> probe(
    String sourceUri, {
    required String mediaType,
    Map<String, String> httpHeaders = const <String, String>{},
    bool captureFrame = true,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<MediaMetadata, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '元数据探测已取消'),
      );
    }
    if (MediaSourceHandle.isManagedLocalReference(sourceUri)) {
      return const Err<MediaMetadata, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '受管本地引用需先解析为实际文件路径后再探测元数据',
        ),
      );
    }
    final handleRes = MediaSourceHandle.create(
      uri: sourceUri,
      scheme: MpvAudioFilterBuilder.inferScheme(sourceUri),
      httpHeaders: httpHeaders,
    );
    if (handleRes.isErr) {
      return Err<MediaMetadata, EchoError>(handleRes.errorOrNull!);
    }
    final probeRes = await thumbnailPort.probeMedia(
      handleRes.valueOrNull!,
      mediaType: mediaType,
      maxThumbnailWidth: maxThumbnailWidth,
      captureFrame: captureFrame,
      cancelToken: cancelToken,
    );
    return probeRes.fold(
      onOk: (result) => Ok<MediaMetadata, EchoError>(
        MediaMetadata(
          durationMs: result.durationMs,
          firstFrameJpeg: result.firstFrameJpeg,
          thumbnailFailureReason: result.thumbnailFailureReason,
        ),
      ),
      onErr: (err) => Err<MediaMetadata, EchoError>(err),
    );
  }
}
