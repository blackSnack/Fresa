import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'vfs_models.dart';

/// Pure-Dart WebDAV VFS adapter (`PROPFIND` directory listing + HTTP `Range`).
final class WebDavVfsAdapter implements VfsAdapter {
  WebDavVfsAdapter({
    required this.config,
    this.credentials,
    http.Client? httpClient,
    this.maxXmlBytes = 10 * 1024 * 1024,
    this.requestTimeout = const Duration(seconds: 10),
  })  : _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final VfsConnectionConfig config;
  final VfsCredentials? credentials;
  final int maxXmlBytes;
  final Duration requestTimeout;
  final http.Client _client;
  final bool _ownsClient;

  static const String _propfindBody =
      '<?xml version="1.0" encoding="utf-8"?>'
      '<d:propfind xmlns:d="DAV:">'
      '<d:prop>'
      '<d:resourcetype/>'
      '<d:getcontentlength/>'
      '<d:getcontenttype/>'
      '<d:getetag/>'
      '<d:getlastmodified/>'
      '</d:prop>'
      '</d:propfind>';

  @override
  VfsProtocol get protocol => VfsProtocol.webdav;

  @override
  Map<String, String> buildPlaybackHeaders() {
    if (credentials == null ||
        (credentials!.username.isEmpty && credentials!.password.isEmpty)) {
      return const <String, String>{};
    }
    return <String, String>{
      'Authorization': credentials!.toBasicAuthHeader(),
    };
  }

  /// Releases the HTTP client if owned by this adapter instance.
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Result<Uri, EchoError> _resolveUri(String remotePath, {bool trailingSlash = false}) {
    final baseRes = validateHttpUrl(config.endpointUrl);
    if (baseRes.isErr) return baseRes;
    final baseUri = baseRes.valueOrNull!;
    final normBasePath = normalizeRemotePath(baseUri.path);
    final normRel = normalizeRemotePath(remotePath);

    final baseSegs =
        normBasePath == '/' ? const <String>[] : normBasePath.substring(1).split('/');
    final relSegs =
        normRel == '/' ? const <String>[] : normRel.substring(1).split('/');

    final fullSegs = <String>[...baseSegs, ...relSegs];
    final joinedPath = fullSegs.isEmpty
        ? '/'
        : '/${fullSegs.map(Uri.encodeComponent).join('/')}${trailingSlash ? '/' : ''}';

    return Ok<Uri, EchoError>(
      Uri(
        scheme: baseUri.scheme,
        host: baseUri.host,
        port: baseUri.hasPort ? baseUri.port : null,
        path: joinedPath,
      ),
    );
  }

  Future<Result<({int statusCode, Map<String, String> headers, Uint8List bodyBytes}), EchoError>>
      _sendRequest({
    required String method,
    required Uri uri,
    Map<String, String> extraHeaders = const <String, String>{},
    String? textBody,
    int? maxBodyBytes,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err(
        EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
      );
    }

    try {
      var currentUri = uri;
      for (var hop = 0; hop < 4; hop++) {
        final req = http.Request(method, currentUri);
        req.followRedirects = false;
        req.headers.addAll(buildPlaybackHeaders());
        req.headers.addAll(extraHeaders);
        if (textBody != null) {
          req.body = textBody;
        }

        final streamed = await _client.send(req).timeout(requestTimeout);
        if (cancelToken?.isCancelled ?? false) {
          await streamed.stream.drain<void>().catchError((_) {});
          return const Err(
            EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
          );
        }

        // Only follow same-origin redirects so credentials are never leaked.
        if (streamed.statusCode >= 300 && streamed.statusCode < 400) {
          await streamed.stream.drain<void>().catchError((_) {});
          final loc = streamed.headers['location'];
          if (loc == null || loc.isEmpty) break;
          final nextUri = currentUri.resolve(loc);
          if (nextUri.scheme != currentUri.scheme ||
              nextUri.host != currentUri.host ||
              nextUri.port != currentUri.port) {
            return const Err(
              EchoError(
                code: EchoErrorCode.authFailed,
                message: '已阻止跨源重定向携带凭据',
              ),
            );
          }
          currentUri = nextUri;
          continue;
        }

        final collected = <int>[];
        await for (final chunk in streamed.stream) {
          if (cancelToken?.isCancelled ?? false) {
            return const Err(
              EchoError(code: EchoErrorCode.cancelled, message: '操作已取消'),
            );
          }
          collected.addAll(chunk);
          if (maxBodyBytes != null && collected.length > maxBodyBytes) {
            return Err(
              EchoError(
                code: EchoErrorCode.invalidInput,
                message: '响应大小超过上限 (${maxBodyBytes ~/ (1024 * 1024)} MB)',
              ),
            );
          }
        }

        return Ok((
          statusCode: streamed.statusCode,
          headers: streamed.headers,
          bodyBytes: Uint8List.fromList(collected),
        ));
      }

      return const Err(
        EchoError(code: EchoErrorCode.networkError, message: 'WebDAV 重定向次数过多'),
      );
    } on TimeoutException {
      return Err(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'WebDAV 请求超时，请检查地址或网络 (${sanitizeUrlForDisplay(uri)})',
        ),
      );
    } catch (e) {
      return Err(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'WebDAV 网络请求失败 (${sanitizeUrlForDisplay(uri)})',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> testConnection({CancelToken? cancelToken}) async {
    final uriRes = _resolveUri('/', trailingSlash: true);
    if (uriRes.isErr) return Err(uriRes.errorOrNull!);
    final targetUri = uriRes.valueOrNull!;

    var res = await _sendRequest(
      method: 'PROPFIND',
      uri: targetUri,
      extraHeaders: const <String, String>{
        'Depth': '0',
        'Content-Type': 'application/xml; charset=utf-8',
      },
      textBody: _propfindBody,
      maxBodyBytes: maxXmlBytes,
      cancelToken: cancelToken,
    );
    if (res.isErr) return Err(res.errorOrNull!);

    var response = res.valueOrNull!;
    // Some WebDAV servers disallow Depth: 0 on root collections; retry with Depth: 1.
    if (response.statusCode == 403 || response.statusCode == 405) {
      final retryRes = await _sendRequest(
        method: 'PROPFIND',
        uri: targetUri,
        extraHeaders: const <String, String>{
          'Depth': '1',
          'Content-Type': 'application/xml; charset=utf-8',
        },
        textBody: _propfindBody,
        maxBodyBytes: maxXmlBytes,
        cancelToken: cancelToken,
      );
      if (retryRes.isOk) {
        res = retryRes;
        response = retryRes.valueOrNull!;
      }
    }

    final status = response.statusCode;
    if (status == 401) {
      return const Err(
        EchoError(code: EchoErrorCode.authFailed, message: 'WebDAV 认证失败，请检查用户名或密码'),
      );
    }
    if (status == 403) {
      return const Err(
        EchoError(code: EchoErrorCode.authFailed, message: 'WebDAV 拒绝访问，请检查账号权限或目录路径'),
      );
    }
    if (status == 404) {
      return const Err(
        EchoError(code: EchoErrorCode.notFound, message: 'WebDAV 目录路径不存在'),
      );
    }
    if (status == 405) {
      return const Err(
        EchoError(code: EchoErrorCode.invalidInput, message: '目标地址不支持 WebDAV PROPFIND，请确认服务路径'),
      );
    }
    if (status != 207 && status != 200) {
      return Err(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'WebDAV 服务器返回 HTTP $status',
        ),
      );
    }

    try {
      final doc = XmlDocument.parse(utf8.decode(response.bodyBytes, allowMalformed: true));
      final rootName = doc.rootElement.localName.toLowerCase();
      if (rootName != 'multistatus') {
        return const Err(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '目标地址未返回标准 WebDAV multistatus 响应',
          ),
        );
      }
      return const Ok(null);
    } catch (_) {
      return const Err(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '目标地址响应不是有效的 WebDAV XML',
        ),
      );
    }
  }

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async {
    final uriRes = _resolveUri(dirPath, trailingSlash: true);
    if (uriRes.isErr) return Err(uriRes.errorOrNull!);
    final targetUri = uriRes.valueOrNull!;

    final res = await _sendRequest(
      method: 'PROPFIND',
      uri: targetUri,
      extraHeaders: const <String, String>{
        'Depth': '1',
        'Content-Type': 'application/xml; charset=utf-8',
      },
      textBody: _propfindBody,
      maxBodyBytes: maxXmlBytes,
      cancelToken: cancelToken,
    );
    if (res.isErr) return Err(res.errorOrNull!);

    final response = res.valueOrNull!;
    if (response.statusCode == 401 || response.statusCode == 403) {
      return const Err(
        EchoError(code: EchoErrorCode.authFailed, message: 'WebDAV 认证失败'),
      );
    }
    if (response.statusCode == 404) {
      return const Err(
        EchoError(code: EchoErrorCode.notFound, message: '远程目录不存在'),
      );
    }
    if (response.statusCode != 207 && response.statusCode != 200) {
      return Err(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '列举目录失败 (HTTP ${response.statusCode})',
        ),
      );
    }

    try {
      final xmlText = utf8.decode(response.bodyBytes, allowMalformed: true);
      final doc = XmlDocument.parse(xmlText);
      if (doc.rootElement.localName.toLowerCase() != 'multistatus') {
        return const Err(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'WebDAV 目录响应无效',
          ),
        );
      }

      final baseEndpoint = validateHttpUrl(config.endpointUrl).valueOrNull!;
      final basePrefixSegs = _decodedPathSegments(baseEndpoint.path);
      final requestedRelPath = normalizeRemotePath(dirPath);
      final entries = <VfsEntry>[];

      for (final node in doc.descendants.whereType<XmlElement>()) {
        if (node.localName.toLowerCase() != 'response') continue;

        final hrefElem = _firstChildByLocalName(node, 'href');
        final rawHref = hrefElem?.innerText.trim() ?? '';
        if (rawHref.isEmpty) continue;

        final entryUri = _safeResolveHref(targetUri, rawHref);
        if (entryUri == null) continue;

        final entryAllSegs = _decodedPathSegments(entryUri.path);
        final relSegs = _stripPrefixSegments(entryAllSegs, basePrefixSegs);
        final relPath = relSegs.isEmpty ? '/' : '/${relSegs.join('/')}';
        if (relPath == requestedRelPath) {
          // Exclude the queried directory itself.
          continue;
        }

        final prop = _findPropElement(node);
        final resType = prop == null ? null : _firstChildByLocalName(prop, 'resourcetype');
        final hasCollection = resType != null &&
            resType.descendants
                .whereType<XmlElement>()
                .any((e) => e.localName.toLowerCase() == 'collection');
        final isDirectory = hasCollection || rawHref.endsWith('/');

        final lenText =
            prop == null ? null : _firstChildByLocalName(prop, 'getcontentlength')?.innerText.trim();
        final sizeBytes = lenText == null ? null : int.tryParse(lenText);
        final contentType =
            prop == null ? null : _firstChildByLocalName(prop, 'getcontenttype')?.innerText.trim();
        final etag =
            prop == null ? null : _firstChildByLocalName(prop, 'getetag')?.innerText.trim();
        final modRaw =
            prop == null ? null : _firstChildByLocalName(prop, 'getlastmodified')?.innerText.trim();
        DateTime? modifiedAt;
        if (modRaw != null && modRaw.isNotEmpty) {
          try {
            modifiedAt = HttpDate.parse(modRaw);
          } catch (_) {
            modifiedAt = DateTime.tryParse(modRaw);
          }
        }

        final name = relSegs.isNotEmpty ? relSegs.last : '/';
        entries.add(
          VfsEntry(
            path: relPath,
            name: name,
            isDirectory: isDirectory,
            sizeBytes: isDirectory ? null : sizeBytes,
            modifiedAt: modifiedAt,
            contentType: (contentType != null && contentType.isNotEmpty)
                ? contentType
                : null,
            etag: (etag != null && etag.isNotEmpty) ? etag : null,
            downloadUri: entryUri,
          ),
        );
      }

      entries.sort((a, b) {
        if (a.isDirectory != b.isDirectory) {
          return a.isDirectory ? -1 : 1;
        }
        return _naturalCompare(a.name, b.name);
      });
      return Ok<List<VfsEntry>, EchoError>(entries);
    } catch (e) {
      return Err<List<VfsEntry>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '解析 WebDAV 目录响应失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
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
    final uriRes = _resolveUri(remotePath);
    if (uriRes.isErr) return Err(uriRes.errorOrNull!);

    final end = offset + length - 1;
    final res = await _sendRequest(
      method: 'GET',
      uri: uriRes.valueOrNull!,
      extraHeaders: <String, String>{
        'Range': 'bytes=$offset-$end',
      },
      maxBodyBytes: 64 * 1024 * 1024,
      cancelToken: cancelToken,
    );
    if (res.isErr) return Err(res.errorOrNull!);

    final response = res.valueOrNull!;
    if (response.statusCode == 401 || response.statusCode == 403) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: 'WebDAV 认证失败'),
      );
    }
    if (response.statusCode == 404) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '远程文件不存在'),
      );
    }

    if (response.statusCode == 206) {
      final total = _parseTotalSizeFromContentRange(response.headers['content-range']);
      final slice = response.bodyBytes.length > length
          ? response.bodyBytes.sublist(0, length)
          : response.bodyBytes;
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: slice,
          totalSize: total,
          etag: response.headers['etag'],
        ),
      );
    }

    if (response.statusCode == 200) {
      final totalLen = response.bodyBytes.length;
      if (offset >= totalLen) {
        return Ok<VfsByteSlice, EchoError>(
          VfsByteSlice(
            offset: offset,
            bytes: Uint8List(0),
            totalSize: totalLen,
            etag: response.headers['etag'],
          ),
        );
      }
      final safeEnd = (offset + length) > totalLen ? totalLen : (offset + length);
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: response.bodyBytes.sublist(offset, safeEnd),
          totalSize: totalLen,
          etag: response.headers['etag'],
        ),
      );
    }

    return Err<VfsByteSlice, EchoError>(
      EchoError(
        code: EchoErrorCode.networkError,
        message: '读取远程文件分片失败 (HTTP ${response.statusCode})',
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async {
    final uriRes = _resolveUri(remotePath);
    if (uriRes.isErr) return Err(uriRes.errorOrNull!);

    final res = await _sendRequest(
      method: 'GET',
      uri: uriRes.valueOrNull!,
      maxBodyBytes: maxBytes,
      cancelToken: cancelToken,
    );
    if (res.isErr) return Err(res.errorOrNull!);

    final response = res.valueOrNull!;
    if (response.statusCode == 401 || response.statusCode == 403) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: 'WebDAV 认证失败'),
      );
    }
    if (response.statusCode == 404) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '远程文件不存在'),
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '下载远程文件失败 (HTTP ${response.statusCode})',
        ),
      );
    }
    return Ok<Uint8List, EchoError>(response.bodyBytes);
  }

  static XmlElement? _firstChildByLocalName(XmlElement parent, String target) {
    final lower = target.toLowerCase();
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.localName.toLowerCase() == lower) return child;
    }
    return null;
  }

  static XmlElement? _findPropElement(XmlElement responseNode) {
    final propstat = _firstChildByLocalName(responseNode, 'propstat');
    if (propstat != null) {
      final p = _firstChildByLocalName(propstat, 'prop');
      if (p != null) return p;
    }
    return _firstChildByLocalName(responseNode, 'prop');
  }

  static Uri? _safeResolveHref(Uri baseUri, String rawHref) {
    try {
      return baseUri.resolve(rawHref);
    } catch (_) {
      final escaped = rawHref.replaceAll(' ', '%20');
      try {
        return baseUri.resolve(escaped);
      } catch (_) {
        return null;
      }
    }
  }

  static List<String> _decodedPathSegments(String rawPath) {
    return rawPath
        .split('/')
        .where((s) => s.isNotEmpty)
        .map(decodeRemoteSegment)
        .toList(growable: false);
  }

  static List<String> _stripPrefixSegments(
    List<String> full,
    List<String> prefix,
  ) {
    if (prefix.isEmpty || full.length < prefix.length) return full;
    for (var i = 0; i < prefix.length; i++) {
      if (full[i] != prefix[i]) return full;
    }
    return full.sublist(prefix.length);
  }

  static int? _parseTotalSizeFromContentRange(String? header) {
    if (header == null || header.isEmpty) return null;
    final slash = header.indexOf('/');
    if (slash < 0 || slash + 1 >= header.length) return null;
    final totalStr = header.substring(slash + 1).trim();
    if (totalStr == '*') return null;
    return int.tryParse(totalStr);
  }

  static int _naturalCompare(String a, String b) {
    final regex = RegExp(r'(\d+)|(\D+)');
    final aTokens = regex.allMatches(a).map((m) => m.group(0)!).toList();
    final bTokens = regex.allMatches(b).map((m) => m.group(0)!).toList();
    final minLen = aTokens.length < bTokens.length ? aTokens.length : bTokens.length;
    for (var i = 0; i < minLen; i++) {
      final sa = aTokens[i];
      final sb = bTokens[i];
      final na = int.tryParse(sa);
      final nb = int.tryParse(sb);
      final cmp = (na != null && nb != null)
          ? na.compareTo(nb)
          : sa.toLowerCase().compareTo(sb.toLowerCase());
      if (cmp != 0) return cmp;
    }
    return aTokens.length.compareTo(bTokens.length);
  }
}
