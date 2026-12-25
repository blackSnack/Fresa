import 'dart:convert';
import 'dart:io';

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

/// Platform speech-activity extractor for automatic `audio <-> subtitle` sync.
///
/// Pipeline:
/// 1. Full-format 16 kHz mono s16le PCM decode via native `extractPcm16ToFile`
///    (Windows `libmpv-2.dll` with MF fallback; iOS `AVAssetReader`), with
///    optional desktop `ffmpeg` fallback.
/// 2. Offline bundled **Silero VAD** (`sherpa_onnx` + `silero_vad.onnx`) run
///    in a background `Isolate` with disk caching keyed by `(path, size, mtime)`.
/// 3. Falls back cleanly to native dB energy envelope (`extractAudioEnvelope`)
///    if the ONNX runtime cannot load on an unsupported environment.
final class PlatformAudioEnvelopeExtractor
    implements MediaAudioEnvelopeExtractor {
  PlatformAudioEnvelopeExtractor({
    MethodChannel? channel,
    SecurityBookmarkService? bookmarkService,
    Directory? cacheDirectory,
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/media_extractor'),
        _bookmarkService = bookmarkService,
        _cacheDirectory = cacheDirectory;

  final MethodChannel _channel;
  final SecurityBookmarkService? _bookmarkService;
  final Directory? _cacheDirectory;
  static int _seq = 0;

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
  }) {
    final normalizedTrack =
        MpvAudioFilterBuilder.sanitizeAudioTrackId(audioTrackId) ?? 'default';
    final clampedDelay = AudioTrackConfig.clampDelayMs(delayMs);
    final clampedGain = AudioTrackConfig.clampGainDb(gainDb);
    var sig = '$path|$frameMs|$normalizedTrack|$clampedDelay|$clampedGain';
    try {
      final f = File(path);
      if (f.existsSync()) {
        final stat = f.statSync();
        sig =
            '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}|$frameMs|'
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
  }) =>
      _cacheKeyFor(
        path,
        frameMs,
        audioTrackId: audioTrackId,
        delayMs: delayMs,
        gainDb: gainDb,
      );

  AudioSpeechEnvelope? _loadCachedEnvelope(File cacheFile, int frameMs) {
    if (!cacheFile.existsSync()) return null;
    try {
      final decoded = jsonDecode(cacheFile.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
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
        'durationMs': env.durationMs,
        'spans': env.speechSpans.map((s) => s.toJson()).toList(growable: false),
      });
      cacheFile.writeAsStringSync(encoded, flush: true);
    } catch (_) {}
  }

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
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
      if (sourceUri.startsWith(SecurityBookmarkService.schemePrefix) &&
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
      if (!isHttp && !File(effectivePath).existsSync()) {
        return const Err(
          EchoError(
            code: EchoErrorCode.fileMoved,
            message: '找不到原视频文件，无法执行音频对齐',
          ),
        );
      }

      final cacheDir = _resolveCacheDir();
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
      String? lastNativeError;
      try {
        onProgress?.call(
          const TaskProgress(completed: 1, total: 3, message: '正在解码全片音轨…'),
        );
        tempPcm = File(
          '${cacheDir.path}${Platform.pathSeparator}'
          'align_pcm_${DateTime.now().microsecondsSinceEpoch}_${_seq++}.pcm',
        );
        var pcmReady = false;
        try {
          final pcmRes = await _channel.invokeMapMethod<String, Object?>(
            'extractPcm16ToFile',
            <String, Object?>{
              'sourcePath': effectivePath,
              'outputPath': tempPcm.path,
              'sampleRate': 16000,
              'maxDurationMs': maxDurationMs,
              if (safeTrackId != null) 'audioTrackId': safeTrackId,
              'delayMs': delayMs,
              'gainDb': gainDb,
              'preventClipping': true,
            },
          );
          final byteLen = (pcmRes?['byteLength'] as num?)?.toInt() ?? 0;
          pcmReady = tempPcm.existsSync() && byteLen > 0;
        } on MissingPluginException {
          pcmReady = false;
        } on PlatformException catch (e) {
          lastNativeError = _localizeNativeError(e);
          pcmReady = false;
        }

        if (cancelToken?.isCancelled ?? false) {
          return const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
          );
        }

        // Never silently fall back to an untargeted default stream when an
        // explicit audio track or timeline delay/gain adjustment was requested (D9).
        if (!pcmReady &&
            !hasExplicitTrackAdjustments &&
            (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
          pcmReady = await _tryFfmpegPcm16File(
            effectivePath,
            outputPath: tempPcm.path,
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
            final modelFile = await ensureSileroVadModelFile(
              modelCacheDir: cacheDir,
            );
            final env = await runSileroVadOnPcm16File(
              pcmPath: tempPcm.path,
              modelPath: modelFile.path,
              isWindows: Platform.isWindows,
              sampleRate: 16000,
              frameMs: frameMs,
            );
            if (cancelToken?.isCancelled ?? false) {
              return const Err(
                EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
              );
            }
            if (env.levels.isNotEmpty) {
              if (cacheFile != null) _saveCachedEnvelope(cacheFile, env);
              onProgress?.call(
                const TaskProgress(
                  completed: 3,
                  total: 3,
                  message: '人声识别完成，正在动态对齐…',
                  isDone: true,
                ),
              );
              return Ok(env);
            }
          } catch (_) {
            // Fall through to legacy dB envelope if ONNX runtime cannot load.
          }
        }
      } finally {
        try {
          if (tempPcm != null && tempPcm.existsSync()) {
            tempPcm.deleteSync();
          }
        } catch (_) {}
      }

      // Fallback: native dB-scale energy envelope only when no explicit track
      // selection or delay/gain adjustment was requested (D9).
      if (!hasExplicitTrackAdjustments) {
        try {
          final raw = await _channel.invokeMapMethod<String, Object?>(
            'extractAudioEnvelope',
            <String, Object?>{
              'sourcePath': effectivePath,
              'frameMs': frameMs,
              'maxDurationMs': maxDurationMs > 0 ? maxDurationMs : 600000,
            },
          );
          if (cancelToken?.isCancelled ?? false) {
            return const Err(
              EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
            );
          }
          final levels = raw?['levels'];
          final actualFrameMs = (raw?['frameMs'] as num?)?.toInt() ?? frameMs;
          if (levels is Uint8List && levels.isNotEmpty) {
            return Ok(
              AudioSpeechEnvelope(frameMs: actualFrameMs, levels: levels),
            );
          }
        } on MissingPluginException {
          // Fall through to error message.
        } on PlatformException catch (e) {
          lastNativeError ??= _localizeNativeError(e);
        }
      }

      return Err(
        EchoError(
          code: EchoErrorCode.unknown,
          message: lastNativeError ?? '当前视频音频编码暂不支持自动对齐，请手动微调延迟',
        ),
      );
    } finally {
      if (bookmarkHandle != null) {
        await bookmarkHandle.release();
      }
    }
  }

  static String? _localizeNativeError(PlatformException e) => switch (e.code) {
        'SOURCE_OPEN_FAILED' => '无法打开原视频文件以提取音轨特征',
        'NO_AUDIO_STREAM' => '原视频文件中未检测到可用音轨',
        'DECODE_TYPE_FAILED' => '当前视频音频编码暂不支持原生解码自动对齐',
        'EMPTY_ENVELOPE' || 'EMPTY_PCM' => '未从原视频音轨中解码到有效音频帧',
        'MF_INIT_FAILED' => '系统媒体解码组件初始化失败',
        'INVALID_ARGS' => '音频特征提取参数无效',
        _ => (e.message != null && e.message!.isNotEmpty) ? e.message : null,
      };

  Future<bool> _tryFfmpegPcm16File(
    String sourcePath, {
    required String outputPath,
    required int maxDurationMs,
    CancelToken? cancelToken,
  }) async {
    try {
      final args = <String>[
        '-v',
        'error',
        '-y',
        if (maxDurationMs > 0) ...<String>[
          '-t',
          '${(maxDurationMs / 1000.0).ceil()}',
        ],
        '-i',
        sourcePath,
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
