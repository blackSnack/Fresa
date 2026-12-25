import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_import_ports.dart';

void main() {
  late FakeRemoteConnectionStore connStore;
  late FakeImportDataPort importPort;
  late DomainEventBus bus;

  setUp(() {
    bus = DomainEventBus();
    connStore = FakeRemoteConnectionStore();
    importPort = FakeImportDataPort(eventBus: bus, connections: connStore);
  });

  tearDown(() async {
    await bus.dispose();
  });

  Widget buildHarness({
    required SmbTransport transport,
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
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
        smbTransportProvider.overrideWithValue(transport),
        vfsAdapterFactoryProvider.overrideWithValue(
          (config, creds) => _FakeSmbVfsAdapter(
            config: config,
            credentials: creds,
            transport: transport,
          ),
        ),
        streamUrlValidatorProvider.overrideWithValue(const _UnusedValidator()),
        rssFeedClientProvider.overrideWithValue(const _UnusedRssClient()),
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

  group('SMB Unified UI & Bookmark Persistence', () {
    testWidgets(
      'L1 SMB CRUD + anonymous toggle + connection test + static all-language delete warning, L2 single import & folder-as-series',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        final transport = _FakeSmbTransport(
          expectedCredentials: const VfsCredentials(
            username: 'echo_smb',
            password: 'smb_fake_password',
          ),
          directories: <String, List<VfsEntry>>{
            '/': const <VfsEntry>[
              VfsEntry(path: '/Drama', name: 'Drama', isDirectory: true),
            ],
            '/Drama': const <VfsEntry>[
              VfsEntry(
                path: '/Drama/Ep1.mp4',
                name: 'Ep1.mp4',
                isDirectory: false,
                sizeBytes: 2048,
              ),
              VfsEntry(
                path: '/Drama/Ep1.srt',
                name: 'Ep1.srt',
                isDirectory: false,
                sizeBytes: 256,
              ),
              VfsEntry(
                path: '/Drama/Ep10.mp4',
                name: 'Ep10.mp4',
                isDirectory: false,
                sizeBytes: 4096,
              ),
            ],
          },
          files: <String, Uint8List>{
            '/Drama/Ep1.srt': Uint8List.fromList(
              utf8.encode(
                '1\n00:00:00,500 --> 00:00:03,000\nLantern glow over SMB share.\n',
              ),
            ),
          },
        );

        await tester.pumpWidget(
          buildHarness(
            transport: transport,
            child: const ImportCenterView(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('import_smb_card')));
        await tester.pumpAndSettle();
        expect(find.text('SMB 连接管理'), findsOneWidget);

        await tester
            .tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('remote_form_anonymous_switch')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_name')),
          'Home Share',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_url')),
          'smb://192.168.1.50/media',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_user')),
          'echo_smb',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_pass')),
          'smb_fake_password',
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('webdav_form_save_btn')));
        await tester.pumpAndSettle();

        final savedConn =
            (await connStore.listConnections(protocol: VfsProtocol.smb))
                .valueOrNull!
                .single;
        expect(savedConn.protocol, VfsProtocol.smb);
        expect(savedConn.endpointUrl, 'smb://192.168.1.50/media');

        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_test_${savedConn.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('连接成功'), findsOneWidget);

        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_delete_${savedConn.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('所有学习语库'), findsOneWidget);
        expect(find.textContaining('来源不可用'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_open_${savedConn.id}')),
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('remote_entry_Drama')));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('remote_entry_Ep10.mp4')));
        await tester.pumpAndSettle();
        expect(importPort.mediaItems, hasLength(1));
        expect(importPort.mediaItems.single.sourceScheme, 'smb');
        expect(importPort.mediaItems.single.sourceConnId, savedConn.id);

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
        expect(importPort.containers.single.title, 'Drama');
      },
    );

    testWidgets(
      'AddEpisodesSheet appends deduplicated SMB episodes & persists bookmark refresh',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        const transport = _FakeSmbTransport(
          directories: <String, List<VfsEntry>>{
            '/': <VfsEntry>[
              VfsEntry(
                path: '/Ep2.mp4',
                name: 'Ep2.mp4',
                isDirectory: false,
                sizeBytes: 1024,
              ),
            ],
          },
        );

        final connRes = await connStore.saveConnection(
          protocol: VfsProtocol.smb,
          name: 'Guest SMB',
          endpointUrl: 'smb://192.168.1.99/shows',
          clearCredentials: true,
        );
        expect(connRes.isOk, isTrue);

        final localCreate = await importPort.createVirtualSeries(
          title: 'Hybrid Show',
          episodes: const <SeriesEpisodeDraft>[
            SeriesEpisodeDraft(
              filePath: '/local/Ep1.mp4',
              title: 'Ep1',
              mediaType: 'video',
            ),
          ],
        );
        final containerId = localCreate.valueOrNull!;

        await tester.pumpWidget(
          buildHarness(
            transport: transport,
            child: AddEpisodesSheet(containerId: containerId),
          ),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('add_episodes_smb_btn')));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('remote_entry_Ep2.mp4')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('remote_browser_confirm_pick_btn')),
        );
        await tester.pumpAndSettle();

        final allEps = importPort.mediaItems
            .where((m) => m.containerId == containerId)
            .toList()
          ..sort((a, b) => a.episodeOrder.compareTo(b.episodeOrder));
        expect(
          allEps.map((e) => e.sourceScheme).toList(),
          <String>['local', 'smb'],
        );

        final localEp = allEps.first;
        final refreshRes = await importPort.updateResolvedBookmark(
          mediaId: localEp.id,
          refreshedBookmark: 'local-bookmark://REFRESHED_TOKEN',
        );
        expect(refreshRes.isOk, isTrue);
        expect(localEp.sourceUri, 'local-bookmark://REFRESHED_TOKEN');
      },
    );
  });
}

final class _FakeSmbTransport implements SmbTransport {
  const _FakeSmbTransport({
    this.directories = const <String, List<VfsEntry>>{},
    this.files = const <String, Uint8List>{},
    this.expectedCredentials,
  });

  final Map<String, List<VfsEntry>> directories;
  final Map<String, Uint8List> files;
  final VfsCredentials? expectedCredentials;

  bool _authOk(VfsCredentials? c) {
    final exp = expectedCredentials;
    if (exp == null) return true;
    return c != null && c.username == exp.username && c.password == exp.password;
  }

  @override
  Future<Result<void, EchoError>> probe(
    SmbEndpoint endpoint, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async =>
      _authOk(credentials)
          ? const Ok<void, EchoError>(null)
          : const Err<void, EchoError>(
              EchoError(code: EchoErrorCode.authFailed, message: 'SMB 认证失败'),
            );

  @override
  Future<Result<List<VfsEntry>, EchoError>> list(
    SmbEndpoint endpoint,
    String dirPath, {
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    if (!_authOk(credentials)) {
      return const Err<List<VfsEntry>, EchoError>(
        EchoError(code: EchoErrorCode.authFailed, message: 'SMB 认证失败'),
      );
    }
    final list = directories[normalizeRemotePath(dirPath)];
    if (list == null) {
      return const Err<List<VfsEntry>, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'SMB 目录不存在'),
      );
    }
    return Ok<List<VfsEntry>, EchoError>(
      list
          .map(
            (e) => VfsEntry(
              path: e.path,
              name: e.name,
              isDirectory: e.isDirectory,
              sizeBytes: e.sizeBytes,
              downloadUri: Uri.parse(endpoint.toSmbUri(e.path)),
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    SmbEndpoint endpoint,
    String remotePath, {
    required int offset,
    required int length,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    final bytes = files[normalizeRemotePath(remotePath)];
    if (bytes == null) {
      return const Err<VfsByteSlice, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
      );
    }
    final end =
        (offset + length) > bytes.length ? bytes.length : offset + length;
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(
        offset: offset,
        bytes: bytes.sublist(offset, end),
        totalSize: bytes.length,
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFile(
    SmbEndpoint endpoint,
    String remotePath, {
    required int maxBytes,
    VfsCredentials? credentials,
    CancelToken? cancelToken,
  }) async {
    final bytes = files[normalizeRemotePath(remotePath)];
    if (bytes == null) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'SMB 文件不存在'),
      );
    }
    return Ok<Uint8List, EchoError>(bytes);
  }
}

final class _FakeSmbVfsAdapter implements VfsAdapter {
  const _FakeSmbVfsAdapter({
    required this.config,
    required this.transport,
    this.credentials,
  });

  final VfsConnectionConfig config;
  final VfsCredentials? credentials;
  final SmbTransport transport;

  @override
  VfsProtocol get protocol => VfsProtocol.smb;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async =>
      transport.probe(
        validateSmbUrl(config.endpointUrl).valueOrNull!,
        credentials: credentials,
        cancelToken: cancelToken,
      );

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async =>
      transport.list(
        validateSmbUrl(config.endpointUrl).valueOrNull!,
        dirPath,
        credentials: credentials,
        cancelToken: cancelToken,
      );

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async =>
      transport.readRange(
        validateSmbUrl(config.endpointUrl).valueOrNull!,
        remotePath,
        offset: offset,
        length: length,
        credentials: credentials,
        cancelToken: cancelToken,
      );

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      transport.readFile(
        validateSmbUrl(config.endpointUrl).valueOrNull!,
        remotePath,
        maxBytes: maxBytes,
        credentials: credentials,
        cancelToken: cancelToken,
      );
}

final class _UnusedValidator implements StreamUrlValidator {
  const _UnusedValidator();

  @override
  Future<Result<StreamProbeResult, EchoError>> validate(
    String rawUrl, {
    CancelToken? cancelToken,
  }) async =>
      const Err<StreamProbeResult, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'unused'),
      );
}

final class _UnusedRssClient implements RssFeedClient {
  const _UnusedRssClient();

  @override
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  }) async =>
      const Err<ParsedPodcastFeed, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'unused'),
      );
}
