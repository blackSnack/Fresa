import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';

import 'mpv_audio_filter_builder.dart';

/// Raw result captured from an external `ffmpeg` / `ffprobe` invocation.
final class ExternalProcessOutput {
  const ExternalProcessOutput({
    required this.exitCode,
    required this.stdoutBytes,
    required this.stderrText,
  });

  final int exitCode;
  final Uint8List stdoutBytes;
  final String stderrText;
}

/// Telemetry record emitted for each real `ffmpeg`/`ffprobe` invocation.
final class FfmpegThumbnailTelemetryEvent {
  const FfmpegThumbnailTelemetryEvent({
    required this.operation,
    required this.positionMs,
    required this.maxWidth,
    required this.elapsedMs,
    required this.exitCode,
    required this.outputBytes,
    required this.cacheHit,
    this.error,
  });

  final String operation;
  final int positionMs;
  final int maxWidth;
  final int elapsedMs;
  final int exitCode;
  final int outputBytes;
  final bool cacheHit;
  final String? error;

  Map<String, Object?> toJson() => <String, Object?>{
        'operation': operation,
        'positionMs': positionMs,
        'maxWidth': maxWidth,
        'elapsedMs': elapsedMs,
        'exitCode': exitCode,
        'outputBytes': outputBytes,
        'cacheHit': cacheHit,
        if (error != null) 'error': error,
      };
}

typedef ExternalProcessRunner = Future<ExternalProcessOutput> Function(
  String executable,
  List<String> arguments, {
  CancelToken? cancelToken,
});

/// Independent OS-subprocess `ffmpeg` / `ffprobe` implementation of
/// [FrameThumbnailPort] replacing the default headless `libmpv` worker pool.
///
/// Forwards [MediaSourceHandle.httpHeaders] via `-headers` for HTTP(S) URIs,
/// supports cooperative [CancelToken] termination, and caches encoded JPEG
/// bytes in a bounded LRU map keyed by source URI, headers digest, width, and
/// timestamp. Zero `media_kit` or `libmpv` imports.
final class FfmpegFrameThumbnailAdapter implements FrameThumbnailPort {
  FfmpegFrameThumbnailAdapter({
    this.ffmpegExecutable = 'ffmpeg',
    this.ffprobeExecutable = 'ffprobe',
    int cacheLimit = 480,
    int maxConcurrency = 3,
    ExternalProcessRunner? processRunner,
    this.onTelemetry,
  })  : _cacheLimit = cacheLimit.clamp(16, 2000).toInt(),
        _maxConcurrency = maxConcurrency.clamp(1, 8).toInt(),
        _processRunner = processRunner ?? _defaultRunProcess;

  final String ffmpegExecutable;
  final String ffprobeExecutable;
  final int _cacheLimit;
  final int _maxConcurrency;
  final ExternalProcessRunner _processRunner;
  final void Function(FfmpegThumbnailTelemetryEvent event)? onTelemetry;

  final LinkedHashMap<String, Uint8List> _cache =
      LinkedHashMap<String, Uint8List>();
  final List<Completer<void>> _waiters = <Completer<void>>[];
  final List<FfmpegThumbnailTelemetryEvent> _telemetry =
      <FfmpegThumbnailTelemetryEvent>[];

  int _activeCount = 0;
  String? _activePoolKey;
  bool _disposed = false;

  /// Read-only snapshot of recorded telemetry events.
  List<FfmpegThumbnailTelemetryEvent> get telemetry =>
      List<FfmpegThumbnailTelemetryEvent>.unmodifiable(_telemetry);

  int get captureProcessCount => _telemetry
      .where((e) => e.operation == 'captureThumbnail' && !e.cacheHit)
      .length;

  int get cacheHitCount => _telemetry.where((e) => e.cacheHit).length;

  int get probeProcessCount =>
      _telemetry.where((e) => e.operation == 'probeMedia').length;

  static Future<ExternalProcessOutput> _defaultRunProcess(
    String executable,
    List<String> arguments, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return ExternalProcessOutput(
        exitCode: -1,
        stdoutBytes: Uint8List(0),
        stderrText: 'cancelled before spawn',
      );
    }
    final process = await Process.start(executable, arguments);
    var killedByCancel = false;
    void onCancel() {
      killedByCancel = true;
      process.kill(ProcessSignal.sigkill);
    }

    cancelToken?.addListener(onCancel);
    try {
      final stdoutBuilder = BytesBuilder(copy: false);
      final stderrChunks = <int>[];
      final stdoutDone = process.stdout.forEach(stdoutBuilder.add);
      final stderrDone = process.stderr.forEach(stderrChunks.addAll);
      final exitCode = await process.exitCode;
      await Future.wait(<Future<void>>[stdoutDone, stderrDone]);
      return ExternalProcessOutput(
        exitCode: killedByCancel ? -1 : exitCode,
        stdoutBytes: stdoutBuilder.takeBytes(),
        stderrText: utf8.decode(stderrChunks, allowMalformed: true).trim(),
      );
    } finally {
      cancelToken?.removeListener(onCancel);
    }
  }

  static String _sourceKey(MediaSourceHandle source, int maxWidth) {
    final headersDigest =
        MpvAudioFilterBuilder.canonicalHeadersDigest(source.httpHeaders);
    return '${source.uri}|$headersDigest|$maxWidth';
  }

  static String _frameKey(FrameThumbnailRequest request) =>
      '${_sourceKey(request.source, request.maxWidth)}@${request.position.inMilliseconds}';

  static String _resolveInputArg(MediaSourceHandle source) {
    final raw = source.uri.trim();
    if (raw.startsWith('file://')) {
      return Uri.parse(raw).toFilePath();
    }
    return raw;
  }

  static bool _isHttpSource(MediaSourceHandle source) {
    final lower = source.uri.trim().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  static String? _formatHttpHeaders(Map<String, String> headers) {
    if (headers.isEmpty) return null;
    final entries = headers.entries
        .map((e) => '${e.key}: ${e.value}')
        .join('\r\n');
    return '$entries\r\n';
  }

  static bool _isValidJpeg(Uint8List bytes) =>
      bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8;

  static String _formatSeconds(Duration duration) {
    final safeMs = duration.inMilliseconds < 0 ? 0 : duration.inMilliseconds;
    return (safeMs / 1000.0).toStringAsFixed(3);
  }

  /// Builds CLI arguments for extracting a single JPEG frame at [position].
  static List<String> buildCaptureArgs({
    required MediaSourceHandle source,
    required Duration position,
    required int maxWidth,
  }) {
    final args = <String>[
      '-hide_banner',
      '-loglevel',
      'error',
      '-nostdin',
    ];
    if (_isHttpSource(source)) {
      final headerBlock = _formatHttpHeaders(source.httpHeaders);
      if (headerBlock != null) {
        args.addAll(<String>['-headers', headerBlock]);
      }
    }
    args.addAll(<String>[
      '-ss',
      _formatSeconds(position),
      '-i',
      _resolveInputArg(source),
      '-frames:v',
      '1',
      '-vf',
      'scale=$maxWidth:-2',
      '-f',
      'image2',
      '-c:v',
      'mjpeg',
      '-q:v',
      '4',
      'pipe:1',
    ]);
    return args;
  }

  /// Builds CLI arguments for probing container duration and audio tracks.
  static List<String> buildProbeArgs({required MediaSourceHandle source}) {
    final args = <String>[
      '-v',
      'error',
      '-print_format',
      'json',
      '-show_format',
      '-show_streams',
    ];
    if (_isHttpSource(source)) {
      final headerBlock = _formatHttpHeaders(source.httpHeaders);
      if (headerBlock != null) {
        args.addAll(<String>['-headers', headerBlock]);
      }
    }
    args.add(_resolveInputArg(source));
    return args;
  }

  void _record(FfmpegThumbnailTelemetryEvent event) {
    _telemetry.add(event);
    onTelemetry?.call(event);
  }

  Future<void> _acquireSlot() async {
    if (_activeCount < _maxConcurrency) {
      _activeCount++;
      return;
    }
    final completer = Completer<void>();
    _waiters.add(completer);
    await completer.future;
  }

  void _releaseSlot() {
    if (_waiters.isNotEmpty) {
      final next = _waiters.removeAt(0);
      if (!next.isCompleted) {
        next.complete();
        return;
      }
    }
    if (_activeCount > 0) {
      _activeCount--;
    }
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
          message: 'FFmpeg frame thumbnail adapter has been disposed',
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

    final poolKey = _sourceKey(request.source, request.maxWidth);
    if (_activePoolKey != poolKey) {
      _activePoolKey = poolKey;
      _cache.clear();
    }

    final key = _frameKey(request);
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      _record(
        FfmpegThumbnailTelemetryEvent(
          operation: 'captureThumbnail',
          positionMs: request.position.inMilliseconds,
          maxWidth: request.maxWidth,
          elapsedMs: 0,
          exitCode: 0,
          outputBytes: cached.length,
          cacheHit: true,
        ),
      );
      return Ok<Uint8List, EchoError>(Uint8List.fromList(cached));
    }

    final watch = Stopwatch()..start();
    await _acquireSlot();
    try {
      if (_disposed) {
        return const Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'FFmpeg frame thumbnail adapter has been disposed',
          ),
        );
      }
      if (cancelToken?.isCancelled ?? false) {
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '缩略图抽帧已取消'),
        );
      }

      final args = buildCaptureArgs(
        source: request.source,
        position: request.position,
        maxWidth: request.maxWidth,
      );
      final output = await _processRunner(
        ffmpegExecutable,
        args,
        cancelToken: cancelToken,
      );
      watch.stop();

      if (cancelToken?.isCancelled ?? false) {
        _record(
          FfmpegThumbnailTelemetryEvent(
            operation: 'captureThumbnail',
            positionMs: request.position.inMilliseconds,
            maxWidth: request.maxWidth,
            elapsedMs: watch.elapsedMilliseconds,
            exitCode: output.exitCode,
            outputBytes: output.stdoutBytes.length,
            cacheHit: false,
            error: 'cancelled',
          ),
        );
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '缩略图抽帧已取消'),
        );
      }
      if (output.exitCode != 0) {
        _record(
          FfmpegThumbnailTelemetryEvent(
            operation: 'captureThumbnail',
            positionMs: request.position.inMilliseconds,
            maxWidth: request.maxWidth,
            elapsedMs: watch.elapsedMilliseconds,
            exitCode: output.exitCode,
            outputBytes: output.stdoutBytes.length,
            cacheHit: false,
            error: output.stderrText,
          ),
        );
        return Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message:
                'ffmpeg exited with code ${output.exitCode}: ${output.stderrText}',
          ),
        );
      }
      if (!_isValidJpeg(output.stdoutBytes)) {
        _record(
          FfmpegThumbnailTelemetryEvent(
            operation: 'captureThumbnail',
            positionMs: request.position.inMilliseconds,
            maxWidth: request.maxWidth,
            elapsedMs: watch.elapsedMilliseconds,
            exitCode: output.exitCode,
            outputBytes: output.stdoutBytes.length,
            cacheHit: false,
            error: 'invalid_jpeg',
          ),
        );
        return const Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'ffmpeg returned empty or invalid JPEG bytes',
          ),
        );
      }

      _cache[key] = output.stdoutBytes;
      while (_cache.length > _cacheLimit) {
        _cache.remove(_cache.keys.first);
      }
      _record(
        FfmpegThumbnailTelemetryEvent(
          operation: 'captureThumbnail',
          positionMs: request.position.inMilliseconds,
          maxWidth: request.maxWidth,
          elapsedMs: watch.elapsedMilliseconds,
          exitCode: output.exitCode,
          outputBytes: output.stdoutBytes.length,
          cacheHit: false,
        ),
      );
      return Ok<Uint8List, EchoError>(Uint8List.fromList(output.stdoutBytes));
    } catch (e) {
      watch.stop();
      _record(
        FfmpegThumbnailTelemetryEvent(
          operation: 'captureThumbnail',
          positionMs: request.position.inMilliseconds,
          maxWidth: request.maxWidth,
          elapsedMs: watch.elapsedMilliseconds,
          exitCode: -1,
          outputBytes: 0,
          cacheHit: false,
          error: e.toString(),
        ),
      );
      return Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'FFmpeg frame thumbnail extraction failed',
          cause: e,
        ),
      );
    } finally {
      _releaseSlot();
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
          message: 'FFmpeg frame thumbnail adapter has been disposed',
        ),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<MediaProbeResult, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '媒体探测已取消'),
      );
    }

    final watch = Stopwatch()..start();
    try {
      final args = buildProbeArgs(source: source);
      final output = await _processRunner(
        ffprobeExecutable,
        args,
        cancelToken: cancelToken,
      );
      watch.stop();
      if (cancelToken?.isCancelled ?? false) {
        return const Err<MediaProbeResult, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '媒体探测已取消'),
        );
      }
      if (output.exitCode != 0) {
        _record(
          FfmpegThumbnailTelemetryEvent(
            operation: 'probeMedia',
            positionMs: 0,
            maxWidth: maxThumbnailWidth,
            elapsedMs: watch.elapsedMilliseconds,
            exitCode: output.exitCode,
            outputBytes: output.stdoutBytes.length,
            cacheHit: false,
            error: output.stderrText,
          ),
        );
        return Err<MediaProbeResult, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message:
                'ffprobe exited with code ${output.exitCode}: ${output.stderrText}',
          ),
        );
      }

      final jsonText = utf8.decode(output.stdoutBytes, allowMalformed: true);
      final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
      final format = decoded['format'] as Map<String, dynamic>?;
      final rawDuration = format?['duration']?.toString();
      final durationSec =
          rawDuration == null ? 0.0 : (double.tryParse(rawDuration) ?? 0.0);
      final durationMs = (durationSec * 1000).round().clamp(0, 0x7fffffff);
      if (durationMs <= 0) {
        return const Err<MediaProbeResult, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'Media duration is unavailable from ffprobe',
          ),
        );
      }

      final rawStreams =
          (decoded['streams'] as List<dynamic>? ?? const <dynamic>[]);
      final audioTracks = <PlaybackAudioTrack>[];
      var audioIdx = 0;
      for (final item in rawStreams) {
        if (item is! Map<String, dynamic>) continue;
        if (item['codec_type'] != 'audio') continue;
        audioIdx++;
        final tags = item['tags'] as Map<String, dynamic>?;
        final lang = tags?['language']?.toString();
        final title = tags?['title']?.toString() ??
            lang ??
            'Track ${item['index'] ?? audioIdx}';
        audioTracks.add(
          PlaybackAudioTrack(
            id: '$audioIdx',
            title: title,
            languageCode: lang,
          ),
        );
      }

      Uint8List? firstFrame;
      if (mediaType == 'video') {
        final seekOffsetMs = durationMs >= 6000
            ? 3000
            : (durationMs >= 1000 ? durationMs ~/ 3 : 0);
        final thumbRes = await captureThumbnail(
          FrameThumbnailRequest(
            source: source,
            position: Duration(milliseconds: seekOffsetMs),
            maxWidth: maxThumbnailWidth.clamp(160, 1280).toInt(),
          ),
          cancelToken: cancelToken,
        );
        if (thumbRes.isOk) {
          firstFrame = thumbRes.valueOrNull;
        }
      }

      _record(
        FfmpegThumbnailTelemetryEvent(
          operation: 'probeMedia',
          positionMs: 0,
          maxWidth: maxThumbnailWidth,
          elapsedMs: watch.elapsedMilliseconds,
          exitCode: 0,
          outputBytes: output.stdoutBytes.length,
          cacheHit: false,
        ),
      );

      return Ok<MediaProbeResult, EchoError>(
        MediaProbeResult(
          durationMs: durationMs,
          firstFrameJpeg: firstFrame,
          audioTracks: audioTracks,
        ),
      );
    } catch (e) {
      watch.stop();
      return Err<MediaProbeResult, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Media metadata could not be read via ffprobe',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _cache.clear();
    for (final waiter in _waiters) {
      if (!waiter.isCompleted) {
        waiter.complete();
      }
    }
    _waiters.clear();
  }
}
