import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

void main() {
  const desktopDevice = DeviceClass(
    os: HostOperatingSystem.windows,
    formFactor: DeviceFormFactor.desktop,
    orientation: ScreenOrientation.landscape,
  );

  const phoneDevice = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.phone,
    orientation: ScreenOrientation.portrait,
  );

  const ipadPortraitDevice = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.tablet,
    orientation: ScreenOrientation.portrait,
  );

  const sampleSrtEn = '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n';
  const sampleSrtZh = '1\n00:00:01,000 --> 00:00:03,000\n你好，世界。\n';

  Future<void> pumpTrackManagerModal(
    WidgetTester tester, {
    required Size surfaceSize,
    required DeviceClass deviceClass,
    double textScaleFactor = 1.0,
    bool seedPrimary = false,
    bool seedSecondary = false,
  }) async {
    await tester.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 60));
    addTearDown(fakeEngine.dispose);

    final persistence = InMemoryTrackAndSkipPersistence();
    final transport = InMemoryPlaybackTransportPort(
      availableTracks: const <PlaybackAudioTrack>[
        PlaybackAudioTrack(id: '1', title: 'English (Main)', languageCode: 'en'),
      ],
    );
    addTearDown(transport.dispose);

    final audioController = AudioTrackSessionController(
      mediaId: 'm-231',
      tracks: const <AudioTrackDescriptor>[
        AudioTrackDescriptor(
          id: '1',
          title: 'English (Main)',
          languageCode: 'en',
          isDefault: true,
        ),
      ],
      persistence: persistence,
      transport: transport,
      initialActiveTrackId: '1',
    );
    addTearDown(audioController.dispose);
    await audioController.load();

    final repo = InMemorySubtitleRepository();
    if (seedPrimary) {
      await repo.bindLocalSubtitle(
        mediaId: 'm-231',
        slot: SubtitleSlot.primaryTarget,
        fileName: 'Primary.en.srt',
        bytes: Uint8List.fromList(utf8.encode(sampleSrtEn)),
        languageCode: 'en',
      );
    }
    if (seedSecondary) {
      await repo.bindLocalSubtitle(
        mediaId: 'm-231',
        slot: SubtitleSlot.secondaryNative,
        fileName: 'Secondary.zh.srt',
        bytes: Uint8List.fromList(utf8.encode(sampleSrtZh)),
        languageCode: 'zh',
      );
    }
    final facade = PlayerSubtitleTrackFacade(repo);
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(fakeEngine),
          audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
          languagePackRegistryProvider.overrideWithValue(
            LanguagePackRegistry.defaults(),
          ),
          subtitleRepositoryProvider.overrideWithValue(repo),
        ],
        child: EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScaleFactor),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    key: const ValueKey<String>('open_track_mgr_231'),
                    onPressed: () {
                      unawaited(
                        showEchoModal<void>(
                          context: ctx,
                          maxWidth: 480,
                          maxHeightFactor: 0.90,
                          builder: (_) => UnifiedTrackManagerHost(
                            mediaId: 'm-231',
                            title: 'Header Clip Test',
                            sourceScheme: 'local',
                            sourceUri: '/v/header_clip.mp4',
                            repository: facade,
                            pickLocalSubtitle: () async => null,
                            audioController: audioController,
                            isSeriesEpisode: false,
                            onTrackUpdated: (_) {},
                          ),
                        ),
                      );
                    },
                    child: const Text('打开轨道管理'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('open_track_mgr_231')));
    await tester.pumpAndSettle();
  }

  Finder findShellScrollView() => find.descendant(
        of: find.byType(TrackManagerShell),
        matching: find.byType(SingleChildScrollView),
      );

  void expectAddedSubtitlesHeaderUnclipped(WidgetTester tester, String reason) {
    final sheetFinder = find.byType(SubtitleTrackManagerSheet);
    final headerTextFinder = find.text('已添加字幕');
    final modalHeaderFinder = find.byType(EchoModalHeader);
    final scrollViewFinder = findShellScrollView();

    expect(sheetFinder, findsOneWidget, reason: reason);
    expect(headerTextFinder, findsOneWidget, reason: reason);
    expect(modalHeaderFinder, findsOneWidget, reason: reason);
    expect(scrollViewFinder, findsOneWidget, reason: reason);

    // 1. Embedded SubtitleTrackManagerSheet MUST NOT wrap its content in a
    // nested rounded-top clipping Material (which slices the first glyph "已"
    // with a 24px top-left corner arc).
    final nestedClippingMaterials = find
        .descendant(of: sheetFinder, matching: find.byType(Material))
        .evaluate()
        .map((e) => e.widget as Material)
        .where(
          (m) =>
              m.borderRadius != null &&
              m.clipBehavior != Clip.none &&
              m.color == EchoStyleRegistry.cobaltLight.bgCanvas,
        )
        .toList();
    expect(
      nestedClippingMaterials,
      isEmpty,
      reason: '$reason: nested rounded-top clipping Material clips "已"',
    );

    // 2. Geometry: "已添加字幕" must sit cleanly below EchoModalHeader and inside
    // the visible viewport of SingleChildScrollView with positive breathing room.
    final modalHeaderRect = tester.getRect(modalHeaderFinder);
    final scrollRect = tester.getRect(scrollViewFinder);
    final titleRect = tester.getRect(headerTextFinder);

    expect(
      titleRect.top,
      greaterThanOrEqualTo(modalHeaderRect.bottom + 12.0),
      reason: '$reason: title too close to or overlapping modal header',
    );
    expect(
      titleRect.top,
      greaterThanOrEqualTo(scrollRect.top + 2.0),
      reason: '$reason: title clipped against top of scroll viewport',
    );
    expect(
      titleRect.left,
      greaterThanOrEqualTo(scrollRect.left),
      reason: '$reason: left edge clipped',
    );
    expect(
      titleRect.right,
      lessThanOrEqualTo(scrollRect.right),
      reason: '$reason: right edge clipped',
    );
    expect(tester.takeException(), isNull, reason: reason);
  }

  testWidgets(
      '#231 secondary and primary subtitle detail headers are never clipped (populated lists, scroll & return to top)',
      (tester) async {
    await pumpTrackManagerModal(
      tester,
      surfaceSize: const Size(1280, 720),
      deviceClass: desktopDevice,
      seedPrimary: true,
      seedSecondary: true,
    );

    // Open Secondary slot (populated)
    await tester
        .tap(find.byKey(const ValueKey<String>('sub_secondary_slot_card')));
    await tester.pumpAndSettle();
    expectAddedSubtitlesHeaderUnclipped(tester, 'desktop secondary populated');

    // Scroll down and back to top
    final scrollView = findShellScrollView();
    await tester.drag(scrollView, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.drag(scrollView, const Offset(0, 400));
    await tester.pumpAndSettle();
    expectAddedSubtitlesHeaderUnclipped(
      tester,
      'desktop secondary after scroll back to top',
    );

    // Scroll down, navigate back, then open Primary slot -> must reset to top
    await tester.drag(scrollView, const Offset(0, -250));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('sub_mgr_close_btn')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('sub_primary_slot_card')));
    await tester.pumpAndSettle();
    expectAddedSubtitlesHeaderUnclipped(
      tester,
      'desktop primary populated after prior scroll',
    );
  });

  testWidgets(
      '#231 empty secondary & primary slots, small window (640x480), and 1.3x text scaling keep header fully visible',
      (tester) async {
    await pumpTrackManagerModal(
      tester,
      surfaceSize: const Size(640, 480),
      deviceClass: desktopDevice,
      textScaleFactor: 1.3,
    );

    await tester
        .tap(find.byKey(const ValueKey<String>('sub_secondary_slot_card')));
    await tester.pumpAndSettle();
    expectAddedSubtitlesHeaderUnclipped(
      tester,
      'small window 640x480 1.3x secondary empty',
    );

    await tester.tap(find.byKey(const ValueKey<String>('sub_mgr_close_btn')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('sub_primary_slot_card')));
    await tester.pumpAndSettle();
    expectAddedSubtitlesHeaderUnclipped(
      tester,
      'small window 640x480 1.3x primary empty',
    );
  });

  testWidgets(
      '#231 phone (390x844) and iPad portrait (768x1024) layout preview keep header unclipped',
      (tester) async {
    for (final entry in <({String name, Size size, DeviceClass device})>[
      (name: 'phone 390x844', size: const Size(390, 844), device: phoneDevice),
      (
        name: 'iPad portrait 768x1024',
        size: const Size(768, 1024),
        device: ipadPortraitDevice,
      ),
    ]) {
      await pumpTrackManagerModal(
        tester,
        surfaceSize: entry.size,
        deviceClass: entry.device,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();
      expectAddedSubtitlesHeaderUnclipped(tester, '${entry.name} secondary');
      await tester
          .tap(find.byKey(const ValueKey<String>('track_mgr_close_btn')));
      await tester.pumpAndSettle();
    }
  });
}
