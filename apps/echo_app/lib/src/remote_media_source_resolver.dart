import 'dart:async';
import 'dart:io';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';

import 'platform_bookmarks.dart';

/// Scoped playable media handle produced by [resolvePlayableMediaSource].
///
/// Callers MUST invoke [release] in a `finally` block (or transfer ownership
/// to an active playback session) so security-scoped bookmarks and loopback
/// SMB proxy entries never leak.
final class ResolvedPlayableMediaSource {
  ResolvedPlayableMediaSource({
    required this.uri,
    this.httpHeaders = const <String, String>{},
    this.proxyUri,
    this.bookmarkHandle,
    Future<void> Function()? onRelease,
  }) : _onRelease = onRelease;

  final String uri;
  final Map<String, String> httpHeaders;
  final Uri? proxyUri;
  final BookmarkAccessHandle? bookmarkHandle;
  final Future<void> Function()? _onRelease;
  bool _released = false;

  Future<void> release() async {
    if (_released) return;
    _released = true;
    final callback = _onRelease;
    if (callback != null) {
      await callback();
    }
  }
}

/// Checks whether the loopback [LocalVfsStreamProxy] answers a `HEAD` request
/// cleanly before handing the URL to `libmpv`, distinguishing connectivity
/// failures (eligible for socket rebind) from remote file/SMB errors.
Future<({String? failure, bool isConnectivityError})> probeLoopbackStreamProxy(
  Uri uri,
) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6)
    ..findProxy = ((_) => 'DIRECT');
  try {
    final req = await client.headUrl(uri).timeout(const Duration(seconds: 12));
    final res = await req.close().timeout(const Duration(seconds: 12));
    await res.drain<void>().timeout(const Duration(seconds: 12));
    if (res.statusCode != HttpStatus.ok) {
      return (failure: 'HTTP ${res.statusCode}', isConnectivityError: false);
    }
    if (res.contentLength <= 0) {
      return (failure: 'length=0', isConnectivityError: false);
    }
    return (failure: null, isConnectivityError: false);
  } on SocketException catch (e) {
    return (failure: '$e', isConnectivityError: true);
  } on TimeoutException catch (e) {
    return (failure: '$e', isConnectivityError: true);
  } on HttpException catch (e) {
    return (failure: '$e', isConnectivityError: true);
  } catch (e) {
    return (failure: '$e', isConnectivityError: false);
  } finally {
    client.close(force: true);
  }
}

/// Shared composition-root media source resolver bridging `local`,
/// `local-bookmark://`, `smb`, `webdav`, `stream`, and `rss` items into a
/// concrete URI + optional HTTP headers reusable across playback, metadata
/// probing, and cover frame extraction (#228, #263).
Future<Result<ResolvedPlayableMediaSource, EchoError>>
    resolvePlayableMediaSource({
  required MediaSourceScheme scheme,
  required String sourceUri,
  required String title,
  String? sourceConnId,
  required SecurityBookmarkService bookmarkService,
  RemoteConnectionStore? remoteConnectionStore,
  VfsAdapterFactory? vfsAdapterFactory,
  LocalVfsStreamProxy? streamProxy,
  bool preferWindowsUnc = false,
  bool verifyProxyHealth = false,
  CancelToken? cancelToken,
}) async {
  if (cancelToken?.isCancelled ?? false) {
    return const Err<ResolvedPlayableMediaSource, EchoError>(
      EchoError(code: EchoErrorCode.cancelled, message: '媒体解析已取消'),
    );
  }
  final trimmedUri = sourceUri.trim();
  if (trimmedUri.isEmpty) {
    return const Err<ResolvedPlayableMediaSource, EchoError>(
      EchoError(code: EchoErrorCode.invalidInput, message: '媒体源地址为空'),
    );
  }

  switch (scheme) {
    case MediaSourceScheme.local:
      if (MediaSourceHandle.isManagedLocalReference(trimmedUri)) {
        final accessRes = bookmarkService is PlatformSecurityBookmarkService
            ? await bookmarkService.acquireAccessCancellable(
                trimmedUri,
                cancelToken: cancelToken,
              )
            : await bookmarkService.acquireAccess(trimmedUri);
        if (accessRes.isErr) {
          return Err<ResolvedPlayableMediaSource, EchoError>(
            accessRes.errorOrNull!,
          );
        }
        final handle = accessRes.valueOrNull!;
        return Ok<ResolvedPlayableMediaSource, EchoError>(
          ResolvedPlayableMediaSource(
            uri: handle.resolvedPath,
            bookmarkHandle: handle,
            onRelease: handle.release,
          ),
        );
      }
      return Ok<ResolvedPlayableMediaSource, EchoError>(
        ResolvedPlayableMediaSource(uri: trimmedUri),
      );

    case MediaSourceScheme.smb:
      final smbRes = validateSmbUrl(trimmedUri);
      if (smbRes.isErr) {
        return Err<ResolvedPlayableMediaSource, EchoError>(smbRes.errorOrNull!);
      }
      final ep = smbRes.valueOrNull!;
      if (sourceConnId == null || sourceConnId.isEmpty) {
        return const Err<ResolvedPlayableMediaSource, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '来源不可用：关联的 SMB 连接已移除，请重新关联',
          ),
        );
      }
      if (remoteConnectionStore == null ||
          vfsAdapterFactory == null ||
          streamProxy == null) {
        if (preferWindowsUnc) {
          return Ok<ResolvedPlayableMediaSource, EchoError>(
            ResolvedPlayableMediaSource(uri: ep.toUncPath('/')),
          );
        }
        return const Err<ResolvedPlayableMediaSource, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '当前环境未挂载 SMB 串流解析器',
          ),
        );
      }
      final connRes = await remoteConnectionStore.getConnection(sourceConnId);
      if (connRes.isErr) {
        return Err<ResolvedPlayableMediaSource, EchoError>(connRes.errorOrNull!);
      }
      final conn = connRes.valueOrNull;
      if (conn == null) {
        return const Err<ResolvedPlayableMediaSource, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '来源不可用：关联的 SMB 连接已移除，请重新关联',
          ),
        );
      }
      if (preferWindowsUnc) {
        return Ok<ResolvedPlayableMediaSource, EchoError>(
          ResolvedPlayableMediaSource(uri: ep.toUncPath('/')),
        );
      }
      final credsRes = await remoteConnectionStore.loadCredentials(conn.id);
      if (credsRes.isErr) {
        return Err<ResolvedPlayableMediaSource, EchoError>(
          credsRes.errorOrNull!,
        );
      }
      if (cancelToken?.isCancelled ?? false) {
        return const Err<ResolvedPlayableMediaSource, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '媒体解析已取消'),
        );
      }

      final adapter = vfsAdapterFactory(conn, credsRes.valueOrNull);
      final connEpRes = validateSmbUrl(conn.endpointUrl);
      var relPath = ep.basePath;
      if (connEpRes.isOk) {
        final basePrefix =
            normalizeRemotePath(connEpRes.valueOrNull!.basePath);
        if (basePrefix != '/' && relPath.startsWith(basePrefix)) {
          relPath = relPath.substring(basePrefix.length);
        }
      }
      final normRel = normalizeRemotePath(relPath);
      final nameSegments = normRel
          .split('/')
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
      final proxyFileName =
          nameSegments.isNotEmpty ? nameSegments.last : title;

      var proxyUri = await streamProxy.register(
        adapter,
        normRel,
        fileName: proxyFileName,
      );
      if (cancelToken?.isCancelled ?? false) {
        streamProxy.unregister(proxyUri);
        return const Err<ResolvedPlayableMediaSource, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '媒体解析已取消'),
        );
      }

      if (verifyProxyHealth) {
        var probe = await probeLoopbackStreamProxy(proxyUri);
        if (cancelToken?.isCancelled ?? false) {
          streamProxy.unregister(proxyUri);
          return const Err<ResolvedPlayableMediaSource, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '媒体解析已取消'),
          );
        }
        if (probe.isConnectivityError) {
          try {
            final rebound = await streamProxy.rebind();
            if (cancelToken?.isCancelled ?? false) {
              streamProxy.unregister(proxyUri);
              return const Err<ResolvedPlayableMediaSource, EchoError>(
                EchoError(code: EchoErrorCode.cancelled, message: '媒体解析已取消'),
              );
            }
            if (rebound) {
              final retriedUri = streamProxy.resolveCurrentUri(proxyUri);
              if (retriedUri != null) {
                proxyUri = retriedUri;
                probe = await probeLoopbackStreamProxy(retriedUri);
              }
            }
          } catch (e) {
            probe = (
              failure: '${probe.failure} (rebind failed: $e)',
              isConnectivityError: true,
            );
          }
        }
        if (cancelToken?.isCancelled ?? false) {
          streamProxy.unregister(proxyUri);
          return const Err<ResolvedPlayableMediaSource, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '媒体解析已取消'),
          );
        }
        if (probe.failure != null) {
          streamProxy.unregister(proxyUri);
          return Err<ResolvedPlayableMediaSource, EchoError>(
            EchoError(
              code: EchoErrorCode.networkError,
              message: 'SMB 串流代理自检失败：${probe.failure}',
            ),
          );
        }
      }

      final registeredUri = proxyUri;
      return Ok<ResolvedPlayableMediaSource, EchoError>(
        ResolvedPlayableMediaSource(
          uri: registeredUri.toString(),
          proxyUri: registeredUri,
          onRelease: () async {
            streamProxy.unregister(registeredUri);
          },
        ),
      );

    case MediaSourceScheme.webdav:
      if (sourceConnId == null || sourceConnId.isEmpty) {
        return const Err<ResolvedPlayableMediaSource, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '来源不可用：关联的 WebDAV 连接已移除，请重新关联',
          ),
        );
      }
      if (remoteConnectionStore == null) {
        return const Err<ResolvedPlayableMediaSource, EchoError>(
          EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '当前环境未挂载 WebDAV 连接存储',
          ),
        );
      }
      final connRes = await remoteConnectionStore.getConnection(sourceConnId);
      if (connRes.isErr) {
        return Err<ResolvedPlayableMediaSource, EchoError>(connRes.errorOrNull!);
      }
      if (connRes.valueOrNull == null) {
        return const Err<ResolvedPlayableMediaSource, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '来源不可用：关联的 WebDAV 连接已移除，请重新关联',
          ),
        );
      }
      final credsRes = await remoteConnectionStore.loadCredentials(sourceConnId);
      if (credsRes.isErr) {
        return Err<ResolvedPlayableMediaSource, EchoError>(
          credsRes.errorOrNull!,
        );
      }
      final creds = credsRes.valueOrNull;
      final headers = (creds != null &&
              (creds.username.isNotEmpty || creds.password.isNotEmpty))
          ? <String, String>{'Authorization': creds.toBasicAuthHeader()}
          : const <String, String>{};
      return Ok<ResolvedPlayableMediaSource, EchoError>(
        ResolvedPlayableMediaSource(
          uri: trimmedUri,
          httpHeaders: headers,
        ),
      );

    case MediaSourceScheme.stream:
    case MediaSourceScheme.rss:
    case MediaSourceScheme.asset:
      return Ok<ResolvedPlayableMediaSource, EchoError>(
        ResolvedPlayableMediaSource(uri: trimmedUri),
      );
  }
}
