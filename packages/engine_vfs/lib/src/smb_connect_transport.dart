import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:smb_connect/smb_connect.dart';

import 'smb_vfs_adapter.dart';
import 'vfs_models.dart';

/// Pure-Dart cross-platform SMB2/2.1 transport backed by `smb_connect`
/// (works identically on Windows, iOS/iPadOS, macOS, and Linux).
final class SmbConnectTransport implements SmbTransport {
  const SmbConnectTransport({
    this.connectTimeout = const Duration(seconds: 6),
  });

  final Duration connectTimeout;

  ({String domain, String username, String password}) _splitCredentials(
    VfsCredentials? credentials,
  ) {
    final rawUser = credentials?.username.trim() ?? '';
    final password = credentials?.password ?? '';
    if (rawUser.contains('\\')) {
      final idx = rawUser.indexOf('\\');
      return (
        domain: rawUser.substring(0, idx),
        username: rawUser.substring(idx + 1),
        password: password,
      );
    }
    return (domain: '', username: rawUser, password: password);
  }

  Future<SmbConnect> _connect(
    SmbEndpoint endpoint,
    VfsCredentials? credentials,
  ) async {
    final creds = _splitCredentials(credentials);
    return SmbConnect.connectAuth(
      host: endpoint.host,
      domain: creds.domain,
      username: creds.username,
      password: creds.password,
      debugPrint: false,
      debugPrintLowLevel: false,
    ).timeout(connectTimeout);
  }

  String _shareRelativePath(SmbEndpoint endpoint, String remotePath) {
    final normBase = normalizeRemotePath(endpoint.basePath);
    final normRel = normalizeRemotePath(remotePath);
    final baseSegs = normBase == '/'
        ? const <String>[]
        : normBase.substring(1).split('/').where((s) => s.isNotEmpty).toList();
    final relSegs = normRel == '/'
        ? const <String>[]
        : normRel.substring(1).split('/').where((s) => s.isNotEmpty).toList();
    final all = <String>[endpoint.share, ...baseSegs, ...relSegs];
    return '/${all.join('/')}';
  }

  static EchoError _mapError(Object error, String fallback) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('logon_failure') ||
        msg.contains('access_denied') ||
        msg.contains('wrong_password') ||
        msg.contains('auth') ||
        msg.contains('credentials') ||
        msg.contains('account')) {
      return const EchoError(
        code: EchoErrorCode.authFailed,
        message: 'SMB 认证失败，请检查账号、密码或共享权限',
      );
    }
    if (msg.contains('not_found') ||
        msg.contains('no_such_file') ||
        msg.contains('bad_network_name')) {
      return const EchoError(
        code: EchoErrorCode.notFound,
        message: 'SMB 共享或路径不存在',
      );
    }
    return EchoError(
      code: EchoErrorCode.networkError,
      message: fallback,
      cause: error.runtimeType.toString(),
    );
  }

  @override
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
      );
    }
    SmbConnect? conn;
    try {
      conn = await _connect(endpoint, credentials);
      if (endpoint.share.isNotEmpty) {
        final targetPath = _shareRelativePath(endpoint, '/');
        final folder = await conn.file(targetPath);
        if (!folder.isExists) {
          return const Err<void, EchoError>(
            EchoError(code: EchoErrorCode.notFound, message: 'SMB 共享目录不存在'),
          );
        }
      } else {
        await conn.listShares();
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        _mapError(e, '无法连接 SMB 服务器 (${endpoint.host}:${endpoint.port})'),
      );
    } finally {
      await conn?.close().catchError((_) {});
    }
  }

  @override
  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<List<VfsEntry>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
      );
    }
    if (endpoint.share.isEmpty) {
      return const Err<List<VfsEntry>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '请先在 SMB 地址中指定共享名'),
      );
    }
    SmbConnect? conn;
    try {
      conn = await _connect(endpoint, credentials);
      final targetPath = _shareRelativePath(endpoint, dirPath);
      final folder = await conn.file(targetPath);
      if (!folder.isExists) {
        return const Err<List<VfsEntry>, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: 'SMB 目录不存在'),
        );
      }
      final files = await conn.listFiles(folder);
      final normDir = normalizeRemotePath(dirPath);
      final entries = <VfsEntry>[];
      for (final file in files) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<List<VfsEntry>, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
          );
        }
        if (file.name.isEmpty || file.name == '.' || file.name == '..') continue;
        final isDir = file.isDirectory();
        final childPath = joinRemotePath(normDir, file.name);
        entries.add(
          VfsEntry(
            path: childPath,
            name: file.name,
            isDirectory: isDir,
            sizeBytes: isDir ? null : file.size,
            modifiedAt: file.lastModified > 0
                ? DateTime.fromMillisecondsSinceEpoch(file.lastModified)
                : null,
            downloadUri: Uri.parse(endpoint.toSmbUri(childPath)),
          ),
        );
      }
      return Ok<List<VfsEntry>, EchoError>(entries);
    } catch (e) {
      return Err<List<VfsEntry>, EchoError>(_mapError(e, '读取 SMB 目录失败'));
    } finally {
      await conn?.close().catchError((_) {});
    }
  }

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    SmbEndpoint endpoint,
    String remotePath, {
    required int offset,
    required int length,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
      );
    }
    if (endpoint.share.isEmpty) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'SMB 共享名不能为空'),
      );
    }
    SmbConnect? conn;
    try {
      conn = await _connect(endpoint, credentials);
      final file = await conn.file(_shareRelativePath(endpoint, remotePath));
      if (!file.isExists || file.isDirectory()) {
        return const Err<VfsByteSlice, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
        );
      }
      final total = file.size;
      if (offset >= total) {
        return Ok<VfsByteSlice, EchoError>(
          VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: total),
        );
      }
      final end = (offset + length) > total ? total : (offset + length);
      final stream = await conn.openRead(file, offset, end);
      final builder = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<VfsByteSlice, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
          );
        }
        builder.add(chunk);
      }
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: builder.takeBytes(),
          totalSize: total,
        ),
      );
    } catch (e) {
      return Err<VfsByteSlice, EchoError>(_mapError(e, '读取 SMB 分片失败'));
    } finally {
      await conn?.close().catchError((_) {});
    }
  }

  @override
  Future<Result<Uint8List, EchoError>> readFile(
    SmbEndpoint endpoint,
    String remotePath, {
    required int maxBytes,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
      );
    }
    if (endpoint.share.isEmpty) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'SMB 共享名不能为空'),
      );
    }
    SmbConnect? conn;
    try {
      conn = await _connect(endpoint, credentials);
      final file = await conn.file(_shareRelativePath(endpoint, remotePath));
      if (!file.isExists || file.isDirectory()) {
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
        );
      }
      if (file.size > maxBytes) {
        return Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'SMB 文件大小超过限制 ($maxBytes B)',
          ),
        );
      }
      final stream = await conn.openRead(file, 0, file.size);
      final builder = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<Uint8List, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
          );
        }
        builder.add(chunk);
        if (builder.length > maxBytes) {
          return Err<Uint8List, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: 'SMB 文件大小超过限制 ($maxBytes B)',
            ),
          );
        }
      }
      return Ok<Uint8List, EchoError>(builder.takeBytes());
    } catch (e) {
      return Err<Uint8List, EchoError>(_mapError(e, '读取 SMB 文件失败'));
    } finally {
      await conn?.close().catchError((_) {});
    }
  }
}

/// Composite SMB transport: on Windows port 445 anonymous shares prefer native
/// Windows SSPI/UNC access (`TcpAndUncSmbTransport`) so local shares that reject
/// blank-password NTLM work seamlessly; authenticated and non-Windows connections
/// prefer pure-Dart cross-platform `SmbConnectTransport`, falling back to
/// Windows UNC (`net use` / SMB3) when needed.
final class CompositeSmbTransport implements SmbTransport {
  const CompositeSmbTransport({
    SmbTransport? primary,
    SmbTransport? windowsUncFallback,
  })  : _primary = primary ?? const SmbConnectTransport(),
        _windowsUncFallback =
            windowsUncFallback ?? const TcpAndUncSmbTransport();

  final SmbTransport _primary;
  final SmbTransport _windowsUncFallback;

  bool _canUseWindowsFallback(SmbEndpoint endpoint) =>
      Platform.isWindows && endpoint.port == 445 && endpoint.share.isNotEmpty;

  bool _isAnonymous(VfsCredentials? credentials) =>
      credentials == null ||
      (credentials.username.trim().isEmpty && credentials.password.isEmpty);

  Future<Result<T, EchoError>> _run<T>(
    SmbEndpoint endpoint,
    VfsCredentials? credentials,
    Future<Result<T, EchoError>> Function(SmbTransport transport) operation,
  ) async {
    final canFallback = _canUseWindowsFallback(endpoint);
    final preferUnc = canFallback && _isAnonymous(credentials);
    final first = preferUnc ? _windowsUncFallback : _primary;
    final second = preferUnc ? _primary : _windowsUncFallback;

    final firstRes = await operation(first);
    final firstErr = firstRes.errorOrNull;
    if (firstRes.isOk ||
        !canFallback ||
        firstErr!.code == EchoErrorCode.cancelled ||
        (!preferUnc && firstErr.code == EchoErrorCode.authFailed)) {
      return firstRes;
    }

    final secondRes = await operation(second);
    if (secondRes.isOk ||
        secondRes.errorOrNull!.code == EchoErrorCode.cancelled) {
      return secondRes;
    }
    return preferUnc ? firstRes : secondRes;
  }

  @override
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) =>
      _run(
        endpoint,
        credentials,
        (transport) => transport.probe(
          endpoint,
          credentials: credentials,
          cancelToken: cancelToken,
        ),
      );

  @override
  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) =>
      _run(
        endpoint,
        credentials,
        (transport) => transport.list(
          endpoint,
          dirPath,
          credentials: credentials,
          cancelToken: cancelToken,
        ),
      );

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    SmbEndpoint endpoint,
    String remotePath, {
    required int offset,
    required int length,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) =>
      _run(
        endpoint,
        credentials,
        (transport) => transport.readRange(
          endpoint,
          remotePath,
          offset: offset,
          length: length,
          credentials: credentials,
          cancelToken: cancelToken,
        ),
      );

  @override
  Future<Result<Uint8List, EchoError>> readFile(
    SmbEndpoint endpoint,
    String remotePath, {
    required int maxBytes,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) =>
      _run(
        endpoint,
        credentials,
        (transport) => transport.readFile(
          endpoint,
          remotePath,
          maxBytes: maxBytes,
          credentials: credentials,
          cancelToken: cancelToken,
        ),
      );
}
