import 'dart:io';

import 'package:core_foundation/core_foundation.dart';

/// Resolution status returned when opening a stored local or iOS bookmark reference.
enum BookmarkResolveStatus {
  resolved,
  staleRefreshed,
  fileMoved,
  permissionDenied,
}

/// Resolved local file path paired with an optional refreshed bookmark string.
final class BookmarkResolveResult {
  const BookmarkResolveResult({
    required this.status,
    required this.resolvedPath,
    this.refreshedBookmark,
  });

  final BookmarkResolveStatus status;
  final String resolvedPath;
  final String? refreshedBookmark;
}

/// Controlled access lease wrapping a resolved security-scoped bookmark path.
///
/// Callers MUST invoke [release] (or prefer [SecurityBookmarkAccessX.withAccess])
/// once file I/O, playback, thumbnail probing, clip extraction, or hashing
/// finishes so iOS releases the security-scoped resource cleanly.
final class BookmarkAccessHandle {
  BookmarkAccessHandle({
    required this.resolvedPath,
    required this.status,
    this.refreshedBookmark,
    required Future<void> Function() onRelease,
  }) : _onRelease = onRelease;

  final String resolvedPath;
  final BookmarkResolveStatus status;
  final String? refreshedBookmark;
  final Future<void> Function() _onRelease;

  bool _released = false;

  bool get isReleased => _released;

  /// Idempotently releases this access lease.
  Future<void> release() async {
    if (_released) return;
    _released = true;
    await _onRelease();
  }
}

/// Zero-copy platform file reference seam (Windows direct paths & iOS
/// Security-Scoped Bookmarks without copying large videos into app sandbox).
abstract interface class SecurityBookmarkService {
  static const String schemePrefix =
      MediaSourceHandle.localBookmarkSchemePrefix;
  static const String photoAssetSchemePrefix =
      MediaSourceHandle.photoAssetSchemePrefix;

  static bool isPhotoAssetReference(String uri) =>
      MediaSourceHandle.isPhotoAssetReference(uri);

  static bool isManagedReference(String uri) =>
      MediaSourceHandle.isManagedLocalReference(uri);

  Future<Result<String, EchoError>> createBookmark(String rawPath);
  Future<Result<String, EchoError>> resolvePath(String storedReference);
  Future<Result<bool, EchoError>> exists(String storedReference);

  Future<Result<BookmarkResolveResult, EchoError>> resolveBookmark(
    String storedReference,
  );

  /// Acquires a disposable [BookmarkAccessHandle] whose [BookmarkAccessHandle.release]
  /// pairs with native `stopAccessingSecurityScopedResource`.
  Future<Result<BookmarkAccessHandle, EchoError>> acquireAccess(
    String storedReference,
  );

  Future<void> stopAccessing(String resolvedPath);
}

/// Convenience helper guaranteeing paired bookmark release on all exit paths.
extension SecurityBookmarkAccessX on SecurityBookmarkService {
  Future<Result<T, EchoError>> withAccess<T>(
    String storedReference,
    Future<Result<T, EchoError>> Function(BookmarkAccessHandle handle) action,
  ) async {
    final accessRes = await acquireAccess(storedReference);
    if (accessRes.isErr) {
      return Err<T, EchoError>(accessRes.errorOrNull!);
    }
    final handle = accessRes.valueOrNull!;
    try {
      return await action(handle);
    } finally {
      await handle.release();
    }
  }
}

/// Default local path zero-copy service storing canonical file paths directly.
final class LocalPathBookmarkService implements SecurityBookmarkService {
  const LocalPathBookmarkService();

  @override
  Future<Result<String, EchoError>> createBookmark(String rawPath) async =>
      Ok<String, EchoError>(rawPath);

  @override
  Future<Result<String, EchoError>> resolvePath(String storedReference) async =>
      Ok<String, EchoError>(storedReference);

  @override
  Future<Result<bool, EchoError>> exists(String storedReference) async {
    final res = await acquireAccess(storedReference);
    if (res.isErr) return const Ok<bool, EchoError>(false);
    await res.valueOrNull!.release();
    return const Ok<bool, EchoError>(true);
  }

  @override
  Future<Result<BookmarkResolveResult, EchoError>> resolveBookmark(
    String storedReference,
  ) async {
    if (File(storedReference).existsSync()) {
      return Ok<BookmarkResolveResult, EchoError>(
        BookmarkResolveResult(
          status: BookmarkResolveStatus.resolved,
          resolvedPath: storedReference,
        ),
      );
    }
    return const Err<BookmarkResolveResult, EchoError>(
      EchoError(
        code: EchoErrorCode.fileMoved,
        message: '原文件已移动或丢失',
      ),
    );
  }

  @override
  Future<Result<BookmarkAccessHandle, EchoError>> acquireAccess(
    String storedReference,
  ) async {
    final res = await resolveBookmark(storedReference);
    return res.map(
      (r) => BookmarkAccessHandle(
        resolvedPath: r.resolvedPath,
        status: r.status,
        refreshedBookmark: r.refreshedBookmark,
        onRelease: () async {},
      ),
    );
  }

  @override
  Future<void> stopAccessing(String resolvedPath) async {}
}

typedef NativeCreateBookmark = Future<String?> Function(String path);
typedef NativeResolveBookmark = Future<Map<String, Object?>> Function(
  String bookmarkBase64,
);
typedef NativeStopBookmarkAccess = Future<void> Function(String path);

/// Platform-delegating bookmark bridge wrapping native iOS
/// `SecurityBookmarkPlugin` callbacks with per-path reference counting so
/// overlapping readers stay valid and native `stopAccessing` runs as soon as
/// the final lease closes.
final class DelegatedSecurityBookmarkService implements SecurityBookmarkService {
  DelegatedSecurityBookmarkService({
    NativeCreateBookmark? createNative,
    NativeResolveBookmark? resolveNative,
    NativeStopBookmarkAccess? stopNative,
  })  : _createNative = createNative,
        _resolveNative = resolveNative,
        _stopNative = stopNative;

  final NativeCreateBookmark? _createNative;
  final NativeResolveBookmark? _resolveNative;
  final NativeStopBookmarkAccess? _stopNative;
  final Map<String, int> _activeCounts = <String, int>{};

  /// Total outstanding security-scoped access leases across all resolved paths.
  int get activeAccessCount =>
      _activeCounts.values.fold<int>(0, (sum, count) => sum + count);

  /// Outstanding access leases for a specific [resolvedPath].
  int activeAccessCountFor(String resolvedPath) =>
      _activeCounts[resolvedPath] ?? 0;

  void _retain(String resolvedPath) {
    _activeCounts[resolvedPath] = (_activeCounts[resolvedPath] ?? 0) + 1;
  }

  @override
  Future<Result<String, EchoError>> createBookmark(String rawPath) async {
    if (rawPath.startsWith(SecurityBookmarkService.schemePrefix)) {
      return Ok<String, EchoError>(rawPath);
    }
    final creator = _createNative;
    if (creator == null) return Ok<String, EchoError>(rawPath);
    try {
      final token = await creator(rawPath);
      if (token != null && token.isNotEmpty) {
        return Ok<String, EchoError>(
          token.startsWith(SecurityBookmarkService.schemePrefix)
              ? token
              : '${SecurityBookmarkService.schemePrefix}$token',
        );
      }
    } catch (_) {
      // Fall back cleanly to raw path when native creation is unavailable.
    }
    return Ok<String, EchoError>(rawPath);
  }

  Future<Result<BookmarkResolveResult, EchoError>> _resolveInternal(
    String storedReference, {
    required bool trackLease,
  }) async {
    if (!storedReference.startsWith(SecurityBookmarkService.schemePrefix)) {
      return const LocalPathBookmarkService().resolveBookmark(storedReference);
    }
    final resolver = _resolveNative;
    if (resolver == null) {
      return const Err<BookmarkResolveResult, EchoError>(
        EchoError(
          code: EchoErrorCode.fileMoved,
          message: '当前环境未配置书签解析器',
        ),
      );
    }

    final token =
        storedReference.substring(SecurityBookmarkService.schemePrefix.length);
    try {
      final raw = await resolver(token);
      final status = raw['status'] as String? ?? 'fileMoved';
      final resolvedPath = raw['path'] as String? ?? '';
      final rawRefreshed = raw['refreshedBookmark'] as String?;

      if (status == 'permissionDenied') {
        return const Err<BookmarkResolveResult, EchoError>(
          EchoError(
            code: EchoErrorCode.authFailed,
            message: '缺少外部文件访问权限，请重新选择文件授权',
          ),
        );
      }
      if (resolvedPath.isEmpty || status == 'fileMoved') {
        return const Err<BookmarkResolveResult, EchoError>(
          EchoError(
            code: EchoErrorCode.fileMoved,
            message: '原文件已移动或丢失',
          ),
        );
      }
      if (trackLease) {
        _retain(resolvedPath);
      }
      if (status == 'staleRefreshed') {
        final formattedRefresh =
            (rawRefreshed != null && rawRefreshed.isNotEmpty)
                ? (rawRefreshed.startsWith(SecurityBookmarkService.schemePrefix)
                    ? rawRefreshed
                    : '${SecurityBookmarkService.schemePrefix}$rawRefreshed')
                : null;
        return Ok<BookmarkResolveResult, EchoError>(
          BookmarkResolveResult(
            status: BookmarkResolveStatus.staleRefreshed,
            resolvedPath: resolvedPath,
            refreshedBookmark: formattedRefresh,
          ),
        );
      }
      return Ok<BookmarkResolveResult, EchoError>(
        BookmarkResolveResult(
          status: BookmarkResolveStatus.resolved,
          resolvedPath: resolvedPath,
        ),
      );
    } catch (e) {
      return Err<BookmarkResolveResult, EchoError>(
        EchoError(
          code: EchoErrorCode.fileMoved,
          message: '解析安全书签失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<BookmarkResolveResult, EchoError>> resolveBookmark(
    String storedReference,
  ) =>
      _resolveInternal(storedReference, trackLease: true);

  @override
  Future<Result<BookmarkAccessHandle, EchoError>> acquireAccess(
    String storedReference,
  ) async {
    final isScoped =
        storedReference.startsWith(SecurityBookmarkService.schemePrefix);
    final res = await _resolveInternal(storedReference, trackLease: isScoped);
    return res.map(
      (r) => BookmarkAccessHandle(
        resolvedPath: r.resolvedPath,
        status: r.status,
        refreshedBookmark: r.refreshedBookmark,
        onRelease: () =>
            isScoped ? stopAccessing(r.resolvedPath) : Future<void>.value(),
      ),
    );
  }

  @override
  Future<Result<String, EchoError>> resolvePath(String storedReference) async {
    final accessRes = await acquireAccess(storedReference);
    if (accessRes.isErr) return Err<String, EchoError>(accessRes.errorOrNull!);
    final handle = accessRes.valueOrNull!;
    try {
      return Ok<String, EchoError>(handle.resolvedPath);
    } finally {
      await handle.release();
    }
  }

  @override
  Future<Result<bool, EchoError>> exists(String storedReference) async {
    final accessRes = await acquireAccess(storedReference);
    if (accessRes.isErr) return const Ok<bool, EchoError>(false);
    final handle = accessRes.valueOrNull!;
    try {
      return const Ok<bool, EchoError>(true);
    } finally {
      await handle.release();
    }
  }

  @override
  Future<void> stopAccessing(String resolvedPath) async {
    final current = _activeCounts[resolvedPath];
    if (current != null) {
      if (current > 1) {
        _activeCounts[resolvedPath] = current - 1;
        return;
      }
      _activeCounts.remove(resolvedPath);
    }
    final stopper = _stopNative;
    if (stopper != null) {
      await stopper(resolvedPath);
    }
  }
}
