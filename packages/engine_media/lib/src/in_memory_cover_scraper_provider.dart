import 'package:core_foundation/core_foundation.dart';

import 'cover_scraper_provider.dart';

/// Second pure in-memory [CoverScraperProvider] implementation for
/// dual-implementation substitutability contract suites (ADR-0007, #149).
final class InMemoryCoverScraperProvider
    implements CoverScraperProvider, HealthCheckable {
  InMemoryCoverScraperProvider({
    required this.instance,
    this.descriptor = const ServiceProviderDescriptor(
      typeId: 'fake.cover.memory',
      domain: ServiceDomains.coverScraper,
      defaultDisplayName: '内存刮削源',
      subtitle: '用于契约与单元测试',
      builtIn: false,
    ),
    this.healthHandler,
    this.searchHandler,
  });

  @override
  final ServiceProviderInstance instance;

  @override
  final ServiceProviderDescriptor descriptor;

  final Future<Result<bool, EchoError>> Function(CancelToken? cancelToken)?
      healthHandler;
  final Future<Result<List<ScrapedCoverCandidate>, EchoError>> Function(
    ParsedMediaQuery query,
    CancelToken? cancelToken,
  )? searchHandler;

  final List<ParsedMediaQuery> recordedQueries = <ParsedMediaQuery>[];
  int healthCallCount = 0;

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    healthCallCount++;
    if (cancelToken?.isCancelled ?? false) {
      return const Err<bool, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }
    if (healthHandler != null) {
      return healthHandler!(cancelToken);
    }
    return const Ok<bool, EchoError>(true);
  }

  @override
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCovers({
    required ParsedMediaQuery query,
    CancelToken? cancelToken,
  }) async {
    recordedQueries.add(query);
    if (cancelToken?.isCancelled ?? false) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '封面检索已取消'),
      );
    }
    if (searchHandler != null) {
      return searchHandler!(query, cancelToken);
    }
    return const Ok<List<ScrapedCoverCandidate>, EchoError>(
      <ScrapedCoverCandidate>[],
    );
  }
}
