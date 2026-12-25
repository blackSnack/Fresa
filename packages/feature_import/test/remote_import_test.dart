import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
        vfsAdapterFactoryProvider.overrideWithValue(
          (config, creds) => _FakeWebDavAdapter(config: config),
        ),
        streamUrlValidatorProvider.overrideWithValue(
          const _FakeStreamUrlValidator(),
        ),
        rssFeedClientProvider.overrideWithValue(const _FakeRssFeedClient()),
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

  group('Remote Import UI', () {
    testWidgets(
      'L1 WebDAV CRUD + test connection, L2 breadcrumb + last_browse_dir, single import w/ SRT & folder-as-series',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(child: const ImportCenterView()),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('import_webdav_card')));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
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
          'fake_pass123',
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('webdav_form_save_btn')));
        await tester.pumpAndSettle();

        final savedConn = await db.select(db.remoteConnections).getSingle();
        expect(savedConn.name, 'Cloud WebDAV');

        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_test_${savedConn.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('连接成功'), findsOneWidget);

        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_open_${savedConn.id}')),
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('remote_entry_Show')));
        await tester.pumpAndSettle();

        expect(find.text('Show'), findsOneWidget);
        final updatedConn = await (db.select(db.remoteConnections)
              ..where((t) => t.id.equals(savedConn.id)))
            .getSingle();
        expect(updatedConn.lastBrowseDir, '/Show');

        await tester.tap(
          find.byKey(const ValueKey<String>('remote_entry_Ep2 Dusk.mp4')),
        );
        await tester.pumpAndSettle();
        final itemsAfterSingle = await db.select(db.mediaItems).get();
        expect(itemsAfterSingle, hasLength(1));
        expect(itemsAfterSingle.single.sourceScheme, 'webdav');

        await tester.tap(
          find.byKey(const ValueKey<String>('remote_browser_import_folder_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('音轨：默认音轨 · 外挂字幕语种未匹配，稍后可确认或添加'),
          findsOneWidget,
        );
        expect(find.text('音轨：默认音轨 · 主字幕未匹配（稍后可添加）'), findsOneWidget);
        await tester
            .tap(find.byKey(const ValueKey<String>('series_confirm_btn')));
        await tester.pumpAndSettle();

        final containers = await db.select(db.mediaContainers).get();
        expect(containers, hasLength(1));
        expect(containers.single.title, 'Show');
        expect(await db.searchSubtitleFts('WebDAV'), hasLength(1));
      },
    );

    testWidgets(
      'RSS view lists & removes saved sources with all-language warning, separates subscribe vs standalone episode import, and validates Stream URL',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(child: const ImportCenterView()),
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

        await tester
            .tap(find.byKey(const ValueKey<String>('rss_subscribe_btn')));
        await tester.pumpAndSettle();
        final podContainer = await db.select(db.mediaContainers).getSingle();
        expect(podContainer.kind, 'podcast');
        final rssConn = await (db.select(db.remoteConnections)
              ..where((t) => t.protocol.equals('rss')))
            .getSingle();

        // Re-open RSS (onSubscribed already returned to Import Center) -> saved source listed & removable.
        await tester.tap(find.byKey(const ValueKey<String>('import_rss_card')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('rss_saved_sources_section')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('rss_saved_source_${rssConn.id}')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(ValueKey<String>('rss_saved_remove_${rssConn.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('所有学习语库'), findsOneWidget);
        expect(find.textContaining('来源不可用'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('rss_confirm_remove_source_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          await (db.select(db.remoteConnections)
                ..where((t) => t.protocol.equals('rss')))
              .get(),
          isEmpty,
        );

        // Return to Import Center and test direct Stream URL (.m3u8) workflow.
        await tester.tap(find.byKey(const ValueKey<String>('rss_back_btn')));
        await tester.pumpAndSettle();

        // 2. Direct Stream URL (.m3u8) workflow
        await tester.tap(find.byKey(const ValueKey<String>('import_url_card')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('stream_url_input')),
          'https://stream.example.com/live/talk.m3u8',
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('stream_validate_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('stream_probe_card')),
          findsOneWidget,
        );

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
      },
    );
  });
}

final class _FakeWebDavAdapter implements VfsAdapter {
  const _FakeWebDavAdapter({required this.config});

  final VfsConnectionConfig config;

  @override
  VfsProtocol get protocol => VfsProtocol.webdav;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async {
    final norm = normalizeRemotePath(dirPath);
    if (norm == '/') {
      return const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[
        VfsEntry(path: '/Show', name: 'Show', isDirectory: true),
      ]);
    }
    if (norm == '/Show') {
      return Ok<List<VfsEntry>, EchoError>(<VfsEntry>[
        VfsEntry(
          path: '/Show/Ep1 Dawn.mp4',
          name: 'Ep1 Dawn.mp4',
          isDirectory: false,
          sizeBytes: 4096,
          downloadUri: Uri.parse('https://dav.example.com/dav/Show/Ep1%20Dawn.mp4'),
        ),
        VfsEntry(
          path: '/Show/Ep1 Dawn.srt',
          name: 'Ep1 Dawn.srt',
          isDirectory: false,
          sizeBytes: 256,
          downloadUri: Uri.parse('https://dav.example.com/dav/Show/Ep1%20Dawn.srt'),
        ),
        VfsEntry(
          path: '/Show/Ep2 Dusk.mp4',
          name: 'Ep2 Dusk.mp4',
          isDirectory: false,
          sizeBytes: 5120,
          downloadUri: Uri.parse('https://dav.example.com/dav/Show/Ep2%20Dusk.mp4'),
        ),
      ]);
    }
    return const Err<List<VfsEntry>, EchoError>(
      EchoError(code: EchoErrorCode.notFound, message: '目录不存在'),
    );
  }

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async =>
      Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: 0),
      );

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async {
    if (remotePath == '/Show/Ep1 Dawn.srt') {
      return Ok<Uint8List, EchoError>(
        Uint8List.fromList(
          utf8.encode(
            '1\n00:00:01,000 --> 00:00:03,500\nMorning clouds over WebDAV.\n',
          ),
        ),
      );
    }
    return const Err<Uint8List, EchoError>(
      EchoError(code: EchoErrorCode.notFound, message: 'not found'),
    );
  }
}

final class _FakeStreamUrlValidator implements StreamUrlValidator {
  const _FakeStreamUrlValidator();

  @override
  Future<Result<StreamProbeResult, EchoError>> validate(
    String rawUrl, {
    CancelToken? cancelToken,
  }) async =>
      Ok<StreamProbeResult, EchoError>(
        StreamProbeResult(
          canonicalUri: Uri.parse(rawUrl),
          title: 'talk',
          mediaType: 'video',
          isHls: true,
          supportsRange: false,
        ),
      );
}

final class _FakeRssFeedClient implements RssFeedClient {
  const _FakeRssFeedClient();

  @override
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  }) async =>
      Ok<ParsedPodcastFeed, EchoError>(
        ParsedPodcastFeed(
          feedUrl: feedUrl,
          title: 'Stage 2B English Cast',
          episodes: const <ParsedPodcastEpisode>[
            ParsedPodcastEpisode(
              title: 'Episode 02 Harbor',
              enclosureUrl: 'https://pod.example.com/ep02.mp3',
              mediaType: 'audio',
              durationMs: 250000,
            ),
            ParsedPodcastEpisode(
              title: 'Episode 01 Harbor',
              enclosureUrl: 'https://pod.example.com/ep01.mp3',
              mediaType: 'audio',
              durationMs: 120000,
            ),
          ],
        ),
      );
}
