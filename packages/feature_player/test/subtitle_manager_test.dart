import 'dart:convert';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _openTrackManagerFromSubtitleStage(WidgetTester tester) async {
  // The header subtitle button was removed; right-clicking the subtitle stage
  // opens the track manager without adding another visible button.
  final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
  expect(stage, findsOneWidget);
  final spot = tester.getRect(stage).topLeft + const Offset(10, 10);
  await tester.tapAt(
    spot,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

void main() {
  late FakeMediaEngine fakeEngine;
  late EchoDatabase db;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    db = EchoDatabase.inMemory();
  });

  tearDown(() async {
    await fakeEngine.dispose();
    await db.close();
  });

  Widget buildHarness({
    required PlayerLaunchRequest request,
    EchoDatabase? overrideDb,
    LocalSubtitlePicker? picker,
    ServiceProviderRegistry? providerRegistry,
    MediaAudioEnvelopeExtractor? envelopeExtractor,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: [
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        if (overrideDb != null)
          playerDatabaseProvider.overrideWithValue(overrideDb),
        if (picker != null)
          localSubtitlePickerProvider.overrideWithValue(picker),
        if (envelopeExtractor != null)
          playerAudioEnvelopeExtractorProvider
              .overrideWithValue(envelopeExtractor),
        if (providerRegistry != null)
          playerServiceProviderRegistryProvider
              .overrideWithValue(providerRegistry),
        playerSubtitleSearchAggregatorProvider
            .overrideWithValue(SubtitleSearchAggregator()),
      ],
      child: EchoDeviceClassScope(
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: IntensivePlayerView(
              request: request,
              onBack: () {},
            ),
          ),
        ),
      ),
    );
  }

  void assertNoWhisperCopy(WidgetTester tester) {
    for (final textWidget in tester.widgetList<Text>(find.byType(Text))) {
      final data = textWidget.data ?? textWidget.textSpan?.toPlainText() ?? '';
      expect(data.toLowerCase(), isNot(contains('whisper')));
    }
  }

  void expectMinimalEmptyGuide(WidgetTester tester) {
    expect(find.text('当前资源尚未绑定字幕'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('empty_sub_local_btn')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('empty_sub_online_btn')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('empty_sub_ai_btn')),
      findsNothing,
    );
    assertNoWhisperCopy(tester);
  }

  group('Ticket #4: 3-state subtitle mode, empty guide & track manager', () {
    testWidgets(
        'cycles 3-state subtitle modes and preserves mode across independent hide toggle',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const request = PlayerLaunchRequest(
        mediaId: 'm-mode',
        title: 'Mode Test Video',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 500,
            endMs: 4500,
            text: 'Hello adorable creature.',
            translation: '你好可爱的小生物。',
          ),
        ],
      );

      await tester.pumpWidget(buildHarness(request: request));
      await tester.pumpAndSettle();

      final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      Finder stageText(String text) =>
          find.descendant(of: stage, matching: find.text(text));

      // Starts in Bilingual (双语)
      expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_sub_mode_btn')),
            matching: find.text('双语'),
          ),
          findsOneWidget);
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('你好可爱的小生物。'), findsOneWidget);

      // Cycle -> Target Only (仅学习语)
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_sub_mode_btn')),
            matching: find.text('仅学习语'),
          ),
          findsOneWidget);
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('你好可爱的小生物。'), findsNothing);

      // Independent hide toggle hides cue text while preserving 仅学习语 mode
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_hide_btn')));
      await tester.pump();
      expect(stageText('字幕已隐藏'), findsOneWidget);
      expect(stageText('adorable'), findsNothing);
      expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_sub_mode_btn')),
            matching: find.text('仅学习语'),
          ),
          findsOneWidget);

      // Restore hide toggle -> still 仅学习语
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_hide_btn')));
      await tester.pump();
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('你好可爱的小生物。'), findsNothing);

      // Cycle -> Blind (盲听) -> back to 双语
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_sub_mode_btn')),
            matching: find.text('盲听'),
          ),
          findsOneWidget);
      // Known A1 word 'Hello' is masked while C1 'adorable' is revealed by default
      expect(stageText('Hello'), findsNothing);
      expect(stageText('adorable'), findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_sub_mode_btn')),
            matching: find.text('双语'),
          ),
          findsOneWidget);
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('你好可爱的小生物。'), findsOneWidget);
    });

    testWidgets(
        'renders the minimalist unsubtitled guide without mentioning Whisper anywhere',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const request = PlayerLaunchRequest(
        mediaId: 'm-empty',
        title: 'Unsubtitled Video',
        sourceScheme: 'local',
        sourceUri: '/tmp/unsubtitled.mp4',
        cues: <PlayerCueItem>[],
      );

      await tester.pumpWidget(
        buildHarness(request: request, overrideDb: db),
      );
      await tester.pumpAndSettle();

      expect(find.text('当前资源尚未绑定字幕'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('empty_sub_local_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('empty_sub_online_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('empty_sub_ai_btn')),
        findsNothing,
      );
      assertNoWhisperCopy(tester);
    });

    testWidgets(
        'nudges secondary track delay by ±0.1s and persists offsetMs in EchoDatabase',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-offset',
              mediaType: 'video',
              title: 'Offset Test',
              sourceScheme: 'local',
              sourceUri: '/tmp/offset.mp4',
              updatedAt: now,
            ),
          );

      final repo = SubtitleRepository(db: db);
      const enSrt = '1\n00:00:01,000 --> 00:00:04,000\nHello world!\n';
      const zhSrt = '1\n00:00:01,000 --> 00:00:04,000\n你好世界！\n';

      await repo.bindLocalSubtitle(
        mediaId: 'm-offset',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'en.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm-offset',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhSrt)),
        fileName: 'zh.srt',
      );

      final track = (await repo.loadAlignedTrack('m-offset')).valueOrNull!;
      final request = PlayerLaunchRequest(
        mediaId: 'm-offset',
        title: 'Offset Test',
        sourceScheme: 'local',
        sourceUri: '/tmp/offset.mp4',
        cues: track.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false),
      );

      await tester.pumpWidget(buildHarness(request: request, overrideDb: db));
      await tester.pumpAndSettle();

      await _openTrackManagerFromSubtitleStage(tester);

      // Primary & secondary track delays are independent inside each slot.
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('sub_offset_value')))
            .data,
        '0.0s',
      );
      assertNoWhisperCopy(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('sub_offset_value')))
            .data,
        '+0.1s',
      );

      var bindings = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-offset' && b.slot == 'secondary_native')
          .toList();
      expect(bindings.single.offsetMs, 100);

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_offset_minus_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_offset_minus_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('sub_offset_value')))
            .data,
        '-0.1s',
      );

      bindings = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-offset' && b.slot == 'secondary_native')
          .toList();
      expect(bindings.single.offsetMs, -100);

      // Navigate back to root and verify primary slot delay is still 0.0s and independent.
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('sub_offset_value')))
            .data,
        '0.0s',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
      );
      await tester.pumpAndSettle();
      final primaryBinding = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-offset' && b.slot == 'primary_target')
          .single;
      expect(primaryBinding.offsetMs, 100);
      expect(find.text('延迟时间'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('sub_auto_align_btn')),
        findsOneWidget,
      );

      // Return to secondary slot and confirm auto-align button works with no DropdownButtonFormField.
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('sub_auto_align_btn')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('sub_auto_align_btn')));
      await tester.pumpAndSettle();
      expect(find.text('延迟时间'), findsOneWidget);
    });

    testWidgets(
        'imports mixed bilingual SRT, confirms split into dual tracks, indexes FTS5 & updates player',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-bilingual',
              mediaType: 'video',
              title: 'Bilingual Import Test',
              sourceScheme: 'local',
              sourceUri: '/tmp/bi.mp4',
              updatedAt: now,
            ),
          );

      const mixedSrt = '''
1
00:00:00,500 --> 00:00:04,500
Hello Mr. Snail!
你好，蜗牛先生！

2
00:00:05,000 --> 00:00:09,000
Welcome aboard our explorer.
欢迎登上我们的探索船。
''';

      const request = PlayerLaunchRequest(
        mediaId: 'm-bilingual',
        title: 'Bilingual Import Test',
        sourceScheme: 'local',
        sourceUri: '/tmp/bi.mp4',
        cues: <PlayerCueItem>[],
      );

      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideDb: db,
          picker: () async => LocalSubtitlePick(
            fileName: 'bilingual_demo.srt',
            bytes: Uint8List.fromList(utf8.encode(mixedSrt)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expectMinimalEmptyGuide(tester);

      // Open Track Manager from the minimalist empty state
      await _openTrackManagerFromSubtitleStage(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_import_local_btn')),
      );
      await tester.pumpAndSettle();

      // Mixed bilingual confirmation prompt
      expect(find.text('检测到双语字幕'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('bilingual_split_confirm_btn')),
      );
      await tester.pumpAndSettle();

      // Verify DB dual bindings & FTS5 index
      final bindings = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-bilingual')
          .toList();
      expect(bindings, hasLength(2));
      expect(
        bindings.map((b) => b.slot).toSet(),
        equals(<String>{'primary_target', 'secondary_native'}),
      );

      final fts = await db.searchSubtitleFts('Snail');
      expect(fts, hasLength(1));
      expect(fts.single.mediaId, 'm-bilingual');

      // Back to root sheet, then close -> player stage immediately displays imported bilingual cue
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Snail!'), findsOneWidget);
      expect(find.text('你好，蜗牛先生！'), findsWidgets);
    });

    testWidgets(
        'online search from empty guide & cached secondary Smart Translation (#24)',
        timeout: const Timeout(Duration(seconds: 30)), (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-online-24',
              mediaType: 'video',
              title: 'Inception_2010.mp4',
              sourceScheme: 'local',
              sourceUri: '/tmp/inception.mp4',
              updatedAt: now,
            ),
          );

      final store = ServiceProviderStore(db: db);
      await store.ensureSeededAndMigrated();
      await store.saveInstance(
        const ServiceProviderInstance(
          instanceId: 'mem_sub_24',
          domain: ServiceDomains.subtitleSearch,
          typeId: 'fake.subtitle.memory',
          displayName: '内存字幕源',
          enabled: true,
          priority: 1,
        ),
      );
      await store.saveInstance(
        const ServiceProviderInstance(
          instanceId: 'mem_tx_ignored',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: '默认源 A',
          enabled: true,
          priority: 1,
        ),
      );
      await store.saveInstance(
        const ServiceProviderInstance(
          instanceId: 'mem_tx_selected',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: '选中源 B',
          enabled: true,
          priority: 2,
        ),
      );

      var translateRequests = 0;
      var ignoredProviderCalls = 0;
      var selectedProviderCalls = 0;
      String? lastSearchQuery;

      final registry = ServiceProviderRegistry();
      registry.register(
        descriptor: const ServiceProviderDescriptor(
          typeId: 'fake.subtitle.memory',
          domain: ServiceDomains.subtitleSearch,
          defaultDisplayName: '内存字幕源',
          subtitle: '',
          builtIn: false,
        ),
        factory: (inst) => InMemorySubtitleSearchProvider(
          instance: inst,
          searchHandler: (query, _) async {
            lastSearchQuery = query.rawQuery;
            return Ok<SubtitleProviderSearchResult, EchoError>(
              SubtitleProviderSearchResult(
                instanceId: inst.instanceId,
                typeId: inst.typeId,
                providerName: inst.displayName,
                items: <OnlineSubtitleCandidate>[
                  OnlineSubtitleCandidate(
                    id: 'os-20',
                    provider: 'memory',
                    instanceId: inst.instanceId,
                    providerLabel: inst.displayName,
                    title: 'Inception.S01E01.srt',
                    language: 'en',
                    format: 'srt',
                    downloadCount: 4200,
                    releaseName: 'Inception.1080p',
                    downloadToken: 'tok-os-20',
                  ),
                ],
              ),
            );
          },
          downloadHandler: (_, __) async {
            const onlineSrt =
                '1\n00:00:00,500 --> 00:00:04,500\nDreams feel real while asleep.\n';
            return Ok<OnlineSubtitleDownloadResponse, EchoError>(
              OnlineSubtitleDownloadResponse(
                fileName: 'Inception.S01E01.srt',
                format: 'srt',
                bytes: Uint8List.fromList(utf8.encode(onlineSrt)),
                cached: false,
              ),
            );
          },
        ),
      );
      registry.register(
        descriptor: const ServiceProviderDescriptor(
          typeId: 'fake.translation.memory',
          domain: ServiceDomains.subtitleTranslation,
          defaultDisplayName: '内存翻译源',
          subtitle: '',
          builtIn: false,
        ),
        factory: (inst) => InMemorySubtitleTranslationProvider(
          instance: inst,
          translateHandler: (_, __, items, ___) async {
            if (inst.instanceId == 'mem_tx_ignored') {
              ignoredProviderCalls++;
            } else if (inst.instanceId == 'mem_tx_selected') {
              selectedProviderCalls++;
            }
            translateRequests++;
            return Ok<GatewayTranslationResponse, EchoError>(
              GatewayTranslationResponse(
                translations: items
                    .map(
                      (i) => GatewayTranslationCue(
                        index: i.index,
                        text: '熟睡时梦境很真实。',
                      ),
                    )
                    .toList(growable: false),
                cachedCount: 0,
                translatedCount: items.length,
              ),
            );
          },
        ),
      );

      const request = PlayerLaunchRequest(
        mediaId: 'm-online-24',
        title: 'Inception_2010.mp4',
        sourceScheme: 'local',
        sourceUri: '/tmp/inception.mp4',
        cues: <PlayerCueItem>[],
      );

      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideDb: db,
          providerRegistry: registry,
        ),
      );
      await tester.pumpAndSettle();
      expectMinimalEmptyGuide(tester);

      // 1. Open Track Manager, choose primary slot, open Online Subtitle Search Dialog, search & bind
      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();
      assertNoWhisperCopy(tester);

      final onlineBtn =
          find.byKey(const ValueKey<String>('sub_online_fallback_btn'));
      await tester.ensureVisible(onlineBtn);
      await tester.tap(onlineBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('online_sub_query_input')),
        'Inception S01E01',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('online_sub_search_btn')),
      );
      await tester.pumpAndSettle();

      expect(lastSearchQuery, 'Inception S01E01');
      await tester.tap(
        find.byKey(const ValueKey<String>('online_sub_bind_os-20')),
      );
      await tester.pumpAndSettle();

      // Player stage updates & FTS5 indexes online_dl subtitle
      expect(find.text('asleep.'), findsOneWidget);
      expect(await db.searchSubtitleFts('Dreams'), hasLength(1));

      // Inline binding leaves the manager open; close it before reopening for the secondary slot.
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();

      // 2. Open Track Manager, explicitly select provider B, & run Smart Translation
      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();
      final sourceSelect =
          find.byKey(const ValueKey<String>('sub_ai_provider_select'));
      await tester.ensureVisible(sourceSelect);
      await tester.tap(sourceSelect);
      await tester.pumpAndSettle();
      await tester.tap(find.text('选中源 B').last);
      await tester.pumpAndSettle();

      final translateBtn =
          find.byKey(const ValueKey<String>('sub_smart_translate_btn'));
      await tester.ensureVisible(translateBtn);
      await tester.tap(translateBtn);
      await tester.pumpAndSettle();

      expect(ignoredProviderCalls, 0);
      expect(selectedProviderCalls, 1);
      expect(translateRequests, 1);
      expect(find.text('智能翻译已完成'), findsOneWidget);

      // Re-tapping hits local permanent cache with 0 extra network requests!
      await tester.ensureVisible(translateBtn);
      await tester.tap(translateBtn);
      await tester.pumpAndSettle();
      expect(translateRequests, 1);
      expect(find.text('已应用本地翻译缓存'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('熟睡时梦境很真实。'), findsWidgets);
    });

    testWidgets(
        'auto-aligns both primary and secondary tracks independently against audio envelope via sub_auto_align_btn',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-audio-align',
              mediaType: 'video',
              title: 'Audio Align Video',
              sourceScheme: 'local',
              sourceUri: '/tmp/audio_align.mp4',
              updatedAt: now,
            ),
          );

      final levels = Uint8List(360);
      final enBuf = StringBuffer();
      final zhBuf = StringBuffer();
      String fmt(int ms) {
        final s = ms ~/ 1000;
        final milli = ms % 1000;
        return '00:${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')},${milli.toString().padLeft(3, '0')}';
      }

      for (var i = 0; i < 5; i++) {
        final sStart = 5000 + i * 6000;
        final sEnd = sStart + 2200;
        for (var f = sStart ~/ 100; f < sEnd ~/ 100; f++) {
          levels[f] = 220;
        }
        enBuf.writeln('${i + 1}\n${fmt(sStart - 1500)} --> ${fmt(sEnd - 1500)}\nLine $i\n');
        zhBuf.writeln('${i + 1}\n${fmt(sStart + 2000)} --> ${fmt(sEnd + 2000)}\n中文 $i\n');
      }

      final repo = SubtitleRepository(db: db);
      await repo.bindLocalSubtitle(
        mediaId: 'm-audio-align',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enBuf.toString())),
        fileName: 'en.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm-audio-align',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhBuf.toString())),
        fileName: 'zh.srt',
      );
      final initial = (await repo.loadAlignedTrack('m-audio-align')).valueOrNull!;
      final request = PlayerLaunchRequest(
        mediaId: 'm-audio-align',
        title: 'Audio Align Video',
        sourceScheme: 'local',
        sourceUri: '/tmp/audio_align.mp4',
        cues: initial.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false),
      );

      final fakeEnvExtractor = _FakeEnvelopeExtractor(
        AudioSpeechEnvelope(frameMs: 100, levels: levels),
      );
      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideDb: db,
          envelopeExtractor: fakeEnvExtractor,
        ),
      );
      await tester.pumpAndSettle();

      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('sub_auto_align_btn')));
      await tester.pumpAndSettle();

      final pBinding = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-audio-align' && b.slot == 'primary_target')
          .single;
      expect((pBinding.offsetMs - 1500).abs(), lessThanOrEqualTo(100));

      await tester.tap(find.byKey(const ValueKey<String>('sub_mgr_close_btn')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('sub_auto_align_btn')));
      await tester.pumpAndSettle();

      final sBinding = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-audio-align' && b.slot == 'secondary_native')
          .single;
      expect((sBinding.offsetMs + 2000).abs(), lessThanOrEqualTo(100));
    });

    testWidgets(
        'shows persistent inline status caption and overlay toast on unreliable auto-align, cleared by manual nudge',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-flat-align',
              mediaType: 'video',
              title: 'Flat Audio Video',
              sourceScheme: 'local',
              sourceUri: '/tmp/flat_audio.mp4',
              updatedAt: now,
            ),
          );

      final repo = SubtitleRepository(db: db);
      const enSrt = '1\n00:00:01,000 --> 00:00:04,000\nHello world!\n';
      await repo.bindLocalSubtitle(
        mediaId: 'm-flat-align',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'en.srt',
      );
      final initial = (await repo.loadAlignedTrack('m-flat-align')).valueOrNull!;
      final request = PlayerLaunchRequest(
        mediaId: 'm-flat-align',
        title: 'Flat Audio Video',
        sourceScheme: 'local',
        sourceUri: '/tmp/flat_audio.mp4',
        cues: initial.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false),
      );

      final flatExtractor = _FakeEnvelopeExtractor(
        AudioSpeechEnvelope(frameMs: 100, levels: Uint8List(300)),
      );
      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideDb: db,
          envelopeExtractor: flatExtractor,
        ),
      );
      await tester.pumpAndSettle();

      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('sub_auto_align_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('sub_align_status_text')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('echo_overlay_toast')),
        findsOneWidget,
      );
      expect(find.text('音频特征不足以自动对齐，请手动微调'), findsNWidgets(2));

      // Dismiss overlay toast cleanly; inline caption stays visible.
      await tester.tap(find.byKey(const ValueKey<String>('echo_overlay_toast_close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('echo_overlay_toast')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('sub_align_status_text')),
        findsOneWidget,
      );

      // Manual nudge clears the inline alignment status caption.
      await tester.tap(find.byKey(const ValueKey<String>('sub_offset_plus_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sub_align_status_text')),
        findsNothing,
      );
    });
  });
}

final class _FakeEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  const _FakeEnvelopeExtractor(this._envelope);

  final AudioSpeechEnvelope _envelope;

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    return Ok<AudioSpeechEnvelope, EchoError>(_envelope);
  }
}
