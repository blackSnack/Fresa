import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter/services.dart';

import 'silero_vad_runner.dart';

typedef AssetBytesLoader = Future<Uint8List> Function(String assetPath);

/// Native `MethodChannel('app.echospeak/media_extractor')` audio clipper
/// backed by Windows Media Foundation (`IMFSourceReader` -> AAC/M4A
/// `IMFSinkWriter`) and iOS `AVAssetExportSession`.
final class PlatformAudioExtractor implements AudioExtractor {
  PlatformAudioExtractor({
    MethodChannel? channel,
    Directory? tempDirectory,
    AssetBytesLoader? assetBytesLoader,
    SecurityBookmarkService? bookmarkService,
    AudioExtractor? fallback,
    bool? isSupportedPlatformOverride,
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/media_extractor'),
        _tempDirectory = tempDirectory,
        _assetBytesLoader = assetBytesLoader ?? _defaultLoadAssetBytes,
        _bookmarkService = bookmarkService,
        _fallback = fallback,
        _supportsNative =
            isSupportedPlatformOverride ?? (Platform.isWindows || Platform.isIOS);

  final MethodChannel _channel;
  final Directory? _tempDirectory;
  final AssetBytesLoader _assetBytesLoader;
  final SecurityBookmarkService? _bookmarkService;
  final AudioExtractor? _fallback;
  final bool _supportsNative;

  static int _seq = 0;

  static Future<Uint8List> _defaultLoadAssetBytes(String assetPath) async {
    final data = await rootBundle.load(assetPath);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Directory _resolveTempDir() {
    final base = _tempDirectory ??
        Directory('${Directory.systemTemp.path}${Platform.pathSeparator}echo_clip_tmp');
    if (!base.existsSync()) {
      base.createSync(recursive: true);
    }
    return base;
  }

  static bool _isAssetUri(String uri) =>
      uri.startsWith('asset:///') || uri.startsWith('assets/');

  static String _normalizeAssetKey(String uri) {
    if (uri.startsWith('asset:///')) {
      return uri.substring('asset:///'.length);
    }
    if (uri.startsWith('/')) {
      return uri.substring(1);
    }
    return uri;
  }

  @override
  Future<Result<ExtractedClipMedia, EchoError>> extractClip({
    required String sourceUri,
    required int startMs,
    required int endMs,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedClipMedia, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
      );
    }
    if (endMs <= startMs) {
      return const Err<ExtractedClipMedia, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '结束时间必须大于开始时间'),
      );
    }
    if (!_supportsNative) {
      if (_fallback != null) {
        return _fallback.extractClip(
          sourceUri: sourceUri,
          startMs: startMs,
          endMs: endMs,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
      }
      return const Err<ExtractedClipMedia, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '当前平台暂不支持原生 M4A 音频剥离',
        ),
      );
    }

    File? tempSourceFile;
    File? tempOutputFile;
    BookmarkAccessHandle? bookmarkHandle;
    try {
      onProgress?.call(
        const TaskProgress(completed: 1, total: 3, message: '正在准备媒体源'),
      );

      final tmpDir = _resolveTempDir();
      var effectivePath = sourceUri;

      if (_isAssetUri(sourceUri)) {
        final assetKey = _normalizeAssetKey(sourceUri);
        final assetBytes = await _assetBytesLoader(assetKey);
        if (cancelToken?.isCancelled ?? false) {
          return const Err<ExtractedClipMedia, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
          );
        }
        final ext = assetKey.contains('.') ? assetKey.split('.').last : 'mp4';
        tempSourceFile = File(
          '${tmpDir.path}${Platform.pathSeparator}'
          'clip_src_${DateTime.now().microsecondsSinceEpoch}_${_seq++}.$ext',
        );
        tempSourceFile.writeAsBytesSync(assetBytes, flush: true);
        effectivePath = tempSourceFile.path;
      } else if (sourceUri.startsWith(SecurityBookmarkService.schemePrefix) &&
          _bookmarkService != null) {
        final accessRes = await _bookmarkService.acquireAccess(sourceUri);
        if (accessRes.isErr) {
          return Err<ExtractedClipMedia, EchoError>(accessRes.errorOrNull!);
        }
        bookmarkHandle = accessRes.valueOrNull!;
        effectivePath = bookmarkHandle.resolvedPath;
      } else if (!sourceUri.startsWith('http://') &&
          !sourceUri.startsWith('https://')) {
        if (!File(sourceUri).existsSync()) {
          return Err<ExtractedClipMedia, EchoError>(
            EchoError(
              code: EchoErrorCode.fileMoved,
              message: '找不到原媒体文件：$sourceUri',
            ),
          );
        }
      }

      if (cancelToken?.isCancelled ?? false) {
        return const Err<ExtractedClipMedia, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
        );
      }

      onProgress?.call(
        const TaskProgress(completed: 2, total: 3, message: '正在编码 M4A 切片'),
      );

      tempOutputFile = File(
        '${tmpDir.path}${Platform.pathSeparator}'
        'clip_out_${DateTime.now().microsecondsSinceEpoch}_${_seq++}.m4a',
      );

      final raw = await _channel.invokeMapMethod<String, Object?>(
        'extractClipToM4a',
        <String, Object?>{
          'sourcePath': effectivePath,
          'startMs': startMs,
          'endMs': endMs,
          'outputPath': tempOutputFile.path,
        },
      );

      if (cancelToken?.isCancelled ?? false) {
        return const Err<ExtractedClipMedia, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
        );
      }

      if (!tempOutputFile.existsSync()) {
        return const Err<ExtractedClipMedia, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: '未能生成有效的 M4A 切片文件',
          ),
        );
      }

      final bytes = tempOutputFile.readAsBytesSync();
      if (!AudioContainerValidator.isValidMp4FtypHeader(bytes)) {
        return const Err<ExtractedClipMedia, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: '生成的音频切片缺少合法 MP4/M4A 容器头',
          ),
        );
      }

      final durMs = (raw?['durationMs'] as num?)?.toInt() ??
          (endMs - startMs).clamp(1, 600000);

      onProgress?.call(
        const TaskProgress(
          completed: 3,
          total: 3,
          message: '完成 M4A 音频编码',
          isDone: true,
        ),
      );

      return Ok<ExtractedClipMedia, EchoError>(
        ExtractedClipMedia(
          m4aBytes: bytes,
          durationMs: durMs,
        ),
      );
    } on MissingPluginException catch (e) {
      if (_fallback != null) {
        return _fallback.extractClip(
          sourceUri: sourceUri,
          startMs: startMs,
          endMs: endMs,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
      }
      return Err<ExtractedClipMedia, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '原生音频切片通道不可用，请检查平台运行环境',
          cause: e,
        ),
      );
    } on PlatformException catch (e) {
      final localized = switch (e.code) {
        'SOURCE_OPEN_FAILED' => '无法打开源媒体文件进行音频剥离',
        'NO_AUDIO_STREAM' => '源媒体文件不包含有效音轨',
        'EMPTY_SEGMENT' => '所选时间区间未提取到有效音频帧',
        'INVALID_ARGS' => '音频剥离时间参数无效',
        _ => e.message ?? '音频切片导出失败',
      };
      return Err<ExtractedClipMedia, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: localized,
          cause: e,
        ),
      );
    } catch (e) {
      return Err<ExtractedClipMedia, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '音频切片剥离异常',
          cause: e,
        ),
      );
    } finally {
      if (bookmarkHandle != null) {
        await bookmarkHandle.release();
      }
      try {
        if (tempSourceFile != null && tempSourceFile.existsSync()) {
          tempSourceFile.deleteSync();
        }
      } catch (_) {}
      try {
        if (tempOutputFile != null && tempOutputFile.existsSync()) {
          tempOutputFile.deleteSync();
        }
      } catch (_) {}
    }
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

  static String _cacheKeyFor(String path, int frameMs) {
    var sig = '$path|$frameMs';
    try {
      final f = File(path);
      if (f.existsSync()) {
        final stat = f.statSync();
        sig = '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}|$frameMs';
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
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err(
        EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
      );
    }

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
              'vad_${_cacheKeyFor(effectivePath, frameMs)}.json',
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

        if (!pcmReady &&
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

      // Fallback: native dB-scale energy envelope.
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
          return Ok(AudioSpeechEnvelope(frameMs: actualFrameMs, levels: levels));
        }
      } on MissingPluginException {
        // Fall through to error message.
      } on PlatformException catch (e) {
        lastNativeError ??= _localizeNativeError(e);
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
