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
      overrides: [
        importDatabaseProvider.overrideWithValue(db),
        importEventBusProvider.overrideWithValue(bus),
        smbTransportProvider.overrideWithValue(transport),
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

  group('Stage 2D SMB Unified UI & Bookmark Persistence (#25)', () {
    testWidgets(
      'L1 SMB CRUD + anonymous toggle + connection test, L2 browser single import with SRT & folder-as-series',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final transport = InMemorySmbTransport(
          expectedCredentials: const VfsCredentials(
            username: 'echo_smb',
            password: 'smb_secret_password',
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
              utf8.encode('1\n00:00:00,500 --> 00:00:03,000\nLantern glow over SMB share.\n'),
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

        // Tap SMB card (strictly labeled 'SMB', never NAS)
        await tester.tap(find.byKey(const ValueKey<String>('import_smb_card')));
        await tester.pumpAndSettle();
        expect(find.text('SMB 连接管理'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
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
          'smb_secret_password',
        );
        await tester.tap(find.byKey(const ValueKey<String>('webdav_form_save_btn')));
        await tester.pumpAndSettle();

        final savedConn = await db.select(db.remoteConnections).getSingle();
        expect(savedConn.protocol, 'smb');
        expect(savedConn.endpointUrl, 'smb://192.168.1.50/media');

        // Test connection
        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_test_${savedConn.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('连接成功'), findsOneWidget);

        // Browse directory -> enter /Drama
        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_open_${savedConn.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('remote_entry_Drama')));
        await tester.pumpAndSettle();

        // Single import Ep10.mp4 -> stored as smb scheme
        await tester.tap(find.byKey(const ValueKey<String>('remote_entry_Ep10.mp4')));
        await tester.pumpAndSettle();
        final singles = await db.select(db.mediaItems).get();
        expect(singles, hasLength(1));
        expect(singles.single.sourceScheme, 'smb');
        expect(singles.single.sourceConnId, savedConn.id);

        // Folder-as-series imports Ep1.mp4 with sidecar Ep1.srt (Ep10 deduplicated)
        await tester.tap(
          find.byKey(const ValueKey<String>('remote_browser_import_folder_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('已匹配同目录外挂字幕'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey<String>('series_confirm_btn')));
        await tester.pumpAndSettle();

        final containers = await db.select(db.mediaContainers).get();
        expect(containers, hasLength(1));
        expect(containers.single.title, 'Drama');
        expect(await db.searchSubtitleFts('SMB'), hasLength(1));
      },
    );

    testWidgets(
      'AddEpisodesSheet appends deduplicated SMB episodes into existing virtual series & persists bookmark refresh',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final transport = InMemorySmbTransport(
          directories: <String, List<VfsEntry>>{
            '/': const <VfsEntry>[
              VfsEntry(path: '/Ep2.mp4', name: 'Ep2.mp4', isDirectory: false, sizeBytes: 1024),
            ],
          },
        );

        final connRepo = RemoteConnectionRepository(db: db);
        final connRes = await connRepo.saveConnection(
          protocol: VfsProtocol.smb,
          name: 'Guest SMB',
          endpointUrl: 'smb://192.168.1.99/shows',
          clearCredentials: true,
        );
        expect(connRes.isOk, isTrue);

        final importRepo = ImportRepository(db: db, eventBus: bus);
        final localCreate = await importRepo.createVirtualSeries(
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

        await tester.tap(find.byKey(const ValueKey<String>('add_episodes_smb_btn')));
        await tester.pumpAndSettle();

        // Select Ep2.mp4 in RemoteBrowserView pick mode and confirm
        await tester.tap(find.byKey(const ValueKey<String>('remote_entry_Ep2.mp4')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('remote_browser_confirm_pick_btn')),
        );
        await tester.pumpAndSettle();

        final allEps = await (db.select(db.mediaItems)
              ..where((t) => t.containerId.equals(containerId))
              ..orderBy([(t) => OrderingTerm.asc(t.episodeOrder)]))
            .get();
        expect(allEps.map((e) => e.sourceScheme).toList(), <String>['local', 'smb']);

        // Verify silent bookmark refresh persistence
        final localEp = allEps.first;
        final refreshRes = await importRepo.updateResolvedBookmark(
          mediaId: localEp.id,
          refreshedBookmark: 'local-bookmark://REFRESHED_TOKEN',
        );
        expect(refreshRes.isOk, isTrue);
        final reloaded = await (db.select(db.mediaItems)
              ..where((t) => t.id.equals(localEp.id)))
            .getSingle();
        expect(reloaded.sourceUri, 'local-bookmark://REFRESHED_TOKEN');
      },
    );
  });
}
