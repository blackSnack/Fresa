import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late EchoDatabase db;
  late DomainEventBus bus;
  late InMemorySubtitlePayloadStore payloadStore;

  const enSrt = '''
1
00:00:01,000 --> 00:00:05,500
Hello, Mr. Snail! Look at this adorable creature.

2
00:00:06,000 --> 00:00:11,500
To take on board our new dark matter cartographer.
''';
  const zhSrt = '''
1
00:00:01,000 --> 00:00:05,500
你好，蜗牛先生！快看这只可爱的小生物。

2
00:00:06,000 --> 00:00:11,500
欢迎我们新来的暗物质制图师登船。
''';

  setUp(() {
    db = EchoDatabase.inMemory();
    bus = DomainEventBus();
    payloadStore = InMemorySubtitlePayloadStore();
  });

  tearDown(() async {
    await bus.dispose();
    await db.close();
  });

  Widget buildHarness({
    required Widget child,
    SourceExistsCheck? existsCheck,
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: [
        libraryDatabaseProvider.overrideWithValue(db),
        libraryEventBusProvider.overrideWithValue(bus),
        subtitlePayloadStoreProvider.overrideWithValue(payloadStore),
        sourceExistsCheckProvider.overrideWithValue(existsCheck),
        assetStringLoaderProvider.overrideWithValue((path) async {
          if (path.endsWith('_en.srt')) return enSrt;
          if (path.endsWith('_zh.srt')) return zhSrt;
          return '';
        }),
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

  group('LibraryHomeView & MediaDetailView widget flows', () {
    testWidgets('seeds demo video, filters by FTS5 search, and creates custom groups',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      LibraryEntry? openedEntry;
      await tester.pumpWidget(
        buildHarness(
          child: LibraryHomeView(
            onOpenMedia: (entry) => openedEntry = entry,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Demo video card appears on first render
      expect(find.textContaining('Sprite Fright 2021'), findsOneWidget);

      // Search by subtitle keyword via the always-visible V6 input.
      await tester.enterText(
        find.byKey(const ValueKey<String>('library_search_input')),
        'cartographer',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Sprite Fright 2021'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('library_search_input')),
        'nonexistent_token',
      );
      await tester.pumpAndSettle();
      expect(find.text('当前筛选条件下暂无资源'), findsOneWidget);

      // Clear search and tap card.
      await tester.enterText(
        find.byKey(const ValueKey<String>('library_search_input')),
        '',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('library_card_demo-sprite-fright')));
      await tester.pumpAndSettle();
      expect(openedEntry?.id, DemoSeeder.demoMediaId);

      // Open the overflow menu before creating a custom group.
      await tester.tap(find.byKey(const ValueKey<String>('library_more_menu_btn')));
      await tester.pumpAndSettle();
      expect(
         find.byKey(const ValueKey<String>('library_menu_toggle_view')),
         findsOneWidget,
       );
       expect(
         find.byKey(const ValueKey<String>('library_menu_toggle_sort')),
         findsOneWidget,
       );
       expect(
         find.byKey(const ValueKey<String>('library_menu_new_group')),
         findsOneWidget,
       );
       await tester.tap(
         find.byKey(const ValueKey<String>('library_menu_new_group')),
       );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('new_group_name_input')),
        '精听精选',
      );
      await tester.tap(find.byKey(const ValueKey<String>('confirm_new_group_btn')));
      await tester.pumpAndSettle();
      expect(find.text('精听精选'), findsWidgets);
    });

    testWidgets('MediaDetailView jumps to cue timestamp and keeps words/clips interactive when missing',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm_local',
              mediaType: 'video',
              title: 'Missing Film',
              sourceScheme: 'local',
              sourceUri: '/missing/film.mp4',
              durationMs: const Value(60000),
              updatedAt: now,
            ),
          );
      await db.into(db.assetBlobs).insert(
            AssetBlobsCompanion.insert(
              sha256: 'blob_a',
              mimeType: 'audio/mp4',
              byteSize: 81920,
              localRelPath: 'PersistentAssets/blob_a.m4a',
            ),
          );
      await db.into(db.clips).insert(
            ClipsCompanion.insert(
              id: 'c_1',
              mediaId: const Value('m_local'),
              languageCode: 'en',
              title: 'Saved Clip One',
              startMs: 1000,
              endMs: 6000,
              transcriptJson: '{}',
              audioBlobHash: 'blob_a',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'w_1',
              languageCode: 'en',
              cardType: 'word',
              frontText: 'cartographer',
              backMeaning: const Value('制图师'),
              mediaId: const Value('m_local'),
              cefrLevel: const Value('C1'),
              dueAt: now,
              updatedAt: now,
            ),
          );

      await tester.pumpWidget(
        buildHarness(
          existsCheck: (scheme, uri) async => false,
          child: MediaDetailView(
            mediaId: 'm_local',
            onBack: () {},
            onOpenPlayer: (id, {initialPositionMs = 0}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('detail_missing_banner')), findsOneWidget);
      final playButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('detail_play_cta')),
      );
      expect(playButton.onPressed, isNull);

      // Words and Clips tabs remain interactive even when source file is missing
      await tester.tap(find.text('单词 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('cartographer'), findsOneWidget);

      await tester.tap(find.text('切片 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Saved Clip One'), findsOneWidget);
    });

    testWidgets('MediaDetailView tapping subtitle cue triggers onOpenPlayer with cue startMs',
        (tester) async {
      final seeder = DemoSeeder(
        db: db,
        payloadStore: payloadStore,
        loadAssetString: (path) async => path.endsWith('_en.srt') ? enSrt : zhSrt,
      );
      await seeder.seedIfNeeded();

      String? launchedId;
      int? launchedPos;

      await tester.pumpWidget(
        buildHarness(
          child: MediaDetailView(
            mediaId: DemoSeeder.demoMediaId,
            onBack: () {},
            onOpenPlayer: (id, {initialPositionMs = 0}) {
              launchedId = id;
              launchedPos = initialPositionMs;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final snap = (await SubtitleRepository(db: db).loadEffectiveSnapshot(
        StudyLibraryId('en'),
        DemoSeeder.demoMediaId,
        cefrLevel: 'A1',
      ))
          .valueOrNull!;
      expect(snap.cues, hasLength(greaterThanOrEqualTo(3)));

      await tester.tap(find.byKey(const ValueKey<String>('detail_cue_1')));
      await tester.pump();
      expect(launchedId, DemoSeeder.demoMediaId);
      expect(launchedPos, snap.cues[1].startMs);

      await tester.tap(find.textContaining('cartographer'));
      await tester.pump();
      expect(launchedId, DemoSeeder.demoMediaId);
      expect(launchedPos, 6000);
    });

    testWidgets(
        'SeriesDetailView displays episode count overlay, resume CTA, and aggregated tabs',
        (tester) async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'ser_ui_1',
              kind: 'series',
              title: 'Cosmos Series',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'ser_ep_1',
              mediaType: 'video',
              title: 'Ep1 Stardust',
              containerId: const Value('ser_ui_1'),
              episodeOrder: const Value(1),
              sourceScheme: 'local',
              sourceUri: '/tmp/ep1.mp4',
              durationMs: const Value(60000),
              lastPositionMs: const Value(12000),
              updatedAt: now + 10,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'ser_ep_2',
              mediaType: 'video',
              title: 'Ep2 Nebula',
              containerId: const Value('ser_ui_1'),
              episodeOrder: const Value(2),
              sourceScheme: 'local',
              sourceUri: '/tmp/ep2.mp4',
              durationMs: const Value(60000),
              lastPositionMs: const Value(0),
              updatedAt: now,
            ),
          );
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'ser_fc_1',
              languageCode: 'en',
              cardType: 'word',
              frontText: 'nebula',
              backMeaning: const Value('n. 星云'),
              mediaId: const Value('ser_ep_2'),
              dueAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.assetBlobs).insert(
            AssetBlobsCompanion.insert(
              sha256: 'ser-blob-1',
              mimeType: 'audio/mp4',
              byteSize: 80000,
              localRelPath: 'PersistentAssets/sb/ser-blob-1.m4a',
            ),
          );
      await db.into(db.clips).insert(
            ClipsCompanion.insert(
              id: 'ser_clip_1',
              mediaId: const Value('ser_ep_1'),
              languageCode: 'en',
              title: 'Nebula Clip',
              startMs: 1000,
              endMs: 5000,
              transcriptJson: '[]',
              audioBlobHash: 'ser-blob-1',
              createdAt: now,
              updatedAt: now,
            ),
          );

      String? openedEpId;
      await tester.pumpWidget(
        buildHarness(
          existsCheck: (scheme, uri) async => true,
          child: SeriesDetailView(
            containerId: 'ser_ui_1',
            onBack: () {},
            onOpenEpisode: (id) => openedEpId = id,
            onAddEpisodes: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cosmos Series'), findsWidgets);
      expect(find.text('共 2 集'), findsOneWidget);
      expect(find.text('继续学习'), findsOneWidget);
       expect(
         find.byKey(const ValueKey<String>('series_play_cta')),
         findsOneWidget,
       );
      expect(find.text('分集 (2)'), findsOneWidget);
      expect(find.text('单词 (1)'), findsOneWidget);
      expect(find.text('切片 (1)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('series_play_cta')));
      await tester.pump();
      expect(openedEpId, 'ser_ep_1');

      await tester.tap(find.text('单词 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('nebula'), findsOneWidget);

      await tester.tap(find.text('切片 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Nebula Clip'), findsOneWidget);
    });

    testWidgets(
        'SeriesDetailView shows 刷新更新 button for podcast containers and reports added episodes',
        timeout: const Timeout(Duration(seconds: 30)), (tester) async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.remoteConnections).insert(
            RemoteConnectionsCompanion.insert(
              id: 'rss_conn_1',
              protocol: 'rss',
              name: 'Daily Cast',
              endpointUrl: 'https://cast.example.com/feed.xml',
              updatedAt: now,
            ),
          );
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'pod_ui_1',
              kind: 'podcast',
              title: 'Daily Cast',
              rssConnId: const Value('rss_conn_1'),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'pod_ep_1',
              mediaType: 'audio',
              title: 'Ep1 Coffee',
              containerId: const Value('pod_ui_1'),
              episodeOrder: const Value(1),
              sourceScheme: 'rss',
              sourceUri: 'https://cast.example.com/ep1.mp3',
              sourceConnId: const Value('rss_conn_1'),
              updatedAt: now,
            ),
          );

      var refreshedContainerId = '';
      await tester.pumpWidget(
        buildHarness(
          existsCheck: (scheme, uri) async => true,
          child: SeriesDetailView(
            containerId: 'pod_ui_1',
            onBack: () {},
            onOpenEpisode: (_) {},
            onRefreshPodcast: (id) async {
              refreshedContainerId = id;
              return const Ok<int, EchoError>(2);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('播客订阅 · 共 1 集'), findsOneWidget);
      final refreshBtn = find.byKey(
        const ValueKey<String>('series_refresh_podcast_btn'),
      );
      expect(refreshBtn, findsOneWidget);

      await tester.tap(refreshBtn);
      await tester.pumpAndSettle();

      expect(refreshedContainerId, 'pod_ui_1');
      expect(find.text('已更新新增 2 集'), findsOneWidget);
    });

    testWidgets(
        'SeriesDetailView hides + 添加分集 for podcast containers and keeps it for regular series',
        (tester) async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.remoteConnections).insert(
            RemoteConnectionsCompanion.insert(
              id: 'rss_conn_hide',
              protocol: 'rss',
              name: 'Podcast Feed',
              endpointUrl: 'https://cast.example.com/hide.xml',
              updatedAt: now,
            ),
          );
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'pod_hide_1',
              kind: 'podcast',
              title: 'Podcast Only',
              rssConnId: const Value('rss_conn_hide'),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'ser_keep_1',
              kind: 'series',
              title: 'Regular Series',
              createdAt: now,
              updatedAt: now,
            ),
          );

      await tester.pumpWidget(
        buildHarness(
          existsCheck: (_, __) async => true,
          child: SeriesDetailView(
            containerId: 'pod_hide_1',
            onBack: () {},
            onOpenEpisode: (_) {},
            onAddEpisodes: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('series_add_episodes_btn')),
        findsNothing,
      );

      await tester.pumpWidget(
        buildHarness(
          existsCheck: (_, __) async => true,
          child: SeriesDetailView(
            containerId: 'ser_keep_1',
            onBack: () {},
            onOpenEpisode: (_) {},
            onAddEpisodes: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('series_add_episodes_btn')),
        findsOneWidget,
      );
    });

    testWidgets(
        'Deleting global connection marks remote items 来源不可用 at read time and disables play until relinked',
        (tester) async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.remoteConnections).insert(
            RemoteConnectionsCompanion.insert(
              id: 'conn_to_delete',
              protocol: 'webdav',
              name: 'Temp DAV',
              endpointUrl: 'https://dav.example.com',
              updatedAt: now,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'rem_orphan_1',
              mediaType: 'video',
              title: 'Orphan WebDAV Video',
              sourceScheme: 'webdav',
              sourceUri: 'https://dav.example.com/orphan.mp4',
              sourceConnId: const Value('conn_to_delete'),
              updatedAt: now,
            ),
          );
      // Delete the global connection (ON DELETE SET NULL on legacy single DB).
      await (db.delete(db.remoteConnections)
            ..where((t) => t.id.equals('conn_to_delete')))
          .go();

      final repo = LibraryRepository(
        db: db,
        sourceExistsCheck: (_, __) async => true,
      );
      final entriesRes = await repo.loadLibraryEntries();
      expect(entriesRes.isOk, isTrue);
      expect(
        entriesRes.valueOrNull!.single.sourceStatus,
        MediaSourceStatus.sourceUnavailable,
      );
      final detailRes = await repo.loadMediaDetail('rem_orphan_1');
      expect(
        detailRes.valueOrNull!.sourceStatus,
        MediaSourceStatus.sourceUnavailable,
      );
      expect(detailRes.valueOrNull!.canPlay, isFalse);

      var relinkedId = '';
      await tester.pumpWidget(
        buildHarness(
          existsCheck: (_, __) async => true,
          child: MediaDetailView(
            mediaId: 'rem_orphan_1',
            onBack: () {},
            onOpenPlayer: (_, {initialPositionMs = 0}) {},
            onRelinkSource: (id) => relinkedId = id,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('来源不可用'), findsWidgets);
      expect(find.text('重新关联'), findsOneWidget);
      await tester.tap(find.text('重新关联'));
      await tester.pump();
      expect(relinkedId, 'rem_orphan_1');

      // Re-inserting and relinking connection restores availability immediately.
      await db.into(db.remoteConnections).insert(
            RemoteConnectionsCompanion.insert(
              id: 'conn_restored',
              protocol: 'webdav',
              name: 'Restored DAV',
              endpointUrl: 'https://dav.example.com',
              updatedAt: now,
            ),
          );
      await (db.update(db.mediaItems)
            ..where((t) => t.id.equals('rem_orphan_1')))
          .write(const MediaItemsCompanion(sourceConnId: Value('conn_restored')));
      final restoredDetail = await repo.loadMediaDetail('rem_orphan_1');
      expect(
        restoredDetail.valueOrNull!.sourceStatus,
        MediaSourceStatus.available,
      );
      expect(restoredDetail.valueOrNull!.canPlay, isTrue);
    });

    testWidgets(
        'MediaDetailView and SeriesDetailView render CAS cover images and inherit series poster',
        (tester) async {
      final png1x1 = Uint8List.fromList(<int>[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      const coverHash = 'test_series_cover_hash';
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'series_cover_1',
              kind: 'series',
              title: 'Shameless',
              coverBlobHash: const Value(coverHash),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'ep_no_own_cover',
              mediaType: 'video',
              title: 'Shameless S01E01',
              containerId: const Value('series_cover_1'),
              episodeOrder: const Value(1),
              sourceScheme: 'local',
              sourceUri: '/tmp/ep1.mp4',
              updatedAt: now,
            ),
          );

      // Repository inherits parent series cover for episodes lacking their own cover.
      final repo = LibraryRepository(
        db: db,
        sourceExistsCheck: (_, __) async => true,
      );
      final epDetail = await repo.loadMediaDetail('ep_no_own_cover');
      expect(epDetail.valueOrNull?.coverBlobHash, equals(coverHash));

      Widget buildWithCover(Widget child) {
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        return ProviderScope(
          overrides: [
            libraryDatabaseProvider.overrideWithValue(db),
            libraryEventBusProvider.overrideWithValue(bus),
            subtitlePayloadStoreProvider.overrideWithValue(payloadStore),
            sourceExistsCheckProvider.overrideWithValue((_, __) async => true),
            libraryCoverBytesProvider(coverHash).overrideWith(
              (_) async => png1x1,
            ),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: Scaffold(body: child),
          ),
        );
      }

      var scrapeClicked = false;
      await tester.pumpWidget(
        buildWithCover(
          SeriesDetailView(
            containerId: 'series_cover_1',
            onBack: () {},
            onOpenEpisode: (_) {},
            onAddEpisodes: () {},
            onScrapeCover: () => scrapeClicked = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final addRect = tester.getRect(
        find.byKey(const ValueKey<String>('series_add_episodes_btn')),
      );
      final resumeRect = tester.getRect(find.text('第 1 集待续'));
      expect(
        (addRect.center.dy - resumeRect.center.dy).abs(),
        lessThanOrEqualTo(2.0),
      );

      expect(
        find.byKey(const ValueKey<String>('series_detail_cover_image')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('series_scrape_cover_btn')),
      );
      expect(scrapeClicked, isTrue);

      await tester.pumpWidget(
        buildWithCover(
          MediaDetailView(
            mediaId: 'ep_no_own_cover',
            onBack: () {},
            onOpenPlayer: (_, {initialPositionMs = 0}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('detail_cover_image')),
        findsOneWidget,
      );
    });
  });
}
