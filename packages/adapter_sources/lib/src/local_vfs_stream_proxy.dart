import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';

/// Factory signature for binding the loopback HTTP server (injectable in tests).
typedef LoopbackHttpServerBinder = Future<HttpServer> Function(
  InternetAddress address,
  int port,
);

final class _RegisteredStreamEntry {
  _RegisteredStreamEntry({
    required this.id,
    required this.adapter,
    required this.remotePath,
    required this.fileName,
    required this.initialToken,
    this.totalSize,
  }) : issuedTokens = <String>[initialToken];

  static const int maxRetainedTokens = 8;

  final String id;
  final VfsAdapter adapter;
  final String remotePath;
  final String fileName;
  final String initialToken;
  final List<String> issuedTokens;
  int? totalSize;

  bool matchesToken(String token) =>
      token == initialToken || issuedTokens.contains(token);

  void recordToken(String token) {
    if (issuedTokens.contains(token)) return;
    issuedTokens.add(token);
    if (issuedTokens.length > maxRetainedTokens) {
      issuedTokens.removeAt(0);
    }
  }
}

/// Loopback HTTP Range streaming proxy bridging any [VfsAdapter] (SMB / WebDAV)
/// to `libmpv` (`media_kit`) on Windows, macOS, and iOS/iPadOS.
///
/// Serves `HEAD` and `GET` requests with `Accept-Ranges: bytes` and RFC 7233
/// `206 Partial Content` responses using a per-instance random secret token.
final class LocalVfsStreamProxy {
  LocalVfsStreamProxy({
    this.chunkSizeBytes = 1024 * 1024,
    this.firstChunkMaxBytes = 64 * 1024,
    LoopbackHttpServerBinder? bindServer,
    this.onRequestError,
    this.onDiagnostic,
  }) : _bindServer = bindServer ?? HttpServer.bind;

  static const String _healthSegment = '__health';

  final int chunkSizeBytes;
  final int firstChunkMaxBytes;
  final LoopbackHttpServerBinder _bindServer;
  final void Function(Object error, StackTrace stackTrace)? onRequestError;
  final void Function(String event)? onDiagnostic;
  final Map<String, _RegisteredStreamEntry> _entries =
      <String, _RegisteredStreamEntry>{};
  final Random _rng = Random.secure();
  final StreamController<void> _invalidatedController =
      StreamController<void>.broadcast();
  final StreamController<void> _reboundController =
      StreamController<void>.broadcast();

  HttpServer? _server;
  int? _boundPort;
  String? _token;
  int _nextId = 1;
  int _bindGeneration = 0;
  bool _disposed = false;
  Future<void> _lifecycleTail = Future<void>.value();

  bool get isRunning => !_disposed && _server != null;

  /// Currently bound loopback port, or `null` when stopped/disposed.
  int? get listeningPort => _disposed ? null : _boundPort;

  int get registeredCount => _entries.length;

  void _emitDiag(String event) {
    final cb = onDiagnostic;
    if (cb == null) return;
    try {
      cb(event);
    } catch (_) {}
  }

  /// Emits whenever the underlying loopback listening socket drops unexpectedly
  /// (e.g., reclaimed by iOS while backgrounded). Intentional [rebind] and
  /// [dispose] calls do not emit.
  Stream<void> get onServerInvalidated => _invalidatedController.stream;

  /// Emits whenever [rebind] binds a replacement loopback server (new port &
  /// token) so active consumers (player, mini-player, extractors) can reconcile
  /// their URIs even when another caller (e.g. background backfill) triggered
  /// the rebind.
  Stream<void> get onServerRebound => _reboundController.stream;

  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final prev = _lifecycleTail;
    _lifecycleTail = prev.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  String _generateToken() {
    final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Uri _buildEntryUri(_RegisteredStreamEntry entry, HttpServer server, String token) {
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      pathSegments: <String>[token, entry.id, entry.fileName],
    );
  }

  Future<void> _ensureStartedLocked() async {
    if (_disposed) {
      throw StateError('LocalVfsStreamProxy disposed');
    }
    if (_server != null && _token != null) return;
    await _bindLocked();
  }

  Future<void> _closeCurrentServerLocked() async {
    _bindGeneration++;
    final server = _server;
    _server = null;
    _boundPort = null;
    _token = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _bindLocked() async {
    if (_disposed) {
      throw StateError('LocalVfsStreamProxy disposed');
    }
    final gen = ++_bindGeneration;
    final token = _generateToken();
    final server = await _bindServer(InternetAddress.loopbackIPv4, 0);
    if (_disposed || gen != _bindGeneration) {
      await server.close(force: true);
      throw StateError('LocalVfsStreamProxy disposed');
    }
    _token = token;
    _server = server;
    _boundPort = server.port;
    for (final entry in _entries.values) {
      entry.recordToken(token);
    }
    server.listen(
      _handleRequest,
      onError: (Object error, StackTrace stackTrace) {
        _reportError(error, stackTrace);
        _handleServerDropped(server, gen);
      },
      onDone: () => _handleServerDropped(server, gen),
      cancelOnError: false,
    );
  }

  void _reportError(Object error, StackTrace stackTrace) {
    final cb = onRequestError;
    if (cb == null) return;
    try {
      cb(error, stackTrace);
    } catch (_) {}
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  void _handleServerDropped(HttpServer server, int gen) {
    if (_disposed || gen != _bindGeneration || !identical(_server, server)) {
      return;
    }
    final prevPort = _boundPort;
    _bindGeneration++;
    _server = null;
    _boundPort = null;
    _token = null;
    unawaited(server.close(force: true));
    _emitDiag('proxy_invalidated prevPort=$prevPort registered=${_entries.length}');
    if (!_invalidatedController.isClosed) {
      _invalidatedController.add(null);
    }
  }

  /// Checks whether the loopback HTTP listener actively answers an
  /// authenticated health probe without invoking any [VfsAdapter].
  Future<bool> isHealthy({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final server = _server;
    final token = _token;
    if (_disposed || server == null || token == null) return false;
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..findProxy = ((_) => 'DIRECT');
    try {
      final probeUri = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port,
        path: '/$token/$_healthSegment',
      );
      return await (() async {
        final req = await client.headUrl(probeUri);
        final res = await req.close();
        await res.drain<void>();
        return res.statusCode == HttpStatus.noContent;
      })()
          .timeout(timeout);
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Rebinds the loopback server when [force] is true or [isHealthy] fails.
  ///
  /// Existing registered entries are preserved and assigned the new server
  /// token; callers should refresh active URLs via [resolveCurrentUri].
  /// Returns `true` when a replacement server was bound, or `false` if already
  /// healthy or disposed.
  Future<bool> rebind({
    bool force = false,
    Duration healthTimeout = const Duration(seconds: 2),
  }) {
    return _serialize(() async {
      if (_disposed) return false;
      final prevPort = _boundPort;
      if (!force && await isHealthy(timeout: healthTimeout)) {
        return false;
      }
      if (_disposed) return false;
      await _closeCurrentServerLocked();
      if (_disposed) return false;
      try {
        await _bindLocked();
      } on StateError {
        if (_disposed) return false;
        rethrow;
      }
      _emitDiag(
        'proxy_rebound prevPort=$prevPort newPort=$_boundPort '
        'forced=$force registered=${_entries.length}',
      );
      if (!_reboundController.isClosed) {
        _reboundController.add(null);
      }
      return true;
    });
  }

  /// Whether [uri] matches a currently registered entry (either its current
  /// URL or an earlier pre-[rebind] URL issued by this proxy).
  bool isRegisteredUri(Uri uri) => !_disposed && _lookupEntryForUri(uri) != null;

  /// Resolves [previousUri] to a healthy live proxy URL, rebinding the server
  /// first when [forceRebind] is true or when the loopback listener is down or
  /// unhealthy. Returns `null` if [previousUri] is not a registered entry on
  /// this proxy or if the proxy has been disposed.
  Future<Uri?> resolveOrRebindUri(
    Uri previousUri, {
    bool forceRebind = false,
    Duration healthTimeout = const Duration(seconds: 2),
  }) async {
    if (_disposed) return null;
    if (_lookupEntryForUri(previousUri) == null) return null;
    if (forceRebind || _server == null || _token == null) {
      await rebind(force: forceRebind, healthTimeout: healthTimeout);
    } else if (!await isHealthy(timeout: healthTimeout)) {
      await rebind(force: false, healthTimeout: healthTimeout);
    }
    return resolveCurrentUri(previousUri);
  }

  /// Returns the current live URL for an entry previously returned by
  /// [register], or `null` if the entry was unregistered or the proxy is down.
  Uri? resolveCurrentUri(Uri previousUri) {
    final server = _server;
    final token = _token;
    if (_disposed || server == null || token == null) return null;
    final entry = _lookupEntryForUri(previousUri);
    if (entry == null) return null;
    return _buildEntryUri(entry, server, token);
  }

  _RegisteredStreamEntry? _lookupEntryForUri(Uri uri) {
    if (uri.scheme != 'http' || uri.host != '127.0.0.1') return null;
    final segs = uri.pathSegments;
    if (segs.length < 2) return null;
    final entry = _entries[segs[1]];
    if (entry == null || !entry.matchesToken(segs[0])) return null;
    return entry;
  }

  /// Removes the entry associated with [uri] so idle streams do not accumulate.
  /// Accepts both the current URL and previously issued pre-[rebind] URLs.
  bool unregister(Uri uri) {
    final entry = _lookupEntryForUri(uri);
    if (entry == null) return false;
    return _entries.remove(entry.id) != null;
  }

  /// Registers [remotePath] on [adapter] and returns a loopback `http://127.0.0.1`
  /// URL playable by `media_kit` / `libmpv` with random byte-range seeking.
  Future<Uri> register(
    VfsAdapter adapter,
    String remotePath, {
    int? totalSize,
    String? fileName,
  }) {
    return _serialize(() async {
      await _ensureStartedLocked();
      final server = _server!;
      final token = _token!;
      final id = (_nextId++).toString();
      final normPath = normalizeRemotePath(remotePath);
      final segs = normPath.split('/').where((s) => s.isNotEmpty).toList();
      final resolvedName = (fileName != null && fileName.trim().isNotEmpty)
          ? fileName.trim()
          : (segs.isNotEmpty ? segs.last : 'media');

      final entry = _RegisteredStreamEntry(
        id: id,
        adapter: adapter,
        remotePath: normPath,
        fileName: resolvedName,
        initialToken: token,
        totalSize: totalSize,
      );
      _entries[id] = entry;
      return _buildEntryUri(entry, server, token);
    });
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final segs = req.uri.pathSegments;
      final currentToken = _token;
      if (segs.length < 2 ||
          currentToken == null ||
          !_constantTimeEquals(segs[0], currentToken)) {
        req.response.statusCode = HttpStatus.forbidden;
        await req.response.close();
        return;
      }

      if (segs.length == 2 && segs[1] == _healthSegment) {
        req.response.statusCode =
            (req.method == 'GET' || req.method == 'HEAD')
                ? HttpStatus.noContent
                : HttpStatus.methodNotAllowed;
        await req.response.close();
        return;
      }

      final entry = _entries[segs[1]];
      if (entry == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      if (req.method != 'GET' && req.method != 'HEAD') {
        req.response.statusCode = HttpStatus.methodNotAllowed;
        await req.response.close();
        return;
      }

      req.response.bufferOutput = false;
      req.response.headers.set('Accept-Ranges', 'bytes');
      req.response.headers.contentType = _contentTypeFor(entry.fileName);

      // Cancel in-flight VFS chunk reads promptly if the HTTP client (e.g.
      // libmpv probing MKV headers/cues) closes the connection mid-transfer.
      final reqCancel = CancelToken();
      var clientDisconnected = false;
      unawaited(
        req.response.done.then(
          (_) {
            clientDisconnected = true;
            reqCancel.cancel('client closed response');
          },
          onError: (_) {
            clientDisconnected = true;
            reqCancel.cancel('client disconnected');
          },
        ),
      );

      int statusCodeForError(EchoError err) => switch (err.code) {
            EchoErrorCode.notFound => HttpStatus.notFound,
            EchoErrorCode.authFailed => HttpStatus.forbidden,
            _ => HttpStatus.badGateway,
          };

      var totalSize = entry.totalSize;
      if (totalSize == null) {
        final probeRes = await entry.adapter.readRange(
          entry.remotePath,
          offset: 0,
          length: 1,
          cancelToken: reqCancel,
        );
        if (clientDisconnected || reqCancel.isCancelled) return;
        if (probeRes.isErr) {
          final status = statusCodeForError(probeRes.errorOrNull!);
          _emitDiag(
            'proxy_range_err entry=${entry.id} method=${req.method} '
            'phase=probe status=$status errCode=${probeRes.errorOrNull!.code.name}',
          );
          req.response.statusCode = status;
          await req.response.close();
          return;
        }
        totalSize = probeRes.valueOrNull!.totalSize;
        if (totalSize == null) {
          req.response.statusCode = HttpStatus.badGateway;
          await req.response.close();
          return;
        }
        entry.totalSize = totalSize;
      }

      if (totalSize < 0) {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
        return;
      }

      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      var start = 0;
      var end = totalSize > 0 ? totalSize - 1 : 0;
      var isPartial = false;

      if (rangeHeader != null && rangeHeader.trim().startsWith('bytes=')) {
        final parsed = _parseSingleByteRange(rangeHeader.trim(), totalSize);
        if (parsed == null) {
          req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */$totalSize',
          );
          await req.response.close();
          return;
        }
        start = parsed.start;
        end = parsed.end;
        isPartial = true;
      }

      final contentLength = totalSize == 0 ? 0 : (end - start + 1);
      if (req.method == 'HEAD' || contentLength == 0) {
        if (isPartial) {
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/$totalSize',
          );
        } else {
          req.response.statusCode = HttpStatus.ok;
        }
        req.response.contentLength = contentLength;
        await req.response.close();
        return;
      }

      // Fetch the initial small chunk BEFORE committing 200/206 headers so
      // upstream SMB/VFS failures return a truthful 502/404/403 status instead
      // of 200 OK with 0 bytes, and so libmpv receives first header bytes fast.
      final initialChunkCap =
          firstChunkMaxBytes > 0 && firstChunkMaxBytes < chunkSizeBytes
              ? firstChunkMaxBytes
              : chunkSizeBytes;
      final firstReadLen =
          contentLength < initialChunkCap ? contentLength : initialChunkCap;
      final firstSliceRes = await entry.adapter.readRange(
        entry.remotePath,
        offset: start,
        length: firstReadLen,
        cancelToken: reqCancel,
      );
      if (clientDisconnected || reqCancel.isCancelled || _disposed) {
        return;
      }
      if (!identical(_entries[entry.id], entry)) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      if (firstSliceRes.isErr) {
        final status = statusCodeForError(firstSliceRes.errorOrNull!);
        _emitDiag(
          'proxy_range_err entry=${entry.id} method=${req.method} '
          'rangeStart=$start status=$status errCode=${firstSliceRes.errorOrNull!.code.name}',
        );
        req.response.statusCode = status;
        await req.response.close();
        return;
      }
      final firstBytes = firstSliceRes.valueOrNull!.bytes;
      if (firstBytes.isEmpty) {
        entry.totalSize = null;
        _emitDiag(
          'proxy_range_err entry=${entry.id} method=${req.method} '
          'rangeStart=$start status=${HttpStatus.badGateway} errCode=emptyFirstChunk',
        );
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
        return;
      }

      if (isPartial) {
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$totalSize',
        );
      } else {
        req.response.statusCode = HttpStatus.ok;
      }
      req.response.contentLength = contentLength;

      Stream<List<int>> bodyStream() async* {
        var cursor = start;
        yield firstBytes;
        cursor += firstBytes.length;

        while (cursor <= end) {
          if (clientDisconnected ||
              reqCancel.isCancelled ||
              _disposed ||
              !identical(_entries[entry.id], entry)) {
            break;
          }
          final remaining = end - cursor + 1;
          final toRead = remaining < chunkSizeBytes ? remaining : chunkSizeBytes;
          final sliceRes = await entry.adapter.readRange(
            entry.remotePath,
            offset: cursor,
            length: toRead,
            cancelToken: reqCancel,
          );
          if (clientDisconnected ||
              reqCancel.isCancelled ||
              _disposed ||
              !identical(_entries[entry.id], entry)) {
            break;
          }
          if (sliceRes.isErr) {
            break;
          }
          final bytes = sliceRes.valueOrNull!.bytes;
          if (bytes.isEmpty) break;
          yield bytes;
          cursor += bytes.length;
        }
      }

      await req.response.addStream(bodyStream());
      await req.response.close();
    } catch (e, st) {
      final isClientDisconnect =
          e is SocketException || e is HttpException;
      if (!isClientDisconnect) {
        _reportError(e, st);
      }
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  static ({int start, int end})? _parseSingleByteRange(
    String header,
    int totalSize,
  ) {
    if (totalSize <= 0) return null;
    final spec = header.substring('bytes='.length).split(',').first.trim();
    final dashIdx = spec.indexOf('-');
    if (dashIdx < 0) return null;
    final startStr = spec.substring(0, dashIdx).trim();
    final endStr = spec.substring(dashIdx + 1).trim();

    if (startStr.isEmpty) {
      final suffixLen = int.tryParse(endStr);
      if (suffixLen == null || suffixLen <= 0) return null;
      final start = totalSize - suffixLen;
      return (start: start < 0 ? 0 : start, end: totalSize - 1);
    }

    final start = int.tryParse(startStr);
    if (start == null || start < 0 || start >= totalSize) return null;
    if (endStr.isEmpty) {
      return (start: start, end: totalSize - 1);
    }
    final parsedEnd = int.tryParse(endStr);
    if (parsedEnd == null || parsedEnd < start) return null;
    final end = parsedEnd >= totalSize ? totalSize - 1 : parsedEnd;
    return (start: start, end: end);
  }

  static ContentType _contentTypeFor(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.mp4') || lower.endsWith('.m4v')) {
      return ContentType('video', 'mp4');
    }
    if (lower.endsWith('.mkv')) return ContentType('video', 'x-matroska');
    if (lower.endsWith('.webm')) return ContentType('video', 'webm');
    if (lower.endsWith('.mov')) return ContentType('video', 'quicktime');
    if (lower.endsWith('.mp3')) return ContentType('audio', 'mpeg');
    if (lower.endsWith('.m4a')) return ContentType('audio', 'mp4');
    if (lower.endsWith('.aac')) return ContentType('audio', 'aac');
    if (lower.endsWith('.wav')) return ContentType('audio', 'wav');
    if (lower.endsWith('.flac')) return ContentType('audio', 'flac');
    if (lower.endsWith('.ogg')) return ContentType('audio', 'ogg');
    return ContentType.binary;
  }

  /// Shuts down the loopback HTTP server and clears all registered entries.
  Future<void> dispose() {
    _disposed = true;
    _bindGeneration++;
    return _serialize(() async {
      _entries.clear();
      await _closeCurrentServerLocked();
      if (!_invalidatedController.isClosed) {
        await _invalidatedController.close();
      }
      if (!_reboundController.isClosed) {
        await _reboundController.close();
      }
    });
  }
}
