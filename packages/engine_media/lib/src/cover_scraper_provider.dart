import 'package:core_foundation/core_foundation.dart';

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

/// Pure orchestrator querying enabled [CoverScraperProvider]s strictly in the
/// caller-supplied `首选刮削源` priority order (persisted in
/// `service_provider_instances`).
///
/// Stops at the first provider yielding non-empty candidates. Returns an empty
/// list when all enabled providers succeed with no matches (allowing callers to
/// apply the local first-frame fallback), or an error only when no candidates
/// were found and at least one provider failed.
final class CoverScraperOrchestrator {
  const CoverScraperOrchestrator._();

  static Future<Result<List<ScrapedCoverCandidate>, EchoError>>
      searchCandidates({
    required String seriesTitle,
    String? sampleEpisodeTitle,
    required List<CoverScraperProvider> orderedProviders,
    int maxCandidates = 8,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '封面检索已取消'),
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

    final enabledProviders = orderedProviders
        .where((provider) => provider.instance.enabled)
        .toList(growable: false);
    if (enabledProviders.isEmpty) {
      return const Ok<List<ScrapedCoverCandidate>, EchoError>(
        <ScrapedCoverCandidate>[],
      );
    }

    final seenUrls = <String>{};
    final collected = <ScrapedCoverCandidate>[];
    EchoError? lastError;

    for (final provider in enabledProviders) {
      if (cancelToken?.isCancelled ?? false) {
        return const Err<List<ScrapedCoverCandidate>, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '封面检索已取消'),
        );
      }
      for (final q in queries) {
        final res = await provider.searchCovers(
          query: ParsedMediaQuery(
            raw: parsed.raw,
            cleanedTitle: q,
            year: parsed.year,
            season: parsed.season,
            episode: parsed.episode,
          ),
          cancelToken: cancelToken,
        );
        if (res.isErr && res.errorOrNull?.code == EchoErrorCode.cancelled) {
          return Err<List<ScrapedCoverCandidate>, EchoError>(res.errorOrNull!);
        }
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
        if (collected.length >= maxCandidates) break;
      }
      if (collected.isNotEmpty) break;
    }

    if (collected.isEmpty && lastError != null) {
      return Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: lastError!.code,
          message: lastError!.message,
          cause: lastError,
        ),
      );
    }

    return Ok<List<ScrapedCoverCandidate>, EchoError>(
      List<ScrapedCoverCandidate>.unmodifiable(collected),
    );
  }
}
