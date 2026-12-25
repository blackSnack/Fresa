import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:http/http.dart' as http;

import 'validated_provider_http.dart';

/// TVmaze keyless cover scraper provider with real lightweight probing.
final class TvMazeCoverProvider
    implements CoverScraperProvider, HealthCheckable {
  TvMazeCoverProvider({
    required this.instance,
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 8),
  })  : _client = httpClient ?? http.Client(),
        _timeout = timeout;

  final http.Client _client;
  final Duration _timeout;

  @override
  ServiceProviderDescriptor get descriptor => CoverScraperDescriptors.tvmaze;

  @override
  final ServiceProviderInstance instance;

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.https('api.tvmaze.com', '/shows/1');
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final code = respRes.valueOrNull!.statusCode;
    if (code >= 200 && code < 300) {
      return const Ok<bool, EchoError>(true);
    }
    return Err<bool, EchoError>(
      EchoError(
        code: EchoErrorCode.networkError,
        message: 'TVmaze 连通检测返回 HTTP $code',
      ),
    );
  }

  @override
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCovers({
    required ParsedMediaQuery query,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '封面检索已取消'),
      );
    }
    final q = query.cleanedTitle.trim();
    if (q.isEmpty) {
      return const Ok<List<ScrapedCoverCandidate>, EchoError>(
        <ScrapedCoverCandidate>[],
      );
    }
    final uri = Uri.https('api.tvmaze.com', '/search/shows', <String, String>{
      'q': q,
    });
    try {
      final respRes = await ValidatedProviderHttp.send(
        client: _client,
        method: 'GET',
        uri: uri,
        timeout: _timeout,
        cancelToken: cancelToken,
      );
      if (respRes.isErr) {
        return Err<List<ScrapedCoverCandidate>, EchoError>(
          respRes.errorOrNull!,
        );
      }
      final resp = respRes.valueOrNull!;
      if (resp.statusCode != 200) {
        return Err<List<ScrapedCoverCandidate>, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: 'TVmaze HTTP ${resp.statusCode}',
          ),
        );
      }
      final decoded = jsonDecode(utf8.decode(resp.body));
      if (decoded is! List) {
        return const Ok<List<ScrapedCoverCandidate>, EchoError>(
          <ScrapedCoverCandidate>[],
        );
      }
      final out = <ScrapedCoverCandidate>[];
      for (final entry in decoded.take(6)) {
        if (entry is! Map) continue;
        final show = entry['show'];
        if (show is! Map) continue;
        final image = show['image'];
        if (image is! Map) continue;
        final url = (image['original'] ?? image['medium'])?.toString() ?? '';
        if (url.isEmpty) continue;
        final name = (show['name']?.toString() ?? q).trim();
        final premiered = show['premiered']?.toString() ?? '';
        out.add(
          ScrapedCoverCandidate(
            title: name,
            imageUrl: url,
            sourceLabel: 'TVmaze',
            year: premiered.length >= 4 ? premiered.substring(0, 4) : null,
          ),
        );
      }
      return Ok<List<ScrapedCoverCandidate>, EchoError>(out);
    } catch (e) {
      return Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '连接 TVmaze 封面源失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }
}

/// iTunes keyless cover scraper provider with real lightweight probing.
final class ItunesCoverProvider
    implements CoverScraperProvider, HealthCheckable {
  ItunesCoverProvider({
    required this.instance,
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 8),
  })  : _client = httpClient ?? http.Client(),
        _timeout = timeout;

  final http.Client _client;
  final Duration _timeout;

  @override
  ServiceProviderDescriptor get descriptor => CoverScraperDescriptors.itunes;

  @override
  final ServiceProviderInstance instance;

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.https('itunes.apple.com', '/search', <String, String>{
      'term': 'friends',
      'entity': 'tvSeason',
      'limit': '1',
    });
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
    );
    if (respRes.isErr) return Err<bool, EchoError>(respRes.errorOrNull!);
    final code = respRes.valueOrNull!.statusCode;
    if (code >= 200 && code < 300) {
      return const Ok<bool, EchoError>(true);
    }
    return Err<bool, EchoError>(
      EchoError(
        code: EchoErrorCode.networkError,
        message: 'iTunes 连通检测返回 HTTP $code',
      ),
    );
  }

  @override
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCovers({
    required ParsedMediaQuery query,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '封面检索已取消'),
      );
    }
    final q = query.cleanedTitle.trim();
    if (q.isEmpty) {
      return const Ok<List<ScrapedCoverCandidate>, EchoError>(
        <ScrapedCoverCandidate>[],
      );
    }
    final uri = Uri.https('itunes.apple.com', '/search', <String, String>{
      'term': q,
      'entity': 'tvSeason',
      'limit': '6',
    });
    try {
      final respRes = await ValidatedProviderHttp.send(
        client: _client,
        method: 'GET',
        uri: uri,
        timeout: _timeout,
        cancelToken: cancelToken,
      );
      if (respRes.isErr) {
        return Err<List<ScrapedCoverCandidate>, EchoError>(
          respRes.errorOrNull!,
        );
      }
      final resp = respRes.valueOrNull!;
      if (resp.statusCode != 200) {
        return Err<List<ScrapedCoverCandidate>, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: 'iTunes HTTP ${resp.statusCode}',
          ),
        );
      }
      final decoded = jsonDecode(utf8.decode(resp.body));
      if (decoded is! Map) {
        return const Ok<List<ScrapedCoverCandidate>, EchoError>(
          <ScrapedCoverCandidate>[],
        );
      }
      final results = decoded['results'];
      if (results is! List) {
        return const Ok<List<ScrapedCoverCandidate>, EchoError>(
          <ScrapedCoverCandidate>[],
        );
      }
      final out = <ScrapedCoverCandidate>[];
      for (final entry in results) {
        if (entry is! Map) continue;
        final rawUrl = entry['artworkUrl100']?.toString() ?? '';
        if (rawUrl.isEmpty) continue;
        final hiRes = rawUrl.replaceAll('100x100bb', '600x600bb');
        final name = (entry['collectionName']?.toString() ?? q).trim();
        final released = entry['releaseDate']?.toString() ?? '';
        out.add(
          ScrapedCoverCandidate(
            title: name,
            imageUrl: hiRes,
            sourceLabel: 'iTunes',
            year: released.length >= 4 ? released.substring(0, 4) : null,
          ),
        );
      }
      return Ok<List<ScrapedCoverCandidate>, EchoError>(out);
    } catch (e) {
      return Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '连接 iTunes 封面源失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }
}

/// TMDB cover scraper provider backed by encrypted [SecretStore] with real
/// lightweight `/3/configuration` probing.
final class TmdbCoverProvider
    implements CoverScraperProvider, HealthCheckable {
  TmdbCoverProvider({
    required this.instance,
    required this.secretStore,
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 8),
  })  : _client = httpClient ?? http.Client(),
        _timeout = timeout;

  final SecretStore secretStore;
  final http.Client _client;
  final Duration _timeout;

  @override
  ServiceProviderDescriptor get descriptor => CoverScraperDescriptors.tmdb;

  @override
  final ServiceProviderInstance instance;

  static bool _isBearerToken(String key) =>
      key.split('.').length == 3 && key.length > 60;

  Future<Result<String, EchoError>> _requireApiKey() async {
    if (!instance.hasCredential) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: '使用 TMDB 刮削前请先在设置中填写 TMDB API Key',
        ),
      );
    }
    final secRes = await secretStore.getSecret(instance.credentialRef!);
    final apiKey = secRes.valueOrNull?.trim() ?? '';
    if (apiKey.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'TMDB API Key 为空或解密失败',
        ),
      );
    }
    return Ok<String, EchoError>(apiKey);
  }

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    final keyRes = await _requireApiKey();
    if (keyRes.isErr) return Err<bool, EchoError>(keyRes.errorOrNull!);
    final key = keyRes.valueOrNull!;
    final isBearer = _isBearerToken(key);
    final uri = Uri.https(
      'api.themoviedb.org',
      '/3/configuration',
      isBearer ? null : <String, String>{'api_key': key},
    );
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      headers: isBearer
          ? <String, String>{'Authorization': 'Bearer $key'}
          : const <String, String>{'Accept': 'application/json'},
      timeout: const Duration(seconds: 6),
      cancelToken: cancelToken,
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
            ? 'TMDB API Key 鉴权失败'
            : 'TMDB 连通检测返回 HTTP $code',
      ),
    );
  }

  @override
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCovers({
    required ParsedMediaQuery query,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '封面检索已取消'),
      );
    }
    final keyRes = await _requireApiKey();
    if (keyRes.isErr) {
      return Err<List<ScrapedCoverCandidate>, EchoError>(keyRes.errorOrNull!);
    }
    return searchWithApiKey(
      apiKey: keyRes.valueOrNull!,
      query: query.cleanedTitle.trim(),
      httpClient: _client,
      timeout: _timeout,
      cancelToken: cancelToken,
    );
  }

  /// Shared TMDB query helper keeping the frozen `/3/search/tv` scope.
  static Future<Result<List<ScrapedCoverCandidate>, EchoError>>
      searchWithApiKey({
    required String apiKey,
    required String query,
    required http.Client httpClient,
    Duration timeout = const Duration(seconds: 8),
    CancelToken? cancelToken,
  }) async {
    final trimmedKey = apiKey.trim();
    final trimmedQuery = query.trim();
    if (trimmedKey.isEmpty || trimmedQuery.isEmpty) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'TMDB 参数无效'),
      );
    }
    final isBearer = _isBearerToken(trimmedKey);
    final params = <String, String>{
      'query': trimmedQuery,
      'language': 'zh-CN',
      if (!isBearer) 'api_key': trimmedKey,
    };
    final uri = Uri.https('api.themoviedb.org', '/3/search/tv', params);
    try {
      final respRes = await ValidatedProviderHttp.send(
        client: httpClient,
        method: 'GET',
        uri: uri,
        headers: isBearer
            ? <String, String>{'Authorization': 'Bearer $trimmedKey'}
            : const <String, String>{'Accept': 'application/json'},
        timeout: timeout,
        cancelToken: cancelToken,
      );
      if (respRes.isErr) {
        return Err<List<ScrapedCoverCandidate>, EchoError>(
          respRes.errorOrNull!,
        );
      }
      final resp = respRes.valueOrNull!;
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        return const Err<List<ScrapedCoverCandidate>, EchoError>(
          EchoError(
            code: EchoErrorCode.authFailed,
            message: 'TMDB API Key 鉴权失败',
          ),
        );
      }
      if (resp.statusCode != 200) {
        return Err<List<ScrapedCoverCandidate>, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: 'TMDB HTTP ${resp.statusCode}',
          ),
        );
      }
      final decoded = jsonDecode(utf8.decode(resp.body));
      if (decoded is! Map) {
        return const Ok<List<ScrapedCoverCandidate>, EchoError>(
          <ScrapedCoverCandidate>[],
        );
      }
      final results = decoded['results'];
      if (results is! List) {
        return const Ok<List<ScrapedCoverCandidate>, EchoError>(
          <ScrapedCoverCandidate>[],
        );
      }
      final out = <ScrapedCoverCandidate>[];
      for (final entry in results.take(6)) {
        if (entry is! Map) continue;
        final posterPath = entry['poster_path']?.toString() ?? '';
        if (posterPath.isEmpty) continue;
        final name = (entry['name'] ?? entry['original_name'] ?? trimmedQuery)
            .toString()
            .trim();
        final firstAir = entry['first_air_date']?.toString() ?? '';
        out.add(
          ScrapedCoverCandidate(
            title: name,
            imageUrl: 'https://image.tmdb.org/t/p/w500$posterPath',
            sourceLabel: 'TMDB',
            year: firstAir.length >= 4 ? firstAir.substring(0, 4) : null,
          ),
        );
      }
      return Ok<List<ScrapedCoverCandidate>, EchoError>(out);
    } catch (e) {
      return Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '连接 TMDB 封面源失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }
}

/// Concrete cover scraping runner driven strictly by `service_provider_instances`
/// priority order (no hardcoded source order, no shadow keys).
final class CoverScraperService {
  CoverScraperService({
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 8),
  })  : _httpClient = httpClient ?? http.Client(),
        _timeout = timeout;

  final http.Client _httpClient;
  final Duration _timeout;

  static const int maxImageBytes = 8 * 1024 * 1024;

  /// Searches candidate posters using [registry] and persisted [instances]
  /// sorted strictly by `(priority ASC, displayName ASC, instanceId ASC)`.
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCandidates({
    required String seriesTitle,
    String? sampleEpisodeTitle,
    required ServiceProviderRegistry registry,
    required Iterable<ServiceProviderInstance> instances,
    CancelToken? cancelToken,
  }) {
    final orderedProviders = registry.buildForDomain<CoverScraperProvider>(
      ServiceDomains.coverScraper,
      instances,
      enabledOnly: true,
    );
    return CoverScraperOrchestrator.searchCandidates(
      seriesTitle: seriesTitle,
      sampleEpisodeTitle: sampleEpisodeTitle,
      orderedProviders: orderedProviders,
      cancelToken: cancelToken,
    );
  }

  /// Downloads raw JPEG/PNG poster bytes with URL policy, content-type, and
  /// size guards.
  Future<Result<Uint8List, EchoError>> downloadImage(
    String imageUrl, {
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.tryParse(imageUrl.trim());
    if (uri == null) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '无效的封面图片地址'),
      );
    }
    final respRes = await ValidatedProviderHttp.send(
      client: _httpClient,
      method: 'GET',
      uri: uri,
      maxBytes: maxImageBytes,
      timeout: _timeout,
      cancelToken: cancelToken,
    );
    if (respRes.isErr) {
      return Err<Uint8List, EchoError>(respRes.errorOrNull!);
    }
    final resp = respRes.valueOrNull!;
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '下载封面失败 (HTTP ${resp.statusCode})',
        ),
      );
    }
    final bytes = resp.body;
    if (bytes.isEmpty || bytes.length > maxImageBytes) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '封面图片体积异常'),
      );
    }
    final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
    final isImageHeader =
        contentType.startsWith('image/') || _looksLikeImageBytes(bytes);
    if (!isImageHeader) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '返回内容不是有效的图片格式',
        ),
      );
    }
    return Ok<Uint8List, EchoError>(bytes);
  }

  static bool _looksLikeImageBytes(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return true;
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true;
    }
    return false;
  }
}
