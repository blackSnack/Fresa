import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

Future<void> _openTrackManager(WidgetTester tester) async {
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

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 40));
    repo = InMemorySubtitleRepository();
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Future<void> seedMedia(String mediaId, {String title = 'Test Media'}) async {}

  Widget buildHarness({
    required Widget child,
    InMemorySubtitleRepository? subtitleRepo,
    SubtitleSnapshotPort? snapshotPort,
    StudyLibraryId libraryId = StudyLibraryId.en,
    LocalSubtitlePicker? picker,
    MediaAudioEnvelopeExtractor? envelopeExtractor,
    VideoRenderSurface? renderSurface,
    VideoSurfaceWidgetBuilder? surfaceBuilder,
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      key: UniqueKey(),
      overrides: [
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        languagePackRegistryProvider
            .overrideWithValue(LanguagePackRegistry.defaults()),
        playerActiveLibraryIdProvider.overrideWith((_) => libraryId),
        clipTimelineStrategyProvider.overrideWithValue(
          const MagneticClipTimelineStrategy(),
        ),
        frameThumbnailPortProvider.overrideWithValue(
          InMemoryFrameThumbnailPort(),
        ),
        if (subtitleRepo != null)
          subtitleRepositoryProvider.overrideWithValue(subtitleRepo),
        if (snapshotPort != null)
          playerSubtitleSnapshotPortProvider.overrideWithValue(snapshotPort),
        if (picker != null)
          localSubtitlePickerProvider.overrideWithValue(picker),
        if (envelopeExtractor != null)
          playerAudioEnvelopeExtractorProvider
              .overrideWithValue(envelopeExtractor),
        if (renderSurface != null)
          playerVideoRenderSurfaceProvider.overrideWithValue(renderSurface),
        if (surfaceBuilder != null)
          videoSurfaceWidgetBuilderProvider.overrideWithValue(surfaceBuilder),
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

  group('Phase 2 #153: Track Manager explicit audio alignment & unknown lang',
      () {
    testWidgets(
      'extractor Err and unreliable Err fail explicitly without calling autoAlignSecondaryTrack; explicit estimate button works and clears stale timeline_map',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-align-explicit', title: 'Align Explicit');

        const enSrt =
            '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n'
            '2\n00:00:05,000 --> 00:00:07,000\nSecond line.\n';
        const zhSrt =
            '1\n00:00:02,000 --> 00:00:04,000\n你好世界。\n'
            '2\n00:00:06,000 --> 00:00:08,000\n第二行。\n';

        await repo.bindLocalSubtitle(
          mediaId: 'm-align-explicit',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(enSrt)),
          fileName: 'align.en.srt',
        );
        await repo.bindLocalSubtitle(
          mediaId: 'm-align-explicit',
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(utf8.encode(zhSrt)),
          fileName: 'align.zh.srt',
        );

        final secondaryBinding = repo
            .activeBindingsFor('m-align-explicit')
            .singleWhere((b) => b.slot == SubtitleSlot.secondaryNative);
        secondaryBinding.offsetMs = 400;
        final timelineKey = 'subtitle.timeline_map.${secondaryBinding.id}';
        repo.setTimelineMap(
          secondaryBinding.id,
          const SubtitleTimelineMap(
            scale: 1.0,
            segments: <SubtitleTimelineSegment>[
              SubtitleTimelineSegment(
                startCueIndex: 0,
                endCueIndex: 1,
                offsetMs: 250,
              ),
            ],
          ),
        );

        final track =
            (await repo.loadAlignedTrack('m-align-explicit')).valueOrNull!;
        final request = PlayerLaunchRequest(
          mediaId: 'm-align-explicit',
          title: 'Align Explicit',
          sourceScheme: 'local',
          sourceUri: '/tmp/m-align-explicit.mp4',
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

        var updatedCount = 0;
        const failingExtractor = _FakeEnvelopeExtractor(
          Err<AudioSpeechEnvelope, EchoError>(
            EchoError(
              code: EchoErrorCode.resourceUnavailable,
              message: '测试音频提取失败',
            ),
          ),
        );

        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            envelopeExtractor: failingExtractor,
            child: IntensivePlayerView(
              request: request,
              onBack: () {},
              onTrackUpdated: (_) => updatedCount++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _openTrackManager(tester);
        // Level-1 overview MUST NOT show delay values/controls or estimate button (#152).
        expect(find.text('延迟时间'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('sub_offset_value')),
          findsNothing,
        );
        expect(
          find.byKey(
            const ValueKey<String>('sub_estimate_secondary_from_primary_btn'),
          ),
          findsNothing,
        );

        // Primary slot detail MUST NOT show the secondary-only estimate button.
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_primary_slot_card')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('sub_estimate_secondary_from_primary_btn'),
          ),
          findsNothing,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();

        // Enter secondary slot detail and trigger auto-align -> extractor Err.
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();
        // #265: secondary slot MUST NOT show standalone estimate button.
        expect(
          find.byKey(
            const ValueKey<String>('sub_estimate_secondary_from_primary_btn'),
          ),
          findsNothing,
        );
        final secAlignBtn =
            find.byKey(const ValueKey<String>('sub_auto_align_btn'));
        final secImportBtn =
            find.byKey(const ValueKey<String>('sub_import_local_btn'));
        final secBeforeTopLeft = tester.getTopLeft(secImportBtn);
        await tester.tap(secAlignBtn);
        await tester.pumpAndSettle();

        // #264: single top toast only, no duplicate inline status caption.
        expect(
          find.byKey(const ValueKey<String>('sub_align_status_text')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('echo_overlay_toast')),
          findsOneWidget,
        );
        expect(find.text('测试音频提取失败'), findsOneWidget);
        expect(tester.getTopLeft(secImportBtn), secBeforeTopLeft);
        expect(updatedCount, 0);
        final afterErrBinding = repo.bindings
            .singleWhere((b) => b.id == secondaryBinding.id);
        expect(afterErrBinding.offsetMs, 400);
        expect(repo.settings[timelineKey], isNotNull);

        // Close the modal route opened from IntensivePlayerView before mounting standalone sheet.
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();

        // Now test unreliable Err from autoAlignTrackWithAudio.
        final flatExtractor = _FakeEnvelopeExtractor(
          Ok<AudioSpeechEnvelope, EchoError>(
            AudioSpeechEnvelope(frameMs: 100, levels: Uint8List(300)),
          ),
        );
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            envelopeExtractor: flatExtractor,
            child: SubtitleTrackManagerSheet(
              key: const ValueKey<String>('sheet_unreliable'),
              mediaId: 'm-align-explicit',
              repository: PlayerSubtitleTrackFacade(repo),
              sourceUri: '/tmp/m-align-explicit.mp4',
              pickLocalSubtitle: () async => null,
              onTrackUpdated: (_) => updatedCount++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_auto_align_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('sub_align_status_text')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('echo_overlay_toast')),
          findsOneWidget,
        );
        expect(find.text('音频特征不足以自动对齐，请手动微调'), findsOneWidget);
        expect(updatedCount, 0);
        final afterUnreliable = repo.bindings
            .singleWhere((b) => b.id == secondaryBinding.id);
        expect(afterUnreliable.offsetMs, 400);
        expect(repo.settings[timelineKey], isNotNull);

        // #265 / #153: standalone UI button is removed, while the underlying
        // repository port capability remains intact and clears stale timeline_map.
        expect(
          find.byKey(
            const ValueKey<String>('sub_estimate_secondary_from_primary_btn'),
          ),
          findsNothing,
        );
        final directEstimate =
            await repo.autoAlignSecondaryTrack('m-align-explicit');
        expect(directEstimate.isOk, isTrue);
        expect(repo.settings[timelineKey], isNull);
        final afterEstimate = repo.bindings
            .singleWhere((b) => b.id == secondaryBinding.id);
        expect(afterEstimate.offsetMs, -1000);
      },
    );

    testWidgets(
      'local import with unknown filename binds as und, shows 未知语种, and dismissing bilingual dialog aborts without binding',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-import-und', title: 'Unknown Lang');

        const bilingualSrt = '''
1
00:00:00,500 --> 00:00:03,000
Hello world!
你好世界！
''';

        // 1. Dismiss bilingual split dialog -> aborts cleanly with 0 bindings.
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            child: SubtitleTrackManagerSheet(
              mediaId: 'm-import-und',
              repository: PlayerSubtitleTrackFacade(repo),
              pickLocalSubtitle: () async => LocalSubtitlePick(
                fileName: 'mystery_bilingual.srt',
                bytes: Uint8List.fromList(utf8.encode(bilingualSrt)),
              ),
              onTrackUpdated: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('sub_primary_slot_card')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_import_local_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('检测到双语字幕'), findsOneWidget);

        // Dismiss the AlertDialog by popping without true/false (returns null).
        final dialogNavigator = Navigator.of(
          tester.element(find.text('检测到双语字幕')),
        );
        dialogNavigator.pop();
        await tester.pumpAndSettle();

        final afterDismiss = repo.bindingsFor('m-import-und');
        expect(afterDismiss, isEmpty);

        // 2. Confirm single-track import with unknown filename -> languageCode strictly 'und'.
        await seedMedia('m-import-und-2', title: 'Unknown Caption');
        const singleSrt =
            '1\n00:00:00,500 --> 00:00:03,000\nHola amigos.\n';
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            child: SubtitleTrackManagerSheet(
              key: const ValueKey<String>('sheet_und_2'),
              mediaId: 'm-import-und-2',
              repository: PlayerSubtitleTrackFacade(repo),
              pickLocalSubtitle: () async => LocalSubtitlePick(
                fileName: 'unknown_caption.srt',
                bytes: Uint8List.fromList(utf8.encode(singleSrt)),
              ),
              onTrackUpdated: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('sub_primary_slot_card')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_import_local_btn')),
        );
        await tester.pumpAndSettle();

        final boundPrimary = repo.activeBindingsFor('m-import-und-2').single;
        expect(boundPrimary.languageCode, 'und');
        expect(find.textContaining('未知语种'), findsWidgets);
        for (final text in tester.widgetList<Text>(find.byType(Text))) {
          expect(text.data ?? '', isNot(contains('UND')));
        }
      },
    );
  });

  group('Phase 2 #153: language mismatch gating & snapshot parity', () {
    testWidgets(
      'mismatch banner pauses vocab analysis & flashcard creation in player, phone popover, fullscreen & SentenceStudySheet while playback/AB loop work; switching to matched resumes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-mismatch', title: 'Mismatch Video');
        const esSrt = '1\n00:00:00,500 --> 00:00:04,500\nAdorable amigo.\n';
        const enSrt =
            '1\n00:00:00,500 --> 00:00:04,500\nHello adorable friend.\n';

        await repo.bindLocalSubtitle(
          mediaId: 'm-mismatch',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'es',
          bytes: Uint8List.fromList(utf8.encode(esSrt)),
          fileName: 'clip.es.srt',
        );
        await repo.bindLocalSubtitle(
          mediaId: 'm-mismatch',
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(
            utf8.encode('1\n00:00:00,500 --> 00:00:04,500\n可爱的朋友。\n'),
          ),
          fileName: 'clip.zh.srt',
        );

        final mismatchSnap = (await repo.loadEffectiveSnapshot(
          StudyLibraryId.en,
          'm-mismatch',
        ))
            .valueOrNull!;
        expect(
          mismatchSnap.primaryLanguageMatchStatus,
          SubtitleLanguageMatchStatus.mismatch,
        );

        final request = PlayerLaunchRequest(
          mediaId: 'm-mismatch',
          title: 'Mismatch Video',
          sourceScheme: 'local',
          sourceUri: '/tmp/m-mismatch.mp4',
          primaryLanguageCode: mismatchSnap.primaryLanguageCode,
          primarySlotLabel: mismatchSnap.primarySlotLabel,
          secondarySlotLabel: mismatchSnap.secondarySlotLabel,
          secondaryOffsetMs: mismatchSnap.secondaryOffsetMs,
          primaryLanguageMatchStatus: mismatchSnap.primaryLanguageMatchStatus,
          cues: mismatchSnap.cues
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

        // 1. Desktop IntensivePlayerView in mismatch mode.
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            picker: () async => LocalSubtitlePick(
              fileName: 'clip.en.srt',
              bytes: Uint8List.fromList(utf8.encode(enSrt)),
            ),
            child: IntensivePlayerView(
              request: request,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('player_language_mismatch_banner')),
          findsOneWidget,
        );
        // No CEFR badge on subtitle stage during mismatch.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('C1'),
          ),
          findsNothing,
        );
        // Subtitles and AB loop button remain active.
        expect(find.text('Adorable'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('player_loop_btn')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('player_loop_btn')),
        );
        await tester.pump();
        expect(fakeEngine.currentState.abLoop, isNotNull);

        // Tapping a word shows dictionary card with disabled flashcard button.
        await tester.tap(find.text('Adorable'));
        await tester.pumpAndSettle();
        final desktopAddBtn = tester.widget<FilledButton>(
          find.byKey(const ValueKey<String>('add_word_flashcard_btn')),
        );
        expect(desktopAddBtn.onPressed, isNull);
        expect(find.text('已暂停收入闪卡'), findsOneWidget);

        // Switching primary subtitle to matched 'en' clears banner and resumes analysis!
        await _openTrackManager(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_primary_slot_card')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_import_local_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('player_language_mismatch_banner')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('C1'),
          ),
          findsOneWidget,
        );
        final matchedAddBtn = tester.widget<FilledButton>(
          find.byKey(const ValueKey<String>('add_word_flashcard_btn')),
        );
        expect(matchedAddBtn.onPressed, isNotNull);

        // 2. FullscreenPlayerOverlay in mismatch mode.
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            child: FullscreenPlayerOverlay(
              key: const ValueKey<String>('fs_mismatch'),
              request: request,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('fullscreen_language_mismatch_banner'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Adorable'));
        await tester.pumpAndSettle();
        final fsAddBtn = tester.widget<EchoPillButton>(
          find.byKey(
            const ValueKey<String>('fullscreen_add_word_flashcard_btn'),
          ),
        );
        expect(fsAddBtn.onTap, isNull);

        // 3. Phone portrait popover in mismatch mode.
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            child: IntensivePlayerView(
              key: const ValueKey<String>('phone_mismatch'),
              request: request,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('player_language_mismatch_banner')),
          findsOneWidget,
        );
        await tester.tap(find.text('Adorable'));
        await tester.pumpAndSettle();
        final phoneAddBtn = tester.widget<FilledButton>(
          find.byKey(const ValueKey<String>('phone_add_word_flashcard_btn')),
        );
        expect(phoneAddBtn.onPressed, isNull);
        expect(find.text('已暂停加入闪卡'), findsOneWidget);
        await tester.binding.setSurfaceSize(const Size(1280, 800));

        // 4. SentenceStudySheet in mismatch mode.
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            child: SentenceStudySheet(
              cue: request.cues.first,
              mediaId: request.mediaId,
              languageCode: request.primaryLanguageCode ?? 'und',
              isPrimaryLanguageMismatch: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('sentence_study_mismatch_notice')),
          findsOneWidget,
        );
        expect(find.text('+ 闪卡'), findsNothing);
      },
    );

    testWidgets(
      'fullscreen onTrackUpdated propagates secondarySlotLabel/secondaryOffsetMs and preserves all #152 fields across IntensivePlayerView',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-fs-sync', title: 'Fullscreen Sync');
        const enSrt =
            '1\n00:00:01,000 --> 00:00:04,000\nHello adorable world.\n';
        const zhSrt = '1\n00:00:01,000 --> 00:00:04,000\n你好可爱世界。\n';
        await repo.bindLocalSubtitle(
          mediaId: 'm-fs-sync',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(enSrt)),
          fileName: 'fs.en.srt',
        );
        await repo.bindLocalSubtitle(
          mediaId: 'm-fs-sync',
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(utf8.encode(zhSrt)),
          fileName: 'fs.zh.srt',
        );
        final snap = (await repo.loadEffectiveSnapshot(
          StudyLibraryId.en,
          'm-fs-sync',
        ))
            .valueOrNull!;

        final initialRequest = PlayerLaunchRequest(
          mediaId: 'm-fs-sync',
          title: 'Fullscreen Sync',
          sourceScheme: 'local',
          sourceUri: '/tmp/m-fs-sync.mp4',
          primaryLanguageCode: snap.primaryLanguageCode,
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: snap.secondaryOffsetMs,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          containerId: 'series-42',
          skipIntroMs: 12000,
          skipOutroMs: 18000,
          nextEpisodeId: 'm-fs-sync-ep2',
          autoAdvanceFromPreviousOutro: true,
          cues: snap.cues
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

        AlignedSubtitleTrack? forwardedTrack;
        Widget Function(BuildContext, VoidCallback)? capturedOverlayBuilder;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            renderSurface: FakeVideoRenderSurface(),
            surfaceBuilder: (context, surface, overlayBuilder) {
              capturedOverlayBuilder = overlayBuilder;
              return const ColoredBox(color: Colors.black);
            },
            child: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return IntensivePlayerView(
                  request: initialRequest,
                  onBack: () {},
                  onTrackUpdated: (t) => forwardedTrack = t,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(capturedOverlayBuilder, isNotNull);

        // Open the fullscreen overlay produced by IntensivePlayerView.
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            renderSurface: FakeVideoRenderSurface(),
            surfaceBuilder: (context, surface, overlayBuilder) =>
                overlayBuilder(context, () {}),
            child: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return IntensivePlayerView(
                  request: initialRequest,
                  onBack: () {},
                  onTrackUpdated: (t) => forwardedTrack = t,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open subtitle settings drawer via shortcut 'S' or CC icon.
        final ccButton = find.text('CC');
        expect(ccButton, findsOneWidget);
        await tester.tap(ccButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('轨道与同步'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
        );
        await tester.pumpAndSettle();

        expect(forwardedTrack, isNotNull);
        expect(forwardedTrack!.secondaryOffsetMs, 100);

        final updatedReq = capturedRef
            .read(intensivePlayerControllerProvider(initialRequest))
            .launchRequest;
        expect(updatedReq.secondaryOffsetMs, 100);
        expect(updatedReq.secondarySlotLabel, '副字幕 · zh');
        expect(updatedReq.containerId, 'series-42');
        expect(updatedReq.skipIntroMs, 12000);
        expect(updatedReq.skipOutroMs, 18000);
        expect(updatedReq.nextEpisodeId, 'm-fs-sync-ep2');
        expect(updatedReq.autoAdvanceFromPreviousOutro, isTrue);
      },
    );

    testWidgets(
      'normal player, fullscreen player, single-cue study, and magnetic clipper show exact same snapshot cues and timestamps',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-parity', title: 'Parity Video');
        const enSrt =
            '1\n00:00:01,000 --> 00:00:04,000\nOriginal cue text.\n';
        const zhSrt = '1\n00:00:01,000 --> 00:00:04,000\n原始字幕翻译。\n';
        await repo.bindLocalSubtitle(
          mediaId: 'm-parity',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(enSrt)),
          fileName: 'parity.en.srt',
        );
        await repo.bindLocalSubtitle(
          mediaId: 'm-parity',
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(utf8.encode(zhSrt)),
          fileName: 'parity.zh.srt',
        );

        final primaryBinding = repo
            .activeBindingsFor('m-parity')
            .singleWhere((b) => b.slot == SubtitleSlot.primaryTarget);
        await repo.saveCuePatch(
          StudyLibraryId.en,
          bindingId: primaryBinding.id,
          cueIndex: 0,
          startMs: 1200,
          endMs: 4200,
          editedText: 'Patched cue text.',
        );
        await repo.updateTrackOffset(
          mediaId: 'm-parity',
          slot: SubtitleSlot.primaryTarget,
          offsetMs: 300,
        );

        final snap = (await repo.loadEffectiveSnapshot(
          StudyLibraryId.en,
          'm-parity',
        ))
            .valueOrNull!;
        expect(snap.cues, hasLength(1));
        expect(snap.cues.single.text, 'Patched cue text.');
        expect(snap.cues.single.startMs, 1500);
        expect(snap.cues.single.endMs, 4500);

        final playerCues = snap.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false);
        final request = PlayerLaunchRequest(
          mediaId: 'm-parity',
          title: 'Parity Video',
          sourceScheme: 'local',
          sourceUri: '/tmp/m-parity.mp4',
          primaryLanguageCode: snap.primaryLanguageCode,
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: snap.secondaryOffsetMs,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          cues: playerCues,
        );

        // Normal player displays patched cue text.
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            child: IntensivePlayerView(request: request, onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Patched'), findsOneWidget);

        // Magnetic clipper receives the exact same cue range.
        await tester.tap(
          find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
        );
        await tester.pumpAndSettle();
        final clipper = tester.widget<MagneticClipperPanel>(
          find.byType(MagneticClipperPanel),
        );
        expect(clipper.request.cues.single.text, 'Patched cue text.');
        expect(clipper.request.cues.single.startMs, 1500);
        expect(clipper.request.cues.single.endMs, 4500);

        // Fullscreen player displays patched cue text.
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            child: FullscreenPlayerOverlay(
              key: const ValueKey<String>('fs_mismatch'),
              request: request,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Patched'), findsOneWidget);

        // Single-cue study sheet displays patched cue text.
        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            child: SentenceStudySheet(
              cue: request.cues.single,
              mediaId: request.mediaId,
              languageCode: request.primaryLanguageCode ?? 'und',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Patched cue text.'), findsOneWidget);
      },
    );

    testWidgets(
      'snapshotPort Err during Track Manager reload displays error and preserves existing cues',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-snap-err', title: 'Snap Error');
        const enSrt =
            '1\n00:00:01,000 --> 00:00:04,000\nKeep this cue.\n';
        await repo.bindLocalSubtitle(
          mediaId: 'm-snap-err',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(enSrt)),
          fileName: 'keep.en.srt',
        );
        const request = PlayerLaunchRequest(
          mediaId: 'm-snap-err',
          title: 'Snap Error',
          sourceScheme: 'local',
          sourceUri: '/tmp/m-snap-err.mp4',
          primaryLanguageCode: 'en',
          primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 1000,
              endMs: 4000,
              text: 'Keep this cue.',
            ),
          ],
        );

        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            snapshotPort: const _FailingSnapshotPort(),
            child: IntensivePlayerView(request: request, onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();

        await _openTrackManager(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_primary_slot_card')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('快照读取失败测试'), findsOneWidget);
        expect(find.text('Keep'), findsOneWidget);
      },
    );

    testWidgets(
      'open Track Manager modal applies result to replacement controller after same-media proxy rebind (#353 P2)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-rebind-modal', title: 'SMB Rebind Modal');
        const enSrt =
            '1\n00:00:01,000 --> 00:00:04,000\nHello rebind world.\n';
        const zhSrt = '1\n00:00:01,000 --> 00:00:04,000\n你好重连世界。\n';
        await repo.bindLocalSubtitle(
          mediaId: 'm-rebind-modal',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(enSrt)),
          fileName: 'rebind.en.srt',
        );
        await repo.bindLocalSubtitle(
          mediaId: 'm-rebind-modal',
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(utf8.encode(zhSrt)),
          fileName: 'rebind.zh.srt',
        );
        final snap = (await repo.loadEffectiveSnapshot(
          StudyLibraryId.en,
          'm-rebind-modal',
        ))
            .valueOrNull!;
        final initialCues = snap.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false);

        final reqPort1 = PlayerLaunchRequest(
          mediaId: 'm-rebind-modal',
          title: 'SMB Rebind Modal',
          sourceScheme: 'smb',
          sourceUri: 'http://127.0.0.1:49830/media.mp4',
          primaryLanguageCode: snap.primaryLanguageCode,
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: snap.secondaryOffsetMs,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          cues: initialCues,
        );
        final reqPort2 = PlayerLaunchRequest(
          mediaId: 'm-rebind-modal',
          title: 'SMB Rebind Modal',
          sourceScheme: 'smb',
          sourceUri: 'http://127.0.0.1:49865/media.mp4',
          primaryLanguageCode: snap.primaryLanguageCode,
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: snap.secondaryOffsetMs,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          cues: initialCues,
        );

        final requestNotifier = ValueNotifier<PlayerLaunchRequest>(reqPort1);
        addTearDown(requestNotifier.dispose);
        AlignedSubtitleTrack? forwardedTrack;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            snapshotPort: _DelegatingSnapshotPort(repo),
            child: ValueListenableBuilder<PlayerLaunchRequest>(
              valueListenable: requestNotifier,
              builder: (context, req, _) => Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  return IntensivePlayerView(
                    key: const ValueKey<String>('active_intensive_player_view'),
                    request: req,
                    onBack: () {},
                    onTrackUpdated: (t) => forwardedTrack = t,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final oldController = capturedRef.read(
          intensivePlayerControllerProvider(reqPort1).notifier,
        );
        expect(oldController.mounted, isTrue);

        // Open the subtitle Track Manager modal BEFORE proxy rebind.
        await _openTrackManager(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();

        // Simulate SMB background/foreground proxy rebind with stable view key:
        // IntensivePlayerView stays mounted, reqPort1 controller auto-disposes,
        // and reqPort2 controller becomes the live session.
        requestNotifier.value = reqPort2;
        await tester.pumpAndSettle();

        expect(oldController.mounted, isFalse);
        final liveController = capturedRef.read(
          intensivePlayerControllerProvider(reqPort2).notifier,
        );
        expect(liveController.mounted, isTrue);

        // Verify the open modal also rebound its sourceUri & audioController.
        final reboundHost = tester.widget<UnifiedTrackManagerHost>(
          find.byType(UnifiedTrackManagerHost),
        );
        expect(reboundHost.sourceUri, 'http://127.0.0.1:49865/media.mp4');
        expect(
          identical(
            reboundHost.audioController,
            liveController.audioTrackController,
          ),
          isTrue,
        );

        // Apply +100ms offset from the still-open modal.
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(forwardedTrack, isNotNull);
        expect(forwardedTrack!.secondaryOffsetMs, 100);
        final liveReq = capturedRef
            .read(intensivePlayerControllerProvider(reqPort2))
            .launchRequest;
        expect(liveReq.sourceUri, 'http://127.0.0.1:49865/media.mp4');
        expect(liveReq.secondaryOffsetMs, 100);
      },
    );

    testWidgets(
      'pending snapshot load is invalidated when request changes during same-media proxy rebind (#353 P2)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-rebind-inflight', title: 'SMB Rebind Inflight');
        const enSrt =
            '1\n00:00:01,000 --> 00:00:04,000\nHello inflight world.\n';
        const zhSrt = '1\n00:00:01,000 --> 00:00:04,000\n你好飞行世界。\n';
        await repo.bindLocalSubtitle(
          mediaId: 'm-rebind-inflight',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(enSrt)),
          fileName: 'inflight.en.srt',
        );
        await repo.bindLocalSubtitle(
          mediaId: 'm-rebind-inflight',
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(utf8.encode(zhSrt)),
          fileName: 'inflight.zh.srt',
        );
        final snap = (await repo.loadEffectiveSnapshot(
          StudyLibraryId.en,
          'm-rebind-inflight',
        ))
            .valueOrNull!;
        final initialCues = snap.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false);

        final reqPort1 = PlayerLaunchRequest(
          mediaId: 'm-rebind-inflight',
          title: 'SMB Rebind Inflight',
          sourceScheme: 'smb',
          sourceUri: 'http://127.0.0.1:49831/media.mp4',
          primaryLanguageCode: snap.primaryLanguageCode,
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: 0,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          cues: initialCues,
        );
        final reqPort2 = PlayerLaunchRequest(
          mediaId: 'm-rebind-inflight',
          title: 'SMB Rebind Inflight',
          sourceScheme: 'smb',
          sourceUri: 'http://127.0.0.1:49866/media.mp4',
          primaryLanguageCode: snap.primaryLanguageCode,
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: 0,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          cues: initialCues,
        );

        final gate = Completer<void>();
        final gatedPort = _GatedSnapshotPort(repo, gate);
        final requestNotifier = ValueNotifier<PlayerLaunchRequest>(reqPort1);
        addTearDown(requestNotifier.dispose);
        var updatedCallbacks = 0;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            snapshotPort: gatedPort,
            child: ValueListenableBuilder<PlayerLaunchRequest>(
              valueListenable: requestNotifier,
              builder: (context, req, _) => Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  return IntensivePlayerView(
                    key: const ValueKey<String>('active_intensive_player_view'),
                    request: req,
                    onBack: () {},
                    onTrackUpdated: (_) => updatedCallbacks++,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final oldController = capturedRef.read(
          intensivePlayerControllerProvider(reqPort1).notifier,
        );

        await _openTrackManager(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();

        // Trigger +100ms while snapshotPort is gated mid-flight.
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
        );
        await tester.pump();
        await tester.pump();
        expect(gatedPort.startedCount, 1);

        // Proxy rebind happens while snapshot load from reqPort1 is still pending.
        requestNotifier.value = reqPort2;
        await tester.pumpAndSettle();
        expect(oldController.mounted, isFalse);

        // Now release the stale in-flight snapshot load.
        gate.complete();
        await tester.pumpAndSettle();

        // Must NOT throw on disposed oldController and must NOT apply stale load.
        expect(tester.takeException(), isNull);
        expect(updatedCallbacks, 0);
        final liveReq = capturedRef
            .read(intensivePlayerControllerProvider(reqPort2))
            .launchRequest;
        expect(liveReq.sourceUri, 'http://127.0.0.1:49866/media.mp4');
        expect(liveReq.secondaryOffsetMs, 0);
      },
    );

    testWidgets(
      'open Track Manager modal for previous media does not clobber cues after switching mediaId (#353 P2)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-switch-a', title: 'Media A');
        await seedMedia('m-switch-b', title: 'Media B');
        const enSrtA = '1\n00:00:01,000 --> 00:00:04,000\nAlpha line.\n';
        const zhSrtA = '1\n00:00:01,000 --> 00:00:04,000\n甲台词。\n';
        await repo.bindLocalSubtitle(
          mediaId: 'm-switch-a',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(enSrtA)),
          fileName: 'a.en.srt',
        );
        await repo.bindLocalSubtitle(
          mediaId: 'm-switch-a',
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(utf8.encode(zhSrtA)),
          fileName: 'a.zh.srt',
        );

        const reqA = PlayerLaunchRequest(
          mediaId: 'm-switch-a',
          title: 'Media A',
          sourceScheme: 'local',
          sourceUri: '/tmp/a.mp4',
          primaryLanguageCode: 'en',
          secondaryOffsetMs: 0,
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 1000,
              endMs: 4000,
              text: 'Alpha line.',
              translation: '甲台词。',
            ),
          ],
        );
        const reqB = PlayerLaunchRequest(
          mediaId: 'm-switch-b',
          title: 'Media B',
          sourceScheme: 'local',
          sourceUri: '/tmp/b.mp4',
          primaryLanguageCode: 'en',
          secondaryOffsetMs: 0,
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 1000,
              endMs: 4000,
              text: 'Bravo line.',
              translation: '乙台词。',
            ),
          ],
        );

        final requestNotifier = ValueNotifier<PlayerLaunchRequest>(reqA);
        addTearDown(requestNotifier.dispose);
        AlignedSubtitleTrack? forwardedTrack;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            snapshotPort: _DelegatingSnapshotPort(repo),
            child: ValueListenableBuilder<PlayerLaunchRequest>(
              valueListenable: requestNotifier,
              builder: (context, req, _) => Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  return IntensivePlayerView(
                    key: const ValueKey<String>('active_intensive_player_view'),
                    request: req,
                    onBack: () {},
                    onTrackUpdated: (t) => forwardedTrack = t,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _openTrackManager(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();

        // Switch active media to Media B while Media A's modal stays open.
        requestNotifier.value = reqB;
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(forwardedTrack, isNotNull);
        expect(forwardedTrack!.mediaId, 'm-switch-a');
        final liveB = capturedRef
            .read(intensivePlayerControllerProvider(reqB))
            .launchRequest;
        expect(liveB.mediaId, 'm-switch-b');
        expect(liveB.secondaryOffsetMs, 0);
        expect(liveB.cues.single.text, 'Bravo line.');
      },
    );

    testWidgets(
      'fullscreen track drawer invalidates pending snapshot load on same-media proxy rebind and applies subsequent update to live controller (#353 P2 fullscreen)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await seedMedia('m-fs-rebind', title: 'Fullscreen SMB Rebind');
        const enSrt =
            '1\n00:00:01,000 --> 00:00:04,000\nHello fullscreen rebind.\n';
        const zhSrt = '1\n00:00:01,000 --> 00:00:04,000\n你好全屏重连。\n';
        await repo.bindLocalSubtitle(
          mediaId: 'm-fs-rebind',
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: Uint8List.fromList(utf8.encode(enSrt)),
          fileName: 'fs_rebind.en.srt',
        );
        await repo.bindLocalSubtitle(
          mediaId: 'm-fs-rebind',
          slot: SubtitleSlot.secondaryNative,
          languageCode: 'zh',
          bytes: Uint8List.fromList(utf8.encode(zhSrt)),
          fileName: 'fs_rebind.zh.srt',
        );
        final snap = (await repo.loadEffectiveSnapshot(
          StudyLibraryId.en,
          'm-fs-rebind',
        ))
            .valueOrNull!;
        final initialCues = snap.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false);

        final reqPort1 = PlayerLaunchRequest(
          mediaId: 'm-fs-rebind',
          title: 'Fullscreen SMB Rebind',
          sourceScheme: 'smb',
          sourceUri: 'http://127.0.0.1:49910/media.mp4',
          primaryLanguageCode: snap.primaryLanguageCode,
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: 0,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          cues: initialCues,
        );
        final reqPort2 = PlayerLaunchRequest(
          mediaId: 'm-fs-rebind',
          title: 'Fullscreen SMB Rebind',
          sourceScheme: 'smb',
          sourceUri: 'http://127.0.0.1:49920/media.mp4',
          primaryLanguageCode: snap.primaryLanguageCode,
          primarySlotLabel: snap.primarySlotLabel,
          secondarySlotLabel: snap.secondarySlotLabel,
          secondaryOffsetMs: 0,
          primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
          cues: initialCues,
        );

        final gate = Completer<void>();
        final gatedPort = _GatedSnapshotPort(repo, gate);
        final requestNotifier = ValueNotifier<PlayerLaunchRequest>(reqPort1);
        addTearDown(requestNotifier.dispose);
        var updatedCallbacks = 0;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          buildHarness(
            subtitleRepo: repo,
            snapshotPort: gatedPort,
            renderSurface: FakeVideoRenderSurface(),
            surfaceBuilder: (context, surface, overlayBuilder) =>
                overlayBuilder(context, () {}),
            child: ValueListenableBuilder<PlayerLaunchRequest>(
              valueListenable: requestNotifier,
              builder: (context, req, _) => Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  return IntensivePlayerView(
                    key: const ValueKey<String>('active_intensive_player_view'),
                    request: req,
                    onBack: () {},
                    onTrackUpdated: (_) => updatedCallbacks++,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final oldController = capturedRef.read(
          intensivePlayerControllerProvider(reqPort1).notifier,
        );
        expect(oldController.mounted, isTrue);

        // Open fullscreen subtitle settings drawer -> 轨道与同步 -> 副字幕.
        await tester.tap(find.text('CC'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('轨道与同步'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();

        // Trigger +100ms while loadEffectiveSnapshot is gated mid-flight.
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
        );
        await tester.pump();
        await tester.pump();
        expect(gatedPort.startedCount, 1);

        // SMB proxy rebind swaps request while fullscreen snapshot load is pending.
        requestNotifier.value = reqPort2;
        await tester.pumpAndSettle();
        expect(oldController.mounted, isFalse);

        // Release the stale in-flight snapshot load: must be invalidated with no
        // disposed-StateNotifier StateError.
        gate.complete();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(updatedCallbacks, 0);
        expect(
          capturedRef
              .read(intensivePlayerControllerProvider(reqPort2))
              .launchRequest
              .secondaryOffsetMs,
          0,
        );

        // Subsequent +100ms update in the still-open fullscreen drawer must
        // apply cleanly to the replacement live controller (100 + 100 = 200ms).
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(updatedCallbacks, 1);
        final liveReq = capturedRef
            .read(intensivePlayerControllerProvider(reqPort2))
            .launchRequest;
        expect(liveReq.sourceUri, 'http://127.0.0.1:49920/media.mp4');
        expect(liveReq.secondaryOffsetMs, 200);
      },
    );
  });
}

final class _FakeEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  const _FakeEnvelopeExtractor(this._result);

  final Result<AudioSpeechEnvelope, EchoError> _result;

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
    return _result;
  }
}

final class _FailingSnapshotPort implements SubtitleSnapshotPort {
  const _FailingSnapshotPort();

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    return const Err<EffectiveSubtitleSnapshot, EchoError>(
      EchoError(
        code: EchoErrorCode.storageError,
        message: '快照读取失败测试',
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) async {
    return const Ok<void, EchoError>(null);
  }
}

final class _DelegatingSnapshotPort implements SubtitleSnapshotPort {
  const _DelegatingSnapshotPort(this._repo);

  final InMemorySubtitleRepository _repo;

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) =>
      _repo.loadEffectiveSnapshot(libraryId, mediaId, cefrLevel: cefrLevel);

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) async =>
      const Ok<void, EchoError>(null);
}

final class _GatedSnapshotPort implements SubtitleSnapshotPort {
  _GatedSnapshotPort(this._repo, this._gate);

  final InMemorySubtitleRepository _repo;
  final Completer<void> _gate;
  int startedCount = 0;

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    startedCount++;
    await _gate.future;
    return _repo.loadEffectiveSnapshot(
      libraryId,
      mediaId,
      cefrLevel: cefrLevel,
    );
  }

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) async =>
      const Ok<void, EchoError>(null);
}
