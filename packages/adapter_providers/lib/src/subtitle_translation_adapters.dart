import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:http/http.dart' as http;

import 'validated_provider_http.dart';

Result<List<GatewayTranslationCue>, EchoError> _strictAlignTranslations({
  required List<GatewayTranslationCue> items,
  required Map<int, String> byIndex,
  required String providerLabel,
}) {
  final aligned = <GatewayTranslationCue>[];
  final missing = <int>[];
  for (final cue in items) {
    final translated = byIndex[cue.index]?.trim() ?? '';
    if (translated.isEmpty) {
      missing.add(cue.index);
    } else {
      aligned.add(GatewayTranslationCue(index: cue.index, text: translated));
    }
  }
  if (missing.isNotEmpty) {
    return Err<List<GatewayTranslationCue>, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message:
            '$providerLabel 漏句（缺少 ${missing.length} 句：${missing.take(5).map((i) => i + 1).join('、')}），禁止回填原文',
      ),
    );
  }
  return Ok<List<GatewayTranslationCue>, EchoError>(
    List<GatewayTranslationCue>.unmodifiable(aligned),
  );
}

/// Echo standard HTTP translation provider (`echo_http_v1`).
///
/// Rejects malformed JSON or missing/empty translated cues instead of
/// backfilling source text.
final class EchoHttpTranslationProvider
    implements SubtitleTranslationProvider, HealthCheckable {
  EchoHttpTranslationProvider({
    required this.instance,
    required this.secretStore,
    http.Client? httpClient,
    this.dnsLookup,
  }) : _client = httpClient ?? http.Client();

  final SecretStore secretStore;
  final http.Client _client;
  final ProviderDnsLookup? dnsLookup;

  @override
  ServiceProviderDescriptor get descriptor =>
      SubtitleProviderDescriptors.echoHttpTranslate;

  @override
  final ServiceProviderInstance instance;

  Result<Uri, EchoError> _endpoint(String path) {
    final base = instance.baseUrl.replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      return const Err<Uri, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '翻译网关地址未配置'),
      );
    }
    final uri = Uri.tryParse('$base$path');
    if (uri == null) {
      return const Err<Uri, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '翻译网关地址无效'),
      );
    }
    return OutboundUrlPolicy.validate(
      uri,
      allowPrivateNetwork: instance.allowPrivateNetwork,
    );
  }

  Future<Map<String, String>> _headers() async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (instance.hasCredential) {
      final sec = (await secretStore.getSecret(instance.credentialRef!))
              .valueOrNull
              ?.trim() ??
          '';
      if (sec.isNotEmpty) {
        headers['Authorization'] = 'Bearer $sec';
      }
    }
    return headers;
  }

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final uriRes = _endpoint('/health');
    if (uriRes.isErr) return Err<bool, EchoError>(uriRes.errorOrNull!);
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uriRes.valueOrNull!,
      headers: await _headers(),
      allowPrivateNetwork: instance.allowPrivateNetwork,
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
      dnsLookup: dnsLookup,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final code = respRes.valueOrNull!.statusCode;
    if (code >= 200 && code < 300) {
      return const Ok<bool, EchoError>(true);
    }
    return Err<bool, EchoError>(
      EchoError(
        code: code == 401 || code == 403
            ? EchoErrorCode.authFailed
            : EchoErrorCode.networkError,
        message: code == 401 || code == 403
            ? '翻译网关鉴权失败'
            : '翻译网关健康检查返回 HTTP $code',
      ),
    );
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
    final uriRes = _endpoint('/v1/translate');
    if (uriRes.isErr) {
      return Err<GatewayTranslationResponse, EchoError>(uriRes.errorOrNull!);
    }
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'POST',
      uri: uriRes.valueOrNull!,
      headers: await _headers(),
      body: jsonEncode(<String, Object?>{
        'sourceLang': sourceLang,
        'targetLang': targetLang,
        'items': items.map((e) => e.toJson()).toList(growable: false),
      }),
      allowPrivateNetwork: instance.allowPrivateNetwork,
      timeout: const Duration(seconds: 30),
      cancelToken: cancelToken,
      dnsLookup: dnsLookup,
    );
    if (respRes.isErr) {
      return Err<GatewayTranslationResponse, EchoError>(respRes.errorOrNull!);
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<GatewayTranslationResponse, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: '翻译网关鉴权失败'),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<GatewayTranslationResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '翻译网关返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body));
      if (decoded is! Map<String, dynamic> || decoded['translations'] is! List) {
        return const Err<GatewayTranslationResponse, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '翻译网关响应 JSON 缺少 translations 数组',
          ),
        );
      }
      final list = decoded['translations'] as List;
      final byIndex = <int, String>{};
      for (final row in list) {
        if (row is! Map<String, dynamic>) continue;
        final idx = (row['index'] as num?)?.toInt();
        final text = (row['text'] as String?)?.trim();
        if (idx != null && text != null && text.isNotEmpty) {
          byIndex[idx] = text;
        }
      }
      final alignedRes = _strictAlignTranslations(
        items: items,
        byIndex: byIndex,
        providerLabel: instance.displayName,
      );
      if (alignedRes.isErr) {
        return Err<GatewayTranslationResponse, EchoError>(
          alignedRes.errorOrNull!,
        );
      }
      final aligned = alignedRes.valueOrNull!;
      return Ok<GatewayTranslationResponse, EchoError>(
        GatewayTranslationResponse(
          translations: aligned,
          cachedCount: (decoded['cachedCount'] as num?)?.toInt() ?? 0,
          translatedCount:
              (decoded['translatedCount'] as num?)?.toInt() ?? aligned.length,
        ),
      );
    } catch (e) {
      return Err<GatewayTranslationResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '翻译网关响应解析失败',
          cause: e.toString(),
        ),
      );
    }
  }
}

/// OpenAI-compatible AI translation provider (`openai_compatible_v1`).
///
/// Works with OpenAI, DeepSeek, Groq, and keyless local endpoints (Ollama/LM Studio).
/// Strictly rejects missing cues or malformed JSON with zero source-text backfill,
/// and probes connectivity via lightweight `GET /models`.
final class OpenAiCompatibleTranslationProvider
    implements SubtitleTranslationProvider, HealthCheckable {
  OpenAiCompatibleTranslationProvider({
    required this.instance,
    required this.secretStore,
    http.Client? httpClient,
    this.dnsLookup,
  }) : _client = httpClient ?? http.Client();

  final SecretStore secretStore;
  final http.Client _client;
  final ProviderDnsLookup? dnsLookup;

  @override
  ServiceProviderDescriptor get descriptor =>
      SubtitleProviderDescriptors.openAiCompatibleTranslate;

  @override
  final ServiceProviderInstance instance;

  Result<Uri, EchoError> _endpointFor(String suffix) {
    final base = instance.baseUrl.replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      return const Err<Uri, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'AI 翻译接口地址未配置'),
      );
    }
    final root = base.endsWith('/chat/completions')
        ? base.substring(0, base.length - '/chat/completions'.length)
        : base;
    final uri = Uri.tryParse('$root$suffix');
    if (uri == null) {
      return const Err<Uri, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'AI 翻译接口地址无效'),
      );
    }
    return OutboundUrlPolicy.validate(
      uri,
      allowPrivateNetwork: instance.allowPrivateNetwork,
    );
  }

  Future<Map<String, String>> _headers() async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (instance.hasCredential) {
      final sec = (await secretStore.getSecret(instance.credentialRef!))
              .valueOrNull
              ?.trim() ??
          '';
      if (sec.isNotEmpty) {
        headers['Authorization'] = 'Bearer $sec';
      }
    }
    return headers;
  }

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final uriRes = _endpointFor('/models');
    if (uriRes.isErr) return Err<bool, EchoError>(uriRes.errorOrNull!);
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uriRes.valueOrNull!,
      headers: await _headers(),
      allowPrivateNetwork: instance.allowPrivateNetwork,
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
      dnsLookup: dnsLookup,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final code = respRes.valueOrNull!.statusCode;
    if (code >= 200 && code < 300) {
      return const Ok<bool, EchoError>(true);
    }
    return Err<bool, EchoError>(
      EchoError(
        code: code == 401 || code == 403
            ? EchoErrorCode.authFailed
            : EchoErrorCode.networkError,
        message: code == 401 || code == 403
            ? 'AI 翻译 API Key 鉴权失败'
            : 'AI 翻译连通检测返回 HTTP $code',
      ),
    );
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
    final uriRes = _endpointFor('/chat/completions');
    if (uriRes.isErr) {
      return Err<GatewayTranslationResponse, EchoError>(uriRes.errorOrNull!);
    }
    final model = instance.model.trim();
    if (model.isEmpty) {
      return const Err<GatewayTranslationResponse, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'AI 翻译模型名称未配置'),
      );
    }

    final prompt = jsonEncode(<String, Object?>{
      'sourceLang': sourceLang,
      'targetLang': targetLang,
      'items': items.map((e) => e.toJson()).toList(growable: false),
    });

    final body = jsonEncode(<String, Object?>{
      'model': model,
      'temperature': 0.1,
      'messages': <Map<String, String>>[
        <String, String>{
          'role': 'system',
          'content':
              'You are a subtitle translator. Translate each item from sourceLang to targetLang naturally while preserving exact index integers. Return ONLY valid JSON: {"translations":[{"index":0,"text":"..."}]}.',
        },
        <String, String>{'role': 'user', 'content': prompt},
      ],
    });

    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'POST',
      uri: uriRes.valueOrNull!,
      headers: await _headers(),
      body: body,
      allowPrivateNetwork: instance.allowPrivateNetwork,
      timeout: const Duration(seconds: 45),
      cancelToken: cancelToken,
      dnsLookup: dnsLookup,
    );
    if (respRes.isErr) {
      return Err<GatewayTranslationResponse, EchoError>(respRes.errorOrNull!);
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<GatewayTranslationResponse, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: 'AI 翻译 API Key 鉴权失败'),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<GatewayTranslationResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'AI 翻译服务返回 HTTP ${resp.statusCode}',
        ),
      );
    }

    try {
      final decoded = jsonDecode(utf8.decode(resp.body)) as Map<String, dynamic>;
      final choices = decoded['choices'] as List? ?? const <dynamic>[];
      if (choices.isEmpty || choices.first is! Map<String, dynamic>) {
        return const Err<GatewayTranslationResponse, EchoError>(
          EchoError(code: EchoErrorCode.invalidInput, message: 'AI 翻译返回为空'),
        );
      }
      final content = (((choices.first as Map<String, dynamic>)['message']
                  as Map<String, dynamic>?)?['content'] as String? ??
              '')
          .trim();
      final cleanedJson = _extractJsonObject(content);
      final parsed = jsonDecode(cleanedJson);
      if (parsed is! Map<String, dynamic> || parsed['translations'] is! List) {
        return const Err<GatewayTranslationResponse, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'AI 翻译结果缺少 translations 数组',
          ),
        );
      }
      final rawList = parsed['translations'] as List;
      final byIndex = <int, String>{};
      for (final row in rawList) {
        if (row is! Map<String, dynamic>) continue;
        final idx = (row['index'] as num?)?.toInt();
        final text = (row['text'] as String?)?.trim();
        if (idx != null && text != null && text.isNotEmpty) {
          byIndex[idx] = text;
        }
      }

      // Strictly reject missing/blank cues instead of backfilling source text.
      final alignedRes = _strictAlignTranslations(
        items: items,
        byIndex: byIndex,
        providerLabel: instance.displayName,
      );
      if (alignedRes.isErr) {
        return Err<GatewayTranslationResponse, EchoError>(
          alignedRes.errorOrNull!,
        );
      }
      final aligned = alignedRes.valueOrNull!;
      return Ok<GatewayTranslationResponse, EchoError>(
        GatewayTranslationResponse(
          translations: aligned,
          cachedCount: 0,
          translatedCount: aligned.length,
        ),
      );
    } catch (e) {
      return Err<GatewayTranslationResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'AI 翻译结果 JSON 格式解析失败',
          cause: e.toString(),
        ),
      );
    }
  }

  static String _extractJsonObject(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return raw.substring(start, end + 1);
    }
    return raw;
  }
}
