import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

/// Supported remote virtual file system / feed protocols.
enum VfsProtocol {
  webdav('webdav'),
  rss('rss'),
  smb('smb');

  const VfsProtocol(this.dbValue);
  final String dbValue;

  static VfsProtocol? parse(String raw) {
    final lower = raw.trim().toLowerCase();
    for (final v in values) {
      if (v.dbValue == lower) return v;
    }
    return null;
  }
}

/// Decrypted connection credentials. [toString] strictly redacts secrets.
final class VfsCredentials {
  const VfsCredentials({
    required this.username,
    required this.password,
  });

  final String username;
  final String password;

  String toBasicAuthHeader() =>
      'Basic ${base64Encode(utf8.encode('$username:$password'))}';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'username': username,
        'password': password,
      };

  factory VfsCredentials.fromJson(Map<String, dynamic> json) {
    return VfsCredentials(
      username: json['username'] as String? ?? '',
      password: json['password'] as String? ?? '',
    );
  }

  @override
  String toString() => 'VfsCredentials(username: $username, password: [REDACTED])';
}

/// UI-safe saved remote connection metadata excluding ciphertext/secrets.
final class VfsConnectionConfig {
  const VfsConnectionConfig({
    required this.id,
    required this.protocol,
    required this.name,
    required this.endpointUrl,
    required this.updatedAt,
    this.lastBrowseDir,
    this.hasCredentials = false,
  });

  final String id;
  final VfsProtocol protocol;
  final String name;
  final String endpointUrl;
  final String? lastBrowseDir;
  final int updatedAt;
  final bool hasCredentials;
}

/// Single file or directory entry returned by a [VfsAdapter].
final class VfsEntry {
  const VfsEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    this.sizeBytes,
    this.modifiedAt,
    this.contentType,
    this.etag,
    this.downloadUri,
  });

  final String path;
  final String name;
  final bool isDirectory;
  final int? sizeBytes;
  final DateTime? modifiedAt;
  final String? contentType;
  final String? etag;
  final Uri? downloadUri;
}

/// Contiguous byte window read from a remote VFS file.
final class VfsByteSlice {
  const VfsByteSlice({
    required this.offset,
    required this.bytes,
    this.totalSize,
    this.etag,
  });

  final int offset;
  final Uint8List bytes;
  final int? totalSize;
  final String? etag;
}

/// Abstract Virtual File System adapter contract (WebDAV in 2B, SMB in 2D).
abstract interface class VfsAdapter {
  VfsProtocol get protocol;

  Future<Result<void, EchoError>> testConnection({CancelToken? cancelToken});

  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  });

  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  });

  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  });

  Map<String, String> buildPlaybackHeaders();
}

/// Normalizes a virtual remote POSIX path (`/a/b/` -> `/a/b`, empty -> `/`).
String normalizeRemotePath(String rawPath) {
  final replaced = rawPath.trim().replaceAll('\\', '/');
  if (replaced.isEmpty || replaced == '/') return '/';
  final stack = <String>[];
  for (final part in replaced.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (stack.isNotEmpty) stack.removeLast();
      continue;
    }
    stack.add(part);
  }
  if (stack.isEmpty) return '/';
  return '/${stack.join('/')}';
}

/// Joins a remote POSIX directory path and child segment without `package:path`.
String joinRemotePath(String baseDir, String childName) {
  final normBase = normalizeRemotePath(baseDir);
  final cleanChild = childName.trim().replaceAll('/', '');
  if (cleanChild.isEmpty) return normBase;
  return normBase == '/' ? '/$cleanChild' : '$normBase/$cleanChild';
}

/// Returns the parent directory POSIX path (`/` for top-level or root).
String parentRemotePath(String remotePath) {
  final norm = normalizeRemotePath(remotePath);
  if (norm == '/') return '/';
  final idx = norm.lastIndexOf('/');
  if (idx <= 0) return '/';
  return norm.substring(0, idx);
}

/// Percent-decodes a single URI segment once while preserving invalid escapes safely.
String decodeRemoteSegment(String segment) {
  try {
    return Uri.decodeComponent(segment);
  } catch (_) {
    return segment;
  }
}

/// Strips userinfo, fragments, and trailing non-root slashes from an HTTP(S) URL.
Result<Uri, EchoError> validateHttpUrl(String rawUrl) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) {
    return const Err<Uri, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '服务器地址不能为空',
      ),
    );
  }
  final parsed = Uri.tryParse(trimmed);
  if (parsed == null ||
      !parsed.hasScheme ||
      (parsed.scheme != 'http' && parsed.scheme != 'https') ||
      parsed.host.trim().isEmpty) {
    return const Err<Uri, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '请输入有效的 http:// 或 https:// 地址',
      ),
    );
  }
  var cleanPath = parsed.path;
  while (cleanPath.length > 1 && cleanPath.endsWith('/')) {
    cleanPath = cleanPath.substring(0, cleanPath.length - 1);
  }
  final cleanUri = Uri(
    scheme: parsed.scheme.toLowerCase(),
    host: parsed.host.toLowerCase(),
    port: parsed.hasPort ? parsed.port : null,
    path: cleanPath,
    query: parsed.hasQuery ? parsed.query : null,
  );
  return Ok<Uri, EchoError>(cleanUri);
}

/// Strips any userinfo before logging/displaying a URL.
String sanitizeUrlForDisplay(Uri uri) => Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    ).toString();

/// Normalized SMB server/share endpoint (`smb://host[:port]/share[/basePath]`).
final class SmbEndpoint {
  const SmbEndpoint({
    required this.host,
    this.port = 445,
    required this.share,
    this.basePath = '/',
  });

  final String host;
  final int port;
  final String share;
  final String basePath;

  String get canonicalUrl {
    final portSuffix = port == 445 ? '' : ':$port';
    if (share.isEmpty) {
      return 'smb://$host$portSuffix';
    }
    final normBase = normalizeRemotePath(basePath);
    final suffix = normBase == '/' ? '' : normBase;
    return 'smb://$host$portSuffix/$share$suffix';
  }

  /// Resolves [remotePath] to a Windows UNC path (`\\host\share\...`).
  String toUncPath(String remotePath) {
    if (share.isEmpty) return '\\\\$host';
    final segs = _joinedSegments(remotePath);
    if (segs.isEmpty) return '\\\\$host\\$share';
    return '\\\\$host\\$share\\${segs.join('\\')}';
  }

  /// Resolves [remotePath] to an encoded `smb://` URI for non-Windows targets.
  String toSmbUri(String remotePath) {
    final portSuffix = port == 445 ? '' : ':$port';
    if (share.isEmpty) {
      return 'smb://$host$portSuffix';
    }
    final segs = <String>[share, ..._joinedSegments(remotePath)];
    final encodedPath = segs.map(Uri.encodeComponent).join('/');
    return 'smb://$host$portSuffix/$encodedPath';
  }

  List<String> _joinedSegments(String remotePath) {
    final normBase = normalizeRemotePath(basePath);
    final normRel = normalizeRemotePath(remotePath);
    return <String>[
      if (normBase != '/') ...normBase.substring(1).split('/'),
      if (normRel != '/') ...normRel.substring(1).split('/'),
    ];
  }
}

/// Validates and normalizes `smb://...` or Windows UNC `\\host\share\...` input.
Result<SmbEndpoint, EchoError> validateSmbUrl(String rawUrl) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) {
    return const Err<SmbEndpoint, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: 'SMB 服务器地址不能为空',
      ),
    );
  }

  var normalizedInput = trimmed;
  if (normalizedInput.startsWith(r'\\')) {
    final uncBody =
        normalizedInput.substring(2).replaceAll('\\', '/').replaceAll(RegExp('^/+'), '');
    normalizedInput = 'smb://$uncBody';
  } else {
    normalizedInput = normalizedInput.replaceAll('\\', '/');
  }

  final parsed = Uri.tryParse(normalizedInput);
  if (parsed == null ||
      !parsed.hasScheme ||
      parsed.scheme.toLowerCase() != 'smb' ||
      parsed.host.trim().isEmpty) {
    return const Err<SmbEndpoint, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '请输入有效的 smb://host/share 或 \\\\host\\share 地址',
      ),
    );
  }

  final port = parsed.hasPort ? parsed.port : 445;
  if (port < 1 || port > 65535) {
    return const Err<SmbEndpoint, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: 'SMB 端口号必须在 1–65535 之间',
      ),
    );
  }

  final segs = parsed.path
      .split('/')
      .where((s) => s.isNotEmpty)
      .map(decodeRemoteSegment)
      .toList(growable: false);
  final share = segs.isEmpty ? '' : segs.first;
  final basePath =
      segs.length <= 1 ? '/' : '/${segs.sublist(1).join('/')}';

  return Ok<SmbEndpoint, EchoError>(
    SmbEndpoint(
      host: parsed.host.toLowerCase(),
      port: port,
      share: share,
      basePath: basePath,
    ),
  );
}

/// Natural numeric sort comparator (`Ep2` before `Ep10`) for remote directory listings.
int compareRemoteNamesNaturally(String a, String b) {
  final regex = RegExp(r'(\d+)|(\D+)');
  final aTokens = regex.allMatches(a).map((m) => m.group(0)!).toList();
  final bTokens = regex.allMatches(b).map((m) => m.group(0)!).toList();
  final minLen =
      aTokens.length < bTokens.length ? aTokens.length : bTokens.length;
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
