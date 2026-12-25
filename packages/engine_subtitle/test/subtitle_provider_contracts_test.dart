import 'dart:convert';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

final class _FixedImdbLookup implements ImdbIdLookup {
  _FixedImdbLookup(this.id);
  final String? id;
  int calls = 0;

  @override
  Future<String?> resolve({
    required String title,
    List<String> fallbackTitles = const <String>[],
    bool preferSeries = false,
    CancelToken? cancelToken,
  }) async {
    calls++;
    return id;
  }
}

void main() {
  group('SmartTranslationService strict retry & zero-backfill (#149)', () {
    late EchoDatabase db;
    late SubtitleRepository repo;

    setUp(() async {
      db = EchoDatabase.inMemory();
      repo = SubtitleRepository(db: db);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-strict-1',
              mediaType: 'video',
              title: 'Strict Translation Test',
              sourceScheme: 'local',
              sourceUri: '/tmp/strict.mp4',
              updatedAt: now,
            ),
          );
      const srt = '''
1
00:00:01,000 --> 00:00:02,000
Line one.

2
00:00:03,000 --> 00:00:04,000
Line two.

3
00:00:05,000 --> 00:00:06,000
Line three.
''';
      await repo.bindLocalSubtitle(
        mediaId: 'm-strict-1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'en.srt',
        originType: SubtitleOriginType.onlineDl,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('retries a single missing-cue batch once on the same provider and succeeds with cache hit on repeat', () async {
      var batchCalls = 0;
      final provider = InMemorySubtitleTranslationProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'mem_tx_retry_ok',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: 'Memory TX',
          enabled: true,
        ),
        translateHandler: (src, tgt, items, cancelToken) async {
          batchCalls++;
          if (batchCalls == 1) {
            // Omit cue index 1 on first attempt to simulate a dropped line.
            return Ok<GatewayTranslationResponse, EchoError>(
              GatewayTranslationResponse(
                translations: <GatewayTranslationCue>[
                  GatewayTranslationCue(index: items.first.index, text: '第一句'),
                ],
                cachedCount: 0,
                translatedCount: 1,
              ),
            );
          }
          return Ok<GatewayTranslationResponse, EchoError>(
            GatewayTranslationResponse(
              translations: items
                  .map(
                    (i) => GatewayTranslationCue(
                      index: i.index,
                      text: '译文_${i.index}',
                    ),
                  )
                  .toList(growable: false),
              cachedCount: 0,
              translatedCount: items.length,
            ),
          );
        },
      );

      final service = SmartTranslationService(
        repository: repo,
        translationProvider: provider,
        batchSize: 2,
      );

      final progress = <TaskProgress>[];
      final res = await service.translateMediaSecondaryTrack(
        mediaId: 'm-strict-1',
        targetLanguageCode: 'zh',
        onProgress: progress.add,
      );
      expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
      expect(batchCalls, 3); // batch1 retried once (2 calls) + batch2 (1 call)
      expect(res.valueOrNull!.networkBatchCount, 3);
      expect(res.valueOrNull!.track.cues.map((c) => c.translation), <String>[
        '译文_0',
        '译文_1',
        '译文_2',
      ]);
      expect(progress.last.isDone, isTrue);

      // Repeat hits local cache with 0 network requests.
      final repeat = await service.translateMediaSecondaryTrack(
        mediaId: 'm-strict-1',
        targetLanguageCode: 'zh',
      );
      expect(repeat.isOk, isTrue);
      expect(repeat.valueOrNull!.fromLocalCache, isTrue);
      expect(batchCalls, 3);
    });

    test('aborts after 1 retry on persistent missing cue with zero secondary write, zero cache write, and zero source backfill', () async {
      var calls = 0;
      final provider = InMemorySubtitleTranslationProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'mem_tx_missing',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: 'Memory TX Broken',
          enabled: true,
        ),
        translateHandler: (src, tgt, items, cancelToken) async {
          calls++;
          // Always drop the second item.
          return Ok<GatewayTranslationResponse, EchoError>(
            GatewayTranslationResponse(
              translations: <GatewayTranslationCue>[
                GatewayTranslationCue(index: items.first.index, text: '仅第一句'),
              ],
              cachedCount: 0,
              translatedCount: 1,
            ),
          );
        },
      );

      final service = SmartTranslationService(
        repository: repo,
        translationProvider: provider,
        batchSize: 2,
      );

      final res = await service.translateMediaSecondaryTrack(
        mediaId: 'm-strict-1',
        targetLanguageCode: 'zh',
      );
      expect(res.isErr, isTrue);
      expect(calls, 2); // 1 initial attempt + at most 1 retry on the same provider
      expect(res.errorOrNull!.message, contains('漏句'));

      final aligned = (await repo.loadAlignedTrack('m-strict-1')).valueOrNull!;
      expect(aligned.secondaryBindingId, isNull);
      expect(aligned.cues.every((c) => c.translation.isEmpty), isTrue);

      final primary = (await repo.loadPrimaryBindingInfo('m-strict-1')).valueOrNull!;
      final cached = await repo.loadCachedSmartTranslation(
        primaryBlobHash: primary.fileBlobHash!,
        targetLanguageCode: 'zh',
      );
      expect(cached, isNull);
    });

    test('does not retry authFailed and writes nothing on error', () async {
      var calls = 0;
      final provider = InMemorySubtitleTranslationProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'mem_tx_auth',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: 'Memory TX Auth',
          enabled: true,
        ),
        translateHandler: (_, __, ___, ____) async {
          calls++;
          return const Err<GatewayTranslationResponse, EchoError>(
            EchoError(code: EchoErrorCode.authFailed, message: 'Key 无效'),
          );
        },
      );
      final service = SmartTranslationService(
        repository: repo,
        translationProvider: provider,
        batchSize: 2,
      );
      final res = await service.translateMediaSecondaryTrack(
        mediaId: 'm-strict-1',
        targetLanguageCode: 'zh',
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.authFailed);
      expect(calls, 1);

      final aligned = (await repo.loadAlignedTrack('m-strict-1')).valueOrNull!;
      expect(aligned.secondaryBindingId, isNull);
    });
  });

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
