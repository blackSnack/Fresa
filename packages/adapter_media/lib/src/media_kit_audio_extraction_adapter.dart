import 'dart:async';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'mpv_audio_filter_builder.dart';

typedef MediaAssetBytesLoader = Future<Uint8List> Function(String assetPath);

typedef BookmarkAccessRelease = Future<void> Function();

typedef BookmarkAccessHandleTuple = ({
  String resolvedPath,
  BookmarkAccessRelease release,
});

/// Optional iOS Security-Scoped Bookmark resolver callback keeping
/// `adapter_media` independent of `engine_vfs`.
typedef MediaBookmarkAccessResolver
    = Future<Result<BookmarkAccessHandleTuple, EchoError>> Function(
  String bookmarkUri,
);

/// Optional loopback SMB proxy URI refresher callback keeping `adapter_media`
/// independent of `adapter_sources`.
typedef MediaLoopbackUriRefresher = Future<String?> Function(
  String uri, {
  bool forceRebind,
});

/// Concrete `MethodChannel('app.echospeak/media_extractor')` implementation of
/// [AudioExtractionPort].
///
/// Forwards `httpHeaders`, `audioTrackId`, `delayMs`, `gainDb`, and
/// `preventClipping` straight to the Windows (`libmpv -> DSP -> MF AAC-LC M4A`)
/// and iOS native extraction pipelines with zero silent stub fallback.
final class PlatformAudioExtractionAdapter implements AudioExtractionPort {
  PlatformAudioExtractionAdapter({
    MethodChannel? channel,
    Directory? tempDirectory,
    MediaAssetBytesLoader? assetBytesLoader,
    MediaBookmarkAccessResolver? bookmarkResolver,
    MediaLoopbackUriRefresher? loopbackUriRefresher,
    required bool supportsNative,
    this.channelTimeout = const Duration(seconds: 60),
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/media_extractor'),
        _tempDirectory = tempDirectory,
        _assetBytesLoader = assetBytesLoader ?? _defaultLoadAssetBytes,
        _bookmarkResolver = bookmarkResolver,
        _loopbackUriRefresher = loopbackUriRefresher,
        _supportsNative = supportsNative;

  static const String bookmarkSchemePrefix =
      MediaSourceHandle.localBookmarkSchemePrefix;

  final MethodChannel _channel;
  final Directory? _tempDirectory;
  final MediaAssetBytesLoader _assetBytesLoader;
  final MediaBookmarkAccessResolver? _bookmarkResolver;
  final MediaLoopbackUriRefresher? _loopbackUriRefresher;
  final bool _supportsNative;
  final Duration channelTimeout;

  static int _seq = 0;

  static bool _isLoopbackHttpUri(String uri) {
    final parsed = Uri.tryParse(uri);
    return parsed != null &&
        parsed.scheme == 'http' &&
        parsed.host == '127.0.0.1';
  }

  static bool _isRetryableLoopbackErrorCode(String code) =>
      code == 'SOURCE_OPEN_FAILED' ||
      code == 'MPV_LOAD_FAILED' ||
      code == 'OPEN_TIMEOUT' ||
      code == 'READ_FAILED' ||
      code == 'READ_TIMEOUT';

  static bool _isRemoteSource(MediaSourceHandle source) {
    if (source.uri.startsWith('http://') || source.uri.startsWith('https://')) {
      return true;
    }
    return source.scheme == MediaSourceScheme.smb ||
        source.scheme == MediaSourceScheme.webdav ||
        source.scheme == MediaSourceScheme.rss ||
        source.scheme == MediaSourceScheme.stream;
  }

  Future<Result<String, EchoError>> _refreshLoopbackUriSafely(
    String uri, {
    required bool forceRebind,
  }) async {
    final refresher = _loopbackUriRefresher;
    if (refresher == null || !_isLoopbackHttpUri(uri)) {
      return Ok<String, EchoError>(uri);
    }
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

  static Future<Uint8List> _defaultLoadAssetBytes(String assetPath) async {
    final data = await rootBundle.load(assetPath);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Directory _resolveTempDir() {
    final base = _tempDirectory ??
        Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}echo_clip_tmp',
        );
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
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
      );
    }
    final validation = request.validate();
    if (validation.isErr) {
      return Err<ExtractedAudioClip, EchoError>(validation.errorOrNull!);
    }
    if (!_supportsNative) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '当前平台暂不支持原生 M4A 音频剥离',
        ),
      );
    }

    File? tempSourceFile;
    File? tempOutputFile;
    BookmarkAccessRelease? releaseBookmark;
    try {
      onProgress?.call(
        const TaskProgress(completed: 1, total: 3, message: '正在准备媒体源'),
      );

      final tmpDir = _resolveTempDir();
      final sourceUri = request.source.uri;
      var effectivePath = sourceUri;

      if (_isAssetUri(sourceUri)) {
        final assetKey = _normalizeAssetKey(sourceUri);
        final assetBytes = await _assetBytesLoader(assetKey);
        if (cancelToken?.isCancelled ?? false) {
          return const Err<ExtractedAudioClip, EchoError>(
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
      } else if (MediaSourceHandle.isManagedLocalReference(sourceUri) &&
          _bookmarkResolver != null) {
        final accessRes = await _bookmarkResolver(sourceUri);
        if (accessRes.isErr) {
          return Err<ExtractedAudioClip, EchoError>(accessRes.errorOrNull!);
        }
        final access = accessRes.valueOrNull!;
        releaseBookmark = access.release;
        effectivePath = access.resolvedPath;
      } else if (!sourceUri.startsWith('http://') &&
          !sourceUri.startsWith('https://')) {
        if (!File(sourceUri).existsSync()) {
          return Err<ExtractedAudioClip, EchoError>(
            EchoError(
              code: EchoErrorCode.fileMoved,
              message: '找不到原媒体文件：$sourceUri',
            ),
          );
        }
      }

      if (_isLoopbackHttpUri(effectivePath) && _loopbackUriRefresher != null) {
        final refreshedRes = await _refreshLoopbackUriSafely(
          effectivePath,
          forceRebind: false,
        );
        if (refreshedRes.isErr) {
          return Err<ExtractedAudioClip, EchoError>(refreshedRes.errorOrNull!);
        }
        effectivePath = refreshedRes.valueOrNull!;
      }

      if (cancelToken?.isCancelled ?? false) {
        return const Err<ExtractedAudioClip, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
        );
      }

      onProgress?.call(
        const TaskProgress(completed: 2, total: 3, message: '正在编码 M4A 切片'),
      );

      final safeTrackId =
          MpvAudioFilterBuilder.sanitizeAudioTrackId(request.audioTrackId);

      Future<Map<String, Object?>?> invokeOnce(String targetPath) async {
        final seqId = _seq++;
        final extractionId =
            'clip_extract_${DateTime.now().microsecondsSinceEpoch}_$seqId';
        final outFile = File(
          '${tmpDir.path}${Platform.pathSeparator}'
          'clip_out_${DateTime.now().microsecondsSinceEpoch}_$seqId.m4a',
        );
        tempOutputFile = outFile;
        return _invokeExtractClipWithCancel(
          extractionId: extractionId,
          outputFileToCleanupOnLateFinish: outFile,
          arguments: <String, Object?>{
            'extractionId': extractionId,
            'sourcePath': targetPath,
            'startMs': request.startMs,
            'endMs': request.endMs,
            'outputPath': outFile.path,
            if (request.source.httpHeaders.isNotEmpty)
              'httpHeaders':
                  Map<String, String>.from(request.source.httpHeaders),
            if (safeTrackId != null) 'audioTrackId': safeTrackId,
            'delayMs': request.delayMs,
            'gainDb': request.gainDb,
            'preventClipping': request.preventClipping,
            'targetBitrateBps': request.targetBitrateBps,
            'sampleRateHz': request.sampleRateHz,
            'channels': request.channels,
          },
          cancelToken: cancelToken,
        );
      }

      final extractSw = Stopwatch()..start();
      Map<String, Object?>? raw;
      try {
        raw = await invokeOnce(effectivePath);
      } on PlatformException catch (e) {
        final canRetryLoopback = _loopbackUriRefresher != null &&
            _isLoopbackHttpUri(effectivePath) &&
            _isRetryableLoopbackErrorCode(e.code) &&
            !(cancelToken?.isCancelled ?? false);
        if (!canRetryLoopback) rethrow;
        try {
          if (tempOutputFile != null && tempOutputFile!.existsSync()) {
            tempOutputFile!.deleteSync();
          }
        } catch (_) {}
        final reboundRes = await _refreshLoopbackUriSafely(
          effectivePath,
          forceRebind: true,
        );
        if (reboundRes.isErr) {
          return Err<ExtractedAudioClip, EchoError>(reboundRes.errorOrNull!);
        }
        effectivePath = reboundRes.valueOrNull!;
        raw = await invokeOnce(effectivePath);
      }

      if (cancelToken?.isCancelled ?? false) {
        return const Err<ExtractedAudioClip, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
        );
      }

      final outFile = tempOutputFile;
      if (outFile == null || !outFile.existsSync()) {
        return const Err<ExtractedAudioClip, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: '未能生成有效的 M4A 切片文件',
          ),
        );
      }

      final bytes = outFile.readAsBytesSync();
      if (!Mp4ContainerHeader.isValidFtypHeader(bytes)) {
        return const Err<ExtractedAudioClip, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: '生成的音频切片缺少合法 MP4/M4A 容器头',
          ),
        );
      }

      final durMs = (raw?['durationMs'] as num?)?.toInt() ??
          (request.endMs - request.startMs).clamp(1, 600000);
      final peakLimited = (raw?['peakLimited'] as bool?) ?? false;
      final openMs = (raw?['openMs'] as num?)?.toInt();
      final seekMs = (raw?['seekMs'] as num?)?.toInt();
      final decodeMs = (raw?['decodeMs'] as num?)?.toInt();
      final encodeMs = (raw?['encodeMs'] as num?)?.toInt();
      final pcmBytes = (raw?['pcmBytes'] as num?)?.toInt();
      debugPrint(
        '[E131_EXTRACT_TIMING] scheme=${request.source.scheme.name} '
        'clipMs=${request.endMs - request.startMs} startMs=${request.startMs} '
        'totalMs=${extractSw.elapsedMilliseconds} openMs=$openMs '
        'seekMs=$seekMs decodeMs=$decodeMs encodeMs=$encodeMs '
        'pcmBytes=$pcmBytes m4aBytes=${bytes.length}',
      );

      onProgress?.call(
        const TaskProgress(
          completed: 3,
          total: 3,
          message: '完成 M4A 音频编码',
          isDone: true,
        ),
      );

      return Ok<ExtractedAudioClip, EchoError>(
        ExtractedAudioClip(
          m4aBytes: bytes,
          durationMs: durMs,
          peakLimited: peakLimited,
        ),
      );
    } on _ExtractionCancelledException {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
      );
    } on TimeoutException catch (e) {
      return Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '音频切片导出超时，请重试',
          cause: e,
        ),
      );
    } on MissingPluginException catch (e) {
      return Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '原生音频切片通道不可用，请检查平台运行环境',
          cause: e,
        ),
      );
    } on PlatformException catch (e) {
      final isRemote = _isRemoteSource(request.source);
      final localized = switch (e.code) {
        'CANCELLED' => '音频剥离已取消',
        'BACKGROUND_EXPIRED' => '锁屏或后台时间过长，切片保存已中止，请返回后重试',
        'SOURCE_OPEN_FAILED' || 'MPV_LOAD_FAILED' =>
          isRemote ? '无法连接远程媒体源进行音频剥离，请检查网络后重试' : '无法打开源媒体文件进行音频剥离',
        'OPEN_TIMEOUT' => '连接媒体源超时，无法提取切片音频，请重试',
        'MPV_SEEK_TIMEOUT' || 'MPV_SEEK_FAILED' => '定位切片位置超时，请重试',
        'READ_TIMEOUT' => '读取或解码切片音频超时，请检查网络后重试',
        'READ_FAILED' => isRemote ? '读取远程媒体音轨中途中断，请重试' : '读取源媒体音轨中途失败',
        'NO_AUDIO_STREAM' => '源媒体文件不包含有效音轨',
        'EMPTY_SEGMENT' || 'EMPTY_PCM' => '所选时间区间未提取到有效音频帧',
        'INVALID_ARGS' => '音频剥离参数无效',
        'MPV_NOT_FOUND' || 'MPV_SYMBOL_MISSING' => 'libmpv 解码组件不可用',
        _ => e.message ?? '音频切片导出失败',
      };
      final errorCode = switch (e.code) {
        'CANCELLED' || 'BACKGROUND_EXPIRED' => EchoErrorCode.cancelled,
        'INVALID_ARGS' => EchoErrorCode.invalidInput,
        'OPEN_TIMEOUT' ||
        'MPV_SEEK_TIMEOUT' ||
        'READ_TIMEOUT' ||
        'READ_FAILED' ||
        'SOURCE_OPEN_FAILED' ||
        'MPV_LOAD_FAILED'
            when isRemote =>
          EchoErrorCode.networkError,
        _ => EchoErrorCode.storageError,
      };
      return Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: errorCode,
          message: localized,
          cause: e,
        ),
      );
    } catch (e) {
      return Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '音频切片剥离异常',
          cause: e,
        ),
      );
    } finally {
      if (releaseBookmark != null) {
        await releaseBookmark();
      }
      try {
        if (tempSourceFile != null && tempSourceFile.existsSync()) {
          tempSourceFile.deleteSync();
        }
      } catch (_) {}
      try {
        final cleanupOut = tempOutputFile;
        if (cleanupOut != null && cleanupOut.existsSync()) {
          cleanupOut.deleteSync();
        }
      } catch (_) {}
    }
  }

  void _notifyNativeCancel(String extractionId) {
    unawaited(
      _channel
          .invokeMethod<void>(
            'cancelExtraction',
            <String, Object?>{'extractionId': extractionId},
          )
          .catchError((_) {}),
    );
  }

  Future<Map<String, Object?>?> _invokeExtractClipWithCancel({
    required String extractionId,
    required Map<String, Object?> arguments,
    File? outputFileToCleanupOnLateFinish,
    CancelToken? cancelToken,
  }) async {
    final raceCompleter = Completer<Map<String, Object?>?>();
    void onCancelled() {
      _notifyNativeCancel(extractionId);
      if (!raceCompleter.isCompleted) {
        raceCompleter.completeError(const _ExtractionCancelledException());
      }
    }

    cancelToken?.addListener(onCancelled);
    if (cancelToken?.isCancelled ?? false) {
      cancelToken?.removeListener(onCancelled);
      throw const _ExtractionCancelledException();
    }

    void cleanupLateOutput() {
      final file = outputFileToCleanupOnLateFinish;
      if (file == null) return;
      try {
        if (file.existsSync()) {
          file.deleteSync();
        }
      } catch (_) {}
    }

    unawaited(
      _channel
          .invokeMapMethod<String, Object?>('extractClipToM4a', arguments)
          .timeout(channelTimeout)
          .then(
        (value) {
          if (!raceCompleter.isCompleted) {
            raceCompleter.complete(value);
          } else {
            cleanupLateOutput();
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (error is TimeoutException) {
            _notifyNativeCancel(extractionId);
          }
          if (!raceCompleter.isCompleted) {
            raceCompleter.completeError(error, stackTrace);
          } else {
            cleanupLateOutput();
          }
        },
      ),
    );

    try {
      return await raceCompleter.future;
    } finally {
      cancelToken?.removeListener(onCancelled);
    }
  }

  @override
  Future<Result<ExtractedPcmAudio, EchoError>> extractPcm16(
    PcmExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedPcmAudio, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'PCM 解码已取消'),
      );
    }
    final validation = request.validate();
    if (validation.isErr) {
      return Err<ExtractedPcmAudio, EchoError>(validation.errorOrNull!);
    }
    if (!_supportsNative) {
      return const Err<ExtractedPcmAudio, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '当前平台暂不支持原生 PCM 解码',
        ),
      );
    }

    BookmarkAccessRelease? releaseBookmark;
    try {
      onProgress?.call(
        const TaskProgress(completed: 1, total: 2, message: '正在解码音轨 PCM'),
      );
      final sourceUri = request.source.uri;
      var effectivePath = sourceUri;
      if (MediaSourceHandle.isManagedLocalReference(sourceUri) &&
          _bookmarkResolver != null) {
        final accessRes = await _bookmarkResolver(sourceUri);
        if (accessRes.isErr) {
          return Err<ExtractedPcmAudio, EchoError>(accessRes.errorOrNull!);
        }
        final access = accessRes.valueOrNull!;
        releaseBookmark = access.release;
        effectivePath = access.resolvedPath;
      }

      if (cancelToken?.isCancelled ?? false) {
        return const Err<ExtractedPcmAudio, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: 'PCM 解码已取消'),
        );
      }

      final safeTrackId =
          MpvAudioFilterBuilder.sanitizeAudioTrackId(request.audioTrackId);
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'extractPcm16ToFile',
        <String, Object?>{
          'sourcePath': effectivePath,
          'outputPath': request.outputPath,
          'sampleRate': request.sampleRateHz,
          'maxDurationMs': request.maxDurationMs,
          if (request.source.httpHeaders.isNotEmpty)
            'httpHeaders': Map<String, String>.from(request.source.httpHeaders),
          if (safeTrackId != null) 'audioTrackId': safeTrackId,
          'delayMs': request.delayMs,
          'gainDb': request.gainDb,
          'preventClipping': request.preventClipping,
        },
      );
      final byteLength = (raw?['byteLength'] as num?)?.toInt() ?? 0;
      if (!File(request.outputPath).existsSync() || byteLength <= 0) {
        return const Err<ExtractedPcmAudio, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: '未能解码到有效 PCM 音频数据',
          ),
        );
      }
      final peakLimited = (raw?['peakLimited'] as bool?) ?? false;
      onProgress?.call(
        const TaskProgress(
          completed: 2,
          total: 2,
          message: '完成 PCM 解码',
          isDone: true,
        ),
      );
      return Ok<ExtractedPcmAudio, EchoError>(
        ExtractedPcmAudio(
          outputPath: request.outputPath,
          sampleRateHz: (raw?['sampleRate'] as num?)?.toInt() ??
              request.sampleRateHz,
          byteLength: byteLength,
          peakLimited: peakLimited,
        ),
      );
    } on MissingPluginException catch (e) {
      return Err<ExtractedPcmAudio, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '原生 PCM 解码通道不可用',
          cause: e,
        ),
      );
    } on PlatformException catch (e) {
      return Err<ExtractedPcmAudio, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: e.message ?? 'PCM 音频解码失败',
          cause: e,
        ),
      );
    } catch (e) {
      return Err<ExtractedPcmAudio, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'PCM 音频解码异常',
          cause: e,
        ),
      );
    } finally {
      if (releaseBookmark != null) {
        await releaseBookmark();
      }
    }
  }
}

final class _ExtractionCancelledException implements Exception {
  const _ExtractionCancelledException();
}

/// Bridges [AudioExtractionPort] to the legacy [AudioExtractor] interface used
/// by `ClipRepository` so WebDAV headers and per-track adjustments pass through.
final class AudioExtractionPortAdapter implements AudioExtractor {
  const AudioExtractionPortAdapter(this.port);

  final AudioExtractionPort port;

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
  }) async {
    final sourceRes = MediaSourceHandle.create(
      uri: sourceUri,
      scheme: MpvAudioFilterBuilder.inferScheme(sourceUri),
      httpHeaders: httpHeaders ?? const <String, String>{},
    );
    if (sourceRes.isErr) {
      return Err<ExtractedClipMedia, EchoError>(sourceRes.errorOrNull!);
    }
    final res = await port.extractClip(
      AudioExtractionRequest(
        source: sourceRes.valueOrNull!,
        startMs: startMs,
        endMs: endMs,
        audioTrackId: audioTrackId,
        delayMs: delayMs,
        gainDb: gainDb,
        preventClipping: preventClipping,
      ),
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    return res.fold(
      onOk: (clip) => Ok<ExtractedClipMedia, EchoError>(
        ExtractedClipMedia(
          m4aBytes: clip.m4aBytes,
          durationMs: clip.durationMs,
          mimeType: clip.mimeType,
          extension: clip.extension,
          thumbJpegBytes: clip.thumbJpegBytes,
        ),
      ),
      onErr: (err) => Err<ExtractedClipMedia, EchoError>(err),
    );
  }
}
