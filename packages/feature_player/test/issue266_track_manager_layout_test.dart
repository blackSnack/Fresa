import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

List<AudioTrackDescriptor> _buildTracks(int count) {
  const names = <String>[
    'English (Main)',
    'Español (Dub)',
    'Français (Dub)',
    'Deutsch (Dub)',
    '日本語 (Dub)',
    '한국어 (Dub)',
    'Italiano (Dub)',
    'Português (BR)',
    'Commentary · Director',
    'Audio Description (EN)',
    'Polski (Dub)',
    'Nederlands (Dub)',
  ];
  return List<AudioTrackDescriptor>.generate(
    count,
    (i) => AudioTrackDescriptor(
      id: '${i + 1}',
      title: i < names.length ? names[i] : 'Track ${i + 1}',
      languageCode: i == 0 ? 'en' : 'und',
      isDefault: i == 0,
    ),
    growable: false,
  );
}

void main() {
  const phonePro = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.phone,
    orientation: ScreenOrientation.portrait,
  );
  const ipadPortrait = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.tablet,
    orientation: ScreenOrientation.portrait,
  );
  const desktop = DeviceClass(
    os: HostOperatingSystem.windows,
    formFactor: DeviceFormFactor.desktop,
    orientation: ScreenOrientation.landscape,
  );

  const sampleEnSrt = '1\n00:00:01,000 --> 00:00:03,000\nHello Eden.\n';
  const sampleZhSrt = '1\n00:00:01,000 --> 00:00:03,000\n你好，伊甸园。\n';

  final screenshotDir = Platform.environment['FRESA_266_SCREENSHOT_DIR'];

  Future<void> maybeSaveScreenshot(
    WidgetTester tester,
    GlobalKey boundaryKey,
    String fileName,
  ) async {
    if (screenshotDir == null || screenshotDir.isEmpty) return;
    await tester.runAsync(() async {
      final boundary = boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      final out = File('$screenshotDir/$fileName');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(data.buffer.asUint8List());
    });
  }

  Future<({
    AudioTrackSessionController audioController,
    InMemoryTrackAndSkipPersistence persistence,
    InMemoryPlaybackTransportPort transport,
    GlobalKey boundaryKey,
  })> openUnifiedModal(
    WidgetTester tester, {
    required Size size,
    required DeviceClass deviceClass,
    required int trackCount,
    bool isSeriesEpisode = true,
    EdgeInsets padding = EdgeInsets.zero,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final tracks = _buildTracks(trackCount);
    final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 60));
    addTearDown(fakeEngine.dispose);

    final persistence = InMemoryTrackAndSkipPersistence(
      selectedTrackIdByMedia: <String, String>{'ep1': '1', 'ep2': 'orig-2'},
      trackSettingsByMedia: <String, List<MediaAudioTrackSettingRecord>>{
        'ep1': <MediaAudioTrackSettingRecord>[
          const MediaAudioTrackSettingRecord(
            mediaId: 'ep1',
            trackId: '1',
            delayMs: 150,
            gainDb: 2,
            languageCode: 'en',
            title: 'English (Main)',
            isDefault: true,
            updatedAt: 1,
          ),
        ],
      },
      seriesCandidatesByContainer: <String, List<SeriesAudioEpisodeCandidate>>{
        'series-266': <SeriesAudioEpisodeCandidate>[
          SeriesAudioEpisodeCandidate(episodeId: 'ep1', tracks: tracks),
          const SeriesAudioEpisodeCandidate(
            episodeId: 'ep2',
            tracks: <AudioTrackDescriptor>[
              AudioTrackDescriptor(
                id: '99',
                title: 'English',
                languageCode: 'en',
              ),
            ],
          ),
        ],
      },
    );
    final transport = InMemoryPlaybackTransportPort(
      availableTracks: tracks
          .map(
            (t) => PlaybackAudioTrack(
              id: t.id,
              title: t.title,
              languageCode: t.languageCode,
            ),
          )
          .toList(growable: false),
    );
    addTearDown(transport.dispose);

    final audioController = AudioTrackSessionController(
      mediaId: 'ep1',
      containerId: isSeriesEpisode ? 'series-266' : null,
      tracks: tracks,
      persistence: persistence,
      transport: transport,
      initialActiveTrackId: '1',
    );
    addTearDown(audioController.dispose);
    await audioController.load();

    final repo = InMemorySubtitleRepository();
    await repo.bindLocalSubtitle(
      mediaId: 'ep1',
      slot: SubtitleSlot.primaryTarget,
      fileName: 'S01E01.en.srt',
      bytes: Uint8List.fromList(utf8.encode(sampleEnSrt)),
      languageCode: 'en',
    );
    await repo.bindLocalSubtitle(
      mediaId: 'ep1',
      slot: SubtitleSlot.secondaryNative,
      fileName: 'S01E01.zh.srt',
      bytes: Uint8List.fromList(utf8.encode(sampleZhSrt)),
      languageCode: 'zh',
    );
    final facade = PlayerSubtitleTrackFacade(repo);
    final tokens = EchoStyleRegistry.resolve(brightness: brightness);
    final boundaryKey = GlobalKey();

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: ProviderScope(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            audioSessionBridgeProvider
                .overrideWithValue(FakeAudioSessionBridge()),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            subtitleRepositoryProvider.overrideWithValue(repo),
          ],
          child: EchoDeviceClassScope(
            deviceClass: deviceClass,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildEchoTheme(tokens, brightness).copyWith(
                splashFactory: NoSplash.splashFactory,
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: padding,
                  viewPadding: padding,
                ),
                child: child!,
              ),
              home: Scaffold(
                backgroundColor: tokens.bgCanvas,
                body: Builder(
                  builder: (ctx) => Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      Positioned(
                        left: 12,
                        right: 12,
                        top: padding.top + 56,
                        child: Column(
                          children: <Widget>[
                            Container(
                              height: 208,
                              decoration: BoxDecoration(
                                gradient: EchoV6Palettes.coverGradient(0),
                                borderRadius:
                                    BorderRadius.circular(tokens.cardRadius),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              height: 120,
                              decoration: BoxDecoration(
                                color: tokens.bgSurface,
                                borderRadius:
                                    BorderRadius.circular(tokens.cardRadius),
                                border: Border.fromBorderSide(
                                  tokens.subtleBorderSide,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Center(
                        child: ElevatedButton(
                          key: const ValueKey<String>('open_266_btn'),
                          onPressed: () {
                            unawaited(
                              showEchoModal<void>(
                                context: ctx,
                                maxWidth: 480,
                                maxHeightFactor: 0.90,
                                builder: (_) => UnifiedTrackManagerHost(
                                  mediaId: 'ep1',
                                  title: 'S01E01 Midnight in Eden',
                                  sourceScheme: 'smb',
                                  sourceUri: 'smb://nas/s01e01.mkv',
                                  repository: facade,
                                  pickLocalSubtitle: () async => null,
                                  audioController: audioController,
                                  isSeriesEpisode: isSeriesEpisode,
                                  onTrackUpdated: (_) {},
                                ),
                              ),
                            );
                          },
                          child: const Text('open'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('open_266_btn')));
    await tester.pumpAndSettle();

    return (
      audioController: audioController,
      persistence: persistence,
      transport: transport,
      boundaryKey: boundaryKey,
    );
  }

  Rect shellSurfaceRect(WidgetTester tester) =>
      tester.getRect(find.byKey(const ValueKey<String>('track_manager_shell_surface')));

  Rect modalSheetRect(WidgetTester tester) =>
      tester.getRect(find.byKey(const ValueKey<String>('echo_modal_sheet_surface')));

  group('#266 TrackManagerShell Option 1 steady height & series switch', () {
    testWidgets(
      'phone 393x852 (safe area) keeps exact 0px top-edge shift across tabs, 10 tracks, and level-2 details; multi-track scrolls internally',
      (tester) async {
        final ctx = await openUnifiedModal(
          tester,
          size: const Size(393, 852),
          deviceClass: phonePro,
          trackCount: 10,
          padding: const EdgeInsets.only(top: 59, bottom: 34),
        );

        final expectedHeight = (852 * 0.62).clamp(420.0, 620.0);
        final subSheetRect = modalSheetRect(tester);
        final subSurfaceRect = shellSurfaceRect(tester);
        expect(subSurfaceRect.height, closeTo(expectedHeight, 0.5));
        expect(subSheetRect.bottom, closeTo(852.0, 0.5));
        // Confirm bottom safe area is applied exactly once (by showEchoModal),
        // never double-padded inside TrackManagerShell.
        expect(subSheetRect.bottom - subSurfaceRect.bottom, closeTo(34.0, 0.5));
        await maybeSaveScreenshot(
          tester,
          ctx.boundaryKey,
          '266_phone_393_subtitle_tab.png',
        );

        // Switch to Audio tab (10 tracks) -> zero top-edge / height shift!
        await tester.tap(find.byKey(const ValueKey<String>('track_tab_audio')));
        await tester.pumpAndSettle();
        final audioSheetRect = modalSheetRect(tester);
        final audioSurfaceRect = shellSurfaceRect(tester);
        expect(audioSheetRect.top, closeTo(subSheetRect.top, 0.5));
        expect(audioSurfaceRect.height, closeTo(subSurfaceRect.height, 0.5));

        // Redundant copy & duplicate button MUST be completely removed.
        expect(find.byKey(const ValueKey<String>('audio_apply_series_btn')), findsNothing);
        expect(find.textContaining('默认仅对当前集生效'), findsNothing);
        expect(find.textContaining('点选即刻切换播放音轨'), findsNothing);
        expect(find.text('应用到整个剧集'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('audio_apply_series_switch')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('audio_series_footer')),
          findsOneWidget,
        );

        // Multi-track list scrolls internally while header, tabs & footer stay pinned.
        final headerBefore = tester.getRect(find.byType(EchoModalHeader));
        final footerBefore =
            tester.getRect(find.byKey(const ValueKey<String>('audio_series_footer')));
        final scrollFinder = find.descendant(
          of: find.byType(TrackManagerShell),
          matching: find.byType(SingleChildScrollView),
        );
        final scrollable = tester.widget<SingleChildScrollView>(scrollFinder);
        expect(scrollable.controller!.position.maxScrollExtent, greaterThan(0));
        await maybeSaveScreenshot(
          tester,
          ctx.boundaryKey,
          '266_phone_393_audio_10tracks.png',
        );

        await tester.drag(scrollFinder, const Offset(0, -450));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(EchoModalHeader)).top,
          closeTo(headerBefore.top, 0.5),
        );
        expect(
          tester.getRect(find.byKey(const ValueKey<String>('audio_series_footer'))),
          footerBefore,
        );
        expect(find.text('Audio Description (EN)'), findsOneWidget);
        await maybeSaveScreenshot(
          tester,
          ctx.boundaryKey,
          '266_phone_393_audio_10tracks_scrolled.png',
        );

        // Open audio detail -> zero height shift!
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_track_settings_10')),
        );
        await tester.pumpAndSettle();
        expect(modalSheetRect(tester).top, closeTo(subSheetRect.top, 0.5));
        expect(shellSurfaceRect(tester).height, closeTo(subSurfaceRect.height, 0.5));
        await tester.tap(find.byKey(const ValueKey<String>('track_mgr_back_btn')));
        await tester.pumpAndSettle();

        // Switch back to subtitle tab and open primary detail -> zero height shift!
        await tester.tap(find.byKey(const ValueKey<String>('track_tab_subtitle')));
        await tester.pumpAndSettle();
        expect(modalSheetRect(tester).top, closeTo(subSheetRect.top, 0.5));
        await tester.tap(find.byKey(const ValueKey<String>('sub_primary_slot_card')));
        await tester.pumpAndSettle();
        expect(modalSheetRect(tester).top, closeTo(subSheetRect.top, 0.5));
        expect(find.text('S01E01.en.srt'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'single-track phone 375x667 clamps to 420px with zero shift and safe series switch semantics',
      (tester) async {
        final ctx = await openUnifiedModal(
          tester,
          size: const Size(375, 667),
          deviceClass: phonePro,
          trackCount: 1,
        );

        final subRect = modalSheetRect(tester);
        expect(shellSurfaceRect(tester).height, closeTo(420.0, 0.5));

        await tester.tap(find.byKey(const ValueKey<String>('track_tab_audio')));
        await tester.pumpAndSettle();
        expect(modalSheetRect(tester).top, closeTo(subRect.top, 0.5));
        await maybeSaveScreenshot(
          tester,
          ctx.boundaryKey,
          '266_phone_375_audio_1track.png',
        );

        // Cancel snaps switch back OFF and does not touch ep2.
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_apply_series_switch')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(find.byKey(const ValueKey<String>('audio_apply_series_confirm_btn')), findsOneWidget);
        await maybeSaveScreenshot(
          tester,
          ctx.boundaryKey,
          '266_phone_375_confirm_dialog.png',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_apply_series_cancel_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Switch>(
                find.byKey(const ValueKey<String>('audio_apply_series_switch')),
              )
              .value,
          isFalse,
        );
        expect(
          (await ctx.persistence.loadSelectedAudioTrackId('ep2')).valueOrNull,
          'orig-2',
        );

        // Confirm applies to matched ep2 and resets switch to OFF so future
        // edits do NOT silently overwrite other episodes.
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_apply_series_switch')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_apply_series_confirm_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          (await ctx.persistence.loadSelectedAudioTrackId('ep2')).valueOrNull,
          '99',
        );
        expect(
          tester
              .widget<Switch>(
                find.byKey(const ValueKey<String>('audio_apply_series_switch')),
              )
              .value,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'short phone landscape 844x390 and tiny phone 320x568 never overflow',
      (tester) async {
        for (final entry in <({Size size, DeviceClass dc, String name})>[
          (
            size: const Size(320, 568),
            dc: phonePro,
            name: 'tiny 320x568',
          ),
          (
            size: const Size(844, 390),
            dc: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            name: 'landscape 844x390',
          ),
        ]) {
          await openUnifiedModal(
            tester,
            size: entry.size,
            deviceClass: entry.dc,
            trackCount: 10,
          );
          final subRect = modalSheetRect(tester);
          await tester.tap(find.byKey(const ValueKey<String>('track_tab_audio')));
          await tester.pumpAndSettle();
          expect(
            modalSheetRect(tester).top,
            closeTo(subRect.top, 0.5),
            reason: entry.name,
          );
          expect(tester.takeException(), isNull, reason: entry.name);
          await tester.tap(find.byKey(const ValueKey<String>('track_mgr_close_btn')));
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'iPad portrait and Desktop remain centered Dialog with steady height across tabs',
      (tester) async {
        for (final entry in <({Size size, DeviceClass dc, String shot})>[
          (
            size: const Size(768, 1024),
            dc: ipadPortrait,
            shot: '266_ipad_768_audio_10tracks.png',
          ),
          (
            size: const Size(1280, 720),
            dc: desktop,
            shot: '266_desktop_1280_audio_10tracks.png',
          ),
        ]) {
          final ctx = await openUnifiedModal(
            tester,
            size: entry.size,
            deviceClass: entry.dc,
            trackCount: 10,
          );
          expect(find.byType(Dialog), findsOneWidget);
          final subDialogRect = shellSurfaceRect(tester);
          final expectedDialogH =
              (entry.size.height * 0.68).clamp(420.0, 640.0);
          expect(subDialogRect.height, closeTo(expectedDialogH, 1.0));

          await tester.tap(find.byKey(const ValueKey<String>('track_tab_audio')));
          await tester.pumpAndSettle();
          final audioDialogRect = shellSurfaceRect(tester);
          expect(audioDialogRect.top, closeTo(subDialogRect.top, 0.5));
          expect(audioDialogRect.height, closeTo(subDialogRect.height, 0.5));
          await maybeSaveScreenshot(tester, ctx.boundaryKey, entry.shot);
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const ValueKey<String>('track_mgr_close_btn')));
          await tester.pumpAndSettle();
        }
      },
    );
  });
}
