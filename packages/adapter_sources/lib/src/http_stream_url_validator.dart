import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:http/http.dart' as http;

import 'outbound_http_helper.dart';

/// HTTP/HTTPS implementation of [StreamUrlValidator] probing `.m3u8` / `.mp4` /
/// audio direct URLs via `HEAD` with `GET Range` fallback while enforcing
/// [OutboundUrlPolicy] on the initial URL and every redirect hop.
final class HttpStreamUrlValidator implements StreamUrlValidator {
  HttpStreamUrlValidator({
    http.Client? httpClient,
    this.allowPrivateNetwork = false,
    this.maxRedirects = 5,
    this.requestTimeout = const Duration(seconds: 10),
    this.dnsLookup,
  })  : _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final http.Client _client;
  final bool _ownsClient;
  final bool allowPrivateNetwork;
  final int maxRedirects;
  final Duration requestTimeout;
  final Future<List<InternetAddress>> Function(String host)? dnsLookup;

  static const Set<String> _videoExts = <String>{
    '.m3u8',
    '.mp4',
    '.m4v',
    '.mkv',
    '.mov',
    '.webm',
    '.ts',
  };
  static const Set<String> _audioExts = <String>{
    '.mp3',
    '.m4a',
    '.aac',
    '.flac',
    '.wav',
    '.ogg',
    '.opus',
  };

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  /// Probes [rawUrl] for HTTP reachability, media magic/MIME, HLS, and size.
  @override
  Future<Result<StreamProbeResult, EchoError>> validate(
    String rawUrl, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<StreamProbeResult, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '检测已取消'),
      );
    }

    final urlRes = validateHttpUrl(rawUrl);
    if (urlRes.isErr) {
      return Err<StreamProbeResult, EchoError>(urlRes.errorOrNull!);
    }

    try {
      final headSend = await sendWithOutboundPolicy(
        client: _client,
        method: 'HEAD',
        startUri: urlRes.valueOrNull!,
        allowPrivateNetwork: allowPrivateNetwork,
        requestTimeout: requestTimeout,
        maxRedirects: maxRedirects,
        dnsLookup: dnsLookup,
        cancelToken: cancelToken,
        cancelMessage: '检测已取消',
        tooManyRedirectsMessage: '链接重定向次数过多',
      );
      if (headSend.isErr) {
        return Err<StreamProbeResult, EchoError>(headSend.errorOrNull!);
      }
      var finalUri = headSend.valueOrNull!.finalUri;
      final headResp = headSend.valueOrNull!.response;
      await headResp.stream.drain<void>().catchError((_) {});

      if (cancelToken?.isCancelled ?? false) {
        return const Err<StreamProbeResult, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '检测已取消'),
        );
      }

      if (headResp.statusCode == 404) {
        return const Err<StreamProbeResult, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '在线流媒体链接返回 404 不存在'),
        );
      }

      var statusCode = headResp.statusCode;
      var headers = headResp.headers;
      var sniffBytes = Uint8List(0);

      final headMime = _cleanContentType(headers['content-type']);
      final needGetFallback = statusCode == 405 ||
          statusCode == 403 ||
          statusCode == 501 ||
          statusCode >= 400 ||
          headMime == null ||
          headMime == 'application/octet-stream';

      if (needGetFallback) {
        final getSend = await sendWithOutboundPolicy(
          client: _client,
          method: 'GET',
          startUri: finalUri,
          headers: const <String, String>{'Range': 'bytes=0-1023'},
          allowPrivateNetwork: allowPrivateNetwork,
          requestTimeout: requestTimeout,
          maxRedirects: maxRedirects,
          dnsLookup: dnsLookup,
          cancelToken: cancelToken,
          cancelMessage: '检测已取消',
          tooManyRedirectsMessage: '链接重定向次数过多',
        );
        if (getSend.isErr) {
          return Err<StreamProbeResult, EchoError>(getSend.errorOrNull!);
        }
        finalUri = getSend.valueOrNull!.finalUri;
        final getResp = getSend.valueOrNull!.response;
        final collected = <int>[];
        await for (final chunk in getResp.stream) {
          if (cancelToken?.isCancelled ?? false) {
            return const Err<StreamProbeResult, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: '检测已取消'),
            );
          }
          collected.addAll(chunk);
          if (collected.length >= 2048) break;
        }
        if (cancelToken?.isCancelled ?? false) {
          return const Err<StreamProbeResult, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '检测已取消'),
          );
        }
        statusCode = getResp.statusCode;
        headers = getResp.headers;
        sniffBytes = Uint8List.fromList(
          collected.length > 2048 ? collected.sublist(0, 2048) : collected,
        );
      }

      if (statusCode == 404) {
        return const Err<StreamProbeResult, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '在线流媒体链接返回 404'),
        );
      }
      if (statusCode == 401 || statusCode == 403) {
        return const Err<StreamProbeResult, EchoError>(
          EchoError(
            code: EchoErrorCode.authFailed,
            message: '该在线链接拒绝访问（需要鉴权或已过期）',
          ),
        );
      }
      if (statusCode < 200 || statusCode >= 300) {
        return Err<StreamProbeResult, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '链接检测失败 (HTTP $statusCode)',
          ),
        );
      }

      final mime = _cleanContentType(headers['content-type']);
      final pathLower = finalUri.path.toLowerCase();
      final ext = _extensionOf(pathLower);

      final isHlsMagic = _startsWithExtM3u(sniffBytes);
      final isHls = isHlsMagic ||
          ext == '.m3u8' ||
          mime == 'application/vnd.apple.mpegurl' ||
          mime == 'application/x-mpegurl';

      final magicKind = _classifyMagic(sniffBytes, ext: ext, mime: mime);
      String? mediaType;
      if (isHls) {
        mediaType = 'video';
      } else if (magicKind != null) {
        mediaType = magicKind;
      } else if (mime != null && mime.startsWith('video/')) {
        mediaType = 'video';
      } else if (mime != null && mime.startsWith('audio/')) {
        mediaType = 'audio';
      } else if (_videoExts.contains(ext)) {
        mediaType = 'video';
      } else if (_audioExts.contains(ext)) {
        mediaType = 'audio';
      }

      if (mediaType == null) {
        return const Err<StreamProbeResult, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '该链接未指向受支持的音视频或 m3u8 流媒体',
          ),
        );
      }

      final supportsRange = statusCode == 206 ||
          (headers['accept-ranges']?.toLowerCase().contains('bytes') ?? false);
      final totalLen = _parseTotalLength(headers);

      final rawSeg = finalUri.pathSegments.isNotEmpty
          ? decodeRemoteSegment(finalUri.pathSegments.last)
          : '';
      final stem = _stripExtension(rawSeg);
      final title = stem.isNotEmpty ? stem : finalUri.host;

      return Ok<StreamProbeResult, EchoError>(
        StreamProbeResult(
          canonicalUri: finalUri,
          title: title,
          mediaType: mediaType,
          isHls: isHls,
          supportsRange: supportsRange,
          contentType: mime,
          contentLength: isHls ? null : totalLen,
        ),
      );
    } on TimeoutException {
      return const Err<StreamProbeResult, EchoError>(
        EchoError(code: EchoErrorCode.networkError, message: '检测在线媒体链接超时'),
      );
    } catch (e) {
      return Err<StreamProbeResult, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '检测在线媒体链接时发生网络错误',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  static String? _cleanContentType(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.split(';').first.trim().toLowerCase();
  }

  static String _extensionOf(String pathLower) {
    final slash = pathLower.lastIndexOf('/');
    final file = slash >= 0 ? pathLower.substring(slash + 1) : pathLower;
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(dot) : '';
  }

  static String _stripExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  static bool _startsWithExtM3u(Uint8List bytes) {
    if (bytes.length < 7) return false;
    var start = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      start = 3;
    }
    final text =
        utf8.decode(bytes.sublist(start), allowMalformed: true).trimLeft();
    return text.startsWith('#EXTM3U');
  }

  static String? _classifyMagic(
    Uint8List bytes, {
    required String ext,
    String? mime,
  }) {
    if (bytes.length >= 8 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      if (ext == '.m4a' || (mime != null && mime.startsWith('audio/'))) {
        return 'audio';
      }
      return 'video';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x1A &&
        bytes[1] == 0x45 &&
        bytes[2] == 0xDF &&
        bytes[3] == 0xA3) {
      return 'video';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0x49 &&
        bytes[1] == 0x44 &&
        bytes[2] == 0x33) {
      return 'audio';
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0) {
      return 'audio';
    }
    if (bytes.length >= 4 &&
        ((bytes[0] == 0x4F &&
                bytes[1] == 0x67 &&
                bytes[2] == 0x67 &&
                bytes[3] == 0x53) ||
            (bytes[0] == 0x66 &&
                bytes[1] == 0x4C &&
                bytes[2] == 0x61 &&
                bytes[3] == 0x43))) {
      return 'audio';
    }
    return null;
  }

  static int? _parseTotalLength(Map<String, String> headers) {
    final cr = headers['content-range'];
    if (cr != null && cr.contains('/')) {
      final totalStr = cr.substring(cr.indexOf('/') + 1).trim();
      final parsed = int.tryParse(totalStr);
      if (parsed != null) return parsed;
    }
    final cl = headers['content-length'];
    return cl == null ? null : int.tryParse(cl.trim());
  }
}
