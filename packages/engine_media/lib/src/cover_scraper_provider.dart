import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';
import 'package:http/http.dart' as http;

const int _maxCoverRedirects = 5;

Future<Result<({int statusCode, String body}), EchoError>> _validatedCoverGet({
  required http.Client client,
  required Uri uri,
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 8),
  CancelToken? cancelToken,
}) async {
  var currentUri = uri;
  for (var hop = 0; hop <= _maxCoverRedirects; hop++) {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<({int statusCode, String body}), EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '封面检索已取消'),
      );
    }
    final valid = await OutboundUrlPolicy.resolveAndValidate(currentUri);
    if (valid.isErr) {
      return Err<({int statusCode, String body}), EchoError>(valid.errorOrNull!);
    }
    final req = http.Request('GET', currentUri)..followRedirects = false;
    if (headers != null) {
      req.headers.addAll(headers);
    }
    final streamed = await client.send(req).timeout(timeout);
    if (streamed.statusCode >= 300 &&
        streamed.statusCode < 400 &&
        streamed.headers['location'] != null) {
      currentUri = currentUri.resolve(streamed.headers['location']!);
      continue;
    }
    final resp = await http.Response.fromStream(streamed).timeout(timeout);
    return Ok<({int statusCode, String body}), EchoError>(
      (statusCode: resp.statusCode, body: resp.body),
    );
  }
  return const Err<({int statusCode, String body}), EchoError>(
    EchoError(code: EchoErrorCode.networkError, message: '重定向次数过多，已拦截'),
  );
}

/// Single poster candidate returned by a [CoverScraperProvider].
final class ScrapedCoverCandidate {
  const ScrapedCoverCandidate({
    required this.title,
    required this.imageUrl,
    required this.sourceLabel,
    this.year,
  });

  final String title;
  final String imageUrl;
  final String sourceLabel;
  final String? year;
}

/// Domain sub-interface for modular TV/movie cover metadata scrapers.
abstract interface class CoverScraperProvider implements ServiceProvider {
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCovers({
    required ParsedMediaQuery query,
    CancelToken? cancelToken,
  });
}

/// Static code-only descriptors for built-in cover scraper types.
abstract final class CoverScraperDescriptors {
  static const ServiceProviderDescriptor tvmaze = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.tvmazeCover,
    domain: ServiceDomains.coverScraper,
    defaultDisplayName: 'TVmaze',
    subtitle: '免 Key 英文剧集海报源',
    builtIn: true,
    defaultSyncScope: ProviderSyncScope.synced,
  );

  static const ServiceProviderDescriptor itunes = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.itunesCover,
    domain: ServiceDomains.coverScraper,
    defaultDisplayName: 'iTunes',
    subtitle: '免 Key 高清剧季封面源',
    builtIn: true,
    defaultSyncScope: ProviderSyncScope.synced,
  );

  static const ServiceProviderDescriptor tmdb = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.tmdbCover,
    domain: ServiceDomains.coverScraper,
    defaultDisplayName: 'TMDB',
    subtitle: '中英文电影与剧集海报源（需免费 API Key，加密存储）',
    builtIn: true,
    requiresSecret: true,
    defaultSyncScope: ProviderSyncScope.synced,
    configFields: <ServiceConfigField>[
      ServiceConfigField(
        key: 'apiKey',
        label: 'TMDB API Key 或 Read Access Token',
        type: ServiceConfigFieldType.secret,
        required: true,
      ),
    ],
  );
}

/// TVmaze keyless cover scraper provider.
final class TvMazeCoverProvider implements CoverScraperProvider {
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
      final respRes = await _validatedCoverGet(
        client: _client,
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
      final decoded = jsonDecode(resp.body);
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
          cause: e,
        ),
      );
    }
  }
}

/// iTunes keyless cover scraper provider.
final class ItunesCoverProvider implements CoverScraperProvider {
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
      final respRes = await _validatedCoverGet(
        client: _client,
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
      final decoded = jsonDecode(resp.body);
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
          cause: e,
        ),
      );
    }
  }
}

/// TMDB cover scraper provider backed by encrypted [SecretStore].
final class TmdbCoverProvider implements CoverScraperProvider {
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
    if (!instance.hasCredential) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: '使用 TMDB 刮削前请先在设置中填写 TMDB API Key',
        ),
      );
    }
    final secRes = await secretStore.getSecret(instance.credentialRef!);
    final apiKey = secRes.valueOrNull?.trim() ?? '';
    if (apiKey.isEmpty) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.authFailed,
          message: 'TMDB API Key 为空或解密失败',
        ),
      );
    }
    return searchWithApiKey(
      apiKey: apiKey,
      query: query.cleanedTitle.trim(),
      httpClient: _client,
      timeout: _timeout,
    );
  }

  /// Shared TMDB query helper usable both via [SecretStore] and explicit key tests.
  static Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchWithApiKey({
    required String apiKey,
    required String query,
    required http.Client httpClient,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final trimmedKey = apiKey.trim();
    final trimmedQuery = query.trim();
    if (trimmedKey.isEmpty || trimmedQuery.isEmpty) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'TMDB 参数无效'),
      );
    }
    final isBearer = trimmedKey.split('.').length == 3 && trimmedKey.length > 60;
    final params = <String, String>{
      'query': trimmedQuery,
      'language': 'zh-CN',
      if (!isBearer) 'api_key': trimmedKey,
    };
    final uri = Uri.https('api.themoviedb.org', '/3/search/tv', params);
    try {
      final respRes = await _validatedCoverGet(
        client: httpClient,
        uri: uri,
        headers: isBearer
            ? <String, String>{'Authorization': 'Bearer $trimmedKey'}
            : null,
        timeout: timeout,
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
            message: 'TMDB HTTP ${resp.statusCode}',
          ),
        );
      }
      final decoded = jsonDecode(resp.body);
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
        final name =
            (entry['name'] ?? entry['original_name'] ?? trimmedQuery)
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
          cause: e,
        ),
      );
    }
  }
}

/// Registers built-in cover scraper provider factories onto [registry].
void registerBuiltInCoverScraperProviders(
  ServiceProviderRegistry registry, {
  required SecretStore secretStore,
  http.Client? httpClient,
}) {
  registry.register(
    descriptor: CoverScraperDescriptors.tvmaze,
    factory: (inst) => TvMazeCoverProvider(
      instance: inst,
      httpClient: httpClient,
    ),
  );
  registry.register(
    descriptor: CoverScraperDescriptors.itunes,
    factory: (inst) => ItunesCoverProvider(
      instance: inst,
      httpClient: httpClient,
    ),
  );
  registry.register(
    descriptor: CoverScraperDescriptors.tmdb,
    factory: (inst) => TmdbCoverProvider(
      instance: inst,
      secretStore: secretStore,
      httpClient: httpClient,
    ),
  );
}
