import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  const feedUrl = 'https://pod.example.com/feed.xml';
  const ep1 = ParsedPodcastEpisode(
    title: 'Ep 1 - Train Station',
    enclosureUrl: 'https://pod.example.com/audio/ep1.m4a',
    mediaType: 'audio',
    durationMs: 3725000,
    guid: 'ep-001',
  );
  const ep2 = ParsedPodcastEpisode(
    title: 'Ep 2 - Morning Coffee',
    enclosureUrl: 'https://pod.example.com/audio/ep2.mp3',
    mediaType: 'audio',
    durationMs: 200000,
    guid: 'ep-002',
  );
  const ep3 = ParsedPodcastEpisode(
    title: 'Ep 3 - Bookshop Rain',
    enclosureUrl: 'https://pod.example.com/audio/ep3.mp3',
    mediaType: 'audio',
    durationMs: 185000,
    guid: 'ep-003',
  );

  group('RssPodcastService pure orchestration', () {
    test(
      'separates podcast subscription from standalone episode import, deduplicates refresh, and fails closed when connection is deleted',
      () async {
        final connections = _InMemoryConnectionStore();
        final library = _InMemoryPodcastStore();
        final bus = DomainEventBus();
        addTearDown(bus.dispose);

        var fetchCount = 0;
        var remoteEpisodes = <ParsedPodcastEpisode>[ep2, ep1];
        final feedClient = _FakeFeedClient((url) async {
          fetchCount++;
          return Ok<ParsedPodcastFeed, EchoError>(
            ParsedPodcastFeed(
              feedUrl: url,
              title: 'Echo Daily English',
              episodes: remoteEpisodes,
            ),
          );
        });

        final service = RssPodcastService(
          feedClient: feedClient,
          connections: connections,
          libraryStore: library,
          eventBus: bus,
        );

        final initialFeed = (await service.fetchFeed(feedUrl)).valueOrNull!;
        expect(fetchCount, 1);

        // 1. Subscribe creates global RSS connection + podcast container.
        final subRes = await service.subscribePodcast(initialFeed);
        expect(subRes.isOk, isTrue);
        final containerId = subRes.valueOrNull!;
        final conn =
            (await connections.listConnections(protocol: VfsProtocol.rss))
                .valueOrNull!
                .single;
        expect(library.containers[containerId]!.rssConnId, conn.id);
        expect(library.containers[containerId]!.existingEpisodeUris,
            <String>{ep1.enclosureUrl, ep2.enclosureUrl});

        // 2. Refresh with unchanged feed -> 0 added, 2 skipped.
        final noopRefresh = await service.refreshPodcastContainer(containerId);
        expect(noopRefresh.isOk, isTrue);
        expect(noopRefresh.valueOrNull!.addedCount, 0);
        expect(noopRefresh.valueOrNull!.skippedDuplicateCount, 2);

        // 3. New episode published -> incremental append adds only ep3.
        remoteEpisodes = <ParsedPodcastEpisode>[ep3, ep2, ep1];
        final updateRefresh =
            await service.refreshPodcastContainer(containerId);
        expect(updateRefresh.isOk, isTrue);
        expect(updateRefresh.valueOrNull!.addedCount, 1);
        expect(updateRefresh.valueOrNull!.skippedDuplicateCount, 2);
        expect(updateRefresh.valueOrNull!.totalEpisodeCount, 3);

        // 4. Deleting the global connection must block refresh without issuing HTTP requests.
        final fetchesBeforeDelete = fetchCount;
        await connections.deleteConnection(conn.id);
        final unavailableRefresh =
            await service.refreshPodcastContainer(containerId);
        expect(unavailableRefresh.isErr, isTrue);
        expect(unavailableRefresh.errorOrNull!.code, EchoErrorCode.notFound);
        expect(unavailableRefresh.errorOrNull!.message, contains('来源不可用'));
        expect(fetchCount, fetchesBeforeDelete);

        // 5. Importing selected episodes creates standalone entries without a container.
        final singleRes = await service.importSelectedEpisodes(
          const ParsedPodcastFeed(
            feedUrl: 'https://other.example.com/feed.xml',
            title: 'Other Cast',
            episodes: <ParsedPodcastEpisode>[
              ParsedPodcastEpisode(
                title: 'Standalone Ep',
                enclosureUrl: 'https://other.example.com/1.mp3',
                mediaType: 'audio',
              ),
            ],
          ),
          selectedEnclosureUrls: <String>{'https://other.example.com/1.mp3'},
        );
        expect(singleRes.isOk, isTrue);
        expect(singleRes.valueOrNull, hasLength(1));
        expect(library.containers, hasLength(1));
        expect(
          library.standaloneUris,
          <String>{'https://other.example.com/1.mp3'},
        );
      },
    );
  });
}

final class _FakeFeedClient implements RssFeedClient {
  const _FakeFeedClient(this._handler);
  final Future<Result<ParsedPodcastFeed, EchoError>> Function(String url)
      _handler;

  @override
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  }) =>
      _handler(feedUrl);
}

final class _InMemoryConnectionStore implements RemoteConnectionStore {
  final Map<String, VfsConnectionConfig> _rows = <String, VfsConnectionConfig>{};
  int _seq = 1;

  @override
  Future<Result<void, EchoError>> deleteConnection(String id) async {
    _rows.remove(id);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<VfsConnectionConfig?, EchoError>> getConnection(
    String id,
  ) async =>
      Ok<VfsConnectionConfig?, EchoError>(_rows[id]);

  @override
  Future<Result<List<VfsConnectionConfig>, EchoError>> listConnections({
    VfsProtocol? protocol,
  }) async {
    final values = _rows.values
        .where((c) => protocol == null || c.protocol == protocol)
        .toList(growable: false);
    return Ok<List<VfsConnectionConfig>, EchoError>(values);
  }

  @override
  Future<Result<VfsCredentials?, EchoError>> loadCredentials(String id) async =>
      const Ok<VfsCredentials?, EchoError>(null);

  @override
  Future<Result<VfsConnectionConfig, EchoError>> saveConnection({
    String? id,
    required VfsProtocol protocol,
    required String name,
    required String endpointUrl,
    VfsCredentials? credentials,
    bool clearCredentials = false,
    String? lastBrowseDir,
  }) async {
    final connId = id ?? 'conn_${_seq++}';
    final cfg = VfsConnectionConfig(
      id: connId,
      protocol: protocol,
      name: name,
      endpointUrl: endpointUrl,
      lastBrowseDir: lastBrowseDir,
      updatedAt: _seq,
    );
    _rows[connId] = cfg;
    return Ok<VfsConnectionConfig, EchoError>(cfg);
  }

  @override
  Future<Result<void, EchoError>> updateLastBrowseDir(
    String id,
    String dirPath,
  ) async =>
      const Ok<void, EchoError>(null);
}

final class _InMemoryPodcastStore implements PodcastLibraryStore {
  final Map<String, PodcastContainerSnapshot> containers =
      <String, PodcastContainerSnapshot>{};
  final Set<String> standaloneUris = <String>{};
  int _seq = 1;

  @override
  Future<Result<int, EchoError>> appendPodcastEpisodes({
    required String containerId,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    final existing = containers[containerId]!;
    final nextUris = Set<String>.from(existing.existingEpisodeUris);
    var added = 0;
    for (final ep in episodesOldestFirst) {
      if (nextUris.add(ep.enclosureUrl)) added++;
    }
    containers[containerId] = PodcastContainerSnapshot(
      id: existing.id,
      title: existing.title,
      rssConnId: existing.rssConnId,
      existingEpisodeUris: nextUris,
      maxEpisodeOrder: existing.maxEpisodeOrder + added,
    );
    return Ok<int, EchoError>(added);
  }

  @override
  Future<Result<String, EchoError>> createPodcastSubscription({
    required String title,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    final id = 'pod_${_seq++}';
    final uris = episodesOldestFirst.map((e) => e.enclosureUrl).toSet();
    containers[id] = PodcastContainerSnapshot(
      id: id,
      title: title,
      rssConnId: rssConnId,
      existingEpisodeUris: uris,
      maxEpisodeOrder: uris.length,
    );
    return Ok<String, EchoError>(id);
  }

  @override
  Future<Result<bool, EchoError>> hasContainerNamed(String title) async =>
      Ok<bool, EchoError>(containers.values.any((c) => c.title == title));

  @override
  Future<Result<List<String>, EchoError>> importStandaloneEpisodes(
    List<ParsedPodcastEpisode> episodes,
  ) async {
    final ids = <String>[];
    for (final ep in episodes) {
      if (standaloneUris.add(ep.enclosureUrl)) {
        ids.add('media_${_seq++}');
      }
    }
    return Ok<List<String>, EchoError>(ids);
  }

  @override
  Future<Result<PodcastContainerSnapshot?, EchoError>> loadPodcastContainer(
    String containerId,
  ) async =>
      Ok<PodcastContainerSnapshot?, EchoError>(containers[containerId]);
}
