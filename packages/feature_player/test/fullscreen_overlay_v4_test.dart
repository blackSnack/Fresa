import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

void main() {
  late FakeMediaEngine fakeEngine;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Widget buildOverlay({
    required PlayerLaunchRequest request,
    required VoidCallback onExit,
    bool desktop = true,
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
    List<Override> overrides = const <Override>[],
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        ...overrides,
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: FullscreenPlayerOverlay(
            request: request,
            desktop: desktop,
            onExitFullscreen: onExit,
          ),
        ),
      ),
    );
  }

  testWidgets('empty-subtitle fullscreen renders completely pure video frame',
      (tester) async {
    var exited = false;
    const req = PlayerLaunchRequest(
      mediaId: 'empty-1',
      title: 'No Sub Demo',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      cues: <PlayerCueItem>[],
    );
    await tester.pumpWidget(buildOverlay(request: req, onExit: () => exited = true));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('fullscreen_subtitle_box')), findsNothing);
    expect(find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')), findsNothing);
    expect(find.byKey(const ValueKey<String>('fullscreen_sub_hidden_pill')), findsNothing);
    expect(find.textContaining('尚未绑定字幕'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(exited, isTrue);
  });

  testWidgets(
      'fullscreen word lookup is silent, L4 panels are mutually exclusive, shadow mode mic is transparent, and Esc peels stack',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var exited = false;
    const req = PlayerLaunchRequest(
      mediaId: 'fs-1',
      title: 'Fullscreen Demo',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 5000,
          text: 'Hello cartographer world.',
          translation: '你好制图师世界。',
        ),
      ],
    );
    await tester.pumpWidget(
      buildOverlay(
        request: req,
        onExit: () => exited = true,
        overrides: <Override>[
          subtitleAppearancePrefsProvider.overrideWith(
            (_) => const SubtitleAppearancePrefs(
              backdropStyle: SubtitleBackdropStyle.shadow,
              backdropOpacity: 0.62,
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // Shadow backdrop mode keeps mic idle background transparent.
    final micDecor = tester
        .widget<Container>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
            matching: find.byType(Container),
          ),
        )
        .decoration as BoxDecoration;
    expect(micDecor.color, Colors.transparent);

    // Silent word tap -> opens popover with zero SnackBar / echo_overlay_toast.
    await tester.tap(find.text('cartographer'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('fullscreen_word_popover')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsNothing);

    // Esc #1 closes word popover without exiting fullscreen.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('fullscreen_word_popover')), findsNothing);
    expect(exited, isFalse);

    // Open speed panel, then CC drawer -> mutually exclusive.
    await tester.tap(find.byKey(const ValueKey<String>('fullscreen_rate_menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('fullscreen_speed_panel')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('fullscreen_subtitle_settings_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('fullscreen_speed_panel')), findsNothing);
    expect(find.byKey(const ValueKey<String>('fullscreen_subtitle_drawer')), findsOneWidget);

    // Esc #2 closes CC drawer without exiting fullscreen.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('fullscreen_subtitle_drawer')), findsNothing);
    expect(exited, isFalse);

    // Esc #3 exits fullscreen.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(exited, isTrue);
  });

  testWidgets(
      'fixed fullscreen mic button receives taps to enter shadowing recording and stays stationary across subtitle changes',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const req = PlayerLaunchRequest(
      mediaId: 'fs-mic-1',
      title: 'Mic Fixed Test',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 5000,
          text: 'Hi',
        ),
        PlayerCueItem(
          index: 1,
          startMs: 5500,
          endMs: 12000,
          text: 'This is a much longer subtitle sentence that wraps across multiple lines in fullscreen playback.',
          translation: '这是一句非常长并且会换行的双语字幕测试内容。',
        ),
      ],
    );

    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(fakeEngine),
          audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        ],
        child: Builder(
          builder: (ctx) {
            container = ProviderScope.containerOf(ctx);
            final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
            return EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: FullscreenPlayerOverlay(
                  request: req,
                  desktop: true,
                  onExitFullscreen: () {},
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final micFinder = find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn'));
    final rectShort = tester.getRect(micFinder);

    // Jump to long multi-line cue -> mic rect must stay completely stationary.
    await container
        .read(intensivePlayerControllerProvider(req).notifier)
        .jumpToCue(1);
    await tester.pumpAndSettle();
    expect(tester.getRect(micFinder), rectShort);

    // Hide subtitles -> mic rect still stays completely stationary.
    await tester.tap(find.byKey(const ValueKey<String>('fullscreen_sub_hide_btn')));
    await tester.pumpAndSettle();
    expect(tester.getRect(micFinder), rectShort);

    // Tapping mic button MUST enter shadowing recording mode (previously broken by negative stack offset!).
    await tester.tap(micFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      container
          .read(intensivePlayerControllerProvider(req))
          .shadowingState
          .isRecording,
      isTrue,
    );
    expect(
      find.byKey(const ValueKey<String>('fullscreen_mic_status_pill')),
      findsOneWidget,
    );

    // Cleanly stop recording before tearDown so timers cancel.
    await tester.tap(micFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
  });

  testWidgets(
      'fullscreen blind mode masks common words while revealing unfamiliar words with CEFR badge',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const req = PlayerLaunchRequest(
      mediaId: 'fs-blind-1',
      title: 'Blind Hint Test',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      primaryLanguageCode: 'en',
      primaryTrackBindingId: 'bind-fs-blind-1',
      effectiveSubtitleDigest: 'digest-fs-blind-1',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 5000,
          text: 'We are adorable.',
          translation: '我们很可爱。',
        ),
      ],
    );

    await tester.pumpWidget(
      buildOverlay(
        request: req,
        onExit: () {},
      ),
    );
    await tester.pumpAndSettle();

    // Switch bilingual -> targetOnly -> blind
    final modeBtn = find.byKey(const ValueKey<String>('fullscreen_sub_mode_btn'));
    await tester.tap(modeBtn);
    await tester.pumpAndSettle();
    await tester.tap(modeBtn);
    await tester.pumpAndSettle();
    expect(find.text('盲听'), findsOneWidget);

    // Common word `We` is masked (no Text('We') rendered in blind mode).
    expect(find.text('We'), findsNothing);
    // Unfamiliar C1 word `adorable.` IS revealed as a blind-mode hint.
    expect(find.text('adorable.'), findsOneWidget);
  });

  testWidgets(
      'fullscreen appearance follows DeviceClass (desktop stays desktop at 640x480; phone portrait stays phone on wide surface)',
      (tester) async {
    const req = PlayerLaunchRequest(
      mediaId: 'fs-device-class',
      title: 'DeviceClass Fullscreen Test',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 5000,
          text: 'Hello cartographer world.',
        ),
      ],
    );

    // Narrow Windows desktop (640x480) -> desktop fullscreen appearance (44px mic, floating speed card).
    await tester.binding.setSurfaceSize(const Size(640, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      buildOverlay(
        request: req,
        desktop: true,
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        onExit: () {},
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .getSize(find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')))
          .width,
      44.0,
    );
    await tester.tap(find.byKey(const ValueKey<String>('fullscreen_rate_menu')));
    await tester.pumpAndSettle();
    final desktopSpeedRect = tester.getRect(
      find.byKey(const ValueKey<String>('fullscreen_speed_panel')),
    );
    expect(desktopSpeedRect.width, lessThan(400.0));
    expect(tester.takeException(), isNull);

    // Phone portrait even on wide viewport (1024x768) -> phone fullscreen sheet appearance.
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    await tester.pumpWidget(
      buildOverlay(
        request: req,
        desktop: false,
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        onExit: () {},
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .getSize(find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')))
          .width,
      40.0,
    );
    await tester.tap(find.byKey(const ValueKey<String>('fullscreen_rate_menu')));
    await tester.pumpAndSettle();
    final phoneSpeedRect = tester.getRect(
      find.byKey(const ValueKey<String>('fullscreen_speed_panel')),
    );
    expect(phoneSpeedRect.width, 1024.0);
    expect(tester.takeException(), isNull);

    // Remaining skeleton matrix (iPhone 390x844, iPad portrait 768x1024,
    // iPad landscape 1024x768, iPad Slide Over 375x1024, desktop 1280x800).
    for (final s in const <({
      Size size,
      DeviceClass device,
      bool desktop,
      double expectedMic,
    })>[
      (
        size: Size(390, 844),
        device: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        desktop: false,
        expectedMic: 40.0,
      ),
      (
        size: Size(768, 1024),
        device: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
        desktop: false,
        expectedMic: 44.0,
      ),
      (
        size: Size(1024, 768),
        device: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.landscape,
        ),
        desktop: false,
        expectedMic: 44.0,
      ),
      (
        size: Size(375, 1024),
        device: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
        desktop: false,
        expectedMic: 44.0,
      ),
      (
        size: Size(1280, 800),
        device: DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        desktop: true,
        expectedMic: 44.0,
      ),
    ]) {
      await tester.binding.setSurfaceSize(s.size);
      await tester.pumpWidget(
        buildOverlay(
          request: req,
          desktop: s.desktop,
          deviceClass: s.device,
          onExit: () {},
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
            )
            .width,
        s.expectedMic,
        reason: '${s.device} @ ${s.size}',
      );
      expect(tester.takeException(), isNull, reason: '${s.device} @ ${s.size}');
    }
  });

  testWidgets(
      'fullscreen subtitle drawer disables blind-gloss switch with explicit reason when pack is unavailable',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const req = PlayerLaunchRequest(
      mediaId: 'fs-gloss-unavailable',
      title: 'Gloss Unavailable Test',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 5000,
          text: 'We are resilient.',
          translation: '我们很坚韧。',
        ),
      ],
    );

    for (final reason in <ResourceUnavailableReason>[
      ResourceUnavailableReason.packMissing,
      ResourceUnavailableReason.packUninstalled,
      ResourceUnavailableReason.integrityCheckFailed,
      ResourceUnavailableReason.unsupportedLanguage,
    ]) {
      final lang = reason == ResourceUnavailableReason.unsupportedLanguage
          ? StudyLibraryId.es
          : StudyLibraryId.en;
      await tester.pumpWidget(
        KeyedSubtree(
          key: ValueKey<String>('scope_${reason.dbValue}'),
          child: buildOverlay(
            request: req,
            onExit: () {},
            overrides: <Override>[
              playerBlindGlossPackAvailabilityProvider.overrideWithValue(
                LanguageResourcePackAvailability.unavailable(
                  studyLanguage: lang,
                  reason: reason,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('fullscreen_subtitle_settings_btn')),
      );
      await tester.pumpAndSettle();

      final switchFinder =
          find.byKey(const ValueKey<String>('player_blind_show_gloss_switch'));
      await tester.ensureVisible(switchFinder);
      final tile = tester.widget<SwitchListTile>(switchFinder);
      expect(tile.onChanged, isNull, reason: reason.dbValue);
      expect(tile.value, isFalse, reason: reason.dbValue);

      final reasonFinder =
          find.byKey(const ValueKey<String>('player_blind_show_gloss_reason'));
      expect(reasonFinder, findsOneWidget, reason: reason.dbValue);
      expect(
        tester.widget<Text>(reasonFinder).data,
        contains('手动查词不受影响'),
        reason: reason.dbValue,
      );
    }
  });

  group('#133 fullscreen bottom control bar geometry across iOS and desktop', () {
    const req = PlayerLaunchRequest(
      mediaId: 'fs-133-geom',
      title: 'Fullscreen Geometry',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 5000,
          text: 'Hello cartographer world.',
          translation: '你好制图师世界。',
        ),
      ],
    );

    Widget buildPaddedOverlay({
      required Size size,
      required EdgeInsets safePadding,
      required TargetPlatform platform,
      required DeviceClass deviceClass,
      required bool desktop,
    }) {
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      final baseTheme = buildEchoTheme(tokens, Brightness.light).copyWith(
        platform: platform,
      );
      return ProviderScope(
        overrides: <Override>[
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(fakeEngine),
          audioSessionBridgeProvider
              .overrideWithValue(FakeAudioSessionBridge()),
        ],
        child: MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: safePadding,
            viewPadding: safePadding,
          ),
          child: EchoDeviceClassScope(
            deviceClass: deviceClass,
            child: MaterialApp(
              theme: baseTheme,
              home: FullscreenPlayerOverlay(
                request: req,
                desktop: desktop,
                onExitFullscreen: () {},
              ),
            ),
          ),
        ),
      );
    }

    for (final tc in const <({
      String name,
      Size size,
      EdgeInsets safePadding,
      TargetPlatform platform,
      DeviceClass deviceClass,
      bool desktop,
    })>[
      (
        name: 'iPhone portrait (390x844, safeBottom=34)',
        size: Size(390, 844),
        safePadding: EdgeInsets.only(top: 59, bottom: 34),
        platform: TargetPlatform.iOS,
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        desktop: false,
      ),
      (
        name: 'iPhone landscape (844x390, safeBottom=21)',
        size: Size(844, 390),
        safePadding: EdgeInsets.only(left: 59, right: 59, bottom: 21),
        platform: TargetPlatform.iOS,
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.landscape,
        ),
        desktop: false,
      ),
      (
        name: 'iPad landscape (1024x768, safeBottom=20)',
        size: Size(1024, 768),
        safePadding: EdgeInsets.only(bottom: 20),
        platform: TargetPlatform.iOS,
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.landscape,
        ),
        desktop: false,
      ),
      (
        name: 'Windows desktop (1280x800, safeBottom=0)',
        size: Size(1280, 800),
        safePadding: EdgeInsets.zero,
        platform: TargetPlatform.windows,
        deviceClass: DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        desktop: true,
      ),
    ]) {
      testWidgets(
        'keeps bottom bar compact, snug to safe area, and aligned with subtitle & mic on ${tc.name}',
        (tester) async {
          await tester.binding.setSurfaceSize(tc.size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            buildPaddedOverlay(
              size: tc.size,
              safePadding: tc.safePadding,
              platform: tc.platform,
              deviceClass: tc.deviceClass,
              desktop: tc.desktop,
            ),
          );
          await tester.pumpAndSettle();

          final barRect = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
          );
          final sliderRect = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_scrubber_slider')),
          );
          final exitRect = tester.getRect(
            find.byKey(const ValueKey<String>('player_fullscreen_exit_btn')),
          );
          final subtitleRect = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
          );
          final micRect = tester.getRect(
            find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
          );

          // Bar must be anchored flush to bottom of screen.
          expect(barRect.bottom, closeTo(tc.size.height, 0.5), reason: tc.name);

          // Content height above SafeArea.bottom stays compact (<= 86 logical px).
          final contentHeightAboveSafe =
              barRect.height - tc.safePadding.bottom;
          expect(
            contentHeightAboveSafe,
            lessThanOrEqualTo(86.0),
            reason: '${tc.name}: barHeight=${barRect.height}',
          );

          // Compact scrubber & compact button row even under iOS padded tap targets,
          // while preserving >= 24px vertical slider touch target.
          expect(
            sliderRect.height,
            inInclusiveRange(24.0, 32.0),
            reason: '${tc.name}: sliderHeight=${sliderRect.height}',
          );
          expect(
            exitRect.height,
            lessThanOrEqualTo(36.0),
            reason: '${tc.name}: exitHeight=${exitRect.height}',
          );

          // Respect horizontal safe-area insets (e.g., iPhone landscape notch).
          if (tc.safePadding.left > 0) {
            expect(
              sliderRect.left,
              greaterThanOrEqualTo(tc.safePadding.left),
              reason: tc.name,
            );
          }
          if (tc.safePadding.right > 0) {
            expect(
              exitRect.right,
              lessThanOrEqualTo(tc.size.width - tc.safePadding.right),
              reason: tc.name,
            );
          }

          // Snug vertical spacing between scrubber center and button row center.
          expect(
            exitRect.center.dy - sliderRect.center.dy,
            lessThanOrEqualTo(40.0),
            reason: tc.name,
          );

          // Subtitle and fixed shadow mic sit cleanly above the measured bar
          // with zero overlap and no excessive floating gap.
          final subtitleGap = barRect.top - subtitleRect.bottom;
          expect(
            subtitleGap,
            inInclusiveRange(6.0, 24.0),
            reason: '${tc.name}: subtitleGap=$subtitleGap',
          );
          final micGap = barRect.top - micRect.bottom;
          expect(
            micGap,
            inInclusiveRange(4.0, 20.0),
            reason: '${tc.name}: micGap=$micGap',
          );
          expect(tester.takeException(), isNull, reason: tc.name);
        },
      );
    }

    testWidgets(
      're-measures bottom bar cleanly on live iPhone portrait -> landscape rotation and supports slider drag seek',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildPaddedOverlay(
            size: const Size(390, 844),
            safePadding: const EdgeInsets.only(top: 59, bottom: 34),
            platform: TargetPlatform.iOS,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            desktop: false,
          ),
        );
        await tester.pumpAndSettle();

        final portraitBar = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
        );
        expect(portraitBar.height, closeTo(114.0, 2.0));

        // Dragging the compact 28px slider still seeks cleanly.
        await tester.drag(
          find.byKey(const ValueKey<String>('fullscreen_scrubber_slider')),
          const Offset(80, 0),
        );
        await tester.pumpAndSettle();
        expect(fakeEngine.currentState.position, greaterThan(Duration.zero));

        // Rotate same mounted widget to iPhone landscape (safeBottom 34 -> 21).
        await tester.binding.setSurfaceSize(const Size(844, 390));
        await tester.pumpWidget(
          buildPaddedOverlay(
            size: const Size(844, 390),
            safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
            platform: TargetPlatform.iOS,
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            desktop: false,
          ),
        );
        await tester.pumpAndSettle();

        final landscapeBar = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
        );
        final landscapeSubtitle = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final landscapeMic = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
        );

        expect(landscapeBar.height, closeTo(101.0, 2.0));
        expect(
          landscapeBar.top - landscapeSubtitle.bottom,
          inInclusiveRange(6.0, 24.0),
        );
        expect(
          landscapeBar.top - landscapeMic.bottom,
          inInclusiveRange(4.0, 20.0),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
