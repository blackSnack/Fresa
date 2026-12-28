import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_player/src/ui/anchored_word_popover.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

void main() {
  const repeatedWordRequest = PlayerLaunchRequest(
    mediaId: 'p0-audit-repeated-words',
    title: 'Shameless S01E01',
    sourceScheme: 'asset',
    sourceUri: 'assets/demo/demo_sprite_fright.mp4',
    cues: <PlayerCueItem>[
      PlayerCueItem(
        index: 0,
        startMs: 0,
        endMs: 5000,
        text: 'Seriously, you know that you are better than that tonight?',
        translation: '说真的，你知道你今晚比那样更好吗？',
      ),
      PlayerCueItem(
        index: 1,
        startMs: 5000,
        endMs: 12000,
        text:
            'Wait a second, I really waited outside for forty-five freezing minutes while the bouncer checked every single name twice before letting anybody get close to the front entrance of the club tonight.',
        translation: '等一下，我在外面冻了整整四十五分钟，保安把名单上每个人的名字都核对了两遍，才允许任何人靠近今晚俱乐部的前门。',
      ),
    ],
  );

  late FakeMediaEngine fakeEngine;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 60));
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Widget buildInline({
    required DeviceClass deviceClass,
    EdgeInsets safePadding = EdgeInsets.zero,
    double keyboardBottom = 0,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider
            .overrideWithValue(FakeAudioSessionBridge()),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Builder(
            builder: (context) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(
                  padding: safePadding,
                  viewPadding: safePadding,
                  viewInsets: EdgeInsets.only(bottom: keyboardBottom),
                ),
                child: Scaffold(
                  body: IntensivePlayerView(
                    request: repeatedWordRequest,
                    onBack: () {},
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget buildFullscreen({
    required DeviceClass deviceClass,
    EdgeInsets safePadding = EdgeInsets.zero,
    double keyboardBottom = 0,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.dark);
    return ProviderScope(
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider
            .overrideWithValue(FakeAudioSessionBridge()),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.dark),
          home: Builder(
            builder: (context) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(
                  padding: safePadding,
                  viewPadding: safePadding,
                  viewInsets: EdgeInsets.only(bottom: keyboardBottom),
                ),
                child: FullscreenPlayerOverlay(
                  request: repeatedWordRequest,
                  desktop: false,
                  onExitFullscreen: () {},
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  group('P0 subtitle audit on origin/master 1b7cca2', () {
    testWidgets(
      'inline phone portrait: tapping a repeated word ("you") throws ZERO duplicate GlobalKey errors and anchors to the exact tapped occurrence',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          await tester.binding.setSurfaceSize(const Size(393, 852));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            buildInline(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.phone,
                orientation: ScreenOrientation.portrait,
              ),
              safePadding: const EdgeInsets.only(top: 59, bottom: 34),
            ),
          );
          await tester.pumpAndSettle();

          // Bilingual translation must be visible by default (#269).
          expect(find.text('说真的，你知道你今晚比那样更好吗？'), findsOneWidget);

          // Tap the SECOND occurrence of "you" in the same cue.
          final youTokens = find.text('you');
          expect(youTokens, findsNWidgets(2));
          final secondYouRect = tester.getRect(youTokens.at(1));
          await tester.tap(youTokens.at(1));
          await tester.pumpAndSettle();
          FlutterError.onError = prevOnError;

          expect(
            errors.where((e) => e.toString().contains('GlobalKey')),
            isEmpty,
            reason: 'Errors: ${errors.map((e) => e.exceptionAsString()).toList()}',
          );
          final popFinder =
              find.byKey(const ValueKey<String>('player_word_popover'));
          expect(popFinder, findsOneWidget);
          final frame = tester.widget<AnchoredWordPopoverFrame>(
            find.byType(AnchoredWordPopoverFrame),
          );
          final popRect = tester.getRect(popFinder);
          expect(
            popRect.left + frame.placement.arrowCenterX,
            closeTo(secondYouRect.center.dx, 6.0),
          );
          expect(popRect.overlaps(secondYouRect), isFalse);
        } finally {
          FlutterError.onError = prevOnError;
        }
      },
    );

    testWidgets(
      'fullscreen phone landscape: tapping a repeated word ("that") throws ZERO duplicate GlobalKey errors and anchors to the tapped occurrence',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          await tester.binding.setSurfaceSize(const Size(852, 393));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            buildFullscreen(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.phone,
                orientation: ScreenOrientation.landscape,
              ),
              safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
            ),
          );
          await tester.pumpAndSettle();

          final youTokens = find.text('you');
          expect(youTokens, findsNWidgets(2));
          final secondYouRect = tester.getRect(youTokens.at(1));
          await tester.tap(youTokens.at(1));
          await tester.pumpAndSettle();
          FlutterError.onError = prevOnError;

          expect(
            errors.where((e) => e.toString().contains('GlobalKey')),
            isEmpty,
            reason: 'Errors: ${errors.map((e) => e.exceptionAsString()).toList()}',
          );
          final popFinder =
              find.byKey(const ValueKey<String>('fullscreen_word_popover'));
          expect(popFinder, findsOneWidget);
          final frame = tester.widget<AnchoredWordPopoverFrame>(
            find.byType(AnchoredWordPopoverFrame),
          );
          final popRect = tester.getRect(popFinder);
          expect(
            popRect.left + frame.placement.arrowCenterX,
            closeTo(secondYouRect.center.dx, 6.0),
          );
          expect(popRect.overlaps(secondYouRect), isFalse);
        } finally {
          FlutterError.onError = prevOnError;
        }
      },
    );

    testWidgets(
      'small iPhone SE landscape 667x375 fullscreen keeps bar snug and long subtitle clear of 36pt mic',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(667, 375));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildFullscreen(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            safePadding: EdgeInsets.zero,
          ),
        );
        await tester.pumpAndSettle();

        await fakeEngine.seek(const Duration(seconds: 6));
        await tester.pumpAndSettle();

        final bar = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_bottom_controls')),
        );
        final sub = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_subtitle_box')),
        );
        final mic = tester.getRect(
          find.byKey(const ValueKey<String>('fullscreen_shadow_mic_btn')),
        );
        expect(bar.height, closeTo(60.0, 2.0));
        expect(sub.overlaps(mic), isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'rotation + keyboard open/close + cue advance preserve stability without overflow or GlobalKey errors',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = prevOnError);

        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildInline(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            safePadding: const EdgeInsets.only(top: 59, bottom: 34),
          ),
        );
        await tester.pumpAndSettle();

        final dockBefore = tester
            .getTopLeft(find.byKey(const ValueKey<String>('player_control_dock')))
            .dy;

        // Open keyboard (viewInsets.bottom = 336) and close it.
        await tester.pumpWidget(
          buildInline(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            safePadding: const EdgeInsets.only(top: 59, bottom: 34),
            keyboardBottom: 336,
          ),
        );
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          buildInline(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            safePadding: const EdgeInsets.only(top: 59, bottom: 34),
            keyboardBottom: 0,
          ),
        );
        await tester.pumpAndSettle();

        final dockAfterKeyboard = tester
            .getTopLeft(find.byKey(const ValueKey<String>('player_control_dock')))
            .dy;
        expect(dockAfterKeyboard, closeTo(dockBefore, 0.5));

        // Rotate portrait -> landscape -> portrait.
        await tester.binding.setSurfaceSize(const Size(852, 393));
        await tester.pumpWidget(
          buildInline(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
          ),
        );
        await tester.pumpAndSettle();

        await tester.binding.setSurfaceSize(const Size(393, 852));
        await tester.pumpWidget(
          buildInline(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            safePadding: const EdgeInsets.only(top: 59, bottom: 34),
          ),
        );
        await tester.pumpAndSettle();

        // Advance to long cue (>5 lines) during continuous playback -> dock 0pt jump.
        await fakeEngine.seek(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        final dockOnLongCue = tester
            .getTopLeft(find.byKey(const ValueKey<String>('player_control_dock')))
            .dy;
        expect(dockOnLongCue, closeTo(dockBefore, 0.5));

        expect(errors, isEmpty);
      },
    );
  });
}
