import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter/services.dart';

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
  }) async {
    try {
      final raw = await _photoChannel.invokeMapMethod<String, Object?>(
        'resolveAsset',
        <String, Object?>{
          'ref': ref,
          if (checkOnly) 'checkOnly': true,
        },
      );
      final statusRaw = raw?['status'] as String?;
      final path = raw?['path'] as String?;
      final isTemporary = raw?['temporary'] == true;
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

  @override
  Future<Result<BookmarkAccessHandle, EchoError>> acquireAccess(
    String storedReference,
  ) async {
    if (storedReference
        .startsWith(SecurityBookmarkService.photoAssetSchemePrefix)) {
      final res = await _resolvePhotoAsset(storedReference);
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
