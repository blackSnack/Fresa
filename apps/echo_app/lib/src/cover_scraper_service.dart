import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:http/http.dart' as http;

export 'package:engine_media/engine_media.dart' show ScrapedCoverCandidate;

/// Thin compatibility shim delegating series title cleaning to [MediaTitleParser].
final class SeriesTitleParser {
  const SeriesTitleParser._();

  static List<String> extractSearchQueries({
    required String seriesTitle,
    String? sampleEpisodeTitle,
  }) {
    final parsed = MediaTitleParser.parse(
      seriesTitle,
      fallbackTitle: sampleEpisodeTitle,
    );
    return parsed.rankedQueries;
  }
}

/// Fetches TV series poster candidates via [CoverScraperProvider]s registered
/// on [ServiceProviderRegistry] (TVmaze, iTunes, TMDB backed by [SecretStore]).
final class CoverScraperService {
  CoverScraperService({
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 8),
    this.providerStore,
    this.secretStore,
  })  : _httpClient = httpClient ?? http.Client(),
        _timeout = timeout;

  final http.Client _httpClient;
  final Duration _timeout;
  final ServiceProviderStore? providerStore;
  final SecretStore? secretStore;

  static const int maxImageBytes = 8 * 1024 * 1024;

  /// Searches candidate posters according to [settings] and encrypted [SecretStore].
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCandidates({
    required String seriesTitle,
    String? sampleEpisodeTitle,
    required CoverScraperSettings settings,
  }) async {
    if (!settings.enabled) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '剧集封面刮削器已在设置中关闭',
        ),
      );
    }

    final parsed = MediaTitleParser.parse(
      seriesTitle,
      fallbackTitle: sampleEpisodeTitle,
    );
    final queries = parsed.rankedQueries;
    if (queries.isEmpty) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '无法从标题提取有效剧集名称',
        ),
      );
    }

    // Resolve TMDB secret from encrypted SecretStore if settings.tmdbApiKey is empty.
    var effectiveTmdbKey = settings.tmdbApiKey.trim();
    final effectiveSecrets = secretStore ?? providerStore?.secretStore;
    if (effectiveTmdbKey.isEmpty && providerStore != null) {
      final tmdbRow = (await providerStore!.getById('builtin_cover_tmdb')).valueOrNull;
      if (tmdbRow != null && tmdbRow.hasCredential) {
        effectiveTmdbKey =
            (await providerStore!.readSecretForInstance(tmdbRow)).valueOrNull?.trim() ??
                '';
      }
    }

    final runtimeSecrets = effectiveSecrets ?? InMemorySecretStore();
    final registry = ServiceProviderRegistry();
    registerBuiltInCoverScraperProviders(
      registry,
      secretStore: runtimeSecrets,
      httpClient: _httpClient,
    );

    final desiredTypes = switch (settings.provider) {
      CoverScraperSource.tvmaze => const <String>[ProviderTypeIds.tvmazeCover],
      CoverScraperSource.itunes => const <String>[ProviderTypeIds.itunesCover],
      CoverScraperSource.tmdb => const <String>[ProviderTypeIds.tmdbCover],
      CoverScraperSource.auto => <String>[
          if (effectiveTmdbKey.isNotEmpty) ProviderTypeIds.tmdbCover,
          ProviderTypeIds.tvmazeCover,
          ProviderTypeIds.itunesCover,
        ],
    };

    if (desiredTypes.length == 1 &&
        desiredTypes.first == ProviderTypeIds.tmdbCover &&
        effectiveTmdbKey.isEmpty) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '使用 TMDB 刮削前请先在设置中填写 TMDB API Key',
        ),
      );
    }

    // Build provider instances respecting order and encrypted key.
    final instances = <ServiceProviderInstance>[];
    for (var i = 0; i < desiredTypes.length; i++) {
      final typeId = desiredTypes[i];
      String? credRef;
      if (typeId == ProviderTypeIds.tmdbCover && effectiveTmdbKey.isNotEmpty) {
        if (settings.tmdbApiKey.trim().isNotEmpty || effectiveSecrets == null) {
          final put = await runtimeSecrets.putSecret(
            existingRef: 'sec_runtime_cover_tmdb',
            plaintext: effectiveTmdbKey,
          );
          credRef = put.valueOrNull;
        } else {
          final tmdbRow =
              (await providerStore!.getById('builtin_cover_tmdb')).valueOrNull;
          credRef = tmdbRow?.credentialRef;
        }
      }
      instances.add(
        ServiceProviderInstance(
          instanceId: 'cover_$typeId',
          domain: ServiceDomains.coverScraper,
          typeId: typeId,
          displayName: typeId,
          enabled: true,
          priority: i,
          credentialRef: credRef,
        ),
      );
    }

    final providers = registry.buildForDomain<CoverScraperProvider>(
      ServiceDomains.coverScraper,
      instances,
      enabledOnly: true,
    );

    final seenUrls = <String>{};
    final collected = <ScrapedCoverCandidate>[];
    EchoError? lastError;

    for (final provider in providers) {
      for (final q in queries) {
        final res = await provider.searchCovers(
          query: ParsedMediaQuery(
            raw: parsed.raw,
            cleanedTitle: q,
            year: parsed.year,
            season: parsed.season,
            episode: parsed.episode,
          ),
        );
        res.fold(
          onOk: (batch) {
            for (final item in batch) {
              if (seenUrls.add(item.imageUrl)) {
                collected.add(item);
              }
            }
          },
          onErr: (err) => lastError = err,
        );
        if (collected.length >= 8) break;
      }
      if (collected.isNotEmpty) break;
    }

    if (collected.isEmpty && lastError != null) {
      return Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '连接封面刮削服务失败，请检查网络或切换刮削源',
          cause: lastError,
        ),
      );
    }

    return Ok<List<ScrapedCoverCandidate>, EchoError>(collected);
  }

  /// Downloads raw JPEG/PNG poster bytes with URL policy, content-type and size guards.
  Future<Result<Uint8List, EchoError>> downloadImage(String imageUrl) async {
    final uri = Uri.tryParse(imageUrl.trim());
    if (uri == null) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '无效的封面图片地址'),
      );
    }
    try {
      var currentUri = uri;
      http.Response? resp;
      for (var hop = 0; hop <= 5; hop++) {
        final policy = await OutboundUrlPolicy.resolveAndValidate(currentUri);
        if (policy.isErr) {
          return Err<Uint8List, EchoError>(policy.errorOrNull!);
        }
        final req = http.Request('GET', currentUri)..followRedirects = false;
        final streamed = await _httpClient.send(req).timeout(_timeout);
        if (streamed.statusCode >= 300 &&
            streamed.statusCode < 400 &&
            streamed.headers['location'] != null) {
          currentUri = currentUri.resolve(streamed.headers['location']!);
          continue;
        }
        resp = await http.Response.fromStream(streamed).timeout(_timeout);
        break;
      }
      if (resp == null) {
        return const Err<Uint8List, EchoError>(
          EchoError(code: EchoErrorCode.networkError, message: '封面重定向次数过多'),
        );
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '下载封面失败 (HTTP ${resp.statusCode})',
          ),
        );
      }
      final bytes = resp.bodyBytes;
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
    } catch (e) {
      return Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '下载封面图片失败',
          cause: e,
        ),
      );
    }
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
