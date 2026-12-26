import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_ports.dart';

void main() {
  Widget buildHarness({
    required FakeLibraryDataPort port,
    FakeDemoSeederPort? seeder,
    FakeCasAssetStore? casStore,
    bool seedDemo = false,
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
        libraryDataPortProvider.overrideWithValue(port),
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
        seedBundledDemoProvider.overrideWithValue(seedDemo),
        if (seeder != null) demoSeederProvider.overrideWithValue(seeder),
        if (casStore != null)
          libraryCasAssetStoreProvider.overrideWithValue(casStore),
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
    testWidgets(
        'seeds demo video, filters by subtitle search, opens rename, and creates custom groups',
        (tester) async {
      final port = FakeLibraryDataPort();
      final seeder = FakeDemoSeederPort(
        libraryPort: port,
        demoEntry: const LibraryEntry(
          id: 'demo-sprite-fright',
          isContainer: false,
          mediaType: 'video',
          title: 'Sprite Fright 2021',
          sourceScheme: 'asset',
          sourceLabel: '内置',
          durationMs: 30000,
          lastPositionMs: 0,
          updatedAt: 100,
          sourceStatus: MediaSourceStatus.available,
        ),
        searchTokens: const <String>['cartographer'],
      );

      LibraryEntryVm? openedEntry;
      await tester.pumpWidget(
        buildHarness(
          port: port,
          seeder: seeder,
          seedDemo: true,
          child: LibraryHomeView(
            onOpenMedia: (entry) => openedEntry = entry,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Sprite Fright 2021'), findsOneWidget);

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

      await tester.enterText(
        find.byKey(const ValueKey<String>('library_search_input')),
        '',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('library_card_demo-sprite-fright')),
      );
      await tester.pumpAndSettle();
      expect(openedEntry?.id, 'demo-sprite-fright');

      await tester.tap(
        find.byKey(const ValueKey<String>('library_more_menu_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('library_menu_toggle_view')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('library_menu_toggle_sort')),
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
      await tester.tap(
        find.byKey(const ValueKey<String>('confirm_new_group_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('精听精选'), findsWidgets);
    });

    testWidgets(
        'MediaDetailView jumps to cue timestamp and keeps words/clips interactive when missing',
        (tester) async {
      final port = FakeLibraryDataPort(
        mediaDetails: const <String, MediaDetailSnapshot>{
          'm_local': MediaDetailSnapshot(
            id: 'm_local',
            mediaType: 'video',
            title: 'Missing Film',
            sourceScheme: 'local',
            sourceUri: '/missing/film.mp4',
            sourceLabel: '本地',
            durationMs: 60000,
            lastPositionMs: 0,
            sourceStatus: MediaSourceStatus.missing,
            cues: <LibrarySubtitleCue>[
              LibrarySubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 5500,
                text: 'Hello, Mr. Snail!',
                translation: '你好，蜗牛先生！',
              ),
              LibrarySubtitleCue(
                index: 1,
                startMs: 6000,
                endMs: 11500,
                text: 'To take on board our new dark matter cartographer.',
              ),
            ],
            words: <MediaVocabItem>[
              MediaVocabItem(
                id: 'w_1',
                word: 'cartographer',
                meaning: '制图师',
                cefrLevel: 'C1',
              ),
            ],
            clips: <MediaClipSummary>[
              MediaClipSummary(
                id: 'c_1',
                title: 'Saved Clip One',
                startMs: 1000,
                endMs: 6000,
                audioBlobHash: 'blob_a',
                isSourceDetached: false,
              ),
            ],
          ),
          'm_ok': MediaDetailSnapshot(
            id: 'm_ok',
            mediaType: 'video',
            title: 'Playable Film',
            sourceScheme: 'asset',
            sourceUri: 'assets/demo.mp4',
            sourceLabel: '内置',
            durationMs: 60000,
            lastPositionMs: 0,
            sourceStatus: MediaSourceStatus.available,
            cues: <LibrarySubtitleCue>[
              LibrarySubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 5500,
                text: 'Hello, Mr. Snail!',
              ),
              LibrarySubtitleCue(
                index: 1,
                startMs: 6000,
                endMs: 11500,
                text: 'To take on board our new dark matter cartographer.',
              ),
            ],
            words: <MediaVocabItem>[],
            clips: <MediaClipSummary>[],
          ),
        },
      );

      await tester.pumpWidget(
        buildHarness(
          port: port,
          child: MediaDetailView(
            mediaId: 'm_local',
            onBack: () {},
            onOpenPlayer: (id, {initialPositionMs = 0}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('detail_missing_banner')),
        findsOneWidget,
      );
      final playButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('detail_play_cta')),
      );
      expect(playButton.onPressed, isNull);

      await tester.tap(find.text('单词 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('cartographer'), findsOneWidget);

      await tester.tap(find.text('切片 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Saved Clip One'), findsOneWidget);

      String? launchedId;
      int? launchedPos;
      await tester.pumpWidget(
        buildHarness(
          port: port,
          child: MediaDetailView(
            mediaId: 'm_ok',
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
      expect(launchedId, 'm_ok');
      expect(launchedPos, 6000);
    });

    testWidgets(
        'SeriesDetailView displays episode count, resume CTA, podcast refresh, and + 添加分集 visibility',
        (tester) async {
      final port = FakeLibraryDataPort(
        seriesDetails: const <String, SeriesDetailSnapshot>{
          'ser_ui_1': SeriesDetailSnapshot(
            id: 'ser_ui_1',
            title: 'Cosmos Series',
            kind: 'series',
            resumeEpisodeIndex: 0,
            episodes: <SeriesEpisodeSummary>[
              SeriesEpisodeSummary(
                id: 'ser_ep_1',
                title: 'Ep1 Stardust',
                episodeOrder: 1,
                durationMs: 60000,
                lastPositionMs: 12000,
                sourceStatus: MediaSourceStatus.available,
                sourceLabel: '本地',
              ),
              SeriesEpisodeSummary(
                id: 'ser_ep_2',
                title: 'Ep2 Nebula',
                episodeOrder: 2,
                durationMs: 60000,
                lastPositionMs: 0,
                sourceStatus: MediaSourceStatus.available,
                sourceLabel: '本地',
              ),
            ],
            words: <MediaVocabItem>[
              MediaVocabItem(id: 'ser_fc_1', word: 'nebula', meaning: 'n. 星云'),
            ],
            clips: <MediaClipSummary>[
              MediaClipSummary(
                id: 'ser_clip_1',
                title: 'Nebula Clip',
                startMs: 1000,
                endMs: 5000,
                audioBlobHash: 'ser-blob-1',
                isSourceDetached: false,
              ),
            ],
          ),
          'pod_ui_1': SeriesDetailSnapshot(
            id: 'pod_ui_1',
            title: 'Daily Cast',
            kind: 'podcast',
            rssConnId: 'rss_conn_1',
            resumeEpisodeIndex: 0,
            episodes: <SeriesEpisodeSummary>[
              SeriesEpisodeSummary(
                id: 'pod_ep_1',
                title: 'Ep1 Coffee',
                episodeOrder: 1,
                durationMs: 60000,
                lastPositionMs: 0,
                sourceStatus: MediaSourceStatus.available,
                sourceLabel: 'RSS',
              ),
            ],
            words: <MediaVocabItem>[],
            clips: <MediaClipSummary>[],
          ),
        },
      );

      String? openedEpId;
      await tester.pumpWidget(
        buildHarness(
          port: port,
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
      expect(
        find.byKey(const ValueKey<String>('series_add_episodes_btn')),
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

      var refreshedContainerId = '';
      await tester.pumpWidget(
        buildHarness(
          port: port,
          child: SeriesDetailView(
            containerId: 'pod_ui_1',
            onBack: () {},
            onOpenEpisode: (_) {},
            onAddEpisodes: () {},
            onRefreshPodcast: (id) async {
              refreshedContainerId = id;
              return const Ok<int, EchoError>(2);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('播客订阅 · 共 1 集'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('series_add_episodes_btn')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('series_refresh_podcast_btn')),
      );
      await tester.pumpAndSettle();
      expect(refreshedContainerId, 'pod_ui_1');
      expect(find.text('已更新新增 2 集'), findsOneWidget);
    });

    testWidgets(
        'sourceUnavailable item disables play CTA and triggers relink callback',
        (tester) async {
      final port = FakeLibraryDataPort(
        mediaDetails: const <String, MediaDetailSnapshot>{
          'rem_orphan_1': MediaDetailSnapshot(
            id: 'rem_orphan_1',
            mediaType: 'video',
            title: 'Orphan WebDAV Video',
            sourceScheme: 'webdav',
            sourceUri: 'https://dav.example.com/orphan.mp4',
            sourceLabel: 'WebDAV',
            durationMs: 0,
            lastPositionMs: 0,
            sourceStatus: MediaSourceStatus.sourceUnavailable,
            cues: <LibrarySubtitleCue>[],
            words: <MediaVocabItem>[],
            clips: <MediaClipSummary>[],
          ),
        },
      );

      var relinkedId = '';
      await tester.pumpWidget(
        buildHarness(
          port: port,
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
      final playButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('detail_play_cta')),
      );
      expect(playButton.onPressed, isNull);

      await tester.tap(find.text('重新关联'));
      await tester.pump();
      expect(relinkedId, 'rem_orphan_1');
    });

    testWidgets(
        'MediaDetailView and SeriesDetailView render CAS cover images from CasAssetStorePort',
        (tester) async {
      final png1x1 = Uint8List.fromList(<int>[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
      const coverHash = 'test_series_cover_hash';
      final casStore = FakeCasAssetStore()..seed(coverHash, png1x1);
      final port = FakeLibraryDataPort(
        seriesDetails: const <String, SeriesDetailSnapshot>{
          'series_cover_1': SeriesDetailSnapshot(
            id: 'series_cover_1',
            title: 'Shameless',
            kind: 'series',
            coverBlobHash: coverHash,
            resumeEpisodeIndex: 0,
            episodes: <SeriesEpisodeSummary>[
              SeriesEpisodeSummary(
                id: 'ep_no_own_cover',
                title: 'Shameless S01E01',
                episodeOrder: 1,
                durationMs: 60000,
                lastPositionMs: 0,
                sourceStatus: MediaSourceStatus.available,
                sourceLabel: '本地',
              ),
            ],
            words: <MediaVocabItem>[],
            clips: <MediaClipSummary>[],
          ),
        },
        mediaDetails: const <String, MediaDetailSnapshot>{
          'ep_no_own_cover': MediaDetailSnapshot(
            id: 'ep_no_own_cover',
            mediaType: 'video',
            title: 'Shameless S01E01',
            sourceScheme: 'local',
            sourceUri: '/tmp/ep1.mp4',
            sourceLabel: '本地',
            durationMs: 60000,
            lastPositionMs: 0,
            sourceStatus: MediaSourceStatus.available,
            coverBlobHash: coverHash,
            cues: <LibrarySubtitleCue>[],
            words: <MediaVocabItem>[],
            clips: <MediaClipSummary>[],
          ),
        },
      );

      var scrapeClicked = false;
      await tester.pumpWidget(
        buildHarness(
          port: port,
          casStore: casStore,
          child: SeriesDetailView(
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
        buildHarness(
          port: port,
          casStore: casStore,
          child: MediaDetailView(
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

    testWidgets(
        'grid card expands cover area, keeps compact bottom padding, and avoids title jitter or overflow (#227)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final port = FakeLibraryDataPort(
        entries: const <LibraryEntry>[
          LibraryEntry(
            id: 'vid-short',
            isContainer: false,
            mediaType: 'video',
            title: 'Short',
            sourceScheme: 'local',
            sourceLabel: '本地',
            durationMs: 3185000,
            lastPositionMs: 0,
            updatedAt: 400,
            sourceStatus: MediaSourceStatus.available,
          ),
          LibraryEntry(
            id: 'vid-long',
            isContainer: false,
            mediaType: 'video',
            title:
                'Understand FAST English in 2027 [480p] Very Long Title That Truncates Cleanly',
            sourceScheme: 'local',
            sourceLabel: '本地',
            durationMs: 3185000,
            lastPositionMs: 600000,
            updatedAt: 300,
            sourceStatus: MediaSourceStatus.available,
          ),
          LibraryEntry(
            id: 'aud-1',
            isContainer: false,
            mediaType: 'audio',
            title: 'Daily Podcast Episode',
            sourceScheme: 'local',
            sourceLabel: '本地',
            durationMs: 900000,
            lastPositionMs: 0,
            updatedAt: 200,
            sourceStatus: MediaSourceStatus.available,
          ),
          LibraryEntry(
            id: 'ser-1',
            isContainer: true,
            mediaType: 'series',
            title: 'Friends Season 1',
            sourceScheme: 'local',
            sourceLabel: '本地',
            durationMs: 7200000,
            lastPositionMs: 0,
            updatedAt: 100,
            episodeCount: 10,
            sourceStatus: MediaSourceStatus.available,
          ),
        ],
      );

      await tester.pumpWidget(
        buildHarness(
          port: port,
          child: LibraryHomeView(onOpenMedia: (_) {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final shortCardRect = tester.getRect(
        find.byKey(const ValueKey<String>('library_card_vid-short')),
      );
      final longCardRect = tester.getRect(
        find.byKey(const ValueKey<String>('library_card_vid-long')),
      );
      final audioCardRect = tester.getRect(
        find.byKey(const ValueKey<String>('library_card_aud-1')),
      );
      final seriesCardRect = tester.getRect(
        find.byKey(const ValueKey<String>('library_card_ser-1')),
      );

      expect(shortCardRect.height, equals(longCardRect.height));
      expect(shortCardRect.height, equals(audioCardRect.height));
      expect(shortCardRect.height, equals(seriesCardRect.height));

      final shortCoverRect = tester.getRect(
        find
            .descendant(
              of: find.byKey(const ValueKey<String>('library_card_vid-short')),
              matching: find.byType(Stack),
            )
            .first,
      );
      final longCoverRect = tester.getRect(
        find
            .descendant(
              of: find.byKey(const ValueKey<String>('library_card_vid-long')),
              matching: find.byType(Stack),
            )
            .first,
      );
      expect(shortCoverRect.height, greaterThanOrEqualTo(124));
      expect(shortCoverRect.height, equals(longCoverRect.height));

      final metaFinder = find.descendant(
        of: find.byKey(const ValueKey<String>('library_card_vid-long')),
        matching: find.text('本地 · 53:05'),
      );
      expect(metaFinder, findsOneWidget);
      final metaRect = tester.getRect(metaFinder);
      final bottomGap = longCardRect.bottom - metaRect.bottom;
      expect(bottomGap, inInclusiveRange(8.0, 14.0));
    });
  });
}
