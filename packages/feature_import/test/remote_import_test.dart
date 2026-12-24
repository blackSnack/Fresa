import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late EchoDatabase db;
  late DomainEventBus bus;

  setUp(() {
    db = EchoDatabase.inMemory();
    bus = DomainEventBus();
  });

  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  Widget buildHarness({
    required http.Client client,
    required Widget child,
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: [
        importDatabaseProvider.overrideWithValue(db),
        importEventBusProvider.overrideWithValue(bus),
        vfsHttpClientProvider.overrideWithValue(client),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  MockClient buildMockHttpClient() {
    return MockClient((req) async {
      final url = req.url.toString();

      if (req.method == 'PROPFIND' && req.headers['Depth'] == '0') {
        return http.Response(
          '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"><d:response><d:href>/dav/</d:href></d:response></d:multistatus>',
          207,
        );
      }

      if (req.method == 'PROPFIND' && url.endsWith('/dav/')) {
        return http.Response(
          '''<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">
  <d:response><d:href>/dav/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
  <d:response><d:href>/dav/Show/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
</d:multistatus>''',
          207,
        );
      }

      if (req.method == 'PROPFIND' && url.endsWith('/dav/Show/')) {
        return http.Response(
          '''<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">
  <d:response><d:href>/dav/Show/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
  <d:response><d:href>/dav/Show/Ep1%20Dawn.mp4</d:href><d:propstat><d:prop><d:getcontentlength>4096</d:getcontentlength></d:prop></d:propstat></d:response>
  <d:response><d:href>/dav/Show/Ep1%20Dawn.srt</d:href><d:propstat><d:prop><d:getcontentlength>256</d:getcontentlength></d:prop></d:propstat></d:response>
  <d:response><d:href>/dav/Show/Ep2%20Dusk.mp4</d:href><d:propstat><d:prop><d:getcontentlength>5120</d:getcontentlength></d:prop></d:propstat></d:response>
</d:multistatus>''',
          207,
        );
      }

      if (req.method == 'GET' && url.endsWith('/dav/Show/Ep1%20Dawn.srt')) {
        return http.Response.bytes(
          utf8.encode('1\n00:00:01,000 --> 00:00:03,500\nMorning clouds over WebDAV.\n'),
          200,
        );
      }

      if (req.method == 'GET' && url == 'https://pod.example.com/feed.xml') {
        return http.Response.bytes(
          utf8.encode('''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>Stage 2B English Cast</title>
    <item>
      <title>Episode 02 Harbor</title>
      <itunes:duration>04:10</itunes:duration>
      <enclosure url="https://pod.example.com/ep02.mp3" type="audio/mpeg" />
    </item>
    <item>
      <title>Episode 01 Harbor</title>
      <itunes:duration>02:00</itunes:duration>
      <enclosure url="https://pod.example.com/ep01.mp3" type="audio/mpeg" />
    </item>
  </channel>
</rss>'''),
          200,
        );
      }

      if (url == 'https://stream.example.com/live/talk.m3u8') {
        if (req.method == 'HEAD') {
          return http.Response('', 200, headers: <String, String>{
            'content-type': 'application/vnd.apple.mpegurl',
          });
        }
        return http.Response.bytes(
          Uint8List.fromList(utf8.encode('#EXTM3U\n#EXT-X-VERSION:3\n')),
          200,
        );
      }

      return http.Response('Not Found', 404);
    });
  }

  group('Stage 2B Remote Import UI (#22)', () {
    testWidgets(
        'L1 WebDAV CRUD + test connection, L2 breadcrumb + last_browse_dir, single import w/ SRT & folder-as-series',
        timeout: const Timeout(Duration(seconds: 30)), (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          client: buildMockHttpClient(),
          child: const ImportCenterView(),
        ),
      );
      await tester.pumpAndSettle();

      // Open WebDAV connection manager
      await tester.tap(find.byKey(const ValueKey<String>('import_webdav_card')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('webdav_form_name')),
        'Cloud WebDAV',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('webdav_form_url')),
        'https://dav.example.com/dav',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('webdav_form_user')),
        'echo',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('webdav_form_pass')),
        'pass123',
      );
      await tester.tap(find.byKey(const ValueKey<String>('webdav_form_save_btn')));
      await tester.pumpAndSettle();

      final savedConn = await db.select(db.remoteConnections).getSingle();
      expect(savedConn.name, 'Cloud WebDAV');

      // Test connection
      await tester.tap(
        find.byKey(ValueKey<String>('remote_conn_test_${savedConn.id}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('连接成功'), findsOneWidget);

      // Browse directory -> enter /Show -> verify lastBrowseDir persisted
      await tester.tap(
        find.byKey(ValueKey<String>('remote_conn_open_${savedConn.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('remote_entry_Show')));
      await tester.pumpAndSettle();

      expect(find.text('Show'), findsOneWidget);
      final updatedConn = await (db.select(db.remoteConnections)
            ..where((t) => t.id.equals(savedConn.id)))
          .getSingle();
      expect(updatedConn.lastBrowseDir, '/Show');

      // Single import Ep2 Dusk.mp4 directly from remote browser
      await tester.tap(
        find.byKey(const ValueKey<String>('remote_entry_Ep2 Dusk.mp4')),
      );
      await tester.pumpAndSettle();
      final itemsAfterSingle = await db.select(db.mediaItems).get();
      expect(itemsAfterSingle, hasLength(1));
      expect(itemsAfterSingle.single.sourceScheme, 'webdav');

      // Folder-as-series -> navigates to NewSeriesConfirmView -> Ep1 Dawn gets remote SRT auto-bound
      await tester.tap(
        find.byKey(const ValueKey<String>('remote_browser_import_folder_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('已匹配同目录外挂字幕'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('series_confirm_btn')));
      await tester.pumpAndSettle();

      final containers = await db.select(db.mediaContainers).get();
      expect(containers, hasLength(1));
      expect(containers.single.title, 'Show');
      // Ep2 Dusk was already imported standalone so it's deduplicated; Ep1 Dawn added w/ SRT FTS5
      expect(await db.searchSubtitleFts('WebDAV'), hasLength(1));
    });

    testWidgets(
        'RSS podcast subscribe/selective import and Stream URL validation import + AddEpisodesSheet WebDAV append',
        timeout: const Timeout(Duration(seconds: 30)), (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = buildMockHttpClient();
      await tester.pumpWidget(
        buildHarness(
          client: client,
          child: const ImportCenterView(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. RSS subscribe workflow
      await tester.tap(find.byKey(const ValueKey<String>('import_rss_card')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('rss_url_input')),
        'https://pod.example.com/feed.xml',
      );
      await tester.tap(find.byKey(const ValueKey<String>('rss_parse_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Episode 02 Harbor'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('rss_subscribe_btn')));
      await tester.pumpAndSettle();
      final podContainer = await db.select(db.mediaContainers).getSingle();
      expect(podContainer.kind, 'podcast');

      // 2. Direct Stream URL (.m3u8) workflow
      await tester.tap(find.byKey(const ValueKey<String>('import_url_card')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('stream_url_input')),
        'https://stream.example.com/live/talk.m3u8',
      );
      await tester.tap(find.byKey(const ValueKey<String>('stream_validate_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('stream_probe_card')), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('stream_confirm_import_btn')),
      );
      await tester.pumpAndSettle();
      final streamItems = await (db.select(db.mediaItems)
            ..where((t) => t.sourceScheme.equals('stream')))
          .get();
      expect(streamItems, hasLength(1));

      // 3. AddEpisodesSheet WebDAV hybrid append into existing series
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.remoteConnections).insert(
            RemoteConnectionsCompanion.insert(
              id: 'wd_hybrid',
              protocol: 'webdav',
              name: 'Hybrid WebDAV',
              endpointUrl: 'https://dav.example.com/dav',
              lastBrowseDir: const Value('/Show'),
              updatedAt: now,
            ),
          );
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'hybrid_ser',
              kind: 'series',
              title: 'Hybrid Show',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'hybrid_ep1',
              mediaType: 'video',
              title: 'Ep1 Dawn',
              containerId: const Value('hybrid_ser'),
              episodeOrder: const Value(1),
              sourceScheme: 'webdav',
              sourceUri: 'https://dav.example.com/dav/Show/Ep1%20Dawn.mp4',
              sourceConnId: const Value('wd_hybrid'),
              updatedAt: now,
            ),
          );

      AppendEpisodesResult? appendRes;
      await tester.pumpWidget(
        buildHarness(
          client: client,
          child: AddEpisodesSheet(
            containerId: 'hybrid_ser',
            onCompleted: (r) => appendRes = r,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('add_episodes_webdav_btn')),
      );
      await tester.pumpAndSettle();

      // Already resumed at /Show due to lastBrowseDir
      await tester.tap(
        find.byKey(const ValueKey<String>('remote_entry_Ep1 Dawn.mp4')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('remote_entry_Ep2 Dusk.mp4')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('remote_browser_confirm_pick_btn')),
      );
      await tester.pumpAndSettle();

      expect(appendRes, isNotNull);
      expect(appendRes!.addedCount, 1);
      expect(appendRes!.skippedDuplicateCount, 1);
    });
  });
}
