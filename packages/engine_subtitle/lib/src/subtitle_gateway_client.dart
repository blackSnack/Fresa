import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:http/http.dart' as http;

/// Single subtitle search candidate returned by a subtitle provider or gateway.
final class OnlineSubtitleCandidate {
  const OnlineSubtitleCandidate({
    required this.id,
    required this.provider,
    required this.title,
    required this.language,
    required this.format,
    required this.downloadCount,
    required this.releaseName,
    required this.downloadToken,
    this.instanceId = '',
    this.providerLabel = '',
    this.downloadUrl,
    this.matchHint,
    this.hearingImpaired = false,
  });

  final String id;
  final String provider;
  final String title;
  final String language;
  final String format;
  final int downloadCount;
  final String releaseName;
  final String downloadToken;
  final String instanceId;
  final String providerLabel;
  final String? downloadUrl;
  final String? matchHint;
  final bool hearingImpaired;

  OnlineSubtitleCandidate copyWith({
    String? id,
    String? provider,
    String? title,
    String? language,
    String? format,
    int? downloadCount,
    String? releaseName,
    String? downloadToken,
    String? instanceId,
    String? providerLabel,
    String? downloadUrl,
    String? matchHint,
    bool? hearingImpaired,
  }) {
    return OnlineSubtitleCandidate(
      id: id ?? this.id,
      provider: provider ?? this.provider,
      title: title ?? this.title,
      language: language ?? this.language,
      format: format ?? this.format,
      downloadCount: downloadCount ?? this.downloadCount,
      releaseName: releaseName ?? this.releaseName,
      downloadToken: downloadToken ?? this.downloadToken,
      instanceId: instanceId ?? this.instanceId,
      providerLabel: providerLabel ?? this.providerLabel,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      matchHint: matchHint ?? this.matchHint,
      hearingImpaired: hearingImpaired ?? this.hearingImpaired,
    );
  }

  factory OnlineSubtitleCandidate.fromJson(Map<String, dynamic> json) {
    return OnlineSubtitleCandidate(
      id: json['id'] as String? ?? '',
      provider: json['provider'] as String? ?? '',
      title: json['title'] as String? ?? '',
      language: json['language'] as String? ?? '',
      format: json['format'] as String? ?? 'srt',
      downloadCount: (json['downloadCount'] as num?)?.toInt() ?? 0,
      releaseName: json['releaseName'] as String? ?? '',
      downloadToken: json['downloadToken'] as String? ?? '',
      instanceId: json['instanceId'] as String? ?? '',
      providerLabel: json['providerLabel'] as String? ?? '',
      downloadUrl: json['downloadUrl'] as String?,
      matchHint: json['matchHint'] as String?,
      hearingImpaired: json['hearingImpaired'] == true,
    );
  }
}

/// Aggregated search response from `/v1/subtitles/search`.
final class OnlineSubtitleSearchResponse {
  const OnlineSubtitleSearchResponse({
    required this.items,
    required this.cached,
    this.warnings = const <String>[],
  });

  final List<OnlineSubtitleCandidate> items;
  final bool cached;
  final List<String> warnings;
}

/// Downloaded subtitle bytes & filename from `/v1/subtitles/download`.
final class OnlineSubtitleDownloadResponse {
  const OnlineSubtitleDownloadResponse({
    required this.fileName,
    required this.format,
    required this.bytes,
    required this.cached,
    this.quotaRemaining,
    this.quotaLimit,
    this.quotaResetAtMs,
  });

  final String fileName;
  final String format;
  final Uint8List bytes;
  final bool cached;
  final int? quotaRemaining;
  final int? quotaLimit;
  final int? quotaResetAtMs;
}

/// Single cue item sent/received through `/v1/translate`.
final class GatewayTranslationCue {
  const GatewayTranslationCue({
    required this.index,
    required this.text,
  });

  final int index;
  final String text;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'text': text,
      };
}

/// Batch translation response returned by `/v1/translate`.
final class GatewayTranslationResponse {
  const GatewayTranslationResponse({
    required this.translations,
    required this.cachedCount,
    required this.translatedCount,
  });

  final List<GatewayTranslationCue> translations;
  final int cachedCount;
  final int translatedCount;
}

/// Contract for Echo Speak cloud subtitle aggregation & batch translation gateway.
abstract interface class SubtitleGatewayClient {
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  });

  Future<Result<OnlineSubtitleSearchResponse, EchoError>> searchSubtitles({
    required String query,
    String? language,
    int? season,
    int? episode,
    int limit = 20,
    CancelToken? cancelToken,
  });

  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> downloadSubtitle({
    required String provider,
    required String downloadToken,
    String? fileName,
    CancelToken? cancelToken,
  });

  Future<Result<GatewayTranslationResponse, EchoError>> translateBatch({
    required String sourceLang,
    required String targetLang,
    required List<GatewayTranslationCue> items,
    CancelToken? cancelToken,
  });
}

/// HTTP implementation of [SubtitleGatewayClient] backed by `http.Client`.
final class HttpSubtitleGatewayClient implements SubtitleGatewayClient {
  HttpSubtitleGatewayClient({
    required String baseUrl,
    http.Client? httpClient,
  })  : baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final String baseUrl;
  final http.Client _client;
  final bool _ownsClient;

  /// Releases owned `http.Client` when constructed without an external client.
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Result<Uri, EchoError> _buildEndpointUri(String path) {
    if (baseUrl.isEmpty) {
      return const Err<Uri, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '尚未配置字幕与智能翻译网关地址，请前往「设置」填写已部署的网关 URL',
        ),
      );
    }
    final uri = Uri.tryParse('$baseUrl$path');
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return const Err<Uri, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '网关地址配置无效，请输入以 http:// 或 https:// 开头的服务地址',
        ),
      );
    }
    return Ok<Uri, EchoError>(uri);
  }

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<bool, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }
    final uriRes = _buildEndpointUri('/health');
    if (uriRes.isErr) return Err<bool, EchoError>(uriRes.errorOrNull!);
    try {
      final resp = await _client
          .get(uriRes.valueOrNull!)
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return const Ok<bool, EchoError>(true);
      }
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '网关健康检查返回 HTTP ${resp.statusCode}，请确认已部署 Echo Speak Gateway',
        ),
      );
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '无法连接网关（$baseUrl），请检查网络或确认后端服务地址已部署且可访问',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  Future<Result<Map<String, dynamic>, EchoError>> _postJson(
    String path,
    Map<String, dynamic> payload, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<Map<String, dynamic>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }

    final uriRes = _buildEndpointUri(path);
    if (uriRes.isErr) {
      return Err<Map<String, dynamic>, EchoError>(uriRes.errorOrNull!);
    }
    final uri = uriRes.valueOrNull!;

    try {
      final req = http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json'
        ..headers['Accept'] = 'application/json'
        ..body = jsonEncode(payload);
      final streamed = await _client.send(req);
      final bytes = <int>[];
      await for (final chunk in streamed.stream) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<Map<String, dynamic>, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
          );
        }
        bytes.addAll(chunk);
      }

      if (streamed.statusCode == 429) {
        final retryAfter = streamed.headers['retry-after'];
        final suffix = retryAfter != null ? '（请于 ${retryAfter}s 后重试）' : '';
        return Err<Map<String, dynamic>, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '云端网关请求过于频繁$suffix',
          ),
        );
      }
      if (streamed.statusCode == 401 || streamed.statusCode == 403) {
        return const Err<Map<String, dynamic>, EchoError>(
          EchoError(code: EchoErrorCode.authFailed, message: '网关鉴权失败'),
        );
      }
      if (streamed.statusCode == 404) {
        return const Err<Map<String, dynamic>, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '云端接口不存在'),
        );
      }
      if (streamed.statusCode == 413) {
        return const Err<Map<String, dynamic>, EchoError>(
          EchoError(code: EchoErrorCode.invalidInput, message: '字幕文件体积超过网关限制'),
        );
      }
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        return Err<Map<String, dynamic>, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '网关服务返回 HTTP ${streamed.statusCode}',
          ),
        );
      }

      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) {
        return const Err<Map<String, dynamic>, EchoError>(
          EchoError(code: EchoErrorCode.invalidInput, message: '网关响应 JSON 格式无效'),
        );
      }
      return Ok<Map<String, dynamic>, EchoError>(decoded);
    } catch (e) {
      return Err<Map<String, dynamic>, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '无法连接云端网关（$baseUrl），请检查网络或在「设置」中确认网关服务已部署且可达',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<OnlineSubtitleSearchResponse, EchoError>> searchSubtitles({
    required String query,
    String? language,
    int? season,
    int? episode,
    int limit = 20,
    CancelToken? cancelToken,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const Err<OnlineSubtitleSearchResponse, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '请输入剧名或关键词'),
      );
    }

    final body = <String, dynamic>{
      'query': trimmed,
      'limit': limit,
      if (language != null && language.trim().isNotEmpty)
        'language': language.trim(),
      if (season != null) 'season': season,
      if (episode != null) 'episode': episode,
    };

    final res = await _postJson(
      '/v1/subtitles/search',
      body,
      cancelToken: cancelToken,
    );
    return res.map((json) {
      final rawItems =
          (json['items'] as List<dynamic>? ?? const <dynamic>[])
              .cast<Map<String, dynamic>>();
      final warnings = (json['warnings'] as List<dynamic>? ?? const <dynamic>[])
          .map((w) => w.toString())
          .toList(growable: false);
      return OnlineSubtitleSearchResponse(
        items: rawItems
            .map(OnlineSubtitleCandidate.fromJson)
            .toList(growable: false),
        cached: json['cached'] as bool? ?? false,
        warnings: warnings,
      );
    });
  }

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> downloadSubtitle({
    required String provider,
    required String downloadToken,
    String? fileName,
    CancelToken? cancelToken,
  }) async {
    final body = <String, dynamic>{
      'provider': provider,
      'downloadToken': downloadToken,
      if (fileName != null && fileName.trim().isNotEmpty)
        'fileName': fileName.trim(),
    };
    final res = await _postJson(
      '/v1/subtitles/download',
      body,
      cancelToken: cancelToken,
    );
    if (res.isErr) return Err(res.errorOrNull!);

    final json = res.valueOrNull!;
    final b64 = json['contentBase64'] as String? ?? '';
    if (b64.isEmpty) {
      return const Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '下载字幕内容为空'),
      );
    }
    try {
      final decodedBytes = base64Decode(b64);
      return Ok<OnlineSubtitleDownloadResponse, EchoError>(
        OnlineSubtitleDownloadResponse(
          fileName: json['fileName'] as String? ?? fileName ?? 'subtitle.srt',
          format: json['format'] as String? ?? 'srt',
          bytes: Uint8List.fromList(decodedBytes),
          cached: json['cached'] as bool? ?? false,
        ),
      );
    } catch (e) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '解码在线字幕 Base64 内容失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<GatewayTranslationResponse, EchoError>> translateBatch({
    required String sourceLang,
    required String targetLang,
    required List<GatewayTranslationCue> items,
    CancelToken? cancelToken,
  }) async {
    if (items.isEmpty) {
      return const Ok<GatewayTranslationResponse, EchoError>(
        GatewayTranslationResponse(
          translations: <GatewayTranslationCue>[],
          cachedCount: 0,
          translatedCount: 0,
        ),
      );
    }

    final res = await _postJson(
      '/v1/translate',
      <String, dynamic>{
        'sourceLang': sourceLang,
        'targetLang': targetLang,
        'items': items.map((e) => e.toJson()).toList(growable: false),
      },
      cancelToken: cancelToken,
    );
    return res.map((json) {
      final rawList =
          (json['translations'] as List<dynamic>? ?? const <dynamic>[])
              .cast<Map<String, dynamic>>();
      final mapped = rawList
          .map(
            (m) => GatewayTranslationCue(
              index: (m['index'] as num).toInt(),
              text: m['text'] as String? ?? '',
            ),
          )
          .toList(growable: false);
      return GatewayTranslationResponse(
        translations: mapped,
        cachedCount: (json['cachedCount'] as num?)?.toInt() ?? 0,
        translatedCount: (json['translatedCount'] as num?)?.toInt() ?? 0,
      );
    });
  }
}
