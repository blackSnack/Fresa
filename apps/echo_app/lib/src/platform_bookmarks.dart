import 'dart:async';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter/services.dart';

/// Process memory snapshot reported by iOS Mach `task_vm_info` (`phys_footprint`
/// is the exact accounting metric iOS Jetsam uses).
final class IosProcessMemoryStats {
  const IosProcessMemoryStats({
    required this.physFootprintBytes,
    required this.residentBytes,
  });

  final int physFootprintBytes;
  final int residentBytes;

  double get physFootprintMb => physFootprintBytes / (1024 * 1024);
  double get residentMb => residentBytes / (1024 * 1024);
}

/// Outcome of probing a `phasset://` or local iOS video via native PhotoKit /
/// AVFoundation without spawning headless `libmpv` or exporting `AVComposition`.
final class NativeMediaMetadataProbeOutcome {
  const NativeMediaMetadataProbeOutcome({
    required this.supported,
    this.metadata,
    this.error,
  });

  /// `false` when the container/platform is unsupported by native AVFoundation
  /// (e.g. `.mkv` or non-iOS) and callers should fall back to `libmpv`.
  final bool supported;
  final MediaMetadata? metadata;
  final EchoError? error;
}

/// Platform Security-Scoped Bookmark adapter bridging iOS `SecurityBookmarkPlugin`
/// via `MethodChannel('app.echospeak/security_bookmark')` while using direct
/// zero-copy paths on Windows/desktop and test environments.
final class PlatformSecurityBookmarkService implements SecurityBookmarkService {
  PlatformSecurityBookmarkService({
    MethodChannel? channel,
    MethodChannel? photoChannel,
    bool? isIosOverride,
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/security_bookmark'),
        _photoChannel =
            photoChannel ?? const MethodChannel('app.echospeak/photo_picker'),
        _isIos = isIosOverride ?? Platform.isIOS {
    _iosDelegate = DelegatedSecurityBookmarkService(
      createNative: _nativeCreate,
      resolveNative: _nativeResolve,
      stopNative: _nativeStop,
    );
  }

  final MethodChannel _channel;
  final MethodChannel _photoChannel;
  final bool _isIos;
  final LocalPathBookmarkService _localFallback =
      const LocalPathBookmarkService();
  late final DelegatedSecurityBookmarkService _iosDelegate;
  int _photoRequestSeq = 0;

  bool get supportsNativePhotoMetadataProbe => _isIos;

  String _nextPhotoRequestId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${++_photoRequestSeq}';

  Future<void> _cancelPhotoRequest(String requestId) async {
    try {
      await _photoChannel.invokeMethod<void>(
        'cancelRequest',
        <String, Object?>{'requestId': requestId},
      );
    } on MissingPluginException {
      // Safe no-op in headless/test environments.
    } on PlatformException {
      // Safe no-op.
    }
  }

  /// Reads Mach `task_vm_info` physical footprint & resident memory on iOS.
  Future<IosProcessMemoryStats?> readProcessMemoryStats() async {
    if (!_isIos) return null;
    try {
      final raw = await _photoChannel.invokeMapMethod<String, Object?>(
        'getProcessMemoryStats',
      );
      if (raw == null) return null;
      final phys = (raw['physFootprintBytes'] as num?)?.toInt() ?? -1;
      final res = (raw['residentBytes'] as num?)?.toInt() ?? -1;
      if (phys < 0 && res < 0) return null;
      return IosProcessMemoryStats(
        physFootprintBytes: phys,
        residentBytes: res,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Lightweight native iOS metadata + downscaled cover probe backed by
  /// PhotoKit (`PHAsset.duration` + `PHImageManager.requestImage`) for
  /// `phasset://` and `AVURLAsset` + hardware `AVAssetImageGenerator` for
  /// Apple-native local files (`.mp4`/`.mov`/`.m4v`), avoiding headless
  /// `libmpv` software decoding, full-res `screenshot-raw`, and full-video
  /// `AVAssetExportSession` during library backfill (#334).
  Future<NativeMediaMetadataProbeOutcome> probeNativeMediaMetadata(
    String referenceOrPath, {
    int maxWidth = 720,
    bool captureFrame = true,
    CancelToken? cancelToken,
  }) async {
    if (!_isIos) {
      return const NativeMediaMetadataProbeOutcome(supported: false);
    }
    if (cancelToken?.isCancelled ?? false) {
      return const NativeMediaMetadataProbeOutcome(
        supported: true,
        error: EchoError(
          code: EchoErrorCode.cancelled,
          message: '元数据探测已取消',
        ),
      );
    }
    final requestId = _nextPhotoRequestId('probe');
    void onCancel() {
      unawaited(_cancelPhotoRequest(requestId));
    }
    cancelToken?.addListener(onCancel);
    try {
      final raw = await _photoChannel.invokeMapMethod<String, Object?>(
        'probeAssetMetadata',
        <String, Object?>{
          'ref': referenceOrPath,
          'maxWidth': maxWidth,
          'captureFrame': captureFrame,
          'requestId': requestId,
        },
      );
      if (cancelToken?.isCancelled ?? false) {
        return const NativeMediaMetadataProbeOutcome(
          supported: true,
          error: EchoError(
            code: EchoErrorCode.cancelled,
            message: '元数据探测已取消',
          ),
        );
      }
      final status = raw?['status'] as String?;
      if (status == 'unsupported') {
        return const NativeMediaMetadataProbeOutcome(supported: false);
      }
      if (status == 'cancelled') {
        return const NativeMediaMetadataProbeOutcome(
          supported: true,
          error: EchoError(
            code: EchoErrorCode.cancelled,
            message: '元数据探测已取消',
          ),
        );
      }
      if (status == 'permissionDenied') {
        return const NativeMediaMetadataProbeOutcome(
          supported: true,
          error: EchoError(
            code: EchoErrorCode.permissionDenied,
            message: '缺少照片图库访问权限，请在系统设置中授权',
          ),
        );
      }
      if (status == 'fileMoved') {
        return const NativeMediaMetadataProbeOutcome(
          supported: true,
          error: EchoError(
            code: EchoErrorCode.fileMoved,
            message: '原相册视频已删除或不可用',
          ),
        );
      }
      if (status == 'ok') {
        final durationMs = (raw?['durationMs'] as num?)?.toInt() ?? 0;
        final rawThumb = raw?['thumbnailBytes'];
        final thumbBytes = rawThumb is Uint8List && rawThumb.isNotEmpty
            ? rawThumb
            : null;
        return NativeMediaMetadataProbeOutcome(
          supported: true,
          metadata: MediaMetadata(
            durationMs: durationMs < 0 ? 0 : durationMs,
            firstFrameJpeg: thumbBytes,
            thumbnailFailureReason:
                (captureFrame && thumbBytes == null) ? 'native_no_thumbnail' : null,
          ),
        );
      }
      return const NativeMediaMetadataProbeOutcome(supported: false);
    } on MissingPluginException {
      return const NativeMediaMetadataProbeOutcome(supported: false);
    } on PlatformException catch (e) {
      return NativeMediaMetadataProbeOutcome(
        supported: true,
        error: EchoError(
          code: EchoErrorCode.unknown,
          message: e.message ?? '读取视频元数据失败',
          cause: e,
        ),
      );
    } finally {
      cancelToken?.removeListener(onCancel);
    }
  }

  int get activeAccessCount => _iosDelegate.activeAccessCount;
  int activeAccessCountFor(String resolvedPath) =>
      _iosDelegate.activeAccessCountFor(resolvedPath);

  Future<String?> _nativeCreate(String path) async {
    try {
      return await _channel.invokeMethod<String>(
        'createBookmark',
        <String, Object?>{'path': path},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<Map<String, Object?>> _nativeResolve(String token) async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'resolveBookmark',
        <String, Object?>{'bookmarkBase64': token},
      );
      return raw ?? const <String, Object?>{'status': 'fileMoved'};
    } on MissingPluginException {
      return const <String, Object?>{'status': 'fileMoved'};
    } on PlatformException {
      return const <String, Object?>{'status': 'fileMoved'};
    }
  }

  Future<void> _nativeStop(String path) async {
    try {
      await _channel.invokeMethod<void>(
        'stopAccessing',
        <String, Object?>{'path': path},
      );
    } on MissingPluginException {
      // Safe no-op in headless/test environments.
    } on PlatformException {
      // Safe no-op.
    }
  }

  Future<Result<BookmarkResolveResult, EchoError>> _resolvePhotoAsset(
    String ref, {
    bool checkOnly = false,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<BookmarkResolveResult, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '已取消读取相册视频',
        ),
      );
    }
    final requestId = (!checkOnly && cancelToken != null)
        ? _nextPhotoRequestId('resolve')
        : null;
    void onCancel() {
      if (requestId != null) {
        unawaited(_cancelPhotoRequest(requestId));
      }
    }
    if (requestId != null) {
      cancelToken?.addListener(onCancel);
    }
    try {
      final raw = await _photoChannel.invokeMapMethod<String, Object?>(
        'resolveAsset',
        <String, Object?>{
          'ref': ref,
          if (checkOnly) 'checkOnly': true,
          if (requestId != null) 'requestId': requestId,
        },
      );
      final statusRaw = raw?['status'] as String?;
      final path = raw?['path'] as String?;
      final isTemporary = raw?['temporary'] == true;
      if (statusRaw == 'cancelled' || (cancelToken?.isCancelled ?? false)) {
        if (isTemporary && path != null && path.isNotEmpty) {
          try {
            final f = File(path);
            if (await f.exists()) await f.delete();
          } on FileSystemException {
            // Best-effort cleanup on late cancellation race.
          }
        }
        return const Err<BookmarkResolveResult, EchoError>(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: '已取消读取相册视频',
          ),
        );
      }
      if (statusRaw == 'insufficientSpace') {
        return const Err<BookmarkResolveResult, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: '设备可用存储空间不足，无法导出编辑后的相册视频',
          ),
        );
      }
      if (statusRaw == 'resolved' && path != null && path.isNotEmpty) {
        return Ok<BookmarkResolveResult, EchoError>(
          BookmarkResolveResult(
            status: BookmarkResolveStatus.resolved,
            resolvedPath: path,
            refreshedBookmark: isTemporary ? '__temporary__' : null,
          ),
        );
      }
      if (statusRaw == 'permissionDenied') {
        return const Ok<BookmarkResolveResult, EchoError>(
          BookmarkResolveResult(
            status: BookmarkResolveStatus.permissionDenied,
            resolvedPath: '',
          ),
        );
      }
      return const Ok<BookmarkResolveResult, EchoError>(
        BookmarkResolveResult(
          status: BookmarkResolveStatus.fileMoved,
          resolvedPath: '',
        ),
      );
    } on MissingPluginException {
      return const Err<BookmarkResolveResult, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前环境不支持解析相册视频引用',
        ),
      );
    } on PlatformException catch (e) {
      return Err<BookmarkResolveResult, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: e.message ?? '无法读取相册视频',
          cause: e,
        ),
      );
    } finally {
      if (requestId != null) {
        cancelToken?.removeListener(onCancel);
      }
    }
  }

  @override
  Future<Result<String, EchoError>> createBookmark(String rawPath) {
    if (rawPath.startsWith(SecurityBookmarkService.photoAssetSchemePrefix)) {
      return Future<Result<String, EchoError>>.value(
        Ok<String, EchoError>(rawPath),
      );
    }
    if (!_isIos) return _localFallback.createBookmark(rawPath);
    return _iosDelegate.createBookmark(rawPath);
  }

  /// Resolves a stored reference without taking an ownership lease.
  ///
  /// Production callers for `phasset://` MUST prefer [acquireAccess] /
  /// `withAccess` so any ephemeral edited `AVComposition` export has a
  /// deterministic `release()` owner.
  @override
  Future<Result<BookmarkResolveResult, EchoError>> resolveBookmark(
    String storedReference,
  ) {
    if (storedReference
        .startsWith(SecurityBookmarkService.photoAssetSchemePrefix)) {
      return _resolvePhotoAsset(storedReference);
    }
    if (!_isIos &&
        !storedReference.startsWith(SecurityBookmarkService.schemePrefix)) {
      return _localFallback.resolveBookmark(storedReference);
    }
    return _iosDelegate.resolveBookmark(storedReference);
  }

  /// Cancels any in-flight `phasset://` resolution/export when [cancelToken]
  /// triggers while preserving the exact [SecurityBookmarkService.acquireAccess]
  /// lease contract.
  Future<Result<BookmarkAccessHandle, EchoError>> acquireAccessCancellable(
    String storedReference, {
    CancelToken? cancelToken,
  }) async {
    if (storedReference
        .startsWith(SecurityBookmarkService.photoAssetSchemePrefix)) {
      final res = await _resolvePhotoAsset(
        storedReference,
        cancelToken: cancelToken,
      );
      if (res.isErr) {
        return Err<BookmarkAccessHandle, EchoError>(res.errorOrNull!);
      }
      final resolved = res.valueOrNull!;
      if (resolved.status == BookmarkResolveStatus.permissionDenied) {
        return const Err<BookmarkAccessHandle, EchoError>(
          EchoError(
            code: EchoErrorCode.permissionDenied,
            message: '缺少照片图库访问权限，请在系统设置中授权',
          ),
        );
      }
      if (resolved.status == BookmarkResolveStatus.fileMoved ||
          resolved.resolvedPath.isEmpty) {
        return const Err<BookmarkAccessHandle, EchoError>(
          EchoError(
            code: EchoErrorCode.fileMoved,
            message: '原相册视频已删除或不可用',
          ),
        );
      }
      final isTemporary = resolved.refreshedBookmark == '__temporary__';
      final resolvedPath = resolved.resolvedPath;
      return Ok<BookmarkAccessHandle, EchoError>(
        BookmarkAccessHandle(
          resolvedPath: resolvedPath,
          status: BookmarkResolveStatus.resolved,
          onRelease: () async {
            if (!isTemporary) return;
            try {
              final f = File(resolvedPath);
              if (await f.exists()) await f.delete();
            } on FileSystemException {
              // Best-effort cleanup for purgeable temporary export.
            }
          },
        ),
      );
    }
    if (!_isIos &&
        !storedReference.startsWith(SecurityBookmarkService.schemePrefix)) {
      return _localFallback.acquireAccess(storedReference);
    }
    return _iosDelegate.acquireAccess(storedReference);
  }

  @override
  Future<Result<BookmarkAccessHandle, EchoError>> acquireAccess(
    String storedReference,
  ) =>
      acquireAccessCancellable(storedReference);

  /// Resolves a stored reference to a filesystem path without an access lease.
  ///
  /// Currently has no production callers for `phasset://` (all call sites use
  /// [acquireAccess] / `withAccess` or [exists]). If an edited Photos video
  /// produces an ephemeral temporary export, deletes it and returns an explicit
  /// error rather than leaking an unowned temp file.
  @override
  Future<Result<String, EchoError>> resolvePath(String storedReference) async {
    if (MediaSourceHandle.isPhotoAssetReference(storedReference)) {
      final res = await _resolvePhotoAsset(storedReference);
      if (res.isErr) return Err<String, EchoError>(res.errorOrNull!);
      final resolved = res.valueOrNull!;
      if (resolved.status == BookmarkResolveStatus.permissionDenied) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.permissionDenied,
            message: '缺少照片图库访问权限，请在系统设置中授权',
          ),
        );
      }
      if (resolved.status == BookmarkResolveStatus.fileMoved ||
          resolved.resolvedPath.isEmpty) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.fileMoved,
            message: '原相册视频已删除或不可用',
          ),
        );
      }
      if (resolved.refreshedBookmark == '__temporary__') {
        try {
          final f = File(resolved.resolvedPath);
          if (await f.exists()) await f.delete();
        } on FileSystemException {
          // Best-effort cleanup of unowned temporary export.
        }
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '编辑后的相册视频需通过 acquireAccess 按需访问并在完成后释放',
          ),
        );
      }
      return Ok<String, EchoError>(resolved.resolvedPath);
    }
    if (!_isIos &&
        !storedReference.startsWith(SecurityBookmarkService.schemePrefix)) {
      return _localFallback.resolvePath(storedReference);
    }
    return _iosDelegate.resolvePath(storedReference);
  }

  @override
  Future<Result<bool, EchoError>> exists(String storedReference) async {
    if (MediaSourceHandle.isPhotoAssetReference(storedReference)) {
      final res = await _resolvePhotoAsset(storedReference, checkOnly: true);
      if (res.isErr) return Err<bool, EchoError>(res.errorOrNull!);
      final resolved = res.valueOrNull!;
      return Ok<bool, EchoError>(
        resolved.status == BookmarkResolveStatus.resolved &&
            resolved.resolvedPath.isNotEmpty,
      );
    }
    if (!_isIos &&
        !storedReference.startsWith(SecurityBookmarkService.schemePrefix)) {
      return _localFallback.exists(storedReference);
    }
    return _iosDelegate.exists(storedReference);
  }

  @override
  Future<void> stopAccessing(String resolvedPath) {
    if (!_isIos) return _localFallback.stopAccessing(resolvedPath);
    return _iosDelegate.stopAccessing(resolvedPath);
  }
}
