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
    bool? isIosOverride,
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/security_bookmark'),
        _isIos = isIosOverride ?? Platform.isIOS {
    _iosDelegate = DelegatedSecurityBookmarkService(
      createNative: _nativeCreate,
      resolveNative: _nativeResolve,
      stopNative: _nativeStop,
    );
  }

  final MethodChannel _channel;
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

  @override
  Future<Result<String, EchoError>> createBookmark(String rawPath) {
    if (!_isIos) return _localFallback.createBookmark(rawPath);
    return _iosDelegate.createBookmark(rawPath);
  }

  @override
  Future<Result<BookmarkResolveResult, EchoError>> resolveBookmark(
    String storedReference,
  ) {
    if (!_isIos &&
        !storedReference.startsWith(SecurityBookmarkService.schemePrefix)) {
      return _localFallback.resolveBookmark(storedReference);
    }
    return _iosDelegate.resolveBookmark(storedReference);
  }

  @override
  Future<Result<BookmarkAccessHandle, EchoError>> acquireAccess(
    String storedReference,
  ) {
    if (!_isIos &&
        !storedReference.startsWith(SecurityBookmarkService.schemePrefix)) {
      return _localFallback.acquireAccess(storedReference);
    }
    return _iosDelegate.acquireAccess(storedReference);
  }

  @override
  Future<Result<String, EchoError>> resolvePath(String storedReference) {
    if (!_isIos &&
        !storedReference.startsWith(SecurityBookmarkService.schemePrefix)) {
      return _localFallback.resolvePath(storedReference);
    }
    return _iosDelegate.resolvePath(storedReference);
  }

  @override
  Future<Result<bool, EchoError>> exists(String storedReference) {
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
