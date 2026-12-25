import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:http/http.dart' as http;

import 'validated_provider_http.dart';

String _inferSubtitleFormat(String fileName) {
  final lower = fileName.trim().toLowerCase();
  for (final ext in const <String>[
    'srt',
    'ass',
    'ssa',
    'vtt',
    'lrc',
    'smi',
    'zip',
  ]) {
    if (lower.endsWith('.$ext')) return ext;
  }
  return 'srt';
}

String _normalizeLanguage(String? raw, {String fallback = 'en'}) {
  final v = (raw ?? '').trim().toLowerCase();
  if (v.isEmpty) return fallback;
  if (v.startsWith('eng') || v == 'en') return 'en';
  if (v.startsWith('zho') ||
      v.startsWith('chi') ||
      v.startsWith('zh') ||
      v == 'chs' ||
      v == 'cht') {
    return 'zh';
  }
  if (v.startsWith('jpn') || v.startsWith('ja')) return 'ja';
  if (v.startsWith('kor') || v.startsWith('ko')) return 'ko';
  return v.length > 2 ? v.substring(0, 2) : v;
}

/// Built-in keyless OpenSubtitles v3 public Stremio addon index.
final class OpenSubtitlesPublicProvider
    implements SubtitleSearchProvider, HealthCheckable {
  OpenSubtitlesPublicProvider({
    required this.instance,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  final http.Client _client;

  @override
  ServiceProviderDescriptor get descriptor =>
      SubtitleProviderDescriptors.openSubtitlesPublic;

  @override
  final ServiceProviderInstance instance;

  @override
  bool get requiresImdbId => true;

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.https('opensubtitles-v3.strem.io', '/manifest.json');
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      headers: const <String, String>{'Accept': 'application/json'},
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final resp = respRes.valueOrNull!;
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'OpenSubtitles 连通检测返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body));
      if (decoded is Map<String, dynamic>) {
        return const Ok<bool, EchoError>(true);
      }
      return const Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'OpenSubtitles 响应格式异常',
        ),
      );
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'OpenSubtitles 连通检测响应解析失败',
          cause: e.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async {
    final imdbId = (query.imdbId ?? '').trim();
    if (imdbId.isEmpty) {
      return Ok<SubtitleProviderSearchResult, EchoError>(
        SubtitleProviderSearchResult(
          instanceId: instance.instanceId,
          typeId: instance.typeId,
          providerName: instance.displayName,
          items: const <OnlineSubtitleCandidate>[],
          warnings: const <String>[
            '未匹配到影视 IMDb ID（非影视/播客类内容可尝试调整英文片名或使用其他字幕源）',
          ],
        ),
      );
    }

    final isSeries = query.season != null && query.episode != null;
    final mediaType = isSeries ? 'series' : 'movie';
    final idSeg =
        isSeries ? '$imdbId:${query.season}:${query.episode}' : imdbId;
    final extraParts = <String>[
      if (query.osdbHash != null && query.osdbHash!.isNotEmpty)
        'videoHash=${Uri.encodeComponent(query.osdbHash!)}',
      if (query.fileSizeBytes != null && query.fileSizeBytes! > 0)
        'videoSize=${query.fileSizeBytes}',
    ];
    final path = extraParts.isEmpty
        ? '/subtitles/$mediaType/$idSeg.json'
        : '/subtitles/$mediaType/$idSeg/${extraParts.join('&')}.json';

    final uri = Uri.https('opensubtitles-v3.strem.io', path);
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      headers: const <String, String>{'Accept': 'application/json'},
      cancelToken: cancelToken,
    );
    if (respRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(respRes.errorOrNull!);
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'OpenSubtitles 公共索引返回 HTTP ${resp.statusCode}',
        ),
      );
    }

    try {
      final decoded = jsonDecode(utf8.decode(resp.body));
      final subs =
          decoded is Map<String, dynamic> && decoded['subtitles'] is List
              ? decoded['subtitles'] as List
              : const <dynamic>[];
      final targetNorm = _normalizeLanguage(query.language, fallback: '');
      final items = <OnlineSubtitleCandidate>[];
      for (final raw in subs) {
        if (raw is! Map<String, dynamic>) continue;
        final url = (raw['url'] as String? ?? '').trim();
        if (url.isEmpty) continue;
        final rawLang = (raw['lang'] as String? ?? '').trim().toLowerCase();
        final lang =
            _normalizeLanguage(rawLang, fallback: query.language ?? 'en');
        if (targetNorm.isNotEmpty && lang != targetNorm) {
          continue;
        }
        final id = (raw['id']?.toString() ?? url);
        final subFileName = (raw['subtitleFileName'] as String? ?? '').trim();
        final releaseName = (raw['movieReleaseName'] as String? ?? '').trim();
        final releaseFormat = (raw['releaseFormat'] as String? ?? '').trim();
        final matchType = (raw['m'] as String? ?? '').trim().toLowerCase();

        final rawTitle = subFileName.isNotEmpty
            ? subFileName
            : (releaseName.isNotEmpty ? releaseName : query.effectiveQuery);
        final cleanTitle = rawTitle.replaceFirst(
          RegExp(r'\.(srt|ass|ssa|vtt|lrc|smi)$', caseSensitive: false),
          '',
        );
        final inferredFormat = subFileName.isNotEmpty
            ? _inferSubtitleFormat(subFileName)
            : 'srt';
        final matchHint = matchType == 'h'
            ? '精准匹配'
            : (releaseFormat.isNotEmpty ? releaseFormat : null);

        items.add(
          OnlineSubtitleCandidate(
            id: 'osv3_$id',
            provider: 'opensubtitles_public',
            instanceId: instance.instanceId,
            providerLabel: instance.displayName,
            title: cleanTitle.isNotEmpty ? cleanTitle : query.effectiveQuery,
            language: lang,
            format: inferredFormat,
            downloadCount: 0,
            releaseName: cleanTitle.isNotEmpty ? cleanTitle : id,
            downloadToken: url,
            downloadUrl: url,
            matchHint: matchHint,
          ),
        );
        if (items.length >= query.limit) break;
      }
      return Ok<SubtitleProviderSearchResult, EchoError>(
        SubtitleProviderSearchResult(
          instanceId: instance.instanceId,
          typeId: instance.typeId,
          providerName: instance.displayName,
          items: List<OnlineSubtitleCandidate>.unmodifiable(items),
        ),
      );
    } catch (e) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'OpenSubtitles 公共索引响应解析失败',
          cause: e.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  }) async {
    final target =
        Uri.tryParse(candidate.downloadUrl ?? candidate.downloadToken);
    if (target == null) {
      return const Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '无效的字幕下载链接'),
      );
    }
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: target,
      cancelToken: cancelToken,
    );
    if (respRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        respRes.errorOrNull!,
      );
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '字幕下载失败（HTTP ${resp.statusCode}）',
        ),
      );
    }
    return Ok<OnlineSubtitleDownloadResponse, EchoError>(
      OnlineSubtitleDownloadResponse(
        fileName: '${candidate.releaseName}.srt',
        format: 'srt',
        bytes: resp.body,
        cached: false,
      ),
    );
  }
}

/// Official Assrt REST provider prioritizing `filelist` single-file direct
/// downloads before archive fallback.
final class AssrtSubtitleProvider
    implements SubtitleSearchProvider, HealthCheckable {
  AssrtSubtitleProvider({
    required this.instance,
    required this.secretStore,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  final SecretStore secretStore;
  final http.Client _client;

  @override
  ServiceProviderDescriptor get descriptor => SubtitleProviderDescriptors.assrt;

  @override
  final ServiceProviderInstance instance;

  @override
  bool get requiresImdbId => false;

  Future<Result<String, EchoError>> _requireToken() async {
    if (!instance.hasCredential) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'Assrt 尚未配置 Token，请前往「设置 → 字幕 → 字幕供应商」填写',
        ),
      );
    }
    final secRes = await secretStore.getSecret(instance.credentialRef!);
    final token = secRes.valueOrNull?.trim() ?? '';
    if (token.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'Assrt Token 为空或已失效',
        ),
      );
    }
    return Ok<String, EchoError>(token);
  }

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final tokenRes = await _requireToken();
    if (tokenRes.isErr) return Err<bool, EchoError>(tokenRes.errorOrNull!);
    final uri = Uri.https('api.assrt.net', '/v1/user/quota', <String, String>{
      'token': tokenRes.valueOrNull!,
    });
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      headers: const <String, String>{'Accept': 'application/json'},
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<bool, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: 'Assrt Token 鉴权失败'),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'Assrt 连通检测返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body));
      if (decoded is Map<String, dynamic>) {
        final status = (decoded['status'] as num?)?.toInt();
        if (status != null && status != 0) {
          final msg = (decoded['errmsg'] as String? ?? 'Assrt 鉴权或配额检测失败').trim();
          return Err<bool, EchoError>(
            EchoError(
              code: status == 20001
                  ? EchoErrorCode.authFailed
                  : EchoErrorCode.networkError,
              message: msg,
            ),
          );
        }
        return const Ok<bool, EchoError>(true);
      }
      return const Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Assrt 连通检测响应格式异常',
        ),
      );
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Assrt 连通检测响应解析失败',
          cause: e.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async {
    final tokenRes = await _requireToken();
    if (tokenRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        tokenRes.errorOrNull!,
      );
    }
    final uri = Uri.https('api.assrt.net', '/v1/sub/search', <String, String>{
      'token': tokenRes.valueOrNull!,
      'q': query.effectiveQuery,
      'cnt': '${query.limit}',
    });
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      cancelToken: cancelToken,
    );
    if (respRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(respRes.errorOrNull!);
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: 'Assrt Token 鉴权失败'),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'Assrt 搜索返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body)) as Map<String, dynamic>;
      final subs =
          ((decoded['sub'] as Map<String, dynamic>?)?['subs'] as List?) ??
              const <dynamic>[];
      final items = <OnlineSubtitleCandidate>[];
      for (final raw in subs) {
        if (raw is! Map<String, dynamic>) continue;
        final id = raw['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        final title = (raw['native_name'] as String?)?.trim().isNotEmpty == true
            ? (raw['native_name'] as String).trim()
            : ((raw['videoname'] as String?)?.trim() ?? 'assrt_$id.srt');
        final subtype = (raw['subtype'] as String? ?? '').trim();
        items.add(
          OnlineSubtitleCandidate(
            id: 'assrt_$id',
            provider: 'assrt',
            instanceId: instance.instanceId,
            providerLabel: instance.displayName,
            title: title,
            language: _normalizeLanguage(query.language, fallback: 'zh'),
            format:
                _inferSubtitleFormat(subtype.isNotEmpty ? 'f.$subtype' : title),
            downloadCount: 0,
            releaseName: (raw['videoname'] as String? ?? title).trim(),
            downloadToken: id,
          ),
        );
        if (items.length >= query.limit) break;
      }
      return Ok<SubtitleProviderSearchResult, EchoError>(
        SubtitleProviderSearchResult(
          instanceId: instance.instanceId,
          typeId: instance.typeId,
          providerName: instance.displayName,
          items: List<OnlineSubtitleCandidate>.unmodifiable(items),
        ),
      );
    } catch (e) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Assrt 响应解析失败',
          cause: e.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  }) async {
    final tokenRes = await _requireToken();
    if (tokenRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        tokenRes.errorOrNull!,
      );
    }
    final detailUri =
        Uri.https('api.assrt.net', '/v1/sub/detail', <String, String>{
      'token': tokenRes.valueOrNull!,
      'id': candidate.downloadToken,
    });
    final detailRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: detailUri,
      cancelToken: cancelToken,
    );
    if (detailRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        detailRes.errorOrNull!,
      );
    }
    final detailHttp = detailRes.valueOrNull!;
    if (detailHttp.statusCode < 200 || detailHttp.statusCode >= 300) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'Assrt 获取详情失败（HTTP ${detailHttp.statusCode}）',
        ),
      );
    }

    String? downloadUrl;
    String fileName = candidate.title;
    try {
      final json =
          jsonDecode(utf8.decode(detailHttp.body)) as Map<String, dynamic>;
      final subs = ((json['sub'] as Map<String, dynamic>?)?['subs'] as List?) ??
          const <dynamic>[];
      if (subs.isNotEmpty && subs.first is Map<String, dynamic>) {
        final first = subs.first as Map<String, dynamic>;
        final filelist = first['filelist'] as List?;
        if (filelist != null) {
          for (final entry in filelist) {
            if (entry is! Map<String, dynamic>) continue;
            final f = (entry['f'] as String? ?? '').trim();
            final u = (entry['url'] as String? ?? '').trim();
            if (u.startsWith('https://') &&
                RegExp(r'\.(srt|ass|ssa|vtt|lrc|smi)$', caseSensitive: false)
                    .hasMatch(f)) {
              downloadUrl = u;
              fileName = f;
              break;
            }
          }
        }
        downloadUrl ??= (first['url'] as String? ?? '').trim();
        if (fileName.isEmpty) {
          fileName =
              (first['filename'] as String? ?? 'assrt_subtitle.srt').trim();
        }
      }
    } catch (e) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Assrt 详情 JSON 解析失败',
          cause: e.toString(),
        ),
      );
    }

    final uri = Uri.tryParse(downloadUrl ?? '');
    if (uri == null) {
      return const Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'Assrt 未返回有效下载链接'),
      );
    }
    final fileRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      cancelToken: cancelToken,
    );
    if (fileRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        fileRes.errorOrNull!,
      );
    }
    final fileHttp = fileRes.valueOrNull!;
    if (fileHttp.statusCode < 200 || fileHttp.statusCode >= 300) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'Assrt 文件下载失败（HTTP ${fileHttp.statusCode}）',
        ),
      );
    }
    return Ok<OnlineSubtitleDownloadResponse, EchoError>(
      OnlineSubtitleDownloadResponse(
        fileName: fileName,
        format: _inferSubtitleFormat(fileName),
        bytes: fileHttp.body,
        cached: false,
      ),
    );
  }
}

/// Official SubDL REST provider (ZIP responses handled by [SubtitleArchiveExtractor]).
final class SubDlSubtitleProvider
    implements SubtitleSearchProvider, HealthCheckable {
  SubDlSubtitleProvider({
    required this.instance,
    required this.secretStore,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  final SecretStore secretStore;
  final http.Client _client;

  @override
  ServiceProviderDescriptor get descriptor => SubtitleProviderDescriptors.subdl;

  @override
  final ServiceProviderInstance instance;

  @override
  bool get requiresImdbId => false;

  Future<Result<String, EchoError>> _requireKey() async {
    if (!instance.hasCredential) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'SubDL 尚未配置 API Key，请前往「设置 → 字幕 → 字幕供应商」填写',
        ),
      );
    }
    final secRes = await secretStore.getSecret(instance.credentialRef!);
    final key = secRes.valueOrNull?.trim() ?? '';
    if (key.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: 'SubDL API Key 无效'),
      );
    }
    return Ok<String, EchoError>(key);
  }

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final keyRes = await _requireKey();
    if (keyRes.isErr) return Err<bool, EchoError>(keyRes.errorOrNull!);
    final uri =
        Uri.https('api.subdl.com', '/api/v1/subtitles', <String, String>{
      'api_key': keyRes.valueOrNull!,
      'film_name': 'ping',
      'type': 'movie',
    });
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      headers: const <String, String>{'Accept': 'application/json'},
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'SubDL API Key 鉴权失败',
        ),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'SubDL 连通检测返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body));
      if (decoded is Map<String, dynamic>) {
        if (decoded['status'] == false) {
          final rawErr = (decoded['error'] ?? decoded['message'] ?? '').toString();
          final lower = rawErr.toLowerCase();
          final isAuth =
              lower.contains('key') || lower.contains('auth') || lower.contains('invalid');
          return Err<bool, EchoError>(
            EchoError(
              code: isAuth ? EchoErrorCode.authFailed : EchoErrorCode.networkError,
              message: rawErr.trim().isNotEmpty ? rawErr.trim() : 'SubDL 连通检测失败',
            ),
          );
        }
        return const Ok<bool, EchoError>(true);
      }
      return const Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'SubDL 连通检测响应格式异常',
        ),
      );
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'SubDL 连通检测响应解析失败',
          cause: e.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async {
    final keyRes = await _requireKey();
    if (keyRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(keyRes.errorOrNull!);
    }
    final params = <String, String>{
      'api_key': keyRes.valueOrNull!,
      'film_name': query.effectiveQuery,
    };
    if (query.language != null && query.language!.trim().isNotEmpty) {
      params['languages'] = _normalizeLanguage(query.language).toUpperCase();
    }
    if (query.season != null) params['season_number'] = '${query.season}';
    if (query.episode != null) params['episode_number'] = '${query.episode}';

    final uri = Uri.https('api.subdl.com', '/api/v1/subtitles', params);
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      cancelToken: cancelToken,
    );
    if (respRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(respRes.errorOrNull!);
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'SubDL API Key 鉴权失败',
        ),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'SubDL 搜索返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body)) as Map<String, dynamic>;
      final subs = (decoded['subtitles'] as List?) ?? const <dynamic>[];
      final items = <OnlineSubtitleCandidate>[];
      for (final raw in subs) {
        if (raw is! Map<String, dynamic>) continue;
        final urlPath = (raw['url'] as String? ?? '').trim();
        if (urlPath.isEmpty) continue;
        final release =
            (raw['release_name'] as String? ?? 'subdl_subtitle.zip').trim();
        final id = (raw['sd_id']?.toString() ?? urlPath);
        items.add(
          OnlineSubtitleCandidate(
            id: 'subdl_$id',
            provider: 'subdl',
            instanceId: instance.instanceId,
            providerLabel: instance.displayName,
            title: release,
            language: _normalizeLanguage(
              raw['lang'] as String?,
              fallback: query.language ?? 'en',
            ),
            format: _inferSubtitleFormat(release),
            downloadCount: 0,
            releaseName: release,
            downloadToken: urlPath,
            matchHint: 'ZIP',
          ),
        );
        if (items.length >= query.limit) break;
      }
      return Ok<SubtitleProviderSearchResult, EchoError>(
        SubtitleProviderSearchResult(
          instanceId: instance.instanceId,
          typeId: instance.typeId,
          providerName: instance.displayName,
          items: List<OnlineSubtitleCandidate>.unmodifiable(items),
        ),
      );
    } catch (e) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'SubDL 响应解析失败',
          cause: e.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  }) async {
    final cleanPath = candidate.downloadToken.startsWith('/')
        ? candidate.downloadToken
        : '/${candidate.downloadToken}';
    final uri = Uri.parse('https://dl.subdl.com$cleanPath');
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      cancelToken: cancelToken,
    );
    if (respRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        respRes.errorOrNull!,
      );
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'SubDL 下载返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    return Ok<OnlineSubtitleDownloadResponse, EchoError>(
      OnlineSubtitleDownloadResponse(
        fileName: candidate.title,
        format: _inferSubtitleFormat(candidate.title),
        bytes: resp.body,
        cached: false,
      ),
    );
  }
}

/// Official OpenSubtitles REST API v1 provider supporting both keyword search
/// and OSDB 64-bit `moviehash`.
final class OpenSubtitlesOfficialProvider
    implements SubtitleSearchProvider, HealthCheckable {
  OpenSubtitlesOfficialProvider({
    required this.instance,
    required this.secretStore,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  final SecretStore secretStore;
  final http.Client _client;

  @override
  ServiceProviderDescriptor get descriptor =>
      SubtitleProviderDescriptors.openSubtitlesOfficial;

  @override
  final ServiceProviderInstance instance;

  @override
  bool get requiresImdbId => false;

  Future<Result<String, EchoError>> _requireKey() async {
    if (!instance.hasCredential) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'OpenSubtitles 官方 API 尚未配置 API Key',
        ),
      );
    }
    final secRes = await secretStore.getSecret(instance.credentialRef!);
    final key = secRes.valueOrNull?.trim() ?? '';
    if (key.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'OpenSubtitles API Key 无效',
        ),
      );
    }
    return Ok<String, EchoError>(key);
  }

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final keyRes = await _requireKey();
    if (keyRes.isErr) return Err<bool, EchoError>(keyRes.errorOrNull!);
    final uri = Uri.https('api.opensubtitles.com', '/api/v1/infos/formats');
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      headers: <String, String>{
        'Api-Key': keyRes.valueOrNull!,
        'Accept': 'application/json',
        'User-Agent': 'EchoSpeak/0.2.7',
      },
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'OpenSubtitles API Key 鉴权失败',
        ),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'OpenSubtitles 连通检测返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    return const Ok<bool, EchoError>(true);
  }

  @override
  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async {
    final keyRes = await _requireKey();
    if (keyRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(keyRes.errorOrNull!);
    }
    final params = <String, String>{'query': query.effectiveQuery};
    if (query.language != null && query.language!.trim().isNotEmpty) {
      params['languages'] = _normalizeLanguage(query.language);
    }
    if (query.season != null) params['season_number'] = '${query.season}';
    if (query.episode != null) params['episode_number'] = '${query.episode}';
    if (query.osdbHash != null && query.osdbHash!.isNotEmpty) {
      params['moviehash'] = query.osdbHash!;
    }

    final uri = Uri.https('api.opensubtitles.com', '/api/v1/subtitles', params);
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      headers: <String, String>{
        'Api-Key': keyRes.valueOrNull!,
        'Accept': 'application/json',
        'User-Agent': 'EchoSpeak/0.2.7',
      },
      cancelToken: cancelToken,
    );
    if (respRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(respRes.errorOrNull!);
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'OpenSubtitles API Key 鉴权失败',
        ),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'OpenSubtitles 搜索返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body)) as Map<String, dynamic>;
      final data = (decoded['data'] as List?) ?? const <dynamic>[];
      final items = <OnlineSubtitleCandidate>[];
      for (final row in data) {
        if (row is! Map<String, dynamic>) continue;
        final attrs = row['attributes'] as Map<String, dynamic>? ??
            const <String, dynamic>{};
        final files = attrs['files'] as List? ?? const <dynamic>[];
        if (files.isEmpty || files.first is! Map<String, dynamic>) continue;
        final file = files.first as Map<String, dynamic>;
        final fileId = file['file_id']?.toString() ?? '';
        if (fileId.isEmpty) continue;
        final fileName =
            (file['file_name'] as String?)?.trim().isNotEmpty == true
                ? (file['file_name'] as String).trim()
                : ((attrs['release'] as String?)?.trim() ??
                    'opensub_$fileId.srt');
        final hashMatch = attrs['moviehash_match'] == true;
        items.add(
          OnlineSubtitleCandidate(
            id: 'os_${row['id'] ?? fileId}',
            provider: 'opensubtitles',
            instanceId: instance.instanceId,
            providerLabel: instance.displayName,
            title: fileName,
            language: _normalizeLanguage(
              attrs['language'] as String?,
              fallback: query.language ?? 'en',
            ),
            format: _inferSubtitleFormat(fileName),
            downloadCount: (attrs['download_count'] as num?)?.toInt() ?? 0,
            releaseName: (attrs['release'] as String? ?? fileName).trim(),
            downloadToken: fileId,
            matchHint: hashMatch ? 'OSDB 指纹精确匹配' : null,
            hearingImpaired: attrs['hearing_impaired'] == true,
          ),
        );
        if (items.length >= query.limit) break;
      }
      return Ok<SubtitleProviderSearchResult, EchoError>(
        SubtitleProviderSearchResult(
          instanceId: instance.instanceId,
          typeId: instance.typeId,
          providerName: instance.displayName,
          items: List<OnlineSubtitleCandidate>.unmodifiable(items),
        ),
      );
    } catch (e) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'OpenSubtitles 响应解析失败',
          cause: e.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  }) async {
    final keyRes = await _requireKey();
    if (keyRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        keyRes.errorOrNull!,
      );
    }
    final metaUri = Uri.https('api.opensubtitles.com', '/api/v1/download');
    final metaRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'POST',
      uri: metaUri,
      headers: <String, String>{
        'Api-Key': keyRes.valueOrNull!,
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'User-Agent': 'EchoSpeak/0.2.7',
      },
      body: jsonEncode(<String, Object?>{
        'file_id':
            int.tryParse(candidate.downloadToken) ?? candidate.downloadToken,
      }),
      cancelToken: cancelToken,
    );
    if (metaRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        metaRes.errorOrNull!,
      );
    }
    final metaHttp = metaRes.valueOrNull!;
    if (metaHttp.statusCode < 200 || metaHttp.statusCode >= 300) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'OpenSubtitles 获取下载链接失败（HTTP ${metaHttp.statusCode}）',
        ),
      );
    }
    final Map<String, dynamic> meta;
    try {
      final decoded = jsonDecode(utf8.decode(metaHttp.body));
      if (decoded is! Map<String, dynamic>) {
        return const Err<OnlineSubtitleDownloadResponse, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'OpenSubtitles 下载响应格式异常',
          ),
        );
      }
      meta = decoded;
    } catch (e) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'OpenSubtitles 下载响应解析失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
    final link = Uri.tryParse((meta['link'] as String? ?? '').trim());
    if (link == null) {
      return const Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message: 'OpenSubtitles 未返回下载链接',
        ),
      );
    }
    final fileRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: link,
      cancelToken: cancelToken,
    );
    if (fileRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        fileRes.errorOrNull!,
      );
    }
    final fileHttp = fileRes.valueOrNull!;
    if (fileHttp.statusCode < 200 || fileHttp.statusCode >= 300) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: 'OpenSubtitles 下载字幕文件失败（HTTP ${fileHttp.statusCode}）',
        ),
      );
    }
    final fileName =
        (meta['file_name'] as String?)?.trim().isNotEmpty == true
            ? (meta['file_name'] as String).trim()
            : candidate.title;
    final quotaRemaining = (meta['remaining'] as num?)?.toInt();
    final resetRaw = (meta['reset_time_utc'] as String?)?.trim();
    final quotaResetAtMs = resetRaw != null && resetRaw.isNotEmpty
        ? DateTime.tryParse(resetRaw)?.toUtc().millisecondsSinceEpoch
        : null;
    return Ok<OnlineSubtitleDownloadResponse, EchoError>(
      OnlineSubtitleDownloadResponse(
        fileName: fileName,
        format: _inferSubtitleFormat(fileName),
        bytes: fileHttp.body,
        cached: false,
        quotaRemaining: quotaRemaining,
        quotaLimit: 5,
        quotaResetAtMs: quotaResetAtMs,
      ),
    );
  }
}

/// Custom Echo standard HTTP subtitle provider (`echo_http_v1`).
///
/// Attaches `Authorization: Bearer <secret>` ONLY when a non-empty secret is
/// configured; empty key sends NO authentication header.
final class EchoHttpSubtitleProvider
    implements SubtitleSearchProvider, HealthCheckable {
  EchoHttpSubtitleProvider({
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
      SubtitleProviderDescriptors.echoHttpSubtitle;

  @override
  final ServiceProviderInstance instance;

  @override
  bool get requiresImdbId => false;

  Result<Uri, EchoError> _endpoint(String path) {
    final base = instance.baseUrl.replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      return const Err<Uri, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '自定义字幕服务地址未填写'),
      );
    }
    final uri = Uri.tryParse('$base$path');
    if (uri == null) {
      return const Err<Uri, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '自定义字幕服务地址格式无效'),
      );
    }
    return OutboundUrlPolicy.validate(
      uri,
      allowPrivateNetwork: instance.allowPrivateNetwork,
    );
  }

  Future<Map<String, String>> _buildHeaders() async {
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
      headers: await _buildHeaders(),
      allowPrivateNetwork: instance.allowPrivateNetwork,
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
      dnsLookup: dnsLookup,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final code = respRes.valueOrNull!.statusCode;
    if (code >= 200 && code < 300) return const Ok<bool, EchoError>(true);
    return Err<bool, EchoError>(
      EchoError(
        code: code == 401 || code == 403
            ? EchoErrorCode.authFailed
            : EchoErrorCode.networkError,
        message: '健康检查返回 HTTP $code',
      ),
    );
  }

  @override
  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async {
    final uriRes = _endpoint('/v1/subtitles/search');
    if (uriRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(uriRes.errorOrNull!);
    }
    final payload = <String, Object?>{
      'query': query.effectiveQuery,
      if (query.language != null && query.language!.trim().isNotEmpty)
        'language': query.language!.trim().toLowerCase(),
      if (query.season != null) 'season': query.season,
      if (query.episode != null) 'episode': query.episode,
      'limit': query.limit.clamp(1, 50),
    };
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'POST',
      uri: uriRes.valueOrNull!,
      headers: await _buildHeaders(),
      body: jsonEncode(payload),
      allowPrivateNetwork: instance.allowPrivateNetwork,
      cancelToken: cancelToken,
      dnsLookup: dnsLookup,
    );
    if (respRes.isErr) {
      return Err<SubtitleProviderSearchResult, EchoError>(respRes.errorOrNull!);
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: '自定义字幕服务鉴权失败，请检查 Key',
        ),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '自定义字幕服务返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body)) as Map<String, dynamic>;
      final rawItems = (decoded['items'] as List?) ?? const <dynamic>[];
      final items = rawItems
          .whereType<Map<String, dynamic>>()
          .map(
            (e) => OnlineSubtitleCandidate.fromJson(e).copyWith(
              instanceId: instance.instanceId,
              providerLabel: instance.displayName,
            ),
          )
          .toList(growable: false);
      final warnings = ((decoded['warnings'] as List?) ?? const <dynamic>[])
          .map((e) => e.toString())
          .toList(growable: false);
      return Ok<SubtitleProviderSearchResult, EchoError>(
        SubtitleProviderSearchResult(
          instanceId: instance.instanceId,
          typeId: instance.typeId,
          providerName: instance.displayName,
          items: items,
          cached: decoded['cached'] == true,
          warnings: warnings,
        ),
      );
    } catch (e) {
      return Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '自定义字幕服务 JSON 响应无效',
          cause: e.toString(),
        ),
      );
    }
  }

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  }) async {
    final uriRes = _endpoint('/v1/subtitles/download');
    if (uriRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        uriRes.errorOrNull!,
      );
    }
    final payload = <String, Object?>{
      'provider': candidate.provider,
      'downloadToken': candidate.downloadToken,
      'fileName': candidate.title,
    };
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'POST',
      uri: uriRes.valueOrNull!,
      headers: await _buildHeaders(),
      body: jsonEncode(payload),
      allowPrivateNetwork: instance.allowPrivateNetwork,
      cancelToken: cancelToken,
      dnsLookup: dnsLookup,
    );
    if (respRes.isErr) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        respRes.errorOrNull!,
      );
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      return const Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: '自定义字幕服务鉴权失败'),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '自定义字幕服务下载返回 HTTP ${resp.statusCode}',
        ),
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.body)) as Map<String, dynamic>;
      final contentB64 = decoded['contentBase64'] as String? ?? '';
      if (contentB64.isEmpty) {
        return const Err<OnlineSubtitleDownloadResponse, EchoError>(
          EchoError(code: EchoErrorCode.invalidInput, message: '下载响应缺少字幕内容'),
        );
      }
      return Ok<OnlineSubtitleDownloadResponse, EchoError>(
        OnlineSubtitleDownloadResponse(
          fileName: decoded['fileName'] as String? ?? candidate.title,
          format: decoded['format'] as String? ?? candidate.format,
          bytes: Uint8List.fromList(base64Decode(contentB64)),
          cached: decoded['cached'] == true,
        ),
      );
    } catch (e) {
      return Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '解析下载字幕内容失败',
          cause: e.toString(),
        ),
      );
    }
  }
}
