import 'dart:io';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('Live RSS podcast & direct stream URL E2E (#17)', () {
    test('subscribes live RSS feed, deduplicates refresh, and validates stream URLs',
        () async {
      final sampleBytes = Uint8List.fromList(List<int>.generate(1024, (i) => i % 251));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';

      var feedEpisodeCount = 1;
      server.listen((HttpRequest req) async {
        if (req.uri.path == '/feed.xml') {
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

        if (req.uri.path.startsWith('/media/ep') && req.uri.path.endsWith('.mp4')) {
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

      final db = EchoDatabase.inMemory();
      addTearDown(db.close);
      final connections = RemoteConnectionRepository(db: db);
      final rss = RssPodcastService(db: db, connections: connections);
      final feedRes = await rss.fetchFeed('$base/feed.xml');
      expect(feedRes.isOk, isTrue);
      final feed = feedRes.valueOrNull!;
      expect(feed.episodes, hasLength(1));

      final subRes = await rss.subscribePodcast(feed);
      expect(subRes.isOk, isTrue);
      final containerId = subRes.valueOrNull!;

      // Refresh with no new episode -> 0 added, 1 skipped.
      final refresh1 = await rss.refreshPodcastContainer(containerId);
      expect(refresh1.isOk, isTrue);
      expect(refresh1.valueOrNull!.addedCount, 0);
      expect(refresh1.valueOrNull!.skippedDuplicateCount, 1);

      // Add a second episode -> 1 added, 1 skipped.
      feedEpisodeCount = 2;
      final refresh2 = await rss.refreshPodcastContainer(containerId);
      expect(refresh2.isOk, isTrue);
      expect(refresh2.valueOrNull!.addedCount, 1);
      expect(refresh2.valueOrNull!.skippedDuplicateCount, 1);
      expect(refresh2.valueOrNull!.totalEpisodeCount, 2);

      // Direct stream validator probes valid MP4 with Range support & rejects 404.
      final validator = StreamUrlValidator();
      final validRes = await validator.validate('$base/media/ep1.mp4');
      expect(validRes.isOk, isTrue);
      expect(validRes.valueOrNull!.supportsRange, isTrue);
      expect(validRes.valueOrNull!.mediaType, 'video');

      final missingRes = await validator.validate('$base/missing.mp4');
      expect(missingRes.isErr, isTrue);
      expect(missingRes.errorOrNull!.code, EchoErrorCode.notFound);
    });
  });
}
