import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:smb_connect/smb_connect.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/connect/impl/base_configuration.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/smb/authentication_type.dart';
// ignore: implementation_imports
import 'package:smb_connect/src/smb/ntlm_password_authenticator.dart';

import 'smb_vfs_adapter.dart';

final class _OpenSmbHandle {
  _OpenSmbHandle({
    required this.path,
    required this.totalSize,
    required this.raf,
    required this.expectedNextOffset,
  });

  final String path;
  final int totalSize;
  final RandomAccessFile raf;
  int expectedNextOffset;
}

final class _PooledSmbSession {
  _PooledSmbSession({required this.key});

  static const int maxOpenHandles = 2;

  final String key;
  SmbConnect? conn;
  final List<_OpenSmbHandle> openHandles = <_OpenSmbHandle>[];
  int activeOps = 0;
  DateTime lastUsedAt = DateTime.now();
  Future<void> _serialTail = Future<void>.value();

  bool get isIdle => activeOps <= 0;
  bool get hasOpenResources => conn != null || openHandles.isNotEmpty;

  Future<T> runSerialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final prev = _serialTail;
    _serialTail = prev.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  _OpenSmbHandle? takeMatchingHandle(String shareRelPath, int offset) {
    for (var i = openHandles.length - 1; i >= 0; i--) {
      final h = openHandles[i];
      if (h.path == shareRelPath && h.expectedNextOffset == offset) {
        return openHandles.removeAt(i);
      }
    }
    return null;
  }

  Future<void> retainHandle(
    _OpenSmbHandle handle, {
    Duration closeTimeout = const Duration(seconds: 2),
  }) async {
    openHandles.add(handle);
    while (openHandles.length > maxOpenHandles) {
      final evicted = openHandles.removeAt(0);
      await evicted.raf.close().timeout(closeTimeout).catchError((_) {});
    }
  }

  Future<void> closeAllHandles({
    Duration closeTimeout = const Duration(seconds: 2),
  }) async {
    if (openHandles.isEmpty) return;
    final handles = List<_OpenSmbHandle>.of(openHandles);
    openHandles.clear();
    for (final h in handles) {
      await h.raf.close().timeout(closeTimeout).catchError((_) {});
    }
  }

  Future<void> closeConnection({
    bool skipHandleClose = false,
    Duration closeTimeout = const Duration(seconds: 2),
  }) async {
    if (skipHandleClose) {
      openHandles.clear();
    } else {
      await closeAllHandles(closeTimeout: closeTimeout);
    }
    final c = conn;
    conn = null;
    if (c != null) {
      await c.close().timeout(closeTimeout).catchError((_) {});
    }
  }
}

/// Pure-Dart cross-platform SMB2/2.1 transport backed by `smb_connect`
/// (works identically on Windows, iOS/iPadOS, macOS, and Linux).
///
/// Reuses authenticated [SmbConnect] sessions and sequential read handles
/// across [readRange] chunks to avoid repeated TCP/NTLM/TreeConnect handshakes
/// during playback, metadata probing, and full-track PCM decoding. Non-sequential
/// seeks reopen the file handle on the warm session to avoid `smb_connect`'s
/// internal read-buffer forward-seek bug.
final class SmbConnectTransport implements SmbTransport {
  SmbConnectTransport({
    this.connectTimeout = const Duration(seconds: 6),
    this.sessionSetupTimeout = const Duration(seconds: 12),
    this.ioTimeout = const Duration(seconds: 12),
    this.closeTimeout = const Duration(seconds: 2),
    this.sessionIdleTimeout = const Duration(seconds: 25),
    this.maxPooledSessions = 4,
    Future<SmbConnect> Function(SmbEndpoint, VfsCredentials?)? connectOverride,
    this.onDiagnostic,
  }) : _connectOverride = connectOverride;

  final Duration connectTimeout;
  final Duration sessionSetupTimeout;
  final Duration ioTimeout;
  final Duration closeTimeout;
  final Duration sessionIdleTimeout;
  final int maxPooledSessions;

  /// Total bounded handshake budget (TCP/negotiate + NTLMv2 session setup).
  Duration get handshakeTimeout => connectTimeout + sessionSetupTimeout;
  final Future<SmbConnect> Function(SmbEndpoint, VfsCredentials?)?
      _connectOverride;
  final void Function(String event)? onDiagnostic;

  void _emitDiag(String event) {
    final cb = onDiagnostic;
    if (cb == null) return;
    try {
      cb(event);
    } catch (_) {}
  }
  final LinkedHashMap<String, _PooledSmbSession> _sessions =
      LinkedHashMap<String, _PooledSmbSession>();
  Timer? _idleTimer;
  bool _disposed = false;
  Future<void>? _disposeFuture;

  /// Number of sessions currently held in the pool (for diagnostics/testing).
  int get pooledSessionCount => _sessions.length;

  /// Whether an idle reclamation timer is currently scheduled.
  bool get hasScheduledIdleSweep => _idleTimer != null;

  static ({String domain, String username, String password}) _splitCredentials(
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

  /// Builds an explicit `smb_connect` configuration for [credentials].
  ///
  /// Blank credentials always use [AuthenticationType.USER] with an empty
  /// account instead of [AuthenticationType.ANONYMOUS]. Windows SMB servers
  /// map an empty USER logon to the Guest account (honoring
  /// `NullSessionShares`), while an explicit ANONYMOUS/NULL session is
  /// rejected with `STATUS_ACCESS_DENIED` because signing is negotiated.
  /// Named accounts (including explicit `Guest`) also use
  /// [AuthenticationType.USER] so `smb_connect`'s null-domain `GUEST` crash
  /// path is never entered.
  static BaseConfiguration buildConnectConfiguration(
    VfsCredentials? credentials,
  ) {
    final creds = _splitCredentials(credentials);
    return BaseConfiguration(
      credentials: NtlmPasswordAuthenticator(
        type: AuthenticationType.USER,
        domain: creds.domain,
        username: creds.username,
        password: creds.password,
      ),
      username: creds.username,
      password: creds.password,
      domain: creds.domain,
      bufferCacheSize: 0x1FFF,
    );
  }

  static String _sessionKey(SmbEndpoint endpoint, VfsCredentials? credentials) {
    final creds = _splitCredentials(credentials);
    final secretInput = '${creds.domain}\u0000${creds.username}\u0000${creds.password}';
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(secretInput)) {
      h ^= b;
      h = (h * 0x100000001b3) & 0x7fffffffffffffff;
    }
    final digest = h.toRadixString(16).padLeft(16, '0');
    return '${endpoint.host.toLowerCase()}:${endpoint.port}|$digest';
  }

  void _scheduleIdleSweep() {
    _idleTimer?.cancel();
    _idleTimer = null;
    if (_disposed || _sessions.isEmpty) return;

    final now = DateTime.now();
    Duration? soonest;
    for (final session in _sessions.values) {
      if (!session.isIdle) continue;
      final remaining = sessionIdleTimeout - now.difference(session.lastUsedAt);
      if (soonest == null || remaining < soonest) {
        soonest = remaining;
      }
    }
    if (soonest == null) return;
    final delay = soonest <= Duration.zero ? Duration.zero : soonest;
    _idleTimer = Timer(delay, _reapIdleSessions);
  }

  void _reapIdleSessions() {
    _idleTimer = null;
    if (_disposed || _sessions.isEmpty) return;

    final now = DateTime.now();
    final expiredKeys = <String>[];
    for (final entry in _sessions.entries) {
      final session = entry.value;
      if (session.isIdle &&
          now.difference(session.lastUsedAt) >= sessionIdleTimeout) {
        expiredKeys.add(entry.key);
      }
    }
    for (final k in expiredKeys) {
      final removed = _sessions.remove(k);
      if (removed != null) {
        unawaited(
          removed.runSerialized(
            () => removed.closeConnection(closeTimeout: closeTimeout),
          ),
        );
      }
    }
    _scheduleIdleSweep();
  }

  _PooledSmbSession _acquireSession(
    SmbEndpoint endpoint,
    VfsCredentials? credentials,
  ) {
    final now = DateTime.now();
    final expiredKeys = <String>[];
    for (final entry in _sessions.entries) {
      final session = entry.value;
      if (session.isIdle &&
          now.difference(session.lastUsedAt) >= sessionIdleTimeout) {
        expiredKeys.add(entry.key);
      }
    }
    for (final k in expiredKeys) {
      final removed = _sessions.remove(k);
      if (removed != null) {
        unawaited(
          removed.runSerialized(
            () => removed.closeConnection(closeTimeout: closeTimeout),
          ),
        );
      }
    }

    final key = _sessionKey(endpoint, credentials);
    final existing = _sessions.remove(key);
    if (existing != null) {
      existing.activeOps++;
      existing.lastUsedAt = now;
      _sessions[key] = existing;
      _scheduleIdleSweep();
      return existing;
    }

    final created = _PooledSmbSession(key: key)
      ..activeOps = 1
      ..lastUsedAt = now;
    _sessions[key] = created;
    final cap = maxPooledSessions < 1 ? 1 : maxPooledSessions;
    while (_sessions.length > cap) {
      String? victimKey;
      for (final entry in _sessions.entries) {
        if (entry.key == key) continue;
        if (entry.value.isIdle) {
          victimKey = entry.key;
          break;
        }
      }
      victimKey ??= _sessions.keys.firstWhere((k) => k != key, orElse: () => '');
      if (victimKey.isEmpty) break;
      final victim = _sessions.remove(victimKey);
      if (victim != null) {
        unawaited(
          victim.runSerialized(
            () => victim.closeConnection(closeTimeout: closeTimeout),
          ),
        );
      }
    }
    _scheduleIdleSweep();
    return created;
  }

  /// Evicts all currently idle pooled SMB sessions (for example after iOS
  /// background/screen-lock suspension where OS-reclaimed TCP sockets would
  /// otherwise stall until [ioTimeout]) without interrupting any active read.
  Future<void> evictIdleSessions() async {
    if (_disposed || _sessions.isEmpty) return;
    final sw = Stopwatch()..start();
    final idleKeys = <String>[];
    for (final entry in _sessions.entries) {
      if (entry.value.isIdle) {
        idleKeys.add(entry.key);
      }
    }
    if (idleKeys.isEmpty) return;
    final removed = <_PooledSmbSession>[];
    for (final k in idleKeys) {
      final session = _sessions.remove(k);
      if (session != null) removed.add(session);
    }
    _scheduleIdleSweep();
    await Future.wait(
      removed.map(
        (s) => s.runSerialized(
          () => s.closeConnection(
            skipHandleClose: true,
            closeTimeout: closeTimeout,
          ),
        ),
      ),
    );
    sw.stop();
    _emitDiag(
      'smb_evict_idle evicted=${removed.length} active=${_sessions.length} '
      'elapsedMs=${sw.elapsedMilliseconds}',
    );
  }

  /// Evicts all pooled sessions targeting [host] (and optional [port]),
  /// draining any in-flight operations cleanly before closing handles/sockets.
  Future<void> evictEndpoint({required String host, int? port}) async {
    final normalizedHost = host.trim().toLowerCase();
    if (normalizedHost.isEmpty) return;
    final prefix = port != null ? '$normalizedHost:$port|' : '$normalizedHost:';
    final matchingKeys = _sessions.keys
        .where((k) => k.startsWith(prefix))
        .toList(growable: false);
    if (matchingKeys.isEmpty) return;
    final evicted = <_PooledSmbSession>[];
    for (final k in matchingKeys) {
      final removed = _sessions.remove(k);
      if (removed != null) evicted.add(removed);
    }
    _scheduleIdleSweep();
    await Future.wait<void>(
      evicted.map(
        (s) => s.runSerialized(
          () => s.closeConnection(closeTimeout: closeTimeout),
        ),
      ),
    );
  }

  /// Closes all cached SMB sessions, open file handles, and idle sweep timers.
  /// Idempotent: concurrent or repeated callers await the same cleanup future.
  Future<void> dispose() {
    final existing = _disposeFuture;
    if (existing != null) return existing;
    _disposed = true;
    _idleTimer?.cancel();
    _idleTimer = null;
    final all = _sessions.values.toList(growable: false);
    _sessions.clear();
    final future = Future.wait<void>(
      all.map(
        (s) => s.runSerialized(
          () => s.closeConnection(closeTimeout: closeTimeout),
        ),
      ),
    ).then((_) {});
    _disposeFuture = future;
    return future;
  }

  Future<SmbConnect> _connect(
    SmbEndpoint endpoint,
    VfsCredentials? credentials,
  ) async {
    final override = _connectOverride;
    if (override != null) {
      return override(endpoint, credentials).timeout(handshakeTimeout);
    }
    final config = buildConnectConfiguration(credentials);
    return SmbConnect.connect(
      config,
      endpoint.host,
      port: endpoint.port,
      connectTimeout: connectTimeout,
      sessionSetupTimeout: sessionSetupTimeout,
    );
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
    // Check TimeoutException before generic substring matching so a
    // session-setup/auth timeout never masquerades as wrong credentials.
    if (error is TimeoutException) {
      if (msg.contains('session setup/auth')) {
        return const EchoError(
          code: EchoErrorCode.networkError,
          message: 'SMB 认证握手超时，请检查网络延迟或重试',
          cause: 'TimeoutException',
        );
      }
      if (msg.contains('connect/negotiate')) {
        return const EchoError(
          code: EchoErrorCode.networkError,
          message: '连接 SMB 服务器超时，请检查网络或端口可达性',
          cause: 'TimeoutException',
        );
      }
      return EchoError(
        code: EchoErrorCode.networkError,
        message: '$fallback（超时）',
        cause: 'TimeoutException',
      );
    }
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
        final folder = await conn.file(targetPath).timeout(ioTimeout);
        if (!folder.isExists) {
          return const Err<void, EchoError>(
            EchoError(code: EchoErrorCode.notFound, message: 'SMB 共享目录不存在'),
          );
        }
      } else {
        await conn.listShares().timeout(ioTimeout);
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        _mapError(e, '无法连接 SMB 服务器 (${endpoint.host}:${endpoint.port})'),
      );
    } finally {
      if (conn != null) {
        await conn.close().timeout(closeTimeout).catchError((_) {});
      }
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
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '请先在 SMB 地址中指定共享名',
        ),
      );
    }
    SmbConnect? conn;
    try {
      conn = await _connect(endpoint, credentials);
      final targetPath = _shareRelativePath(endpoint, dirPath);
      final folder = await conn.file(targetPath).timeout(ioTimeout);
      if (!folder.isExists) {
        return const Err<List<VfsEntry>, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: 'SMB 目录不存在'),
        );
      }
      final files = await conn.listFiles(folder).timeout(ioTimeout);
      final normDir = normalizeRemotePath(dirPath);
      final entries = <VfsEntry>[];
      for (final file in files) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<List<VfsEntry>, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
          );
        }
        if (file.name.isEmpty || file.name == '.' || file.name == '..') {
          continue;
        }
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
      if (conn != null) {
        await conn.close().timeout(closeTimeout).catchError((_) {});
      }
    }
  }

  Future<Uint8List> _readHandleRange(
    RandomAccessFile raf, {
    required int offset,
    required int length,
    bool seekFirst = true,
    CancelToken? cancelToken,
  }) async {
    if (length <= 0) return Uint8List(0);
    if (seekFirst) {
      await raf.setPosition(offset).timeout(ioTimeout);
    }
    final buffer = Uint8List(length);
    var read = 0;
    while (read < length) {
      if (cancelToken?.isCancelled ?? false) break;
      final n = await raf.readInto(buffer, read, length).timeout(ioTimeout);
      if (n <= 0) break;
      read += n;
    }
    return read == length ? buffer : Uint8List.sublistView(buffer, 0, read);
  }

  Future<Result<VfsByteSlice, EchoError>> _readRangeAttempt(
    _PooledSmbSession session,
    SmbEndpoint endpoint,
    String shareRelPath, {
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

    var conn = session.conn;
    if (conn == null) {
      conn = await _connect(endpoint, credentials);
      session.conn = conn;
    }

    // Fast path: exact sequential continuation on an already-open file handle
    // (2-slot LRU so concurrent playback + auto-align readers on the same file
    // do not thrash SMB2_CLOSE + SMB2_CREATE on every interleaved chunk).
    // Never seek forward/backward on an existing SmbRandomAccessFile because
    // smb_connect's internal 64 KiB read buffer does not advance its cursor on
    // forward setPosition() within the buffered window.
    final cachedHandle = session.takeMatchingHandle(shareRelPath, offset);
    if (cachedHandle != null) {
      final cachedRaf = cachedHandle.raf;
      final cachedTotal = cachedHandle.totalSize;
      if (offset >= cachedTotal) {
        await cachedRaf.close().timeout(closeTimeout).catchError((_) {});
        return Ok<VfsByteSlice, EchoError>(
          VfsByteSlice(
            offset: offset,
            bytes: Uint8List(0),
            totalSize: cachedTotal,
          ),
        );
      }
      final end = (offset + length) > cachedTotal ? cachedTotal : (offset + length);
      final toRead = end - offset;
      try {
        final bytes = await _readHandleRange(
          cachedRaf,
          offset: offset,
          length: toRead,
          seekFirst: false,
          cancelToken: cancelToken,
        );
        if (cancelToken?.isCancelled ?? false) {
          await cachedRaf.close().timeout(closeTimeout).catchError((_) {});
          return const Err<VfsByteSlice, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
          );
        }
        final nextOffset = offset + bytes.length;
        if (bytes.length < toRead || nextOffset >= cachedTotal) {
          await cachedRaf.close().timeout(closeTimeout).catchError((_) {});
        } else {
          cachedHandle.expectedNextOffset = nextOffset;
          await session.retainHandle(cachedHandle, closeTimeout: closeTimeout);
        }
        session.lastUsedAt = DateTime.now();
        return Ok<VfsByteSlice, EchoError>(
          VfsByteSlice(offset: offset, bytes: bytes, totalSize: cachedTotal),
        );
      } catch (e) {
        if (e is! TimeoutException && e is! SocketException) {
          await cachedRaf.close().timeout(closeTimeout).catchError((_) {});
        }
        rethrow;
      }
    }

    final file = await conn.file(shareRelPath).timeout(ioTimeout);
    if (!file.isExists || file.isDirectory()) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
      );
    }
    final total = file.size;
    if (offset >= total) {
      session.lastUsedAt = DateTime.now();
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: total),
      );
    }
    final end = (offset + length) > total ? total : (offset + length);
    final toRead = end - offset;
    if (toRead <= 0) {
      session.lastUsedAt = DateTime.now();
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: total),
      );
    }

    final raf = await conn.open(file, mode: FileMode.read).timeout(ioTimeout);
    try {
      final bytes = await _readHandleRange(
        raf,
        offset: offset,
        length: toRead,
        seekFirst: offset > 0,
        cancelToken: cancelToken,
      );
      if (cancelToken?.isCancelled ?? false) {
        await raf.close().timeout(closeTimeout).catchError((_) {});
        return const Err<VfsByteSlice, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
        );
      }
      final nextOffset = offset + bytes.length;
      if (bytes.length == toRead && nextOffset < total) {
        await session.retainHandle(
          _OpenSmbHandle(
            path: shareRelPath,
            totalSize: total,
            raf: raf,
            expectedNextOffset: nextOffset,
          ),
          closeTimeout: closeTimeout,
        );
      } else {
        await raf.close().timeout(closeTimeout).catchError((_) {});
      }
      session.lastUsedAt = DateTime.now();
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(offset: offset, bytes: bytes, totalSize: total),
      );
    } catch (e) {
      if (e is! TimeoutException && e is! SocketException) {
        await raf.close().timeout(closeTimeout).catchError((_) {});
      }
      rethrow;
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
    if (_disposed) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'SMB 传输层已释放'),
      );
    }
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

    final session = _acquireSession(endpoint, credentials);
    final shareRelPath = _shareRelativePath(endpoint, remotePath);
    return session.runSerialized(() async {
      try {
        if (_disposed) {
          await session.closeConnection(closeTimeout: closeTimeout);
          return const Err<VfsByteSlice, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: 'SMB 传输层已释放'),
          );
        }
        final reusedExisting = session.conn != null;
        final attemptSw = Stopwatch()..start();
        try {
          return await _readRangeAttempt(
            session,
            endpoint,
            shareRelPath,
            offset: offset,
            length: length,
            credentials: credentials,
            cancelToken: cancelToken,
          );
        } catch (e) {
          final mapped = _mapError(e, '读取 SMB 分片失败');
          final isTimeout = e is TimeoutException;
          await session.closeConnection(
            skipHandleClose: isTimeout || e is SocketException,
            closeTimeout: closeTimeout,
          );
          final willRetry = !(_disposed ||
              !reusedExisting ||
              mapped.code == EchoErrorCode.authFailed ||
              mapped.code == EchoErrorCode.notFound ||
              (cancelToken?.isCancelled ?? false));
          _emitDiag(
            'smb_read_err code=${mapped.code.name} timeout=$isTimeout '
            'reused=$reusedExisting retry=$willRetry '
            'elapsedMs=${attemptSw.elapsedMilliseconds}',
          );
          if (!willRetry) {
            return Err<VfsByteSlice, EchoError>(mapped);
          }
          // Single transparent reconnect retry when a pooled session went stale.
          final retrySw = Stopwatch()..start();
          try {
            final res = await _readRangeAttempt(
              session,
              endpoint,
              shareRelPath,
              offset: offset,
              length: length,
              credentials: credentials,
              cancelToken: cancelToken,
            );
            _emitDiag(
              'smb_reconnect_ok ok=${res.isOk} elapsedMs=${retrySw.elapsedMilliseconds}',
            );
            return res;
          } catch (retryErr) {
            final retryMapped = _mapError(retryErr, '读取 SMB 分片失败');
            await session.closeConnection(
              skipHandleClose:
                  retryErr is TimeoutException || retryErr is SocketException,
              closeTimeout: closeTimeout,
            );
            _emitDiag(
              'smb_read_err code=${retryMapped.code.name} '
              'timeout=${retryErr is TimeoutException} reused=false retry=false '
              'elapsedMs=${retrySw.elapsedMilliseconds}',
            );
            return Err<VfsByteSlice, EchoError>(retryMapped);
          }
        }
      } finally {
        session.activeOps = session.activeOps > 0 ? session.activeOps - 1 : 0;
        session.lastUsedAt = DateTime.now();
        if (!_disposed && identical(_sessions[session.key], session)) {
          if (session.isIdle && !session.hasOpenResources) {
            _sessions.remove(session.key);
          }
          _scheduleIdleSweep();
        }
      }
    });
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
      final file = await conn
          .file(_shareRelativePath(endpoint, remotePath))
          .timeout(ioTimeout);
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
      if (file.size == 0) {
        return Ok<Uint8List, EchoError>(Uint8List(0));
      }
      final raf = await conn.open(file, mode: FileMode.read).timeout(ioTimeout);
      try {
        final bytes = await _readHandleRange(
          raf,
          offset: 0,
          length: file.size,
          cancelToken: cancelToken,
        );
        if (cancelToken?.isCancelled ?? false) {
          return const Err<Uint8List, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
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
      } finally {
        await raf.close().timeout(closeTimeout).catchError((_) {});
      }
    } catch (e) {
      return Err<Uint8List, EchoError>(_mapError(e, '读取 SMB 文件失败'));
    } finally {
      if (conn != null) {
        await conn.close().timeout(closeTimeout).catchError((_) {});
      }
    }
  }
}

/// Composite SMB transport: always tries pure-Dart [SmbConnectTransport]
/// first, including explicit anonymous/NULL sessions. On Windows port 445,
/// authenticated connections may fall back to native Windows UNC
/// (`TcpAndUncSmbTransport`) when the primary fails with a non-auth transport
/// error. Anonymous sessions never use Windows UNC because UNC inherits the
/// logged-in Windows account and would mask anonymous failures.
final class CompositeSmbTransport implements SmbTransport {
  CompositeSmbTransport({
    SmbTransport? primary,
    SmbTransport? windowsUncFallback,
    this.enableWindowsUnc = false,
  })  : _primary = primary ?? SmbConnectTransport(),
        _windowsUncFallback =
            windowsUncFallback ?? const TcpAndUncSmbTransport();

  final SmbTransport _primary;
  final SmbTransport _windowsUncFallback;
  final bool enableWindowsUnc;

  /// Evicts all currently idle pooled SMB sessions on the underlying transport
  /// without interrupting active in-flight reads.
  Future<void> evictIdleSessions() async {
    final primary = _primary;
    if (primary is SmbConnectTransport) {
      await primary.evictIdleSessions();
    } else if (primary is CompositeSmbTransport) {
      await primary.evictIdleSessions();
    }
  }

  /// Evicts pooled SMB sessions for [host] (and optional [port]) on the
  /// underlying transport without interrupting in-flight reads.
  Future<void> evictEndpoint({required String host, int? port}) async {
    final primary = _primary;
    if (primary is SmbConnectTransport) {
      await primary.evictEndpoint(host: host, port: port);
    } else if (primary is CompositeSmbTransport) {
      await primary.evictEndpoint(host: host, port: port);
    }
  }

  /// Disposes pooled SMB sessions and timers on the underlying transport.
  Future<void> dispose() async {
    final primary = _primary;
    if (primary is SmbConnectTransport) {
      await primary.dispose();
    } else if (primary is CompositeSmbTransport) {
      await primary.dispose();
    }
  }

  bool _canUseWindowsFallback(SmbEndpoint endpoint) =>
      enableWindowsUnc && endpoint.port == 445 && endpoint.share.isNotEmpty;

  bool _isAnonymous(VfsCredentials? credentials) =>
      credentials == null ||
      (credentials.username.trim().isEmpty && credentials.password.isEmpty);

  Future<Result<T, EchoError>> _run<T>(
    SmbEndpoint endpoint,
    VfsCredentials? credentials,
    Future<Result<T, EchoError>> Function(SmbTransport transport) operation,
  ) async {
    final canFallback =
        _canUseWindowsFallback(endpoint) && !_isAnonymous(credentials);

    final firstRes = await operation(_primary);
    final firstErr = firstRes.errorOrNull;
    if (firstRes.isOk ||
        !canFallback ||
        firstErr!.code == EchoErrorCode.cancelled ||
        firstErr.code == EchoErrorCode.authFailed) {
      return firstRes;
    }

    return operation(_windowsUncFallback);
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
