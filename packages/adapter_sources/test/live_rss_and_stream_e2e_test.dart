import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('Live RSS podcast & direct stream URL loopback E2E', () {
    test(
      'blocks loopback by default, then subscribes, deduplicates, probes Range/404 when allowPrivateNetwork is true',
      () async {
        final sampleBytes =
            Uint8List.fromList(List<int>.generate(1024, (i) => i % 251));
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final base = 'http://127.0.0.1:${server.port}';

        var feedEpisodeCount = 1;
        var feedHits = 0;
        server.listen((HttpRequest req) async {
          if (req.uri.path == '/feed.xml') {
            feedHits++;
            final items = StringBuffer();
            for (var i = 1; i <= feedEpisodeCount; i++) {
              items.writeln('''
    <item>
      <guid>ep-$i</guid>
      <title>Live Podcast Episode $i</title>
      <enclosure url="$base/media/ep$i.mp4" length="${sampleBytes.length}" type="video/mp4" />
    </item>''');
            }
            req.response.statusCode = HttpStatus.ok;
            req.response.headers.contentType =
                ContentType('application', 'rss+xml', charset: 'utf-8');
            req.response.write('''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0">
  <channel>
    <title>Echo Live Podcast</title>
    <description>Loopback test feed</description>
$items
  </channel>
</rss>''');
            await req.response.close();
            return;
          }

          if (req.uri.path.startsWith('/media/ep') &&
              req.uri.path.endsWith('.mp4')) {
            req.response.headers.set('Accept-Ranges', 'bytes');
            req.response.headers.contentType = ContentType('video', 'mp4');
            final range = req.headers.value(HttpHeaders.rangeHeader);
            if (range != null && range.startsWith('bytes=')) {
              req.response.statusCode = HttpStatus.partialContent;
              req.response.headers.set(
                HttpHeaders.contentRangeHeader,
                'bytes 0-0/${sampleBytes.length}',
              );
              req.response.contentLength = 1;
              if (req.method == 'GET') {
                req.response.add(<int>[sampleBytes.first]);
              }
            } else {
              req.response.statusCode = HttpStatus.ok;
              req.response.contentLength = sampleBytes.length;
              if (req.method == 'GET') {
                req.response.add(sampleBytes);
              }
            }
            await req.response.close();
            return;
          }

          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        // Default strict SSRF rejects loopback without touching the server.
        final defaultRss = HttpRssFeedClient();
        addTearDown(defaultRss.dispose);
        expect(
          (await defaultRss.fetchFeed('$base/feed.xml')).errorOrNull?.code,
          EchoErrorCode.permissionDenied,
        );
        final defaultValidator = HttpStreamUrlValidator();
        addTearDown(defaultValidator.dispose);
        expect(
          (await defaultValidator.validate('$base/media/ep1.mp4'))
              .errorOrNull
              ?.code,
          EchoErrorCode.permissionDenied,
        );
        expect(feedHits, 0);

        // Explicit LAN/loopback opt-in succeeds end-to-end.
        final loopbackRssClient = HttpRssFeedClient(allowPrivateNetwork: true);
        addTearDown(loopbackRssClient.dispose);
        final connections = _MemoryConnectionStore();
        final library = _MemoryPodcastStore();
        final rss = RssPodcastService(
          feedClient: loopbackRssClient,
          connections: connections,
          libraryStore: library,
        );

        final feedRes = await rss.fetchFeed('$base/feed.xml');
        expect(feedRes.isOk, isTrue);
        final feed = feedRes.valueOrNull!;
        expect(feed.episodes, hasLength(1));

        final subRes = await rss.subscribePodcast(feed);
        expect(subRes.isOk, isTrue);
        final containerId = subRes.valueOrNull!;

        final refresh1 = await rss.refreshPodcastContainer(containerId);
        expect(refresh1.isOk, isTrue);
        expect(refresh1.valueOrNull!.addedCount, 0);
        expect(refresh1.valueOrNull!.skippedDuplicateCount, 1);

        feedEpisodeCount = 2;
        final refresh2 = await rss.refreshPodcastContainer(containerId);
        expect(refresh2.isOk, isTrue);
        expect(refresh2.valueOrNull!.addedCount, 1);
        expect(refresh2.valueOrNull!.skippedDuplicateCount, 1);
        expect(refresh2.valueOrNull!.totalEpisodeCount, 2);

        // Deleted connection returns source-unavailable without hitting server.
        final hitsBeforeDelete = feedHits;
        await connections.deleteConnection(
          library.containers[containerId]!.rssConnId!,
        );
        final afterDelete = await rss.refreshPodcastContainer(containerId);
        expect(afterDelete.isErr, isTrue);
        expect(afterDelete.errorOrNull!.message, contains('来源不可用'));
        expect(feedHits, hitsBeforeDelete);

        // Direct stream validator probes valid MP4 with Range support & rejects 404.
        final validator = HttpStreamUrlValidator(allowPrivateNetwork: true);
        addTearDown(validator.dispose);
        final validRes = await validator.validate('$base/media/ep1.mp4');
        expect(validRes.isOk, isTrue);
        expect(validRes.valueOrNull!.supportsRange, isTrue);
        expect(validRes.valueOrNull!.mediaType, 'video');

        final missingRes = await validator.validate('$base/missing.mp4');
        expect(missingRes.isErr, isTrue);
        expect(missingRes.errorOrNull!.code, EchoErrorCode.notFound);
      },
    );
  });
}

final class _MemoryConnectionStore implements RemoteConnectionStore {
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
  }) async =>
      Ok<List<VfsConnectionConfig>, EchoError>(
        _rows.values
            .where((c) => protocol == null || c.protocol == protocol)
            .toList(growable: false),
      );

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
    final connId = id ?? 'rss_${_seq++}';
    final cfg = VfsConnectionConfig(
      id: connId,
      protocol: protocol,
      name: name,
      endpointUrl: endpointUrl,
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

final class _MemoryPodcastStore implements PodcastLibraryStore {
  final Map<String, PodcastContainerSnapshot> containers =
      <String, PodcastContainerSnapshot>{};
  int _seq = 1;

  @override
  Future<Result<int, EchoError>> appendPodcastEpisodes({
    required String containerId,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    final cur = containers[containerId]!;
    final next = Set<String>.from(cur.existingEpisodeUris);
    var added = 0;
    for (final ep in episodesOldestFirst) {
      if (next.add(ep.enclosureUrl)) added++;
    }
    containers[containerId] = PodcastContainerSnapshot(
      id: cur.id,
      title: cur.title,
      rssConnId: cur.rssConnId,
      existingEpisodeUris: next,
      maxEpisodeOrder: cur.maxEpisodeOrder + added,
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
  ) async =>
      const Ok<List<String>, EchoError>(<String>[]);

  @override
  Future<Result<PodcastContainerSnapshot?, EchoError>> loadPodcastContainer(
    String containerId,
  ) async =>
      Ok<PodcastContainerSnapshot?, EchoError>(containers[containerId]);
}
