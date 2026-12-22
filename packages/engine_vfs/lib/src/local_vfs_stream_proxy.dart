import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'vfs_models.dart';

final class _RegisteredStreamEntry {
  _RegisteredStreamEntry({
    required this.adapter,
    required this.remotePath,
    required this.fileName,
    this.totalSize,
  });

  final VfsAdapter adapter;
  final String remotePath;
  final String fileName;
  int? totalSize;
}

/// Loopback HTTP Range streaming proxy bridging any [VfsAdapter] (SMB / WebDAV)
/// to `libmpv` (`media_kit`) on Windows, macOS, and iOS/iPadOS.
///
/// Serves `HEAD` and `GET` requests with `Accept-Ranges: bytes` and RFC 7233
/// `206 Partial Content` responses using a per-instance random secret token.
final class LocalVfsStreamProxy {
  /// Larger chunks cut SMB session/handle setup overhead during streaming
  /// while keeping per-request memory bounded.
  LocalVfsStreamProxy({this.chunkSizeBytes = 2 * 1024 * 1024});

  final int chunkSizeBytes;
  final Map<String, _RegisteredStreamEntry> _entries =
      <String, _RegisteredStreamEntry>{};
  final Random _rng = Random.secure();

  HttpServer? _server;
  String? _token;
  int _nextId = 1;
  Future<void>? _startFuture;

  bool get isRunning => _server != null;

  String _generateToken() {
    final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _ensureStarted() {
    if (_server != null) return Future<void>.value();
    return _startFuture ??= _bind();
  }

  Future<void> _bind() async {
    final token = _generateToken();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _token = token;
    _server = server;
    server.listen(_handleRequest);
  }

  /// Registers [remotePath] on [adapter] and returns a loopback `http://127.0.0.1`
  /// URL playable by `media_kit` / `libmpv` with random byte-range seeking.
  Future<Uri> register(
    VfsAdapter adapter,
    String remotePath, {
    int? totalSize,
    String? fileName,
  }) async {
    await _ensureStarted();
    final id = (_nextId++).toString();
    final normPath = normalizeRemotePath(remotePath);
    final segs = normPath.split('/').where((s) => s.isNotEmpty).toList();
    final resolvedName = (fileName != null && fileName.trim().isNotEmpty)
        ? fileName.trim()
        : (segs.isNotEmpty ? segs.last : 'media');

    _entries[id] = _RegisteredStreamEntry(
      adapter: adapter,
      remotePath: normPath,
      fileName: resolvedName,
      totalSize: totalSize,
    );

    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: _server!.port,
      path: '/$_token/$id/${Uri.encodeComponent(resolvedName)}',
    );
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final segs = req.uri.pathSegments;
      if (segs.length < 2 || segs[0] != _token) {
        req.response.statusCode = HttpStatus.forbidden;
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

      req.response.headers.set('Accept-Ranges', 'bytes');
      req.response.headers.contentType = _contentTypeFor(entry.fileName);

      var totalSize = entry.totalSize;
      if (totalSize == null) {
        final probeRes = await entry.adapter.readRange(
          entry.remotePath,
          offset: 0,
          length: 1,
        );
        if (probeRes.isErr) {
          req.response.statusCode = HttpStatus.badGateway;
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

      if (req.method == 'HEAD' || contentLength == 0) {
        await req.response.close();
        return;
      }

      var cursor = start;
      while (cursor <= end) {
        final remaining = end - cursor + 1;
        final toRead = remaining < chunkSizeBytes ? remaining : chunkSizeBytes;
        final sliceRes = await entry.adapter.readRange(
          entry.remotePath,
          offset: cursor,
          length: toRead,
        );
        if (sliceRes.isErr) {
          break;
        }
        final bytes = sliceRes.valueOrNull!.bytes;
        if (bytes.isEmpty) break;
        req.response.add(bytes);
        await req.response.flush();
        cursor += bytes.length;
      }
      await req.response.close();
    } catch (_) {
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
  Future<void> dispose() async {
    _entries.clear();
    final server = _server;
    _server = null;
    _startFuture = null;
    if (server != null) {
      await server.close(force: true);
    }
  }
}
