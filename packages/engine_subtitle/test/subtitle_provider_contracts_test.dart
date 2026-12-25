import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

final class _FixedImdbLookup implements ImdbIdLookup {
  _FixedImdbLookup(this.id);
  final String? id;
  int calls = 0;

  @override
  Future<Result<String?, EchoError>> resolve({
    required String title,
    List<String> fallbackTitles = const <String>[],
    bool preferSeries = false,
    CancelToken? cancelToken,
  }) async {
    calls++;
    return Ok<String?, EchoError>(id);
  }
}

void main() {
  group('SubtitleSearchAggregator & warnings', () {
    test('resolves IMDb once via injected lookup, propagates warnings, isolates failures, and deduplicates', () async {
      final lookup = _FixedImdbLookup('tt0108778');
      final aggregator = SubtitleSearchAggregator(imdbResolver: lookup);

      final p1 = InMemorySubtitleSearchProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'p1',
          domain: ServiceDomains.subtitleSearch,
          typeId: 'fake.subtitle.memory',
          displayName: 'P1',
          enabled: true,
        ),
        requiresImdbId: true,
        searchHandler: (query, _) async {
          expect(query.imdbId, 'tt0108778');
          return const Ok<SubtitleProviderSearchResult, EchoError>(
            SubtitleProviderSearchResult(
              instanceId: 'p1',
              typeId: 'fake.subtitle.memory',
              providerName: 'P1',
              items: <OnlineSubtitleCandidate>[],
              warnings: <String>['未匹配到影视 IMDb ID', '未匹配到影视 IMDb ID'],
            ),
          );
        },
      );
      final p2 = InMemorySubtitleSearchProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'p2',
          domain: ServiceDomains.subtitleSearch,
          typeId: 'fake.subtitle.memory',
          displayName: 'P2',
          enabled: true,
        ),
        searchHandler: (_, __) async =>
            const Err<SubtitleProviderSearchResult, EchoError>(
          EchoError(code: EchoErrorCode.networkError, message: '上游故障'),
        ),
      );

      final events = await aggregator
          .searchStream(
            providers: <SubtitleSearchProvider>[p1, p2],
            query: const SubtitleSearchQuery(rawQuery: 'Friends S01E01'),
          )
          .toList();

      expect(lookup.calls, 1);
      final okEvents = events.whereType<ProviderSearchSucceeded>().toList();
      final errEvents = events.whereType<ProviderSearchFailed>().toList();
      expect(okEvents, hasLength(1));
      expect(errEvents, hasLength(1));
      expect(
        SubtitleSearchAggregator.deduplicateWarnings(
          okEvents.map((e) => e.result),
        ),
        equals(<String>['未匹配到影视 IMDb ID']),
      );
    });
  });
}
