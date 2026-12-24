import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'smb_connect_transport.dart';
import 'vfs_models.dart';

/// Pluggable low-level SMB transport contract separating protocol I/O from [SmbVfsAdapter].
abstract interface class SmbTransport {
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  });

  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  });

  Future<Result<VfsByteSlice, EchoError>> readRange(
    SmbEndpoint endpoint,
    String remotePath, {
    required int offset,
    required int length,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  });

  Future<Result<Uint8List, EchoError>> readFile(
    SmbEndpoint endpoint,
    String remotePath, {
    required int maxBytes,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  });
}

/// Deterministic in-memory [SmbTransport] used by unit, widget, and E2E tests.
final class InMemorySmbTransport implements SmbTransport {
  InMemorySmbTransport({
    Map<String, List<VfsEntry>>? directories,
    Map<String, Uint8List>? files,
    this.expectedCredentials,
    this.isOnline = true,
  })  : _directories = directories ?? const <String, List<VfsEntry>>{},
        _files = files ?? const <String, Uint8List>{};

  final Map<String, List<VfsEntry>> _directories;
  final Map<String, Uint8List> _files;
  final VfsCredentials? expectedCredentials;
  final bool isOnline;

  Result<void, EchoError>? _checkGate(CancelToken? cancelToken) {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
      );
    }
    if (!isOnline) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.networkError, message: '无法连接 SMB 服务器'),
      );
    }
    return null;
  }

  Result<void, EchoError>? _checkAuth(VfsCredentials? credentials) {
    final expected = expectedCredentials;
    if (expected == null) return null;
    if (credentials == null ||
        credentials.username != expected.username ||
        credentials.password != expected.password) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: 'SMB 用户名或密码错误'),
      );
    }
    return null;
  }

  @override
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    final gate = _checkGate(cancelToken) ?? _checkAuth(credentials);
    if (gate != null) return gate;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    final gate = _checkGate(cancelToken) ?? _checkAuth(credentials);
    if (gate != null) return Err<List<VfsEntry>, EchoError>(gate.errorOrNull!);

    final norm = normalizeRemotePath(dirPath);
    final raw = _directories[norm];
    if (raw == null) {
      return const Err<List<VfsEntry>, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'SMB 共享目录不存在'),
      );
    }

    final mapped = raw
        .map(
          (e) => VfsEntry(
            path: e.path,
            name: e.name,
            isDirectory: e.isDirectory,
            sizeBytes: e.sizeBytes,
            modifiedAt: e.modifiedAt,
            contentType: e.contentType,
            etag: e.etag,
            downloadUri:
                e.downloadUri ?? Uri.parse(endpoint.toSmbUri(e.path)),
          ),
        )
        .toList(growable: false);
    return Ok<List<VfsEntry>, EchoError>(mapped);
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
    final gate = _checkGate(cancelToken) ?? _checkAuth(credentials);
    if (gate != null) return Err<VfsByteSlice, EchoError>(gate.errorOrNull!);

    final norm = normalizeRemotePath(remotePath);
    final bytes = _files[norm];
    if (bytes == null) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
      );
    }
    if (offset >= bytes.length) {
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: Uint8List(0),
          totalSize: bytes.length,
        ),
      );
    }
    final end = (offset + length) > bytes.length ? bytes.length : offset + length;
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(
        offset: offset,
        bytes: bytes.sublist(offset, end),
        totalSize: bytes.length,
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFile(
    SmbEndpoint endpoint,
    String remotePath, {
    required int maxBytes,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    final gate = _checkGate(cancelToken) ?? _checkAuth(credentials);
    if (gate != null) return Err<Uint8List, EchoError>(gate.errorOrNull!);

    final norm = normalizeRemotePath(remotePath);
    final bytes = _files[norm];
    if (bytes == null) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
      );
    }
    if (bytes.length > maxBytes) {
      return Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'SMB 文件大小超过限制 ($maxBytes B)',
        ),
      );
    }
    return Ok<Uint8List, EchoError>(bytes);
  }
}

/// Default live SMB transport performing non-blocking TCP reachability checks and
/// native UNC directory/range reads on Windows.
final class TcpAndUncSmbTransport implements SmbTransport {
  const TcpAndUncSmbTransport({
    this.connectTimeout = const Duration(seconds: 4),
    this.enableWindowsUnc = false,
  });

  final Duration connectTimeout;
  final bool enableWindowsUnc;

  /// Establishes an authenticated Windows UNC session when credentials are provided
  /// without ever surfacing passwords in error messages or logs.
  Future<Result<void, EchoError>> _ensureWindowsUncAuth(
    SmbEndpoint endpoint,
    VfsCredentials? credentials,
  ) async {
    if (!enableWindowsUnc || endpoint.share.isEmpty || endpoint.port != 445) {
      return const Ok<void, EchoError>(null);
    }
    if (credentials == null ||
        (credentials.username.trim().isEmpty && credentials.password.isEmpty)) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'Windows UNC 不支持匿名 SMB 会话，请使用认证账号',
        ),
      );
    }
    final uncShareRoot = '\\\\${endpoint.host}\\${endpoint.share}';
    try {
      final result = await Process.run(
        'net',
        <String>[
          'use',
          uncShareRoot,
          credentials.password,
          '/user:${credentials.username.trim()}',
          '/persistent:no',
        ],
      ).timeout(const Duration(seconds: 6));
      if (result.exitCode == 0) {
        return const Ok<void, EchoError>(null);
      }
      final errText = '${result.stderr} ${result.stdout}'.toLowerCase();
      // Error 1219 / already connected means an active session already exists.
      if (RegExp(r'(?:error|错误)\s*1219\b').hasMatch(errText) ||
          errText.contains('already')) {
        return const Ok<void, EchoError>(null);
      }
      if (RegExp(r'(?:error|错误)\s*(?:5|86|1326)\b').hasMatch(errText) ||
          errText.contains('access is denied') ||
          errText.contains('拒绝访问') ||
          errText.contains('password') ||
          errText.contains('密码')) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.authFailed,
            message: 'SMB 认证失败，请检查账号密码或共享权限',
          ),
        );
      }
      if (RegExp(r'(?:error|错误)\s*(?:53|67)\b').hasMatch(errText) ||
          errText.contains('network path') ||
          errText.contains('network name') ||
          errText.contains('找不到网络路径') ||
          errText.contains('找不到网络名')) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: 'SMB 共享路径或主机不可达',
          ),
        );
      }
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'Windows UNC 认证失败',
        ),
      );
    } on TimeoutException {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'SMB 认证请求超时，请检查地址与网络',
        ),
      );
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '无法执行 Windows UNC 认证',
          cause: e.runtimeType.toString(),
        ),
      );
    }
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
    try {
      final socket = await Socket.connect(
        endpoint.host,
        endpoint.port,
        timeout: connectTimeout,
      );
      await socket.close();
      if (cancelToken?.isCancelled ?? false) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
        );
      }
      final authRes = await _ensureWindowsUncAuth(endpoint, credentials);
      if (authRes.isErr) return authRes;
      if (enableWindowsUnc && endpoint.share.isNotEmpty) {
        final uncRoot = endpoint.toUncPath('/');
        final dir = Directory(uncRoot);
        if (!dir.existsSync()) {
          return const Err<void, EchoError>(
            EchoError(code: EchoErrorCode.notFound, message: 'SMB 共享目录不可达'),
          );
        }
      }
      return const Ok<void, EchoError>(null);
    } on FileSystemException catch (e) {
      return Err<void, EchoError>(_mapOsError(e, 'SMB 共享连接失败'));
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '无法连接 SMB 服务器 (${endpoint.host}:${endpoint.port})',
          cause: e.runtimeType.toString(),
        ),
      );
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
    if (!enableWindowsUnc || endpoint.share.isEmpty) {
      return const Err<List<VfsEntry>, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '当前平台 SMB 直连列举需要在共享路径或注入传输适配器下运行',
        ),
      );
    }
    try {
      final authRes = await _ensureWindowsUncAuth(endpoint, credentials);
      if (authRes.isErr) {
        return Err<List<VfsEntry>, EchoError>(authRes.errorOrNull!);
      }
      final dir = Directory(endpoint.toUncPath(dirPath));
      if (!dir.existsSync()) {
        return const Err<List<VfsEntry>, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: 'SMB 目录不存在'),
        );
      }
      final normDir = normalizeRemotePath(dirPath);
      final entries = <VfsEntry>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<List<VfsEntry>, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
          );
        }
        final parts = entity.path
            .replaceAll('\\', '/')
            .split('/')
            .where((s) => s.isNotEmpty)
            .toList(growable: false);
        if (parts.isEmpty) continue;
        final name = parts.last;
        final isDir = entity is Directory;
        final childRemotePath = joinRemotePath(normDir, name);
        int? sizeBytes;
        DateTime? modifiedAt;
        if (!isDir && entity is File) {
          final stat = entity.statSync();
          sizeBytes = stat.size;
          modifiedAt = stat.modified;
        }
        entries.add(
          VfsEntry(
            path: childRemotePath,
            name: name,
            isDirectory: isDir,
            sizeBytes: sizeBytes,
            modifiedAt: modifiedAt,
            downloadUri: Uri.parse(endpoint.toSmbUri(childRemotePath)),
          ),
        );
      }
      return Ok<List<VfsEntry>, EchoError>(entries);
    } on FileSystemException catch (e) {
      return Err<List<VfsEntry>, EchoError>(_mapOsError(e, '读取 SMB 目录失败'));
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
    if (!enableWindowsUnc || endpoint.share.isEmpty) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '当前平台无法直接读取 SMB 分片',
        ),
      );
    }
    try {
      final authRes = await _ensureWindowsUncAuth(endpoint, credentials);
      if (authRes.isErr) {
        return Err<VfsByteSlice, EchoError>(authRes.errorOrNull!);
      }
      final file = File(endpoint.toUncPath(remotePath));
      if (!file.existsSync()) {
        return const Err<VfsByteSlice, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
        );
      }
      final raf = await file.open();
      try {
        final total = await raf.length();
        if (offset >= total) {
          return Ok<VfsByteSlice, EchoError>(
            VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: total),
          );
        }
        await raf.setPosition(offset);
        final chunk = await raf.read(length);
        return Ok<VfsByteSlice, EchoError>(
          VfsByteSlice(offset: offset, bytes: chunk, totalSize: total),
        );
      } finally {
        await raf.close();
      }
    } on FileSystemException catch (e) {
      return Err<VfsByteSlice, EchoError>(_mapOsError(e, '读取 SMB 分片失败'));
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
    if (!enableWindowsUnc || endpoint.share.isEmpty) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '当前平台无法直接下载 SMB 文件',
        ),
      );
    }
    try {
      final authRes = await _ensureWindowsUncAuth(endpoint, credentials);
      if (authRes.isErr) {
        return Err<Uint8List, EchoError>(authRes.errorOrNull!);
      }
      final file = File(endpoint.toUncPath(remotePath));
      if (!file.existsSync()) {
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
        );
      }
      final size = file.lengthSync();
      if (size > maxBytes) {
        return Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'SMB 文件大小超过限制 ($maxBytes B)',
          ),
        );
      }
      return Ok<Uint8List, EchoError>(await file.readAsBytes());
    } on FileSystemException catch (e) {
      return Err<Uint8List, EchoError>(_mapOsError(e, '读取 SMB 文件失败'));
    }
  }

  static EchoError _mapOsError(FileSystemException e, String fallback) {
    final code = e.osError?.errorCode;
    if (code == 5 || code == 86 || code == 1326) {
      return const EchoError(
        code: EchoErrorCode.authFailed,
        message: 'SMB 认证失败，请检查账号密码或共享权限',
      );
    }
    if (code == 2 || code == 3 || code == 53 || code == 67) {
      return const EchoError(
        code: EchoErrorCode.notFound,
        message: 'SMB 共享路径或主机不可达',
      );
    }
    return EchoError(
      code: EchoErrorCode.networkError,
      message: fallback,
      cause: e.osError?.message ?? e.message,
    );
  }
}

/// Pure-Dart SMB VFS adapter implementing [VfsAdapter] for unified L1/L2 UI reuse.
final class SmbVfsAdapter implements VfsAdapter {
  SmbVfsAdapter({
    required this.config,
    this.credentials,
    SmbTransport? transport,
    this.isWindows = false,
  }) : _transport = transport ??
            CompositeSmbTransport(
              enableWindowsUnc: isWindows,
              windowsUncFallback: TcpAndUncSmbTransport(
                enableWindowsUnc: isWindows,
              ),
            );

  final VfsConnectionConfig config;
  final VfsCredentials? credentials;
  final SmbTransport _transport;
  final bool isWindows;

  @override
  VfsProtocol get protocol => VfsProtocol.smb;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  Result<SmbEndpoint, EchoError> _endpoint() => validateSmbUrl(config.endpointUrl);

  /// Formats a playable URI (Windows UNC `\\host\share\...` or `smb://...`).
  String buildPlaybackUri(String remotePath, {bool? isWindows}) {
    final res = _endpoint();
    if (res.isErr) return remotePath;
    final ep = res.valueOrNull!;
    final win = isWindows ?? this.isWindows;
    return win ? ep.toUncPath(remotePath) : ep.toSmbUri(remotePath);
  }

  @override
  Future<Result<void, EchoError>> testConnection({CancelToken? cancelToken}) async {
    final epRes = _endpoint();
    if (epRes.isErr) return Err<void, EchoError>(epRes.errorOrNull!);
    return _transport.probe(
      epRes.valueOrNull!,
      credentials: credentials,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async {
    final epRes = _endpoint();
    if (epRes.isErr) {
      return Err<List<VfsEntry>, EchoError>(epRes.errorOrNull!);
    }
    final listRes = await _transport.list(
      epRes.valueOrNull!,
      normalizeRemotePath(dirPath),
      credentials: credentials,
      cancelToken: cancelToken,
    );
    return listRes.map((entries) {
      final sorted = List<VfsEntry>.from(entries)
        ..sort((a, b) {
          if (a.isDirectory != b.isDirectory) {
            return a.isDirectory ? -1 : 1;
          }
          return compareRemoteNamesNaturally(a.name, b.name);
        });
      return sorted;
    });
  }

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async {
    if (offset < 0 || length <= 0) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '无效的字节区间请求'),
      );
    }
    final epRes = _endpoint();
    if (epRes.isErr) return Err<VfsByteSlice, EchoError>(epRes.errorOrNull!);
    return _transport.readRange(
      epRes.valueOrNull!,
      normalizeRemotePath(remotePath),
      offset: offset,
      length: length,
      credentials: credentials,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async {
    final epRes = _endpoint();
    if (epRes.isErr) return Err<Uint8List, EchoError>(epRes.errorOrNull!);
    return _transport.readFile(
      epRes.valueOrNull!,
      normalizeRemotePath(remotePath),
      maxBytes: maxBytes,
      credentials: credentials,
      cancelToken: cancelToken,
    );
  }
}
