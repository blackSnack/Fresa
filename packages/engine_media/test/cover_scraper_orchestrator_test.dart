import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:test/test.dart';

void main() {
  group('CoverScraperOrchestrator (#149)', () {
    test('queries enabled providers strictly in supplied priority order and stops at first non-empty hit', () async {
      final calledOrder = <String>[];
      final first = InMemoryCoverScraperProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'cov_itunes',
          domain: ServiceDomains.coverScraper,
          typeId: ProviderTypeIds.itunesCover,
          displayName: 'iTunes',
          enabled: true,
          priority: 10,
        ),
        searchHandler: (q, _) async {
          calledOrder.add('itunes:${q.cleanedTitle}');
          return const Ok<List<ScrapedCoverCandidate>, EchoError>(
            <ScrapedCoverCandidate>[],
          );
        },
      );
      final disabled = InMemoryCoverScraperProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'cov_disabled',
          domain: ServiceDomains.coverScraper,
          typeId: ProviderTypeIds.tmdbCover,
          displayName: 'TMDB',
          enabled: false,
          priority: 5,
        ),
        searchHandler: (q, _) async {
          calledOrder.add('disabled');
          return const Ok<List<ScrapedCoverCandidate>, EchoError>(
            <ScrapedCoverCandidate>[
              ScrapedCoverCandidate(
                title: 'ShouldNotRun',
                imageUrl: 'https://img.example.com/disabled.jpg',
                sourceLabel: 'TMDB',
              ),
            ],
          );
        },
      );
      final second = InMemoryCoverScraperProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'cov_tvmaze',
          domain: ServiceDomains.coverScraper,
          typeId: ProviderTypeIds.tvmazeCover,
          displayName: 'TVmaze',
          enabled: true,
          priority: 20,
        ),
        searchHandler: (q, _) async {
          calledOrder.add('tvmaze:${q.cleanedTitle}');
          return const Ok<List<ScrapedCoverCandidate>, EchoError>(
            <ScrapedCoverCandidate>[
              ScrapedCoverCandidate(
                title: 'Friends',
                imageUrl: 'https://img.example.com/friends.jpg',
                sourceLabel: 'TVmaze',
              ),
            ],
          );
        },
      );
      final third = InMemoryCoverScraperProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'cov_third',
          domain: ServiceDomains.coverScraper,
          typeId: 'fake.cover.memory',
          displayName: 'Third',
          enabled: true,
          priority: 30,
        ),
        searchHandler: (q, _) async {
          calledOrder.add('third');
          return const Ok<List<ScrapedCoverCandidate>, EchoError>(
            <ScrapedCoverCandidate>[],
          );
        },
      );

      final res = await CoverScraperOrchestrator.searchCandidates(
        seriesTitle: 'Friends S01',
        orderedProviders: <CoverScraperProvider>[disabled, first, second, third],
      );

      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.single.sourceLabel, 'TVmaze');
      expect(calledOrder, equals(<String>['itunes:Friends', 'tvmaze:Friends']));
    });

    test('returns empty list when all enabled providers return empty (for first-frame fallback)', () async {
      final p = InMemoryCoverScraperProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'cov_empty',
          domain: ServiceDomains.coverScraper,
          typeId: 'fake.cover.memory',
          displayName: 'Empty',
          enabled: true,
        ),
      );
      final res = await CoverScraperOrchestrator.searchCandidates(
        seriesTitle: 'Unknown Indie Show',
        orderedProviders: <CoverScraperProvider>[p],
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull, isEmpty);
    });
  });
}
