import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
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
      child: MaterialApp(
        theme: buildEchoTheme(tokens, Brightness.light),
        home: Scaffold(body: child),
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

      await tester.tap(find.byKey(const ValueKey<String>('detail_cue_1')));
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
  });
}
