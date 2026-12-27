import 'package:meta/meta.dart';

import 'echo_logger.dart';
import 'result.dart';

/// Canonical media source schemes across library, source, and playback ports.
enum MediaSourceScheme {
  local('local'),
  asset('asset'),
  smb('smb'),
  webdav('webdav'),
  rss('rss'),
  stream('stream');

  const MediaSourceScheme(this.dbValue);

  final String dbValue;

  static MediaSourceScheme? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final scheme in values) {
      if (scheme.dbValue == normalized) return scheme;
    }
    return null;
  }
}

/// Resolved media source passed to playback, frame thumbnail, and audio
/// extraction ports so auth headers and opaque references never get dropped.
@immutable
final class MediaSourceHandle {
  const MediaSourceHandle._({
    required this.uri,
    required this.scheme,
    required this.httpHeaders,
    this.bookmarkRef,
    this.sourceConnectionId,
    this.sourceIdentity,
  });

  /// Canonical prefix for iOS security-scoped file bookmarks.
  static const String localBookmarkSchemePrefix = 'local-bookmark://';

  /// Canonical prefix for zero-duplication iOS Photos asset references.
  static const String photoAssetSchemePrefix = 'phasset://';

  /// Returns `true` when [uri] is an iOS Photos library asset reference.
  static bool isPhotoAssetReference(String uri) =>
      uri.startsWith(photoAssetSchemePrefix);

  /// Returns `true` when [uri] is an opaque managed local reference
  /// (`local-bookmark://` or `phasset://`) that must be resolved via
  /// `SecurityBookmarkService` instead of raw `File(...)` / direct probing.
  static bool isManagedLocalReference(String uri) =>
      uri.startsWith(localBookmarkSchemePrefix) ||
      uri.startsWith(photoAssetSchemePrefix);

  factory MediaSourceHandle({
    required String uri,
    required MediaSourceScheme scheme,
    Map<String, String> httpHeaders = const <String, String>{},
    String? bookmarkRef,
    String? sourceConnectionId,
    String? sourceIdentity,
  }) {
    final created = create(
      uri: uri,
      scheme: scheme,
      httpHeaders: httpHeaders,
      bookmarkRef: bookmarkRef,
      sourceConnectionId: sourceConnectionId,
      sourceIdentity: sourceIdentity,
    );
    return created.fold(
      onOk: (handle) => handle,
      onErr: (error) => throw ArgumentError.value(uri, 'uri', error.message),
    );
  }

  /// Validates and constructs a [MediaSourceHandle] without throwing.
  static Result<MediaSourceHandle, EchoError> create({
    required String uri,
    required MediaSourceScheme scheme,
    Map<String, String> httpHeaders = const <String, String>{},
    String? bookmarkRef,
    String? sourceConnectionId,
    String? sourceIdentity,
  }) {
    final trimmedUri = uri.trim();
    if (trimmedUri.isEmpty) {
      return const Err<MediaSourceHandle, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Media source uri must not be empty',
        ),
      );
    }
    return Ok<MediaSourceHandle, EchoError>(
      MediaSourceHandle._(
        uri: trimmedUri,
        scheme: scheme,
        httpHeaders: Map<String, String>.unmodifiable(
          Map<String, String>.from(httpHeaders),
        ),
        bookmarkRef: bookmarkRef,
        sourceConnectionId: sourceConnectionId,
        sourceIdentity: sourceIdentity,
      ),
    );
  }

  final String uri;
  final MediaSourceScheme scheme;

  /// Deeply frozen HTTP request headers (e.g., WebDAV/stream auth).
  ///
  /// Original header casing is preserved for outbound requests; equality and
  /// hashing compare header names case-insensitively per HTTP semantics.
  final Map<String, String> httpHeaders;

  /// Opaque platform reference token (e.g., iOS Security-Scoped Bookmark handle).
  final String? bookmarkRef;

  /// Optional global `remote_connections.id` for read-time availability checks.
  final String? sourceConnectionId;

  /// Optional stable source identity fingerprint for stale-write protection (D24).
  final String? sourceIdentity;

  MediaSourceHandle copyWith({
    String? uri,
    MediaSourceScheme? scheme,
    Map<String, String>? httpHeaders,
    String? bookmarkRef,
    bool clearBookmarkRef = false,
    String? sourceConnectionId,
    bool clearSourceConnectionId = false,
    String? sourceIdentity,
    bool clearSourceIdentity = false,
  }) {
    return MediaSourceHandle(
      uri: uri ?? this.uri,
      scheme: scheme ?? this.scheme,
      httpHeaders: httpHeaders ?? this.httpHeaders,
      bookmarkRef: clearBookmarkRef ? null : (bookmarkRef ?? this.bookmarkRef),
      sourceConnectionId: clearSourceConnectionId
          ? null
          : (sourceConnectionId ?? this.sourceConnectionId),
      sourceIdentity:
          clearSourceIdentity ? null : (sourceIdentity ?? this.sourceIdentity),
    );
  }

  static bool _isSensitiveName(String name) {
    final lower = name.toLowerCase();
    return lower == 'authorization' ||
        lower == 'proxy-authorization' ||
        lower == 'cookie' ||
        lower == 'set-cookie' ||
        lower == 'x-api-key' ||
        lower == 'api-key' ||
        lower == 'sig' ||
        lower == 'signature' ||
        lower.contains('token') ||
        lower.contains('secret') ||
        lower.contains('password');
  }

  static Map<String, String> _canonicalHeaders(Map<String, String> headers) {
    final normalized = <String, String>{};
    for (final entry in headers.entries) {
      normalized[entry.key.toLowerCase()] = entry.value;
    }
    return normalized;
  }

  static bool _mapsEqual(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  static String _sanitizeUriForLog(String raw) {
    final parsed = Uri.tryParse(raw);
    if (parsed == null || (!parsed.hasAuthority && !parsed.hasQuery)) {
      return EchoLogger.sanitize(raw);
    }
    var updated = parsed;
    if (updated.userInfo.isNotEmpty) {
      updated = updated.replace(userInfo: '');
    }
    if (!updated.hasQuery) {
      return EchoLogger.sanitize(updated.toString());
    }
    final queryParts = <String>[];
    for (final entry in updated.queryParametersAll.entries) {
      final safeKey = Uri.encodeQueryComponent(entry.key);
      if (_isSensitiveName(entry.key)) {
        queryParts.add('$safeKey=[REDACTED]');
      } else {
        for (final val in entry.value) {
          queryParts.add('$safeKey=${Uri.encodeQueryComponent(val)}');
        }
      }
    }
    final withoutQuery = updated.replace(query: '').toString();
    final base = withoutQuery.endsWith('?')
        ? withoutQuery.substring(0, withoutQuery.length - 1)
        : withoutQuery;
    final sanitizedBase = EchoLogger.sanitize(base);
    final fragIdx = sanitizedBase.indexOf('#');
    if (fragIdx >= 0) {
      final prefix = sanitizedBase.substring(0, fragIdx);
      final fragment = sanitizedBase.substring(fragIdx);
      return '$prefix?${queryParts.join('&')}$fragment';
    }
    return '$sanitizedBase?${queryParts.join('&')}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MediaSourceHandle || runtimeType != other.runtimeType) {
      return false;
    }
    return uri == other.uri &&
        scheme == other.scheme &&
        bookmarkRef == other.bookmarkRef &&
        sourceConnectionId == other.sourceConnectionId &&
        sourceIdentity == other.sourceIdentity &&
        _mapsEqual(
          _canonicalHeaders(httpHeaders),
          _canonicalHeaders(other.httpHeaders),
        );
  }

  @override
  int get hashCode {
    final canonical = _canonicalHeaders(httpHeaders);
    final sortedKeys = canonical.keys.toList()..sort();
    return Object.hash(
      uri,
      scheme,
      bookmarkRef,
      sourceConnectionId,
      sourceIdentity,
      Object.hashAll(
        sortedKeys.map((k) => Object.hash(k, canonical[k])),
      ),
    );
  }

  @override
  String toString() {
    final sanitizedHeaders = <String, String>{
      for (final entry in httpHeaders.entries)
        entry.key: _isSensitiveName(entry.key) ? '[REDACTED]' : entry.value,
    };
    return 'MediaSourceHandle(scheme: ${scheme.dbValue}, '
        'uri: ${_sanitizeUriForLog(uri)}, '
        'httpHeaders: $sanitizedHeaders, bookmarkRef: $bookmarkRef, '
        'sourceConnectionId: $sourceConnectionId, '
        'sourceIdentity: $sourceIdentity)';
  }
}
