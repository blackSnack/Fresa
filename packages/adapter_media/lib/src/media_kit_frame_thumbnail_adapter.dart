import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'mpv_audio_filter_builder.dart';

/// Internal seam over an isolated headless player used by
/// [MediaKitFrameThumbnailAdapter] so pool caching and `httpHeaders`
/// propagation can be unit-tested without spinning up native libmpv windows.
abstract interface class HeadlessMediaWorkerBackend {
  Future<void> open(MediaSourceHandle source);
  Future<Duration> waitForDuration(Duration timeout);
  Future<void> seek(Duration position);
  Future<Uint8List?> screenshotJpeg();
  Future<List<PlaybackAudioTrack>> listAudioTracks();
  Future<void> dispose();
}

typedef HeadlessMediaWorkerFactory = HeadlessMediaWorkerBackend Function({
  required int maxWidth,
});

/// Real `media_kit` headless worker preserving `MediaSourceHandle.httpHeaders`.
final class _MediaKitHeadlessWorkerBackend
    implements HeadlessMediaWorkerBackend {
  _MediaKitHeadlessWorkerBackend({required int maxWidth})
      : player = Player(
          configuration: const PlayerConfiguration(
            title: 'Fresa Timeline Thumbnails',
            muted: true,
            libass: false,
          ),
        ) {
    final safeWidth = maxWidth.clamp(64, 1280).toInt();
    VideoController(
      player,
      configuration: VideoControllerConfiguration(
        width: safeWidth,
        height: (safeWidth * 9 / 16).round(),
        enableHardwareAcceleration: false,
      ),
    );
  }

  final Player player;

  @override
  Future<void> open(MediaSourceHandle source) async {
    final durationReady = Completer<void>();
    final durationSub = player.stream.duration.listen((duration) {
      if (duration > Duration.zero && !durationReady.isCompleted) {
        durationReady.complete();
      }
    });
    try {
      await (player.platform as dynamic).setProperty('cache-on-disk', 'no');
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
        await (player.platform as dynamic).setProperty('hr-seek', 'no');
      } catch (_) {}
      if (player.state.duration <= Duration.zero &&
          !durationReady.isCompleted) {
        await durationReady.future.timeout(const Duration(seconds: 2));
      }
    } catch (_) {
      // Containers missing duration metadata can still seek and capture frames.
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
  Future<Uint8List?> screenshotJpeg() async {
    final wasPlaying = player.state.playing;
    if (!wasPlaying) await player.play();
    try {
      await Future<void>.delayed(const Duration(milliseconds: 24));
      final bytes = await player.screenshot(format: 'image/jpeg');
      if (bytes == null || bytes.isEmpty) return null;
      return bytes;
    } finally {
      if (!wasPlaying && player.state.playing) {
        try {
          await player.pause();
        } catch (_) {}
      }
    }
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
  bool _opened = false;
  bool retired = false;

  Future<void> ensureOpened(MediaSourceHandle source) {
    if (_opened) return Future<void>.value();
    final existing = _opening;
    if (existing != null) return existing;
    final future = () async {
      await backend.open(source);
      _opened = true;
    }();
    _opening = future;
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
  })  : _workerCount = workerCount.clamp(1, 8).toInt(),
        _cacheLimit = cacheLimit.clamp(16, 2000).toInt(),
        _probeTimeout = probeTimeout,
        _workerFactory = workerFactory ??
            (({required int maxWidth}) =>
                _MediaKitHeadlessWorkerBackend(maxWidth: maxWidth));

  final int _workerCount;
  final int _cacheLimit;
  final Duration _probeTimeout;
  final HeadlessMediaWorkerFactory _workerFactory;

  final List<_PooledWorker> _workers = <_PooledWorker>[];
  final List<_PooledWorker> _idleWorkers = <_PooledWorker>[];
  final List<Completer<_PooledWorker>> _waiters =
      <Completer<_PooledWorker>>[];
  final LinkedHashMap<String, Uint8List> _cache =
      LinkedHashMap<String, Uint8List>();

  String? _activePoolKey;
  bool _disposed = false;

  static String _sourceKey(MediaSourceHandle source, int maxWidth) {
    final headersDigest =
        MpvAudioFilterBuilder.canonicalHeadersDigest(source.httpHeaders);
    return '${source.uri}|$headersDigest|$maxWidth';
  }

  static String _frameKey(FrameThumbnailRequest request) =>
      '${_sourceKey(request.source, request.maxWidth)}@${request.position.inMilliseconds}';

  void _retirePoolForNewKey() {
    for (final worker in _idleWorkers) {
      _workers.remove(worker);
      unawaited(worker.backend.dispose());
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
      unawaited(worker.backend.dispose());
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
    final poolKey = _sourceKey(source, maxWidth);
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
      unawaited(worker.backend.dispose());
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

  static bool _isValidJpeg(Uint8List? bytes) {
    return bytes != null &&
        bytes.length >= 4 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8;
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
      await worker.ensureOpened(request.source);
      if (cancelToken?.isCancelled ?? false) {
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '缩略图抽帧已取消'),
        );
      }
      await worker.backend.seek(request.position);
      final bytes = await worker.backend.screenshotJpeg();
      if (bytes == null || bytes.isEmpty) {
        return const Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'Empty thumbnail frame',
          ),
        );
      }
      _cache[key] = bytes;
      while (_cache.length > _cacheLimit) {
        _cache.remove(_cache.keys.first);
      }
      return Ok<Uint8List, EchoError>(Uint8List.fromList(bytes));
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

    final worker = _workerFactory(maxWidth: maxThumbnailWidth.clamp(160, 1280));
    try {
      await worker.open(source);
      if (cancelToken?.isCancelled ?? false) {
        return const Err<MediaProbeResult, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '媒体探测已取消'),
        );
      }
      final duration = await worker.waitForDuration(_probeTimeout);
      if (duration <= Duration.zero) {
        return const Err<MediaProbeResult, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'Media duration is unavailable',
          ),
        );
      }
      final durationMs = duration.inMilliseconds.clamp(0, 0x7fffffff).toInt();
      Uint8List? firstFrame;
      if (mediaType == 'video') {
        final seekOffsetMs = durationMs >= 6000
            ? 3000
            : (durationMs >= 1000 ? durationMs ~/ 3 : 0);
        if (seekOffsetMs > 0) {
          await worker.seek(Duration(milliseconds: seekOffsetMs));
        }
        final bytes = await worker.screenshotJpeg();
        if (_isValidJpeg(bytes)) {
          firstFrame = Uint8List.fromList(bytes!);
        }
      }
      final tracks = await worker.listAudioTracks();
      return Ok<MediaProbeResult, EchoError>(
        MediaProbeResult(
          durationMs: durationMs,
          firstFrameJpeg: firstFrame,
          audioTracks: tracks,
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
    _disposed = true;
    _disposePool();
    _cache.clear();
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
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<MediaMetadata, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '元数据探测已取消'),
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
    );
    return probeRes.fold(
      onOk: (result) => Ok<MediaMetadata, EchoError>(
        MediaMetadata(
          durationMs: result.durationMs,
          firstFrameJpeg: result.firstFrameJpeg,
        ),
      ),
      onErr: (err) => Err<MediaMetadata, EchoError>(err),
    );
  }
}
