import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:adapter_media/adapter_media.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'silero_vad_runner.dart';

typedef AssetBytesLoader = Future<Uint8List> Function(String assetPath);

/// Native `MethodChannel('app.echospeak/media_extractor')` audio clipper
/// delegating directly to [PlatformAudioExtractionAdapter] (`adapter_media`)
/// while adapting [SecurityBookmarkService] access handles.
final class PlatformAudioExtractor implements AudioExtractor {
  PlatformAudioExtractor({
    MethodChannel? channel,
    Directory? tempDirectory,
    AssetBytesLoader? assetBytesLoader,
    SecurityBookmarkService? bookmarkService,
    LoopbackUriRefresher? loopbackUriRefresher,
    bool? isSupportedPlatformOverride,
  }) : _delegate = PlatformAudioExtractionAdapter(
          channel: channel,
          tempDirectory: tempDirectory,
          assetBytesLoader: assetBytesLoader,
          bookmarkResolver: bookmarkService == null
              ? null
              : (bookmarkUri) async {
                  final accessRes =
                      await bookmarkService.acquireAccess(bookmarkUri);
                  if (accessRes.isErr) {
                    return Err<BookmarkAccessHandleTuple, EchoError>(
                      accessRes.errorOrNull!,
                    );
                  }
                  final handle = accessRes.valueOrNull!;
                  return Ok<BookmarkAccessHandleTuple, EchoError>((
                    resolvedPath: handle.resolvedPath,
                    release: handle.release,
                  ));
                },
          loopbackUriRefresher: loopbackUriRefresher,
          supportsNative: isSupportedPlatformOverride ??
              (Platform.isWindows || Platform.isIOS),
        );

  final PlatformAudioExtractionAdapter _delegate;

  /// Underlying `engine_playback` port implementation.
  AudioExtractionPort get port => _delegate;

  @override
  Future<Result<ExtractedClipMedia, EchoError>> extractClip({
    required String sourceUri,
    required int startMs,
    required int endMs,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    bool preventClipping = true,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) {
    return AudioExtractionPortAdapter(_delegate).extractClip(
      sourceUri: sourceUri,
      startMs: startMs,
      endMs: endMs,
      httpHeaders: httpHeaders,
      audioTrackId: audioTrackId,
      delayMs: delayMs,
      gainDb: gainDb,
      preventClipping: preventClipping,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }
}

/// Injectable offline Silero VAD runner signature for [PlatformAudioEnvelopeExtractor].
typedef SileroVadPcmRunner = Future<AudioSpeechEnvelope> Function({
  required String pcmPath,
  required int frameMs,
  CancelToken? cancelToken,
});

/// Injectable Silero VAD ONNX model file loader for [PlatformAudioEnvelopeExtractor].
typedef SileroVadModelFileLoader = Future<File> Function({
  required Directory modelCacheDir,
});

/// Injectable desktop `ffmpeg` PCM16 fallback signature for [PlatformAudioEnvelopeExtractor].
typedef FfmpegPcm16Fallback = Future<bool> Function(
  String sourcePath, {
  required String outputPath,
  int startMs,
  required int maxDurationMs,
  CancelToken? cancelToken,
});

typedef _PipelinedVadOutcome = ({
  AudioSpeechWindow? window,
  Object? error,
  StackTrace? stackTrace,
});

/// Optional callback that refreshes or rebinds a loopback SMB proxy URI
/// (`http://127.0.0.1:<port>/...`) before native extraction starts.
///
/// Returns:
/// - The refreshed live URI string when [uri] is a registered proxy entry (or
///   the original [uri] unchanged when it is not managed by the loopback proxy).
/// - `null` when [uri] belonged to a loopback proxy entry that is no longer
///   registered or whose proxy has been disposed.
typedef LoopbackUriRefresher = Future<String?> Function(
  String uri, {
  bool forceRebind,
});

/// Platform speech-activity extractor for automatic `audio <-> subtitle` sync.
///
/// Pipeline:
/// 1. Full-format 16 kHz mono s16le PCM decode via native `extractPcm16ToFile`
///    (Windows `libmpv-2.dll` with local MF fallback; iOS `Mpv.framework`
///    `libmpv` with local `AVAssetReader` fallback), with optional desktop
///    `ffmpeg` fallback.
/// 2. Offline bundled **Silero VAD** (`sherpa_onnx` + `silero_vad.onnx`) run
///    in a background `Isolate` with disk caching keyed by
///    `(algoVersion, path, size, mtime, frameMs, audioTrackId, delayMs, gainDb)`.
/// 3. Zero energy-envelope fallback: PCM decode failures, Silero VAD load or
///    inference errors, and empty speech detections always return explicit [Err].
final class PlatformAudioEnvelopeExtractor
    implements MediaAudioEnvelopeExtractor {
  PlatformAudioEnvelopeExtractor({
    MethodChannel? channel,
    SecurityBookmarkService? bookmarkService,
    Directory? cacheDirectory,
    SileroVadPcmRunner? vadRunner,
    SileroVadModelFileLoader? vadModelLoader,
    FfmpegPcm16Fallback? ffmpegFallback,
    LoopbackUriRefresher? loopbackUriRefresher,
    this.onDiagnostic,
    this.vadNumThreadsOverride,
    @visibleForTesting this.sparseMaxConcurrencyOverride,
    Duration nativeCallTimeout = const Duration(minutes: 15),
    Duration cancelGraceTimeout = const Duration(seconds: 3),
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/media_extractor'),
        _bookmarkService = bookmarkService,
        _cacheDirectory = cacheDirectory,
        _vadRunner = vadRunner,
        _vadModelLoader = vadModelLoader ?? ensureSileroVadModelFile,
        _ffmpegFallback = ffmpegFallback,
        _loopbackUriRefresher = loopbackUriRefresher,
        _nativeCallTimeout = nativeCallTimeout,
        _cancelGraceTimeout = cancelGraceTimeout;

  /// Explicit algorithm compatibility version embedded in both the disk cache
  /// filename hash and JSON payload so stale spans produced by pre-#278
  /// unversioned caches or pre-#263 zero-PTS-assumed caches naturally miss.
  static const String kCacheAlgoVersion = 'vad512_pts1';
  static const String kSparseCacheAlgoVersion = 'vad512_sparse_v2';

  final MethodChannel _channel;
  final SecurityBookmarkService? _bookmarkService;
  final Directory? _cacheDirectory;
  final SileroVadPcmRunner? _vadRunner;
  final SileroVadModelFileLoader _vadModelLoader;
  final FfmpegPcm16Fallback? _ffmpegFallback;
  final LoopbackUriRefresher? _loopbackUriRefresher;
  final void Function(String event)? onDiagnostic;
  final int? vadNumThreadsOverride;
  final int? sparseMaxConcurrencyOverride;
  final Duration _nativeCallTimeout;
  final Duration _cancelGraceTimeout;
  static int _seq = 0;

  /// Bounded in-memory session cache for remote (SMB loopback / HTTP / WebDAV)
  /// speech envelopes so aligning primary then secondary tracks (or re-aligning
  /// after switching online subtitles) reuses the verified Silero VAD spans
  /// without re-downloading multi-gigabyte media over SMB.
  static const int _maxRemoteCacheEntries = 4;
  final LinkedHashMap<String, AudioSpeechEnvelope> _remoteEnvelopeCache =
      LinkedHashMap<String, AudioSpeechEnvelope>();

  static String _sparseWindowSignature(List<AudioProbeWindow> windows) =>
      windows.map((w) => '${w.targetStartMs}:${w.durationMs}').join(',');

  static String _remoteCacheKeyFor({
    required String uri,
    required int frameMs,
    required int maxDurationMs,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    String algoVersion = kCacheAlgoVersion,
    String windowSig = '',
  }) {
    final parsed = Uri.tryParse(uri);
    final String stableIdentity;
    if (parsed != null &&
        parsed.scheme == 'http' &&
        parsed.host == '127.0.0.1' &&
        parsed.pathSegments.length >= 2) {
      // Strip ephemeral loopback port & rotated token while keeping the
      // monotonically assigned proxy entry ID + file name.
      stableIdentity = 'loopback/${parsed.pathSegments.skip(1).join('/')}';
    } else {
      stableIdentity = uri;
    }
    final headersDigest = (httpHeaders == null || httpHeaders.isEmpty)
        ? 'none'
        : MpvAudioFilterBuilder.canonicalHeadersDigest(httpHeaders);
    final normalizedTrack =
        MpvAudioFilterBuilder.sanitizeAudioTrackId(audioTrackId) ?? 'default';
    final clampedDelay = AudioTrackConfig.clampDelayMs(delayMs);
    final clampedGain = AudioTrackConfig.clampGainDb(gainDb);
    return '$algoVersion|$stableIdentity|$frameMs|$maxDurationMs|$windowSig|'
        '$headersDigest|$normalizedTrack|$clampedDelay|$clampedGain';
  }

  AudioSpeechEnvelope? _takeRemoteCachedEnvelope(String key) {
    final hit = _remoteEnvelopeCache.remove(key);
    if (hit != null) {
      _remoteEnvelopeCache[key] = hit;
    }
    return hit;
  }

  void _storeRemoteCachedEnvelope(String key, AudioSpeechEnvelope envelope) {
    _remoteEnvelopeCache.remove(key);
    _remoteEnvelopeCache[key] = envelope;
    while (_remoteEnvelopeCache.length > _maxRemoteCacheEntries) {
      _remoteEnvelopeCache.remove(_remoteEnvelopeCache.keys.first);
    }
  }

  void _emitDiag(String event) {
    final cb = onDiagnostic;
    if (cb == null) return;
    try {
      cb(event);
    } catch (_) {}
  }

  static bool _isLoopbackHttpUri(String uri) {
    final parsed = Uri.tryParse(uri);
    return parsed != null &&
        parsed.scheme == 'http' &&
        parsed.host == '127.0.0.1';
  }

  Future<Result<String, EchoError>> _refreshLoopbackUriSafely(
    String uri, {
    required bool forceRebind,
  }) async {
    final refresher = _loopbackUriRefresher;
    if (refresher == null) return Ok<String, EchoError>(uri);
    try {
      final refreshed = await refresher(uri, forceRebind: forceRebind);
      if (refreshed == null || refreshed.isEmpty) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: 'SMB 串流代理已失效，请重新打开媒体后再试',
          ),
        );
      }
      return Ok<String, EchoError>(refreshed);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'SMB 串流代理重建失败，请检查网络或重新打开媒体后再试',
          cause: e,
        ),
      );
    }
  }

  Future<Map<String, Object?>?> _invokeExtractPcmWithGuards({
    required String extractionId,
    required Map<String, Object?> args,
    CancelToken? cancelToken,
  }) async {
    void sendCancel() {
      unawaited(
        _channel
            .invokeMethod<void>(
              'cancelExtraction',
              <String, Object?>{'extractionId': extractionId},
            )
            .catchError((_) {}),
      );
    }

    final completer = Completer<Map<String, Object?>?>();
    Timer? cancelGraceTimer;
    Timer? safetyTimer;

    void onCancelled() {
      sendCancel();
      cancelGraceTimer ??= Timer(_cancelGraceTimeout, () {
        if (!completer.isCompleted) {
          completer.completeError(
            PlatformException(code: 'CANCELLED', message: '音频对齐已取消'),
          );
        }
      });
    }

    cancelToken?.addListener(onCancelled);
    if (cancelToken?.isCancelled ?? false) {
      onCancelled();
    }
    safetyTimer = Timer(_nativeCallTimeout, () {
      sendCancel();
      if (!completer.isCompleted) {
        completer.completeError(
          PlatformException(
            code: 'READ_TIMEOUT',
            message: '音轨提取超时，请检查网络连接后重试',
          ),
        );
      }
    });

    unawaited(
      _channel
          .invokeMapMethod<String, Object?>('extractPcm16ToFile', args)
          .then(
        (value) {
          if (!completer.isCompleted) completer.complete(value);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
      ),
    );

    try {
      return await completer.future;
    } finally {
      cancelToken?.removeListener(onCancelled);
      cancelGraceTimer?.cancel();
      safetyTimer.cancel();
    }
  }

  Directory _resolveCacheDir() {
    final dir = _cacheDirectory ??
        Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}echo_vad_cache',
        );
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  static String _cacheKeyFor(
    String path,
    int frameMs, {
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    String algoVersion = kCacheAlgoVersion,
  }) {
    final normalizedTrack =
        MpvAudioFilterBuilder.sanitizeAudioTrackId(audioTrackId) ?? 'default';
    final clampedDelay = AudioTrackConfig.clampDelayMs(delayMs);
    final clampedGain = AudioTrackConfig.clampGainDb(gainDb);
    var sig =
        '$algoVersion|$path|$frameMs|$normalizedTrack|$clampedDelay|$clampedGain';
    try {
      final f = File(path);
      if (f.existsSync()) {
        final stat = f.statSync();
        sig =
            '$algoVersion|$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}|$frameMs|'
            '$normalizedTrack|$clampedDelay|$clampedGain';
      }
    } catch (_) {}
    // 64-bit FNV-1a hex digest (zero extra package dependency).
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(sig)) {
      h ^= b;
      h = (h * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return h.toRadixString(16).padLeft(16, '0');
  }

  /// Exposes the deterministic VAD cache key computation for unit tests.
  @visibleForTesting
  static String buildCacheKeyForTest(
    String path, {
    int frameMs = 100,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    String algoVersion = kCacheAlgoVersion,
  }) =>
      _cacheKeyFor(
        path,
        frameMs,
        audioTrackId: audioTrackId,
        delayMs: delayMs,
        gainDb: gainDb,
        algoVersion: algoVersion,
      );

  AudioSpeechEnvelope? _loadCachedEnvelope(File cacheFile, int frameMs) {
    if (!cacheFile.existsSync()) return null;
    try {
      final decoded = jsonDecode(cacheFile.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['algoVersion'] != kCacheAlgoVersion) return null;
      final durMs = (decoded['durationMs'] as num?)?.toInt() ?? 0;
      final rawSpans = decoded['spans'];
      if (durMs <= 0 || rawSpans is! List) return null;
      final spans = <AudioSpeechSpan>[
        for (final item in rawSpans)
          if (item is Map<String, dynamic>) AudioSpeechSpan.fromJson(item),
      ];
      return AudioSpeechEnvelope.fromSpeechSpans(
        spans,
        durationMs: durMs,
        frameMs: frameMs,
        isNeuralVad: true,
      );
    } catch (_) {
      return null;
    }
  }

  void _saveCachedEnvelope(File cacheFile, AudioSpeechEnvelope env) {
    try {
      final encoded = jsonEncode(<String, dynamic>{
        'algoVersion': kCacheAlgoVersion,
        'durationMs': env.durationMs,
        'spans': env.speechSpans.map((s) => s.toJson()).toList(growable: false),
      });
      cacheFile.writeAsStringSync(encoded, flush: true);
    } catch (_) {}
  }

  AudioSpeechEnvelope? _loadCachedSparseEnvelope(File cacheFile, int frameMs) {
    if (!cacheFile.existsSync()) return null;
    try {
      final decoded = jsonDecode(cacheFile.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['algoVersion'] != kSparseCacheAlgoVersion) return null;
      final rawWindows = decoded['windows'];
      if (rawWindows is! List || rawWindows.isEmpty) return null;
      final windows = <AudioSpeechWindow>[
        for (final item in rawWindows)
          if (item is Map<String, dynamic>) AudioSpeechWindow.fromJson(item),
      ];
      if (windows.isEmpty) return null;
      return AudioSpeechEnvelope.fromProbeWindows(windows, frameMs: frameMs);
    } catch (_) {
      return null;
    }
  }

  void _saveCachedSparseEnvelope(File cacheFile, AudioSpeechEnvelope env) {
    try {
      final encoded = jsonEncode(<String, dynamic>{
        'algoVersion': kSparseCacheAlgoVersion,
        'windows':
            env.probeWindows.map((w) => w.toJson()).toList(growable: false),
      });
      cacheFile.writeAsStringSync(encoded, flush: true);
    } catch (_) {}
  }

  Future<Result<AudioSpeechEnvelope, EchoError>> _extractSparseProbeEnvelope({
    required String initialEffectivePath,
    required bool isHttp,
    required int frameMs,
    required Map<String, String>? httpHeaders,
    required String? safeTrackId,
    required int delayMs,
    required int gainDb,
    required bool hasExplicitTrackAdjustments,
    required Directory cacheDir,
    required List<AudioProbeWindow> primaryWindows,
    required List<AudioProbeWindow> fallbackWindows,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    var effectivePath = initialEffectivePath;
    final windowSig = _sparseWindowSignature(primaryWindows);
    final remoteCacheKey = isHttp
        ? _remoteCacheKeyFor(
            uri: effectivePath,
            frameMs: frameMs,
            maxDurationMs: 0,
            httpHeaders: httpHeaders,
            audioTrackId: safeTrackId,
            delayMs: delayMs,
            gainDb: gainDb,
            algoVersion: kSparseCacheAlgoVersion,
            windowSig: windowSig,
          )
        : null;
    if (remoteCacheKey != null) {
      final hit = _takeRemoteCachedEnvelope(remoteCacheKey);
      if (hit != null) {
        onProgress?.call(
          const TaskProgress(completed: 1, total: 1, isDone: true),
        );
        return Ok(hit);
      }
    }
    final localCacheFile = !isHttp
        ? File(
            '${cacheDir.path}${Platform.pathSeparator}'
            'vad_${_cacheKeyFor(effectivePath, frameMs, audioTrackId: safeTrackId, delayMs: delayMs, gainDb: gainDb, algoVersion: '$kSparseCacheAlgoVersion|$windowSig')}.json',
          )
        : null;
    if (localCacheFile != null) {
      final hit = _loadCachedSparseEnvelope(localCacheFile, frameMs);
      if (hit != null) {
        onProgress?.call(
          const TaskProgress(completed: 1, total: 1, isDone: true),
        );
        return Ok(hit);
      }
    }

    final customVad = _vadRunner;
    File? modelFile;
    final collected = <AudioSpeechWindow>[];
    final tempFiles = <File>[];
    var completedUnits = 0;
    var totalUnits = primaryWindows.length * 2 + 1;
    var lastEmittedFraction = 0.0;

    void emitMonotonicProgress({bool isDone = false}) {
      if (onProgress == null) return;
      final rawFrac = isDone
          ? 1.0
          : (totalUnits > 0 ? (completedUnits / totalUnits).clamp(0.0, 0.99) : 0.0);
      final clamped = rawFrac < lastEmittedFraction ? lastEmittedFraction : rawFrac;
      lastEmittedFraction = clamped;
      final scaledCompleted = isDone ? 100 : (clamped * 100).round().clamp(1, 99);
      onProgress(
        TaskProgress(
          completed: scaledCompleted,
          total: 100,
          isDone: isDone,
        ),
      );
    }

    // Reusable per-worker Silero VAD Isolate sessions scoped to this sparse
    // alignment call (#263). Pre-opening slot 0 overlaps cold sherpa_onnx +
    // VoiceActivityDetector initialization with libmpv window 0/1 decoding,
    // eliminates dual cold Ort::Env lock contention, and reuses the ONNX
    // session via vad.reset() across subsequent windows.
    final vadSessions =
        <int, Future<({SileroVadWorkerSession? session, Object? error})>>{};

    Future<({SileroVadWorkerSession? session, Object? error})>
        ensureVadSession(int workerSlot) {
      return vadSessions.putIfAbsent(workerSlot, () {
        return SileroVadWorkerSession.open(
          modelPath: modelFile!.path,
          isWindows: Platform.isWindows,
          sampleRate: 16000,
          numThreadsOverride: vadNumThreadsOverride,
        ).then<({SileroVadWorkerSession? session, Object? error})>(
          (s) => (session: s, error: null),
          onError: (Object error, StackTrace _) => (
            session: null,
            error: error,
          ),
        );
      });
    }

    Future<AudioSpeechWindow> runVadForWindow({
      required int workerSlot,
      required int windowIndex,
      required int requestedStartMs,
      required File pcmFile,
      required int actualStartMs,
      required int firstTimePosMs,
      required int audioTrackCount,
      required int openMs,
      required int decodeMs,
      required int fallbackDurationMs,
      required int decodedBytes,
      required CancelToken? effectiveCancel,
    }) async {
      try {
        final vadSw = Stopwatch()..start();
        SileroVadStageTimings? vadStages;
        final AudioSpeechEnvelope localEnv;
        if (customVad != null) {
          localEnv = await customVad(
            pcmPath: pcmFile.path,
            frameMs: frameMs,
            cancelToken: effectiveCancel,
          );
        } else {
          final sessionRes = await ensureVadSession(workerSlot);
          if (sessionRes.error != null || sessionRes.session == null) {
            throw sessionRes.error ??
                StateError('Failed to initialize Silero VAD worker session');
          }
          localEnv = await sessionRes.session!.runOnPcm16File(
            pcmPath: pcmFile.path,
            frameMs: frameMs,
            cancelToken: effectiveCancel,
            onStageTimings: (t) => vadStages = t,
          );
        }
        vadSw.stop();
        final decodedDurMs = decodedBytes > 0
            ? ((decodedBytes / 2.0) * 1000.0 / 16000.0).round()
            : fallbackDurationMs;
        final winDurationMs =
            decodedDurMs > 0 ? decodedDurMs : fallbackDurationMs;
        final shiftedSpans = localEnv.speechSpans
            .map(
              (s) => AudioSpeechSpan(
                startMs: actualStartMs + s.startMs,
                endMs: actualStartMs + s.endMs,
              ),
            )
            .toList(growable: false);
        final window = AudioSpeechWindow(
          startMs: actualStartMs,
          durationMs: winDurationMs,
          speechSpans: shiftedSpans,
          isNeuralVad: localEnv.isNeuralVad || localEnv.speechSpans.isNotEmpty,
        );
        final stageStr = vadStages == null
            ? ''
            : ' vadInitMs=${vadStages!.initMs} vadCreateMs=${vadStages!.createMs}'
                ' vadInferMs=${vadStages!.inferMs} vadFreeMs=${vadStages!.freeMs}';
        _emitDiag(
          'align_sparse_win idx=$windowIndex reqStartMs=$requestedStartMs '
          'actualStartMs=$actualStartMs firstPosMs=$firstTimePosMs '
          'bytes=$decodedBytes pcmDurMs=$winDurationMs '
          'openMs=$openMs decodeMs=$decodeMs vadMs=${vadSw.elapsedMilliseconds}'
          '$stageStr '
          'tracks=$audioTrackCount '
          'spans=${shiftedSpans.length} '
          'cov=${window.speechCoverageRatio.toStringAsFixed(2)}',
        );
        return window;
      } finally {
        try {
          if (pcmFile.existsSync()) pcmFile.deleteSync();
        } catch (_) {}
      }
    }

    // Attach error handling synchronously when starting pipelined VAD so an
    // inference failure during another window's native PCM decode can never
    // surface as an uncaught asynchronous Zone error.
    Future<_PipelinedVadOutcome> startPipelinedVad({
      required int workerSlot,
      required int windowIndex,
      required int requestedStartMs,
      required File pcmFile,
      required int actualStartMs,
      required int firstTimePosMs,
      required int audioTrackCount,
      required int openMs,
      required int decodeMs,
      required int fallbackDurationMs,
      required int decodedBytes,
      required CancelToken? effectiveCancel,
    }) {
      return runVadForWindow(
        workerSlot: workerSlot,
        windowIndex: windowIndex,
        requestedStartMs: requestedStartMs,
        pcmFile: pcmFile,
        actualStartMs: actualStartMs,
        firstTimePosMs: firstTimePosMs,
        audioTrackCount: audioTrackCount,
        openMs: openMs,
        decodeMs: decodeMs,
        fallbackDurationMs: fallbackDurationMs,
        decodedBytes: decodedBytes,
        effectiveCancel: effectiveCancel,
      ).then<_PipelinedVadOutcome>(
        (window) => (window: window, error: null, stackTrace: null),
        onError: (Object error, StackTrace stackTrace) => (
          window: null,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }

    final sparseSw = Stopwatch()..start();
    var nativePluginMissing = false;

    // Keep managed SMB loopback proxies at concurrency=1 so a single SMB TCP
    // session never contends or races on forceRebind, while allowing bounded
    // parallel window extraction + VAD (2-way on 2-3 cores, 3-way on 4+ cores
    // leaving 1 core free for UI/system) on local files and HTTP/WebDAV Range
    // servers (#263).
    final isManagedSmbLoopback =
        isHttp && _isLoopbackHttpUri(effectivePath) && _loopbackUriRefresher != null;
    final cpuCount = Platform.numberOfProcessors;
    final defaultConcurrency = (isManagedSmbLoopback || cpuCount < 2)
        ? 1
        : (cpuCount >= 4 ? 3 : 2);
    final maxConcurrency = math.max<int>(
      1,
      math.min<int>(3, sparseMaxConcurrencyOverride ?? defaultConcurrency),
    );

    Future<Result<List<AudioSpeechWindow>, EchoError>> runBatch(
      List<AudioProbeWindow> batch,
      int startWindowIndex,
    ) async {
      if (batch.isEmpty) {
        return const Ok<List<AudioSpeechWindow>, EchoError>(
          <AudioSpeechWindow>[],
        );
      }
      final batchCancel = CancelToken();
      void forwardParentCancel() {
        if (!batchCancel.isCancelled) {
          batchCancel.cancel(cancelToken?.reason ?? 'cancelled');
        }
      }

      if (cancelToken?.isCancelled ?? false) {
        forwardParentCancel();
      } else {
        cancelToken?.addListener(forwardParentCancel);
      }

      final batchResults = List<AudioSpeechWindow?>.filled(batch.length, null);
      var nextLocalIdx = 0;
      EchoError? firstError;

      void recordFailure(EchoError err) {
        firstError ??= err;
        if (!batchCancel.isCancelled) {
          batchCancel.cancel('sparse-worker-aborted');
        }
      }

      Future<void> runWorker(int workerSlot) async {
        Future<_PipelinedVadOutcome>? workerPendingVad;
        int? pendingLocalIdx;

        Future<bool> drainPendingVad() async {
          final pending = workerPendingVad;
          if (pending == null) return true;
          final outcome = await pending;
          final completedLocalIdx = pendingLocalIdx!;
          workerPendingVad = null;
          pendingLocalIdx = null;
          if (outcome.error != null) {
            if (!(cancelToken?.isCancelled ?? false)) {
              recordFailure(
                EchoError(
                  code: EchoErrorCode.unknown,
                  message: 'Silero VAD 人声识别失败：${outcome.error}',
                  cause: outcome.error,
                ),
              );
            }
            return false;
          }
          if (firstError != null || (cancelToken?.isCancelled ?? false)) {
            return false;
          }
          batchResults[completedLocalIdx] = outcome.window!;
          completedUnits++;
          emitMonotonicProgress();
          return true;
        }

        try {
          while (true) {
            if (batchCancel.isCancelled || firstError != null) break;
            if (nextLocalIdx >= batch.length) break;
            final localIdx = nextLocalIdx++;
            final windowIndex = startWindowIndex + localIdx;
            final w = batch[localIdx];
            final seqId = _seq++;
            final extractionId =
                'align_win_${DateTime.now().microsecondsSinceEpoch}_$seqId';
            final tempPcm = File(
              '${cacheDir.path}${Platform.pathSeparator}$extractionId.pcm',
            );
            tempFiles.add(tempPcm);

            var pcmReady = false;
            var decodedBytes = 0;
            var actualStartMs = w.targetStartMs;
            var firstTimePosMs = -1;
            var audioTrackCount = 0;
            var openMs = 0;
            var decodeMs = 0;
            EchoError? lastNativeError;
            final maxAttempts =
                (isHttp &&
                        _isLoopbackHttpUri(effectivePath) &&
                        _loopbackUriRefresher != null)
                    ? 2
                    : 1;

            if (!nativePluginMissing) {
              for (var attempt = 0; attempt < maxAttempts; attempt++) {
                if (batchCancel.isCancelled) break;
                final attemptId =
                    attempt == 0 ? extractionId : '${extractionId}_retry$attempt';
                try {
                  final pcmRes = await _invokeExtractPcmWithGuards(
                    extractionId: attemptId,
                    args: <String, Object?>{
                      'extractionId': attemptId,
                      'sourcePath': effectivePath,
                      'outputPath': tempPcm.path,
                      'sampleRate': 16000,
                      'startMs': w.targetStartMs,
                      'maxDurationMs': w.durationMs,
                      'coarseSeek': false,
                      if (httpHeaders != null && httpHeaders.isNotEmpty)
                        'httpHeaders': httpHeaders,
                      if (safeTrackId != null) 'audioTrackId': safeTrackId,
                      'delayMs': delayMs,
                      'gainDb': gainDb,
                      'preventClipping': true,
                    },
                    cancelToken: batchCancel,
                  );
                  decodedBytes = (pcmRes?['byteLength'] as num?)?.toInt() ?? 0;
                  actualStartMs = (pcmRes?['actualStartMs'] as num?)?.toInt() ??
                      w.targetStartMs;
                  firstTimePosMs =
                      (pcmRes?['firstTimePosMs'] as num?)?.toInt() ?? -1;
                  audioTrackCount =
                      (pcmRes?['audioTrackCount'] as num?)?.toInt() ?? 0;
                  openMs = (pcmRes?['openMs'] as num?)?.toInt() ?? 0;
                  decodeMs = (pcmRes?['decodeMs'] as num?)?.toInt() ?? 0;
                  pcmReady = tempPcm.existsSync() && decodedBytes > 0;
                  if (pcmReady) {
                    lastNativeError = null;
                    break;
                  }
                  break;
                } on MissingPluginException {
                  nativePluginMissing = true;
                  pcmReady = false;
                  break;
                } on PlatformException catch (e) {
                  lastNativeError = _mapNativeError(e, isRemoteHttp: isHttp);
                  pcmReady = false;
                  final canRebindRetry = attempt + 1 < maxAttempts &&
                      !batchCancel.isCancelled &&
                      (e.code == 'SOURCE_OPEN_FAILED' ||
                          e.code == 'MPV_LOAD_FAILED' ||
                          e.code == 'OPEN_TIMEOUT' ||
                          e.code == 'READ_FAILED');
                  if (!canRebindRetry) break;
                  final rebindRes = await _refreshLoopbackUriSafely(
                    effectivePath,
                    forceRebind: true,
                  );
                  if (rebindRes.isErr) {
                    lastNativeError = rebindRes.errorOrNull!;
                    break;
                  }
                  effectivePath = rebindRes.valueOrNull!;
                  try {
                    if (tempPcm.existsSync()) tempPcm.deleteSync();
                  } catch (_) {}
                }
              }
            }

            if (batchCancel.isCancelled || firstError != null) {
              try {
                if (tempPcm.existsSync()) tempPcm.deleteSync();
              } catch (_) {}
              break;
            }

            // Preserve desktop (macOS/Linux/Windows) ffmpeg fallback when no
            // native extractor plugin is available (e.g. macOS
            // MissingPluginException), respecting D9 (no silent fallback on
            // explicit track/DSP adjustments or definitive native errors).
            final definitiveError = lastNativeError != null &&
                (lastNativeError.code == EchoErrorCode.cancelled ||
                    lastNativeError.code == EchoErrorCode.notFound ||
                    lastNativeError.code == EchoErrorCode.networkError);
            if (!pcmReady &&
                !hasExplicitTrackAdjustments &&
                !definitiveError &&
                (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
              final fallbackRunner = _ffmpegFallback ?? _tryFfmpegPcm16File;
              pcmReady = await fallbackRunner(
                effectivePath,
                outputPath: tempPcm.path,
                startMs: w.targetStartMs,
                maxDurationMs: w.durationMs,
                cancelToken: batchCancel,
              );
              if (pcmReady) {
                decodedBytes = tempPcm.existsSync() ? tempPcm.lengthSync() : 0;
                actualStartMs = w.targetStartMs;
                pcmReady = decodedBytes > 0;
                if (pcmReady) {
                  lastNativeError = null;
                }
              }
            }

            if (batchCancel.isCancelled || firstError != null) {
              try {
                if (tempPcm.existsSync()) tempPcm.deleteSync();
              } catch (_) {}
              break;
            }

            if (!await drainPendingVad()) {
              try {
                if (tempPcm.existsSync()) tempPcm.deleteSync();
              } catch (_) {}
              break;
            }

            if (!pcmReady) {
              try {
                if (tempPcm.existsSync()) tempPcm.deleteSync();
              } catch (_) {}
              if (lastNativeError != null &&
                  (lastNativeError.code == EchoErrorCode.cancelled ||
                      lastNativeError.code == EchoErrorCode.notFound ||
                      lastNativeError.code == EchoErrorCode.networkError)) {
                recordFailure(lastNativeError);
              } else {
                recordFailure(
                  lastNativeError ??
                      const EchoError(
                        code: EchoErrorCode.unknown,
                        message: '当前视频音频编码暂不支持自动对齐，请手动微调延迟',
                      ),
                );
              }
              break;
            }

            completedUnits++;
            emitMonotonicProgress();

            // Pipeline overlap within this worker: run Silero VAD on this
            // window while this worker starts decoding the next queued window.
            workerPendingVad = startPipelinedVad(
              workerSlot: workerSlot,
              windowIndex: windowIndex,
              requestedStartMs: w.targetStartMs,
              pcmFile: tempPcm,
              actualStartMs: actualStartMs,
              firstTimePosMs: firstTimePosMs,
              audioTrackCount: audioTrackCount,
              openMs: openMs,
              decodeMs: decodeMs,
              fallbackDurationMs: w.durationMs,
              decodedBytes: decodedBytes,
              effectiveCancel: batchCancel,
            );
            pendingLocalIdx = localIdx;
          }

          await drainPendingVad();
        } finally {
          if (workerPendingVad != null) {
            await workerPendingVad;
            workerPendingVad = null;
          }
        }
      }

      try {
        final workerCount = math.min<int>(maxConcurrency, batch.length);
        await Future.wait<void>(
          List<Future<void>>.generate(
            workerCount,
            (slot) => runWorker(slot),
          ),
        );
      } finally {
        cancelToken?.removeListener(forwardParentCancel);
      }

      if (cancelToken?.isCancelled ?? false) {
        return const Err<List<AudioSpeechWindow>, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
        );
      }
      if (firstError != null) {
        return Err<List<AudioSpeechWindow>, EchoError>(firstError!);
      }
      return Ok<List<AudioSpeechWindow>, EchoError>(
        <AudioSpeechWindow>[
          for (final w in batchResults)
            if (w != null) w,
        ],
      );
    }

    var sparseExtractExited = false;
    try {
      if (customVad == null) {
        modelFile = await _vadModelLoader(modelCacheDir: cacheDir);
        if (cancelToken?.isCancelled ?? false) {
          return const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
          );
        }
        // Start initializing worker slot 0's Silero VAD Isolate immediately so
        // cold dyld / ONNX Runtime session creation overlaps with libmpv HTTP
        // Range open + decode; once slot 0 warms the runtime, pre-warm sibling
        // slots while libmpv is still decoding (#263).
        final initialSlotCount = math.min<int>(
          maxConcurrency,
          primaryWindows.length,
        );
        unawaited(
          ensureVadSession(0).then((res) {
            if (sparseExtractExited ||
                (cancelToken?.isCancelled ?? false) ||
                res.error != null ||
                res.session == null) {
              return;
            }
            for (var slot = 1; slot < initialSlotCount; slot++) {
              unawaited(ensureVadSession(slot));
            }
          }),
        );
      }

      final pass1Res = await runBatch(primaryWindows, 0);
      if (pass1Res.isErr) {
        return Err<AudioSpeechEnvelope, EchoError>(pass1Res.errorOrNull!);
      }
      collected.addAll(pass1Res.valueOrNull!);

      // Adaptive fallback: if fewer than 2 primary windows captured informative
      // speech (neither near-silent nor continuous wall-to-wall noise/BGM),
      // probe up to 2 fallback anchors before handing off to the aligner.
      final informativeCount = collected
          .where(
            (win) =>
                win.speechCoverageRatio >= 0.10 &&
                win.speechCoverageRatio <= 0.92,
          )
          .length;
      if (informativeCount < 2 && fallbackWindows.isNotEmpty) {
        final extra = fallbackWindows.take(2).toList(growable: false);
        totalUnits += extra.length * 2;
        final pass2Res = await runBatch(extra, collected.length);
        if (pass2Res.isErr) {
          return Err<AudioSpeechEnvelope, EchoError>(pass2Res.errorOrNull!);
        }
        collected.addAll(pass2Res.valueOrNull!);
      }

      if (cancelToken?.isCancelled ?? false) {
        return const Err(
          EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
        );
      }

      final sparseEnv = AudioSpeechEnvelope.fromProbeWindows(
        collected,
        frameMs: frameMs,
      );
      sparseSw.stop();
      _emitDiag(
        'align_sparse_done windows=${sparseEnv.probeWindows.length} '
        'spans=${sparseEnv.speechSpans.length} '
        'elapsedMs=${sparseSw.elapsedMilliseconds}',
      );
      if (sparseEnv.speechSpans.isEmpty) {
        return const Err(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'Silero VAD 未检测到有效人声区间，请手动微调延迟',
          ),
        );
      }
      if (localCacheFile != null) {
        _saveCachedSparseEnvelope(localCacheFile, sparseEnv);
      }
      if (remoteCacheKey != null) {
        _storeRemoteCachedEnvelope(remoteCacheKey, sparseEnv);
      }
      emitMonotonicProgress(isDone: true);
      return Ok(sparseEnv);
    } catch (e) {
      if (cancelToken?.isCancelled ?? false) {
        return const Err(
          EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
        );
      }
      _emitDiag('align_sparse_err type=${e.runtimeType}');
      return Err(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Silero VAD 人声识别失败：$e',
          cause: e,
        ),
      );
    } finally {
      sparseExtractExited = true;
      for (final sessionFut in vadSessions.values.toList(growable: false)) {
        try {
          final res = await sessionFut;
          await res.session?.close();
        } catch (_) {}
      }
      for (final f in tempFiles) {
        try {
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
  }

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err(
        EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
      );
    }
    if (delayMs < AudioTrackConfig.minDelayMs ||
        delayMs > AudioTrackConfig.maxDelayMs) {
      return Err(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'delayMs must be within [${AudioTrackConfig.minDelayMs}, ${AudioTrackConfig.maxDelayMs}]: $delayMs',
        ),
      );
    }
    if (gainDb < AudioTrackConfig.minGainDb ||
        gainDb > AudioTrackConfig.maxGainDb) {
      return Err(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'gainDb must be within [${AudioTrackConfig.minGainDb}, ${AudioTrackConfig.maxGainDb}]: $gainDb',
        ),
      );
    }
    final trimmedRawTrackId = audioTrackId?.trim() ?? '';
    final isImplicitDefaultTrack = trimmedRawTrackId.isEmpty ||
        trimmedRawTrackId == 'auto' ||
        trimmedRawTrackId == 'no';
    final safeTrackId =
        MpvAudioFilterBuilder.sanitizeAudioTrackId(audioTrackId);
    if (!isImplicitDefaultTrack && safeTrackId == null) {
      return Err(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '音轨标识无效：$audioTrackId',
        ),
      );
    }
    final hasExplicitTrackAdjustments =
        safeTrackId != null || delayMs != 0 || gainDb != 0;

    BookmarkAccessHandle? bookmarkHandle;
    try {
      var effectivePath = sourceUri;
      if (MediaSourceHandle.isManagedLocalReference(sourceUri) &&
          _bookmarkService != null) {
        final accessRes = await _bookmarkService.acquireAccess(sourceUri);
        if (accessRes.isErr) {
          return Err(accessRes.errorOrNull!);
        }
        bookmarkHandle = accessRes.valueOrNull!;
        effectivePath = bookmarkHandle.resolvedPath;
      }

      if (effectivePath.startsWith('asset:///') ||
          effectivePath.startsWith('assets/')) {
        return const Err(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '内置演示资源暂不支持音频对齐，请手动微调延迟',
          ),
        );
      }
      final isHttp = effectivePath.startsWith('http://') ||
          effectivePath.startsWith('https://');
      final isLoopback = isHttp && _isLoopbackHttpUri(effectivePath);
      _emitDiag(
        'align_start remote=$isHttp loopback=$isLoopback '
        'track=${safeTrackId ?? 'default'} maxMs=$maxDurationMs',
      );
      if (isLoopback && _loopbackUriRefresher != null) {
        final prePort = Uri.tryParse(effectivePath)?.port;
        final refreshRes = await _refreshLoopbackUriSafely(
          effectivePath,
          forceRebind: false,
        );
        if (cancelToken?.isCancelled ?? false) {
          return const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
          );
        }
        if (refreshRes.isErr) {
          _emitDiag(
            'align_uri_refresh attempt=0 force=false ok=false '
            'errCode=${refreshRes.errorOrNull!.code.name}',
          );
          return Err(refreshRes.errorOrNull!);
        }
        effectivePath = refreshRes.valueOrNull!;
        final postPort = Uri.tryParse(effectivePath)?.port;
        _emitDiag(
          'align_uri_refresh attempt=0 force=false ok=true '
          'portChanged=${prePort != postPort}',
        );
      }
      if (!isHttp && !File(effectivePath).existsSync()) {
        return const Err(
          EchoError(
            code: EchoErrorCode.fileMoved,
            message: '找不到原视频文件，无法执行音频对齐',
          ),
        );
      }

      final Directory cacheDir;
      try {
        cacheDir = _resolveCacheDir();
      } catch (e) {
        return Err(
          EchoError(
            code: EchoErrorCode.storageError,
            message: '无法初始化人声缓存目录：$e',
            cause: e,
          ),
        );
      }
      if (probeWindows.isNotEmpty) {
        return await _extractSparseProbeEnvelope(
          initialEffectivePath: effectivePath,
          isHttp: isHttp,
          frameMs: frameMs,
          httpHeaders: httpHeaders,
          safeTrackId: safeTrackId,
          delayMs: delayMs,
          gainDb: gainDb,
          hasExplicitTrackAdjustments: hasExplicitTrackAdjustments,
          cacheDir: cacheDir,
          primaryWindows: probeWindows,
          fallbackWindows: fallbackProbeWindows,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
      }
      final remoteCacheKey = isHttp
          ? _remoteCacheKeyFor(
              uri: effectivePath,
              frameMs: frameMs,
              maxDurationMs: maxDurationMs,
              httpHeaders: httpHeaders,
              audioTrackId: safeTrackId,
              delayMs: delayMs,
              gainDb: gainDb,
            )
          : null;
      if (remoteCacheKey != null) {
        final remoteCached = _takeRemoteCachedEnvelope(remoteCacheKey);
        if (remoteCached != null) {
          onProgress?.call(
            const TaskProgress(completed: 3, total: 3, message: '已命中人声缓存，正在对齐…'),
          );
          return Ok(remoteCached);
        }
      }
      final cacheFile = (!isHttp && maxDurationMs == 0)
          ? File(
              '${cacheDir.path}${Platform.pathSeparator}'
              'vad_${_cacheKeyFor(effectivePath, frameMs, audioTrackId: safeTrackId, delayMs: delayMs, gainDb: gainDb)}.json',
            )
          : null;
      if (cacheFile != null) {
        final cached = _loadCachedEnvelope(cacheFile, frameMs);
        if (cached != null) {
          onProgress?.call(
            const TaskProgress(completed: 3, total: 3, message: '已命中人声缓存，正在对齐…'),
          );
          return Ok(cached);
        }
      }

      // Step 1: Full-format 16 kHz mono PCM decode + Step 2: Offline Silero VAD.
      File? tempPcm;
      EchoError? lastNativeError;
      try {
        onProgress?.call(
          const TaskProgress(completed: 1, total: 3, message: '正在解码全片音轨…'),
        );
        final seqId = _seq++;
        final extractionId =
            'align_pcm_${DateTime.now().microsecondsSinceEpoch}_$seqId';
        tempPcm = File(
          '${cacheDir.path}${Platform.pathSeparator}$extractionId.pcm',
        );
        var pcmReady = false;
        var decodedBytes = 0;
        var fullActualStartMs = 0;
        final pcmSw = Stopwatch()..start();
        final maxAttempts =
            (isHttp && _isLoopbackHttpUri(effectivePath) && _loopbackUriRefresher != null)
                ? 2
                : 1;
        for (var attempt = 0; attempt < maxAttempts; attempt++) {
          if (cancelToken?.isCancelled ?? false) break;
          final attemptExtractionId =
              attempt == 0 ? extractionId : '${extractionId}_retry$attempt';
          try {
            final pcmRes = await _invokeExtractPcmWithGuards(
              extractionId: attemptExtractionId,
              args: <String, Object?>{
                'extractionId': attemptExtractionId,
                'sourcePath': effectivePath,
                'outputPath': tempPcm.path,
                'sampleRate': 16000,
                'maxDurationMs': maxDurationMs,
                if (httpHeaders != null && httpHeaders.isNotEmpty)
                  'httpHeaders': httpHeaders,
                if (safeTrackId != null) 'audioTrackId': safeTrackId,
                'delayMs': delayMs,
                'gainDb': gainDb,
                'preventClipping': true,
              },
              cancelToken: cancelToken,
            );
            decodedBytes = (pcmRes?['byteLength'] as num?)?.toInt() ?? 0;
            fullActualStartMs = (pcmRes?['actualStartMs'] as num?)?.toInt() ?? 0;
            if (fullActualStartMs < 0) fullActualStartMs = 0;
            pcmReady = tempPcm.existsSync() && decodedBytes > 0;
            if (pcmReady) {
              lastNativeError = null;
              break;
            }
            break;
          } on MissingPluginException {
            pcmReady = false;
            break;
          } on PlatformException catch (e) {
            lastNativeError = _mapNativeError(e, isRemoteHttp: isHttp);
            pcmReady = false;
            _emitDiag(
              'align_pcm_err attempt=$attempt nativeCode=${e.code} '
              'elapsedMs=${pcmSw.elapsedMilliseconds}',
            );
            final canRebindRetry = attempt + 1 < maxAttempts &&
                !(cancelToken?.isCancelled ?? false) &&
                (e.code == 'SOURCE_OPEN_FAILED' ||
                    e.code == 'MPV_LOAD_FAILED' ||
                    e.code == 'OPEN_TIMEOUT');
            if (!canRebindRetry) break;
            final prePort = Uri.tryParse(effectivePath)?.port;
            final rebindRes = await _refreshLoopbackUriSafely(
              effectivePath,
              forceRebind: true,
            );
            if (rebindRes.isErr) {
              lastNativeError = rebindRes.errorOrNull!;
              _emitDiag(
                'align_uri_refresh attempt=${attempt + 1} force=true ok=false '
                'errCode=${lastNativeError.code.name}',
              );
              break;
            }
            effectivePath = rebindRes.valueOrNull!;
            final postPort = Uri.tryParse(effectivePath)?.port;
            _emitDiag(
              'align_uri_refresh attempt=${attempt + 1} force=true ok=true '
              'portChanged=${prePort != postPort}',
            );
            try {
              if (tempPcm.existsSync()) tempPcm.deleteSync();
            } catch (_) {}
          }
        }
        pcmSw.stop();
        _emitDiag(
          'align_pcm_done ok=$pcmReady bytes=$decodedBytes '
          'actualStartMs=$fullActualStartMs '
          'elapsedMs=${pcmSw.elapsedMilliseconds} '
          'errCode=${lastNativeError?.code.name ?? 'none'}',
        );

        if (cancelToken?.isCancelled ?? false) {
          return const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
          );
        }

        // Never silently fall back to an untargeted default stream when an
        // explicit audio track or timeline delay/gain adjustment was requested
        // (D9), or when native libmpv already reported a definitive failure
        // (cancelled, no audio stream, or remote open/read error).
        final definitiveError = lastNativeError != null &&
            (lastNativeError.code == EchoErrorCode.cancelled ||
                lastNativeError.code == EchoErrorCode.notFound ||
                lastNativeError.code == EchoErrorCode.networkError);
        if (!pcmReady &&
            !hasExplicitTrackAdjustments &&
            !definitiveError &&
            (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
          final fallbackRunner = _ffmpegFallback ?? _tryFfmpegPcm16File;
          pcmReady = await fallbackRunner(
            effectivePath,
            outputPath: tempPcm.path,
            startMs: 0,
            maxDurationMs: maxDurationMs,
            cancelToken: cancelToken,
          );
        }

        if (cancelToken?.isCancelled ?? false) {
          return const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
          );
        }

        if (pcmReady) {
          onProgress?.call(
            const TaskProgress(
              completed: 2,
              total: 3,
              message: '正在识别纯人声区间（Silero VAD）…',
            ),
          );
          try {
            final vadSw = Stopwatch()..start();
            final customVad = _vadRunner;
            final AudioSpeechEnvelope rawEnv;
            if (customVad != null) {
              rawEnv = await customVad(
                pcmPath: tempPcm.path,
                frameMs: frameMs,
                cancelToken: cancelToken,
              );
            } else {
              final modelFile = await _vadModelLoader(
                modelCacheDir: cacheDir,
              );
              rawEnv = await runSileroVadOnPcm16File(
                pcmPath: tempPcm.path,
                modelPath: modelFile.path,
                isWindows: Platform.isWindows,
                sampleRate: 16000,
                frameMs: frameMs,
                cancelToken: cancelToken,
                maxShards: Platform.isIOS ? 2 : null,
              );
            }
            // Rebase full-track envelope by native `actualStartMs` when the
            // audio stream starts after video t=0 (e.g. MP4 elst edit lists or
            // MKV audio track delay offsets) so timestamps stay on the exact
            // player `time-pos` timeline while preserving `isNeuralVad` and
            // levels-only custom VAD envelopes (#263).
            final AudioSpeechEnvelope env;
            if (fullActualStartMs > 0 && rawEnv.speechSpans.isNotEmpty) {
              final rebasedSpans = rawEnv.speechSpans
                  .map(
                    (s) => AudioSpeechSpan(
                      startMs: fullActualStartMs + s.startMs,
                      endMs: fullActualStartMs + s.endMs,
                    ),
                  )
                  .toList(growable: false);
              env = AudioSpeechEnvelope.fromSpeechSpans(
                rebasedSpans,
                durationMs: rawEnv.durationMs + fullActualStartMs,
                frameMs: rawEnv.frameMs,
                isNeuralVad: rawEnv.isNeuralVad,
              );
            } else if (fullActualStartMs > 0 &&
                rawEnv.levels.isNotEmpty &&
                rawEnv.frameMs > 0) {
              final padFrames = (fullActualStartMs / rawEnv.frameMs).round();
              if (padFrames > 0) {
                final padded = Uint8List(padFrames + rawEnv.levels.length);
                padded.setRange(padFrames, padded.length, rawEnv.levels);
                env = AudioSpeechEnvelope(
                  frameMs: rawEnv.frameMs,
                  levels: padded,
                  isNeuralVad: rawEnv.isNeuralVad,
                );
              } else {
                env = rawEnv;
              }
            } else {
              env = rawEnv;
            }
            vadSw.stop();
            _emitDiag(
              'align_vad_done ok=${env.levels.isNotEmpty} '
              'spans=${env.speechSpans.length} durMs=${env.durationMs} '
              'elapsedMs=${vadSw.elapsedMilliseconds}',
            );
            if (cancelToken?.isCancelled ?? false) {
              return const Err(
                EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
              );
            }
            if (env.levels.isEmpty) {
              return const Err(
                EchoError(
                  code: EchoErrorCode.unknown,
                  message: 'Silero VAD 未检测到有效人声区间，请手动微调延迟',
                ),
              );
            }
            if (cacheFile != null) _saveCachedEnvelope(cacheFile, env);
            if (remoteCacheKey != null) {
              _storeRemoteCachedEnvelope(remoteCacheKey, env);
            }
            onProgress?.call(
              const TaskProgress(
                completed: 3,
                total: 3,
                message: '人声识别完成，正在动态对齐…',
                isDone: true,
              ),
            );
            return Ok(env);
          } catch (e) {
            _emitDiag('align_vad_err type=${e.runtimeType}');
            return Err(
              EchoError(
                code: EchoErrorCode.unknown,
                message: 'Silero VAD 人声识别失败：$e',
                cause: e,
              ),
            );
          }
        }
      } finally {
        try {
          if (tempPcm != null && tempPcm.existsSync()) {
            tempPcm.deleteSync();
          }
        } catch (_) {}
      }

      return Err(
        lastNativeError ??
            const EchoError(
              code: EchoErrorCode.unknown,
              message: '当前视频音频编码暂不支持自动对齐，请手动微调延迟',
            ),
      );
    } finally {
      if (bookmarkHandle != null) {
        await bookmarkHandle.release();
      }
    }
  }

  static EchoError _mapNativeError(
    PlatformException e, {
    required bool isRemoteHttp,
  }) =>
      switch (e.code) {
        'BACKGROUND_EXPIRED' => const EchoError(
            code: EchoErrorCode.cancelled,
            message: '锁屏或后台时间过长，自动对齐已暂停，返回后可点击重试',
          ),
        'CANCELLED' => const EchoError(
            code: EchoErrorCode.cancelled,
            message: '音频对齐已取消',
          ),
        'SOURCE_OPEN_FAILED' || 'MPV_LOAD_FAILED' => EchoError(
            code: isRemoteHttp
                ? EchoErrorCode.networkError
                : EchoErrorCode.storageError,
            message: isRemoteHttp
                ? '无法读取远程/SMB 媒体源以提取音轨，请检查网络连接'
                : '无法打开原视频文件以提取音轨特征',
            cause: e,
          ),
        'OPEN_TIMEOUT' => EchoError(
            code: isRemoteHttp
                ? EchoErrorCode.networkError
                : EchoErrorCode.storageError,
            message: isRemoteHttp
                ? '连接远程/SMB 媒体源超时，无法提取音轨，请检查网络后重试'
                : '打开原视频文件超时，无法提取音轨特征',
            cause: e,
          ),
        'READ_TIMEOUT' => EchoError(
            code: isRemoteHttp
                ? EchoErrorCode.networkError
                : EchoErrorCode.storageError,
            message: isRemoteHttp
                ? '提取远程/SMB 音轨长时间无进展，已自动中止，请检查网络后重试'
                : '读取原视频音轨超时无进展，请重试或手动微调延迟',
            cause: e,
          ),
        'READ_FAILED' => EchoError(
            code: isRemoteHttp
                ? EchoErrorCode.networkError
                : EchoErrorCode.storageError,
            message: isRemoteHttp
                ? '读取远程/SMB 音轨中途中断，请检查网络后重试'
                : '读取原视频音轨中途失败',
            cause: e,
          ),
        'AUDIO_OUTPUT_UNAVAILABLE' => EchoError(
            code: EchoErrorCode.unknown,
            message: '系统音频解码输出组件不可用，请手动微调延迟',
            cause: e,
          ),
        'NO_AUDIO_STREAM' => EchoError(
            code: EchoErrorCode.notFound,
            message: '原视频文件中未检测到可用音轨',
            cause: e,
          ),
        'DECODE_TYPE_FAILED' => EchoError(
            code: EchoErrorCode.unknown,
            message: '当前视频音频编码暂不支持原生解码自动对齐',
            cause: e,
          ),
        'EMPTY_ENVELOPE' || 'EMPTY_PCM' => EchoError(
            code: EchoErrorCode.unknown,
            message: '未从原视频音轨中解码到有效音频帧',
            cause: e,
          ),
        'MF_INIT_FAILED' || 'MPV_NOT_FOUND' || 'MPV_INIT_FAILED' => EchoError(
            code: EchoErrorCode.unknown,
            message: '系统媒体解码组件初始化失败',
            cause: e,
          ),
        'INVALID_ARGS' => EchoError(
            code: EchoErrorCode.invalidInput,
            message: '音频特征提取参数无效',
            cause: e,
          ),
        _ => EchoError(
            code: EchoErrorCode.unknown,
            message: (e.message != null && e.message!.isNotEmpty)
                ? e.message!
                : '当前视频音频编码暂不支持自动对齐，请手动微调延迟',
            cause: e,
          ),
      };

  Future<bool> _tryFfmpegPcm16File(
    String sourcePath, {
    required String outputPath,
    int startMs = 0,
    required int maxDurationMs,
    CancelToken? cancelToken,
  }) async {
    try {
      final args = <String>[
        '-v',
        'error',
        '-y',
        if (startMs > 0) ...<String>[
          '-ss',
          (startMs / 1000.0).toStringAsFixed(3),
        ],
        '-i',
        sourcePath,
        if (maxDurationMs > 0) ...<String>[
          '-t',
          (maxDurationMs / 1000.0).toStringAsFixed(3),
        ],
        '-vn',
        '-ac',
        '1',
        '-ar',
        '16000',
        '-f',
        's16le',
        outputPath,
      ];
      final proc = await Process.start('ffmpeg', args);
      while (true) {
        if (cancelToken?.isCancelled ?? false) {
          proc.kill();
          return false;
        }
        final done = await Future.any<bool>(<Future<bool>>[
          proc.exitCode.then((c) => c == 0),
          Future<bool>.delayed(const Duration(milliseconds: 200), () => false),
        ]);
        if (done) break;
        final exitCode = await proc.exitCode.timeout(
          const Duration(milliseconds: 50),
          onTimeout: () => -999,
        );
        if (exitCode != -999) {
          return exitCode == 0 &&
              File(outputPath).existsSync() &&
              File(outputPath).lengthSync() > 1600;
        }
      }
      final out = File(outputPath);
      return out.existsSync() && out.lengthSync() > 1600;
    } catch (_) {
      return false;
    }
  }
}
