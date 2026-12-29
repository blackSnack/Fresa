import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'support/echo_app_test_bootstrap.dart';
import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late SqliteStorageBundle storageBundle;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_stage2b_e2e_');
    db = EchoDatabase.inMemory();
    storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
  });

  tearDown(() async {
    await storageBundle.closeAll();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget pumpApp({
    required FakeMediaEngine engine,
    required http.Client client,
  }) {
    return ProviderScope(
      overrides: buildEchoAppTestOverrides(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        database: db,
        storageBundle: storageBundle,
        storageRoot: tempDir,
        initialActiveLibraryId: StudyLibraryId.en,
        assetStringLoader: (path) async => File(path).readAsStringSync(),
        mediaEngine: engine,
        vfsHttpClient: client,
        outboundDnsLookup: (_) async =>
            <InternetAddress>[InternetAddress('93.184.216.34')],
        animateDictationBreathing: false,
      ),
      child: const EchoApp(),
    );
  }

  group('Stage 2B E2E (#21, #22)', () {
    testWidgets(
      'WebDAV import auto-binds remote SRT and passes decrypted Basic Auth headers to player',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final engine = FakeMediaEngine();
        final client = MockClient((req) async {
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
</d:multistatus>''',
              207,
            );
          }
          if (req.method == 'GET' && url.endsWith('/dav/Show/Ep1%20Dawn.srt')) {
            return http.Response.bytes(
              utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nMorning clouds over WebDAV.\n'),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        await tester.pumpWidget(pumpApp(engine: engine, client: client));
        await tester.pumpAndSettle();

        // Switch to Tab 4 (导入)
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('导入'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('import_webdav_card')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_name')),
          'Nas WebDAV',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_url')),
          'https://dav.example.com/dav',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_user')),
          'u_test',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_pass')),
          's3cr3t',
        );
        await tester.tap(find.byKey(const ValueKey<String>('webdav_form_save_btn')));
        await tester.pumpAndSettle();

        final conn = await db.select(db.remoteConnections).getSingle();
        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_open_${conn.id}')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('remote_entry_Show')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('remote_entry_Ep1 Dawn.mp4')),
        );
        await tester.pumpAndSettle();

        // Switch to Tab 1 (资料库) -> open Ep1 Dawn -> launch IntensivePlayerView
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('资料库'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ep1 Dawn'), findsOneWidget);
        await tester.tap(find.text('Ep1 Dawn'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Morning clouds over WebDAV.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await tester.pumpAndSettle();

        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(
          engine.lastHttpHeaders?['Authorization'],
          const VfsCredentials(username: 'u_test', password: 's3cr3t')
              .toBasicAuthHeader(),
        );
      },
    );

    testWidgets(
      'RSS podcast subscribes & refreshes in SeriesDetailView while .m3u8 stream imports to Library',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var publishEp3 = false;
        final engine = FakeMediaEngine();
        final client = MockClient((req) async {
          final url = req.url.toString();
          if (url == 'https://pod.example.com/feed.xml') {
            final ep3Xml = publishEp3
                ? '''
    <item>
      <title>Episode 03 Harbor Night</title>
      <itunes:duration>03:15</itunes:duration>
      <enclosure url="https://pod.example.com/ep03.mp3" type="audio/mpeg" />
    </item>'''
                : '';
            return http.Response.bytes(
              utf8.encode('''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>Echo Daily Cast</title>
    $ep3Xml
    <item>
      <title>Episode 02 Noon</title>
      <itunes:duration>02:00</itunes:duration>
      <enclosure url="https://pod.example.com/ep02.mp3" type="audio/mpeg" />
    </item>
    <item>
      <title>Episode 01 Morning</title>
      <itunes:duration>01:30</itunes:duration>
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
              utf8.encode('#EXTM3U\n#EXT-X-VERSION:3\n'),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        await tester.pumpWidget(pumpApp(engine: engine, client: client));
        await tester.pumpAndSettle();

        // Tab 4 (导入) -> subscribe RSS feed
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('导入'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('import_rss_card')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('rss_url_input')),
          'https://pod.example.com/feed.xml',
        );
        await tester.tap(find.byKey(const ValueKey<String>('rss_parse_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('rss_subscribe_btn')));
        await tester.pumpAndSettle();

        // Import direct .m3u8 stream link
        await tester.tap(find.byKey(const ValueKey<String>('import_url_card')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('stream_url_input')),
          'https://stream.example.com/live/talk.m3u8',
        );
        await tester.tap(find.byKey(const ValueKey<String>('stream_validate_btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('stream_confirm_import_btn')),
        );
        await tester.pumpAndSettle();

        // Switch to Tab 1 (资料库) -> verify stream item + podcast container -> refresh podcast
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('资料库'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('talk'), findsOneWidget);
        expect(find.text('Echo Daily Cast'), findsOneWidget);

        await tester.tap(find.text('Echo Daily Cast'));
        await tester.pumpAndSettle();
        expect(find.text('分集 (2)'), findsOneWidget);

        publishEp3 = true;
        await tester.tap(
          find.byKey(const ValueKey<String>('series_refresh_podcast_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('已更新新增 1 集'), findsOneWidget);
        expect(find.text('分集 (3)'), findsOneWidget);
      },
    );
  });
}
