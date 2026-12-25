import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_import_ports.dart';

void main() {
  late FakeRemoteConnectionStore connStore;
  late FakeImportDataPort importPort;
  late FakePodcastLibraryStore podcastStore;
  late DomainEventBus bus;

  setUp(() {
    bus = DomainEventBus();
    connStore = FakeRemoteConnectionStore();
    importPort = FakeImportDataPort(eventBus: bus, connections: connStore);
    podcastStore = FakePodcastLibraryStore(importPort);
  });

  tearDown(() async {
    await bus.dispose();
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
      overrides: <Override>[
        importEventBusProvider.overrideWithValue(bus),
        importDataPortProvider.overrideWithValue(importPort),
        remoteConnectionStoreProvider.overrideWithValue(connStore),
        podcastLibraryStoreProvider.overrideWithValue(podcastStore),
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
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

        final savedConn =
            (await connStore.listConnections(protocol: VfsProtocol.webdav))
                .valueOrNull!
                .single;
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
        final updatedConn =
            (await connStore.getConnection(savedConn.id)).valueOrNull!;
        expect(updatedConn.lastBrowseDir, '/Show');

        await tester.tap(
          find.byKey(const ValueKey<String>('remote_entry_Ep2 Dusk.mp4')),
        );
        await tester.pumpAndSettle();
        expect(importPort.mediaItems, hasLength(1));
        expect(importPort.mediaItems.single.sourceScheme, 'webdav');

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

        expect(importPort.containers, hasLength(1));
        expect(importPort.containers.single.title, 'Show');
      },
    );

    testWidgets(
      'RSS view lists & removes saved sources with all-language warning, validates Stream URL, and appends WebDAV episodes',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.pumpWidget(
          buildHarness(child: const ImportCenterView()),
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
        expect(find.text('Episode 02 Harbor'), findsOneWidget);

        await tester
            .tap(find.byKey(const ValueKey<String>('rss_subscribe_btn')));
        await tester.pumpAndSettle();
        expect(importPort.containers.single.kind, 'podcast');
        final rssConn =
            (await connStore.listConnections(protocol: VfsProtocol.rss))
                .valueOrNull!
                .single;

        await tester.tap(find.byKey(const ValueKey<String>('import_rss_card')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('rss_saved_sources_section')),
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
          (await connStore.listConnections(protocol: VfsProtocol.rss))
              .valueOrNull,
          isEmpty,
        );

        await tester.tap(find.byKey(const ValueKey<String>('rss_back_btn')));
        await tester.pumpAndSettle();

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
        expect(
          importPort.mediaItems.where((m) => m.sourceScheme == 'stream'),
          hasLength(1),
        );

        connStore.seed(
          VfsConnectionConfig(
            id: 'wd_hybrid',
            protocol: VfsProtocol.webdav,
            name: 'Hybrid WebDAV',
            endpointUrl: 'https://dav.example.com/dav',
            lastBrowseDir: '/Show',
            updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
          ),
        );
        importPort.seedContainer(
          id: 'hybrid_ser',
          kind: 'series',
          title: 'Hybrid Show',
        );
        importPort.seedEpisode(
          id: 'hybrid_ep1',
          containerId: 'hybrid_ser',
          mediaType: 'video',
          title: 'Ep1 Dawn',
          sourceScheme: 'webdav',
          sourceUri: 'https://dav.example.com/dav/Show/Ep1%20Dawn.mp4',
          episodeOrder: 1,
          sourceConnId: 'wd_hybrid',
        );

        AppendEpisodesResultVm? appendRes;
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
