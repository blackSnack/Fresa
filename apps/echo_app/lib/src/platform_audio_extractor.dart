import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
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
