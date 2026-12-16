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

/// Zero-copy platform file reference seam (Windows direct paths & iOS
/// Security-Scoped Bookmarks without copying large videos into app sandbox).
abstract interface class SecurityBookmarkService {
  static const String schemePrefix = 'local-bookmark://';

  Future<String> createBookmark(String rawPath);
  Future<String> resolvePath(String storedReference);
  Future<bool> exists(String storedReference);

  Future<Result<BookmarkResolveResult, EchoError>> resolveBookmark(
    String storedReference,
  );

  Future<void> stopAccessing(String resolvedPath);
}

/// Default local path zero-copy service storing canonical file paths directly.
final class LocalPathBookmarkService implements SecurityBookmarkService {
  const LocalPathBookmarkService();

  @override
  Future<String> createBookmark(String rawPath) async => rawPath;

  @override
  Future<String> resolvePath(String storedReference) async => storedReference;

  @override
  Future<bool> exists(String storedReference) async =>
      File(storedReference).existsSync();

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
  Future<void> stopAccessing(String resolvedPath) async {}
}

typedef NativeCreateBookmark = Future<String?> Function(String path);
typedef NativeResolveBookmark = Future<Map<String, Object?>> Function(
  String bookmarkBase64,
);
typedef NativeStopBookmarkAccess = Future<void> Function(String path);

/// Platform-delegating bookmark bridge wrapping native iOS `SecurityBookmarkPlugin`
/// callbacks while falling back safely to direct path verification when unprefixed.
final class DelegatedSecurityBookmarkService implements SecurityBookmarkService {
  const DelegatedSecurityBookmarkService({
    NativeCreateBookmark? createNative,
    NativeResolveBookmark? resolveNative,
    NativeStopBookmarkAccess? stopNative,
  })  : _createNative = createNative,
        _resolveNative = resolveNative,
        _stopNative = stopNative;

  final NativeCreateBookmark? _createNative;
  final NativeResolveBookmark? _resolveNative;
  final NativeStopBookmarkAccess? _stopNative;

  @override
  Future<String> createBookmark(String rawPath) async {
    if (rawPath.startsWith(SecurityBookmarkService.schemePrefix)) {
      return rawPath;
    }
    final creator = _createNative;
    if (creator == null) return rawPath;
    try {
      final token = await creator(rawPath);
      if (token != null && token.isNotEmpty) {
        return token.startsWith(SecurityBookmarkService.schemePrefix)
            ? token
            : '${SecurityBookmarkService.schemePrefix}$token';
      }
    } catch (_) {
      // Fall back cleanly to raw path when native creation is unavailable.
    }
    return rawPath;
  }

  @override
  Future<Result<BookmarkResolveResult, EchoError>> resolveBookmark(
    String storedReference,
  ) async {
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
  Future<String> resolvePath(String storedReference) async {
    final res = await resolveBookmark(storedReference);
    return res.fold(
      onOk: (v) => v.resolvedPath,
      onErr: (_) => storedReference,
    );
  }

  @override
  Future<bool> exists(String storedReference) async {
    final res = await resolveBookmark(storedReference);
    return res.isOk;
  }

  @override
  Future<void> stopAccessing(String resolvedPath) async {
    final stopper = _stopNative;
    if (stopper != null) {
      await stopper(resolvedPath);
    }
  }
}
