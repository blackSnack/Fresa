import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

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
  late InMemorySubtitleRepository repo;
  late InMemoryServiceProviderStore store;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    repo = InMemorySubtitleRepository();
    store = InMemoryServiceProviderStore();
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Widget buildHarness({
    required PlayerLaunchRequest request,
    InMemorySubtitleRepository? overrideRepo,
    InMemoryServiceProviderStore? overrideStore,
    LocalSubtitlePicker? picker,
    ServiceProviderRegistry? providerRegistry,
    MediaAudioEnvelopeExtractor? envelopeExtractor,
    LanguagePackRegistry? languagePackRegistry,
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: [
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        languagePackRegistryProvider.overrideWithValue(
          languagePackRegistry ?? LanguagePackRegistry.defaults(),
        ),
        subtitleRepositoryProvider.overrideWithValue(overrideRepo ?? repo),
        playerServiceProviderStoreProvider
            .overrideWithValue(overrideStore ?? store),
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
        deviceClass: deviceClass,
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

  void expectEmptySubtitleTextOnly(WidgetTester tester) {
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
    expect(find.text('本地外挂字幕'), findsNothing);
    expect(find.text('在线检索字幕'), findsNothing);
    expect(find.text('AI 生成字幕'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('empty_sub_ai_progress')),
      findsNothing,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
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
        primaryLanguageCode: 'en',
        primaryTrackBindingId: 'bind-m-mode',
        effectiveSubtitleDigest: 'digest-m-mode',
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
        '#229 unsubtitled state shows text only without 3 shortcut buttons across desktop/mobile, while track manager retains local/online/AI entries',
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
        buildHarness(
          request: request,
          overrideRepo: repo,
          providerRegistry: ServiceProviderRegistry(),
        ),
      );
      await tester.pumpAndSettle();

      expectEmptySubtitleTextOnly(tester);
      // No ElevatedButton/OutlinedButton/FilledButton inside subtitle stage.
      final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      expect(
        find.descendant(of: stage, matching: find.byType(OutlinedButton)),
        findsNothing,
      );
      expect(
        find.descendant(of: stage, matching: find.byType(FilledButton)),
        findsNothing,
      );

      // Existing track manager entry (secondary-tap on subtitle stage) still
      // opens SubtitleTrackManagerSheet with local import, online search, and
      // honest AI unavailable notice.
      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('sub_import_local_btn')),
          matching: find.text('本地外挂字幕'),
        ),
        findsOneWidget,
      );
      expect(find.text('导入本地字幕'), findsNothing);

      // Online search dialog still opens from track manager.
      final onlineFallbackBtn =
          find.byKey(const ValueKey<String>('sub_online_fallback_btn'));
      await tester.ensureVisible(onlineFallbackBtn);
      await tester.tap(onlineFallbackBtn);
      await tester.pumpAndSettle();
      expect(find.byType(OnlineSubtitleSearchDialog), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('online_sub_close_btn')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('online_sub_close_btn')),
      );
      await tester.pumpAndSettle();
      assertNoWhisperCopy(tester);

      // AI subtitle entry in track manager still reports honest unavailable notice.
      final aiBtn = find.byKey(const ValueKey<String>('sub_ai_gen_btn'));
      await tester.ensureVisible(aiBtn);
      expect(
        find.descendant(of: aiBtn, matching: find.text('AI 生成字幕')),
        findsOneWidget,
      );
      await tester.tap(aiBtn);
      await tester.pump();
      expect(find.text('AI 生成字幕：未安装 / 本阶段不提供'), findsOneWidget);
      assertNoWhisperCopy(tester);

      // Close track manager.
      await tester.tap(find.byKey(const ValueKey<String>('sub_mgr_close_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('sub_mgr_close_btn')));
      await tester.pumpAndSettle();

      // Phone portrait (390x844) empty state also shows text only.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideRepo: repo,
          providerRegistry: ServiceProviderRegistry(),
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expectEmptySubtitleTextOnly(tester);
    });

    testWidgets(
        'nudges secondary track delay by ±0.1s and persists offsetMs',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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

      await tester.pumpWidget(buildHarness(request: request, overrideRepo: repo));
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

      var bindings = repo
          .activeBindingsFor('m-offset')
          .where((b) => b.slot == SubtitleSlot.secondaryNative)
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

      bindings = repo
          .activeBindingsFor('m-offset')
          .where((b) => b.slot == SubtitleSlot.secondaryNative)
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
      final primaryBinding = repo
          .activeBindingsFor('m-offset')
          .where((b) => b.slot == SubtitleSlot.primaryTarget)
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
          overrideRepo: repo,
          picker: () async => LocalSubtitlePick(
            fileName: 'bilingual_demo.srt',
            bytes: Uint8List.fromList(utf8.encode(mixedSrt)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expectEmptySubtitleTextOnly(tester);

      // Open Track Manager from the existing subtitle stage entry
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

      // Verify dual bindings & searchable cue index
      final bindings = repo.activeBindingsFor('m-bilingual');
      expect(bindings, hasLength(2));
      expect(
        bindings.map((b) => b.slot).toSet(),
        equals(<SubtitleSlot>{
          SubtitleSlot.primaryTarget,
          SubtitleSlot.secondaryNative,
        }),
      );

      final hits = repo.searchCues('Snail');
      expect(hits, hasLength(1));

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
          overrideRepo: repo,
          providerRegistry: registry,
        ),
      );
      await tester.pumpAndSettle();
      expectEmptySubtitleTextOnly(tester);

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
      expect(repo.searchCues('Dreams'), hasLength(1));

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
          overrideRepo: repo,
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

      final pBinding = repo
          .activeBindingsFor('m-audio-align')
          .where((b) => b.slot == SubtitleSlot.primaryTarget)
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

      final sBinding = repo
          .activeBindingsFor('m-audio-align')
          .where((b) => b.slot == SubtitleSlot.secondaryNative)
          .single;
      expect((sBinding.offsetMs + 2000).abs(), lessThanOrEqualTo(100));
    });

    testWidgets(
        'shows single top overlay toast on unreliable auto-align with zero inline error or layout shift',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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
          overrideRepo: repo,
          envelopeExtractor: flatExtractor,
        ),
      );
      await tester.pumpAndSettle();

      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();
      final alignBtn = find.byKey(const ValueKey<String>('sub_auto_align_btn'));
      final importLocalBtn =
          find.byKey(const ValueKey<String>('sub_import_local_btn'));
      final beforeTopLeft = tester.getTopLeft(importLocalBtn);

      await tester.tap(alignBtn);
      await tester.pumpAndSettle();

      // #264: single top toast only, zero inline error text, zero layout shift.
      expect(
        find.byKey(const ValueKey<String>('sub_align_status_text')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('echo_overlay_toast')),
        findsOneWidget,
      );
      expect(find.text('音频特征不足以自动对齐，请手动微调'), findsOneWidget);
      expect(tester.getTopLeft(importLocalBtn), beforeTopLeft);

      // Dismiss overlay toast cleanly; layout stays fixed.
      await tester
          .tap(find.byKey(const ValueKey<String>('echo_overlay_toast_close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('echo_overlay_toast')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('sub_align_status_text')),
        findsNothing,
      );
      expect(tester.getTopLeft(importLocalBtn), beforeTopLeft);

      // Manual nudge still works without layout shift.
      await tester
          .tap(find.byKey(const ValueKey<String>('sub_offset_plus_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sub_align_status_text')),
        findsNothing,
      );
      expect(tester.getTopLeft(importLocalBtn), beforeTopLeft);
    });
  });

  group('Issue #208: registry-driven Track Manager language selector', () {
    const syntheticFrenchPack = BaseLanguagePack(
      code: 'fr',
      displayNameZh: '法语',
      nativeName: 'Français',
      hasSemanticSupport: false,
      audioTagAliases: <String>{'fr', 'fra', 'fre', 'french'},
      subtitleTagAliases: <String>{'fr', 'fra', 'fre', 'french'},
      dictationTokenizerMode: DictationTokenizerMode.whitespace,
      levels: <LanguageLevelEntry>[
        LanguageLevelEntry(
          cefrLevel: CefrLevel.a1,
          displayLabel: 'A1',
          descriptorZh: '入门',
        ),
      ],
      semanticUnavailableNoticeZh: '法语离线语义包暂未安装。',
    );

    const builtInLabels = <String>['英语', '西班牙语', '日语', '中文', '韩语'];

    Future<ServiceProviderRegistry> registerMemoryTranslator({
      required List<String> capturedTargetLanguages,
    }) async {
      await store.ensureSeededAndMigrated();
      await store.saveInstance(
        const ServiceProviderInstance(
          instanceId: 'mem_tx_208',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: '测试翻译源',
          enabled: true,
          priority: 1,
        ),
      );
      final registry = ServiceProviderRegistry();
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
          translateHandler: (_, targetLang, items, __) async {
            capturedTargetLanguages.add(targetLang);
            return Ok<GatewayTranslationResponse, EchoError>(
              GatewayTranslationResponse(
                translations: items
                    .map(
                      (i) => GatewayTranslationCue(
                        index: i.index,
                        text: '[$targetLang] ${i.text}',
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
      return registry;
    }

    testWidgets(
        'renders all 5 built-in languages on primary & secondary slots and passes es to Smart Translation',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const enSrt = '1\n00:00:01,000 --> 00:00:04,000\nHello world!\n';
      await repo.bindLocalSubtitle(
        mediaId: 'm-208-es',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'en.srt',
      );
      final capturedTargets = <String>[];
      final providerRegistry = await registerMemoryTranslator(
        capturedTargetLanguages: capturedTargets,
      );
      final track = (await repo.loadAlignedTrack('m-208-es')).valueOrNull!;
      final request = PlayerLaunchRequest(
        mediaId: 'm-208-es',
        title: 'Spanish Target Test',
        sourceScheme: 'local',
        sourceUri: '/tmp/es_test.mp4',
        cues: track.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
              ),
            )
            .toList(growable: false),
      );

      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideRepo: repo,
          providerRegistry: providerRegistry,
        ),
      );
      await tester.pumpAndSettle();

      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();

      for (final label in builtInLabels) {
        expect(find.text(label), findsOneWidget);
      }

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();

      for (final label in builtInLabels) {
        expect(find.text(label), findsOneWidget);
      }

      final esOption = find.text('西班牙语');
      await tester.ensureVisible(esOption);
      await tester.tap(esOption);
      await tester.pumpAndSettle();

      final translateBtn =
          find.byKey(const ValueKey<String>('sub_smart_translate_btn'));
      await tester.ensureVisible(translateBtn);
      await tester.tap(translateBtn);
      await tester.pumpAndSettle();

      expect(capturedTargets, <String>['es']);
      expect(find.text('智能翻译已完成'), findsOneWidget);
    });

    testWidgets(
        'exposes synthetic 6th pack (fr) from registry, passes fr callback, and falls back when track language is absent',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const enSrt = '1\n00:00:01,000 --> 00:00:04,000\nGood morning!\n';
      const deSrt = '1\n00:00:01,000 --> 00:00:04,000\nGuten Morgen!\n';
      await repo.bindLocalSubtitle(
        mediaId: 'm-208-fr',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'en.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm-208-fr',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'de',
        bytes: Uint8List.fromList(utf8.encode(deSrt)),
        fileName: 'de.srt',
      );
      final capturedTargets = <String>[];
      final providerRegistry = await registerMemoryTranslator(
        capturedTargetLanguages: capturedTargets,
      );
      final extendedRegistry =
          LanguagePackRegistry.defaults().withPack(syntheticFrenchPack);
      final track = (await repo.loadAlignedTrack('m-208-fr')).valueOrNull!;
      final request = PlayerLaunchRequest(
        mediaId: 'm-208-fr',
        title: 'Synthetic Sixth Pack Test',
        sourceScheme: 'local',
        sourceUri: '/tmp/fr_test.mp4',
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

      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideRepo: repo,
          providerRegistry: providerRegistry,
          languagePackRegistry: extendedRegistry,
        ),
      );
      await tester.pumpAndSettle();

      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();

      for (final label in <String>[...builtInLabels, '法语']) {
        expect(find.text(label), findsOneWidget);
      }

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();

      for (final label in <String>[...builtInLabels, '法语']) {
        expect(find.text(label), findsOneWidget);
      }

      // Secondary track language 'de' is not registered, so fallback prefers
      // the secondary-slot default ('zh') when present in the registry.
      final translateBtn =
          find.byKey(const ValueKey<String>('sub_smart_translate_btn'));
      await tester.ensureVisible(translateBtn);
      await tester.tap(translateBtn);
      await tester.pumpAndSettle();
      expect(capturedTargets, <String>['zh']);

      // Selecting synthetic 6th pack 'fr' passes 'fr' to translation callback.
      final frOption = find.text('法语');
      await tester.ensureVisible(frOption);
      await tester.tap(frOption);
      await tester.pumpAndSettle();
      await tester.ensureVisible(translateBtn);
      await tester.tap(translateBtn);
      await tester.pumpAndSettle();
      expect(capturedTargets, <String>['zh', 'fr']);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'normalizes region subtag and casing (es-ES / zh-Hans) without resetting to fallback',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const enSrt = '1\n00:00:01,000 --> 00:00:04,000\nHola!\n';
      const esSrt = '1\n00:00:01,000 --> 00:00:04,000\n¡Hola!\n';
      await repo.bindLocalSubtitle(
        mediaId: 'm-208-subtag',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'en.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm-208-subtag',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'es-ES',
        bytes: Uint8List.fromList(utf8.encode(esSrt)),
        fileName: 'es-ES.srt',
      );
      final capturedTargets = <String>[];
      final providerRegistry = await registerMemoryTranslator(
        capturedTargetLanguages: capturedTargets,
      );
      final track = (await repo.loadAlignedTrack('m-208-subtag')).valueOrNull!;
      final request = PlayerLaunchRequest(
        mediaId: 'm-208-subtag',
        title: 'Subtag Test',
        sourceScheme: 'local',
        sourceUri: '/tmp/subtag.mp4',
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

      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideRepo: repo,
          providerRegistry: providerRegistry,
        ),
      );
      await tester.pumpAndSettle();

      await _openTrackManagerFromSubtitleStage(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();

      final translateBtn =
          find.byKey(const ValueKey<String>('sub_smart_translate_btn'));
      await tester.ensureVisible(translateBtn);
      await tester.tap(translateBtn);
      await tester.pumpAndSettle();
      expect(capturedTargets, <String>['es']);
      expect(tester.takeException(), isNull);
    });

    for (final preset in <({
      String name,
      DeviceClass deviceClass,
      Size size,
    })>[
      (
        name: 'Desktop 1280x800',
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        size: const Size(1280, 800),
      ),
      (
        name: 'iPhone 390x844 bottom sheet',
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        size: const Size(390, 844),
      ),
      (
        name: 'iPad Slide Over 375x1024',
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
        size: const Size(375, 1024),
      ),
    ]) {
      testWidgets(
          'renders 5+1 packs without overflow or truncation (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final extendedRegistry =
            LanguagePackRegistry.defaults().withPack(syntheticFrenchPack);
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              languagePackRegistryProvider.overrideWithValue(extendedRegistry),
              subtitleRepositoryProvider.overrideWithValue(repo),
              playerServiceProviderStoreProvider.overrideWithValue(store),
              playerServiceProviderRegistryProvider.overrideWithValue(
                ServiceProviderRegistry(),
              ),
              playerSubtitleSearchAggregatorProvider.overrideWithValue(
                SubtitleSearchAggregator(),
              ),
            ],
            child: EchoDeviceClassScope(
              deviceClass: preset.deviceClass,
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: Scaffold(
                  body: Builder(
                    builder: (context) => ElevatedButton(
                      key: const ValueKey<String>('open_208_sheet_btn'),
                      onPressed: () => showEchoModal<void>(
                        context: context,
                        maxWidth: 520,
                        maxHeightFactor: 0.9,
                        builder: (_) => SubtitleTrackManagerSheet(
                          mediaId: 'm-208-layout',
                          repository: PlayerSubtitleTrackFacade(repo),
                          pickLocalSubtitle: () async => null,
                          onTrackUpdated: (_) {},
                        ),
                      ),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('open_208_sheet_btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();

        for (final label in <String>[...builtInLabels, '法语']) {
          final optionFinder = find.text(label);
          await tester.ensureVisible(optionFinder);
          await tester.pumpAndSettle();
          expect(optionFinder, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(optionFinder);
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: 'Label "$label" should not truncate on ${preset.name}',
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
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
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    return Ok<AudioSpeechEnvelope, EchoError>(_envelope);
  }
}
