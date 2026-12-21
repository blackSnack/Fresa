import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter/services.dart';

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
        final resolved = await _bookmarkService.resolveBookmark(sourceUri);
        if (resolved.isErr) {
          return Err<ExtractedClipMedia, EchoError>(resolved.errorOrNull!);
        }
        effectivePath = resolved.valueOrNull!.resolvedPath;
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

/// Platform speech-envelope extractor for automatic `audio <-> subtitle` sync.
///
/// Uses Windows Media Foundation / iOS AVAssetReader via
/// `app.echospeak/media_extractor`, with an optional `ffmpeg` CLI fallback on
/// desktop when encountering codecs (e.g. Opus/DTS in MKV) not decoded by MF.
final class PlatformAudioEnvelopeExtractor
    implements MediaAudioEnvelopeExtractor {
  PlatformAudioEnvelopeExtractor({
    MethodChannel? channel,
    SecurityBookmarkService? bookmarkService,
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/media_extractor'),
        _bookmarkService = bookmarkService;

  final MethodChannel _channel;
  final SecurityBookmarkService? _bookmarkService;

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 600000,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err(
        EchoError(code: EchoErrorCode.cancelled, message: '音频对齐已取消'),
      );
    }

    var effectivePath = sourceUri;
    if (sourceUri.startsWith(SecurityBookmarkService.schemePrefix) &&
        _bookmarkService != null) {
      final resolved = await _bookmarkService.resolveBookmark(sourceUri);
      if (resolved.isErr) {
        return Err(resolved.errorOrNull!);
      }
      effectivePath = resolved.valueOrNull!.resolvedPath;
    }

    if (effectivePath.startsWith('asset:///') ||
        effectivePath.startsWith('assets/')) {
      return const Err(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '内置演示资源暂不支持音频包络对齐，请手动微调延迟',
        ),
      );
    }
    if (!effectivePath.startsWith('http://') &&
        !effectivePath.startsWith('https://') &&
        !File(effectivePath).existsSync()) {
      return const Err(
        EchoError(
          code: EchoErrorCode.fileMoved,
          message: '找不到原视频文件，无法执行音频对齐',
        ),
      );
    }

    String? lastNativeError;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'extractAudioEnvelope',
        <String, Object?>{
          'sourcePath': effectivePath,
          'frameMs': frameMs,
          'maxDurationMs': maxDurationMs,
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
      // Fall through to ffmpeg check on desktop.
    } on PlatformException catch (e) {
      lastNativeError = switch (e.code) {
        'SOURCE_OPEN_FAILED' => '无法打开原视频文件以提取音轨特征',
        'NO_AUDIO_STREAM' => '原视频文件中未检测到可用音轨',
        'DECODE_TYPE_FAILED' => '当前视频音频编码暂不支持原生解码自动对齐',
        'EMPTY_ENVELOPE' => '未从原视频音轨中解码到有效音频帧',
        'MF_INIT_FAILED' => '系统媒体解码组件初始化失败',
        'INVALID_ARGS' => '音频特征提取参数无效',
        _ => (e.message != null && e.message!.isNotEmpty) ? e.message : null,
      };
    }

    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      final ff = await _tryFfmpegEnvelope(
        effectivePath,
        frameMs: frameMs,
        maxDurationMs: maxDurationMs,
        cancelToken: cancelToken,
      );
      if (ff != null) return Ok(ff);
    }

    return Err(
      EchoError(
        code: EchoErrorCode.unknown,
        message: lastNativeError ?? '当前视频音频编码暂不支持自动对齐，请手动微调延迟',
      ),
    );
  }

  Future<AudioSpeechEnvelope?> _tryFfmpegEnvelope(
    String sourcePath, {
    required int frameMs,
    required int maxDurationMs,
    CancelToken? cancelToken,
  }) async {
    try {
      final maxSec = (maxDurationMs / 1000.0).ceil();
      final proc = await Process.start('ffmpeg', <String>[
        '-v',
        'error',
        '-t',
        '$maxSec',
        '-i',
        sourcePath,
        '-vn',
        '-ac',
        '1',
        '-ar',
        '8000',
        '-f',
        's16le',
        'pipe:1',
      ]);
      final builder = BytesBuilder(copy: false);
      await for (final chunk in proc.stdout) {
        if (cancelToken?.isCancelled ?? false) {
          proc.kill();
          return null;
        }
        builder.add(chunk);
      }
      final code = await proc.exitCode;
      if (code != 0) return null;
      final bytes = builder.takeBytes();
      final evenLen = bytes.length & ~1;
      if (evenLen < 1600) return null;
      final samples = bytes.buffer.asInt16List(bytes.offsetInBytes, evenLen ~/ 2);
      final env = AudioSubtitleAligner.envelopeFromPcm16(
        samples,
        sampleRateHz: 8000,
        frameMs: frameMs,
      );
      return env.levels.isEmpty ? null : env;
    } catch (_) {
      return null;
    }
  }
}
