import 'dart:convert';
import 'dart:math';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  const rssXmlV1 = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>Echo Daily English</title>
    <description>Slow English listening daily.</description>
    <itunes:image href="https://pod.example.com/cover.jpg" />
    <item>
      <title>Ep 2 - Morning Coffee</title>
      <guid>ep-002</guid>
      <pubDate>Tue, 10 Dec 2026 08:00:00 GMT</pubDate>
      <itunes:duration>03:20</itunes:duration>
      <enclosure url="/audio/ep2.mp3" type="audio/mpeg" length="123456" />
    </item>
    <item>
      <title>Ep 1 - Train Station</title>
      <guid>ep-001</guid>
      <pubDate>Mon, 09 Dec 2026 08:00:00 GMT</pubDate>
      <itunes:duration>01:02:05</itunes:duration>
      <enclosure url="https://pod.example.com/audio/ep1.m4a" type="audio/mp4" length="234567" />
    </item>
  </channel>
</rss>''';

  const rssXmlV2 = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>Echo Daily English</title>
    <item>
      <title>Ep 3 - Bookshop Rain</title>
      <guid>ep-003</guid>
      <pubDate>Wed, 11 Dec 2026 08:00:00 GMT</pubDate>
      <itunes:duration>185</itunes:duration>
      <enclosure url="https://pod.example.com/audio/ep3.mp3" type="audio/mpeg" />
    </item>
    <item>
      <title>Ep 2 - Morning Coffee</title>
      <enclosure url="/audio/ep2.mp3" type="audio/mpeg" />
    </item>
    <item>
      <title>Ep 1 - Train Station</title>
      <enclosure url="https://pod.example.com/audio/ep1.m4a" type="audio/mp4" />
    </item>
  </channel>
</rss>''';

  const atomXml = '''<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Atom Language Cast</title>
  <entry>
    <id>tag:atom:1</id>
    <title>Lesson One</title>
    <updated>2026-12-01T10:00:00Z</updated>
    <link rel="enclosure" type="audio/mpeg" href="https://atom.example.com/1.mp3" />
  </entry>
</feed>''';

  group('RssFeedParser (#22)', () {
    test('parses RSS 2.0 with relative enclosures and HH:MM:SS / MM:SS / seconds durations plus Atom 1.0 feeds', () {
      final rssRes = RssFeedParser.parse(
        rssXmlV1,
        baseUri: Uri.parse('https://pod.example.com/feed.xml'),
      );
      expect(rssRes.isOk, isTrue);
      final feed = rssRes.valueOrNull!;
      expect(feed.title, 'Echo Daily English');
      expect(feed.artworkUrl, 'https://pod.example.com/cover.jpg');
      expect(feed.episodes, hasLength(2));
      expect(feed.episodes[0].enclosureUrl, 'https://pod.example.com/audio/ep2.mp3');
      expect(feed.episodes[0].durationMs, 200000); // 03:20
      expect(feed.episodes[1].durationMs, 3725000); // 01:02:05

      final atomRes = RssFeedParser.parse(
        atomXml,
        baseUri: Uri.parse('https://atom.example.com/atom.xml'),
      );
      expect(atomRes.isOk, isTrue);
      expect(atomRes.valueOrNull!.title, 'Atom Language Cast');
      expect(atomRes.valueOrNull!.episodes.single.enclosureUrl, 'https://atom.example.com/1.mp3');
    });
  });

  group('RssPodcastService (#22)', () {
    late EchoDatabase db;
    late RemoteConnectionRepository connRepo;
    late DomainEventBus bus;

    setUp(() {
      db = EchoDatabase.inMemory();
      connRepo = RemoteConnectionRepository(
        db: db,
        cipher: ChaCha20HmacCredentialCipher(random: Random(21)),
        random: Random(22),
      );
      bus = DomainEventBus();
    });

    tearDown(() async {
      await bus.dispose();
      await db.close();
    });

    test('subscribes podcast container, imports standalone selected episode, and incrementally refreshes without duplicating', () async {
      var serveUpdated = false;
      final client = MockClient((req) async {
        final body = serveUpdated ? rssXmlV2 : rssXmlV1;
        return http.Response.bytes(utf8.encode(body), 200);
      });

      final service = RssPodcastService(
        db: db,
        connections: connRepo,
        httpClient: client,
        eventBus: bus,
      );

      final fetchRes = await service.fetchFeed('https://pod.example.com/feed.xml');
      expect(fetchRes.isOk, isTrue);
      final feed = fetchRes.valueOrNull!;

      // 1. Subscribe podcast -> creates connection, podcast container, and 2 episodes
      final subRes = await service.subscribePodcast(feed);
      expect(subRes.isOk, isTrue);
      final containerId = subRes.valueOrNull!;

      final container = await (db.select(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .getSingle();
      expect(container.kind, 'podcast');
      expect(container.rssConnId, isNotNull);

      final initialItems = await (db.select(db.mediaItems)
            ..where((t) => t.containerId.equals(containerId)))
          .get();
      expect(initialItems, hasLength(2));
      expect(initialItems.every((e) => e.sourceScheme == 'rss'), isTrue);

      // 2. Refresh when server has no new episodes -> addedCount == 0
      final noopRefresh = await service.refreshPodcastContainer(containerId);
      expect(noopRefresh.isOk, isTrue);
      expect(noopRefresh.valueOrNull!.addedCount, 0);
      expect(noopRefresh.valueOrNull!.skippedDuplicateCount, 2);

      // 3. Server publishes Ep 3 -> incremental refresh adds ONLY Ep 3 (185s duration)
      serveUpdated = true;
      final updateRefresh = await service.refreshPodcastContainer(containerId);
      expect(updateRefresh.isOk, isTrue);
      expect(updateRefresh.valueOrNull!.addedCount, 1);
      expect(updateRefresh.valueOrNull!.skippedDuplicateCount, 2);

      final afterRefresh = await (db.select(db.mediaItems)
            ..where((t) => t.containerId.equals(containerId)))
          .get();
      expect(afterRefresh, hasLength(3));
      expect(
        afterRefresh.any((e) => e.title == 'Ep 3 - Bookshop Rain' && e.durationMs == 185000),
        isTrue,
      );

      // 4. Selective import from another Atom feed into standalone Library
      final atomFeed = RssFeedParser.parse(
        atomXml,
        baseUri: Uri.parse('https://atom.example.com/atom.xml'),
      ).valueOrNull!;
      final singleRes = await service.importSelectedEpisodes(
        atomFeed,
        selectedEnclosureUrls: <String>{'https://atom.example.com/1.mp3'},
      );
      expect(singleRes.isOk, isTrue);
      expect(singleRes.valueOrNull, hasLength(1));
    });
  });
}
