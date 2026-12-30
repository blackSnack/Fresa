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
  const testRequest = PlayerLaunchRequest(
    mediaId: 'issue-290-media',
    title: 'Shameless S01E01',
    sourceScheme: 'asset',
    sourceUri: 'assets/demo/demo_sprite_fright.mp4',
    cues: <PlayerCueItem>[
      PlayerCueItem(
        index: 0,
        startMs: 0,
        endMs: 5000,
        text: "Seriously, you're gonna let that bouncer treat you tonight?",
        translation: '说真的，你今晚就让那个保安那样对你吗？',
      ),
      PlayerCueItem(
        index: 1,
        startMs: 5000,
        endMs: 10000,
        text: 'Check the front door before closing.',
        translation: '打烊前检查一下前门。',
      ),
    ],
  );

  late FakeMediaEngine fakeEngine;

  setUp(() {
    fakeEngine = FakeMediaEngine();
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Widget buildInlineHarness({
    required DeviceClass deviceClass,
    EdgeInsets safePadding = EdgeInsets.zero,
    Size? viewportSize,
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
                  size: viewportSize ?? mq.size,
                ),
                child: Scaffold(
                  body: IntensivePlayerView(
                    request: testRequest,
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

  Widget buildFullscreenHarness({
    required DeviceClass deviceClass,
    required bool desktop,
    EdgeInsets safePadding = EdgeInsets.zero,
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
                ),
                child: FullscreenPlayerOverlay(
                  request: testRequest,
                  desktop: desktop,
                  onExitFullscreen: () {},
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  group('#290 computeAnchoredWordPopoverPlacement geometry', () {
    test('centers directly above anchor word with downward arrow locked to word center', () {
      const anchor = Rect.fromLTWH(160, 420, 72, 26);
      final p = computeAnchoredWordPopoverPlacement(
        anchorRect: anchor,
        viewportSize: const Size(393, 852),
        safePadding: const EdgeInsets.only(top: 59, bottom: 34),
        preferredWidth: 280,
      );

      expect(p.placeBelow, isFalse);
      expect(p.bottom, isNotNull);
      expect(p.top, isNull);
      expect(p.left + p.arrowCenterX, closeTo(anchor.center.dx, 0.5));
      // Arrow tip sits strictly above anchor.top (8pt arrow + 4pt gap).
      final arrowTipY = 852 - p.bottom! + 8.0;
      expect(arrowTipY, closeTo(anchor.top - 4.0, 0.5));
    });

    test('clamps card inside left and right safe edges while sliding arrow to target word', () {
      const leftAnchor = Rect.fromLTWH(12, 420, 60, 26);
      final leftP = computeAnchoredWordPopoverPlacement(
        anchorRect: leftAnchor,
        viewportSize: const Size(393, 852),
        safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
        preferredWidth: 260,
      );
      expect(leftP.left, greaterThanOrEqualTo(59 + 12));
      expect(leftP.arrowCenterX, closeTo(18.0, 0.5));

      const rightAnchor = Rect.fromLTWH(780, 300, 60, 26);
      final rightP = computeAnchoredWordPopoverPlacement(
        anchorRect: rightAnchor,
        viewportSize: const Size(852, 393),
        safePadding: const EdgeInsets.only(left: 59, right: 59, bottom: 21),
        preferredWidth: 280,
      );
      expect(rightP.left + rightP.width, lessThanOrEqualTo(852 - 59 - 12));
      expect(rightP.arrowCenterX, closeTo(rightP.width - 18.0, 0.5));
    });

    test('flips below word when headroom above is insufficient and keeps upward arrow aligned', () {
      const highAnchor = Rect.fromLTWH(140, 84, 70, 26);
      final p = computeAnchoredWordPopoverPlacement(
        anchorRect: highAnchor,
        viewportSize: const Size(393, 852),
        safePadding: const EdgeInsets.only(top: 59, bottom: 34),
        preferredWidth: 280,
        estimatedHeight: 190,
      );

      expect(p.placeBelow, isTrue);
      expect(p.top, isNotNull);
      expect(p.bottom, isNull);
      expect(p.left + p.arrowCenterX, closeTo(highAnchor.center.dx, 0.5));
      final arrowTipY = p.top! - 8.0;
      expect(arrowTipY, closeTo(highAnchor.bottom + 4.0, 0.5));
    });
  });

  group('#290 responsive side-rail vs anchored word popover across viewports', () {
    for (final spec in const <({
      String name,
      Size size,
      DeviceClass deviceClass,
      bool expectSideRail,
    })>[
      (
        name: 'Windows/macOS desktop wide 1280x720',
        size: Size(1280, 720),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        expectSideRail: true,
      ),
      (
        name: 'macOS desktop wide 1280x720',
        size: Size(1280, 720),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.macos,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        expectSideRail: true,
      ),
      (
        name: 'iPad Pro landscape 1194x834',
        size: Size(1194, 834),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.landscape,
        ),
        expectSideRail: true,
      ),
      (
        name: 'iPad landscape 1024x768',
        size: Size(1024, 768),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.landscape,
        ),
        expectSideRail: true,
      ),
      (
        name: 'Desktop narrow 760x720',
        size: Size(760, 720),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.macos,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        expectSideRail: false,
      ),
      (
        name: 'iPad portrait 768x1024',
        size: Size(768, 1024),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
        expectSideRail: false,
      ),
      (
        name: 'iPad Split View 507x834',
        size: Size(507, 834),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
        expectSideRail: false,
      ),
      (
        name: 'iPhone portrait 393x852',
        size: Size(393, 852),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        expectSideRail: false,
      ),
      (
        name: 'iPhone landscape 852x393 (height < 520)',
        size: Size(852, 393),
        deviceClass: DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.landscape,
        ),
        expectSideRail: false,
      ),
    ]) {
      testWidgets('${spec.name} follows available space threshold', (tester) async {
        await tester.binding.setSurfaceSize(spec.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildInlineHarness(deviceClass: spec.deviceClass),
        );
        await tester.pumpAndSettle();

        final dictCard = find.byKey(const ValueKey<String>('player_dict_card'));
        final transcriptCard =
            find.byKey(const ValueKey<String>('player_transcript_card'));
        final popover = find.byKey(const ValueKey<String>('player_word_popover'));

        if (spec.expectSideRail) {
          expect(dictCard, findsOneWidget);
          expect(transcriptCard, findsOneWidget);
          // Right rail stacks dictionary above synced transcript.
          expect(
            tester.getTopLeft(dictCard).dy,
            lessThan(tester.getTopLeft(transcriptCard).dy),
          );
          expect(
            (tester.getTopLeft(dictCard).dx -
                    tester.getTopLeft(transcriptCard).dx)
                .abs(),
            lessThanOrEqualTo(1.0),
          );

          await tester.tap(find.text('bouncer'));
          await tester.pumpAndSettle();
          expect(popover, findsNothing);
          expect(
            find.descendant(of: dictCard, matching: find.text('bouncer')),
            findsOneWidget,
          );
        } else {
          expect(dictCard, findsNothing);
          expect(transcriptCard, findsNothing);

          final wordFinder = find.text('bouncer');
          await tester.ensureVisible(wordFinder);
          await tester.pumpAndSettle();
          final wordRect = tester.getRect(wordFinder);
          await tester.tap(wordFinder);
          await tester.pumpAndSettle();

          expect(popover, findsOneWidget);
          final frameFinder = find.byType(AnchoredWordPopoverFrame);
          expect(frameFinder, findsOneWidget);
          final frame = tester.widget<AnchoredWordPopoverFrame>(frameFinder);
          final popRect = tester.getRect(popover);

          // Arrow tip stays aligned with tapped word center.
          final arrowTipX = popRect.left + frame.placement.arrowCenterX;
          expect(arrowTipX, closeTo(wordRect.center.dx, 6.0));
          // Never covers the tapped word itself.
          expect(popRect.overlaps(wordRect), isFalse);
        }

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'live window resize switches side-rail <-> popover and preserves selected word',
      (tester) async {
        const dc = DeviceClass(
          os: HostOperatingSystem.macos,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        );
        await tester.binding.setSurfaceSize(const Size(1280, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildInlineHarness(deviceClass: dc));
        await tester.pumpAndSettle();

        // Tap word in wide side-rail mode -> updates right rail, no bubble.
        await tester.tap(find.text('bouncer'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('player_dict_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('player_word_popover')),
          findsNothing,
        );

        // Shrink narrow -> popover appears anchored to bouncer, no side rail.
        await tester.binding.setSurfaceSize(const Size(720, 720));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('player_dict_card')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('player_word_popover')),
          findsOneWidget,
        );

        // Grow wide again -> right rail returns with bouncer still selected, no bubble.
        await tester.binding.setSurfaceSize(const Size(1280, 720));
        await tester.pumpAndSettle();
        final dictCard = find.byKey(const ValueKey<String>('player_dict_card'));
        expect(dictCard, findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('player_word_popover')),
          findsNothing,
        );
        expect(
          find.descendant(of: dictCard, matching: find.text('bouncer')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'fullscreen word tap uses anchored arrow popover directly above tapped word on phone and desktop',
      (tester) async {
        for (final tc in const <({
          String name,
          Size size,
          EdgeInsets safe,
          DeviceClass dc,
          bool desktop,
        })>[
          (
            name: 'iPhone portrait 393x852',
            size: Size(393, 852),
            safe: EdgeInsets.only(top: 59, bottom: 34),
            dc: DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.portrait,
            ),
            desktop: false,
          ),
          (
            name: 'iPhone landscape 852x393',
            size: Size(852, 393),
            safe: EdgeInsets.only(left: 59, right: 59, bottom: 21),
            dc: DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: ScreenOrientation.landscape,
            ),
            desktop: false,
          ),
          (
            name: 'Desktop 1280x720',
            size: Size(1280, 720),
            safe: EdgeInsets.zero,
            dc: DeviceClass(
              os: HostOperatingSystem.macos,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            desktop: true,
          ),
        ]) {
          await tester.binding.setSurfaceSize(tc.size);
          await tester.pumpWidget(
            buildFullscreenHarness(
              deviceClass: tc.dc,
              desktop: tc.desktop,
              safePadding: tc.safe,
            ),
          );
          await tester.pumpAndSettle();

          final wordFinder = find.text('bouncer');
          await tester.ensureVisible(wordFinder);
          await tester.pumpAndSettle();
          final wordRect = tester.getRect(wordFinder);
          await tester.tap(wordFinder);
          await tester.pumpAndSettle();

          final popFinder =
              find.byKey(const ValueKey<String>('fullscreen_word_popover'));
          expect(popFinder, findsOneWidget, reason: tc.name);
          final frame =
              tester.widget<AnchoredWordPopoverFrame>(find.byType(AnchoredWordPopoverFrame));
          final popRect = tester.getRect(popFinder);

          expect(
            popRect.left + frame.placement.arrowCenterX,
            closeTo(wordRect.center.dx, 6.0),
            reason: tc.name,
          );
          expect(popRect.overlaps(wordRect), isFalse, reason: tc.name);
          expect(tester.takeException(), isNull, reason: tc.name);
        }
        await tester.binding.setSurfaceSize(null);
      },
    );

    testWidgets(
      'anchored word popover tracks tapped word vertically when scrolling an overflowing cue',
      (tester) async {
        const longRequest = PlayerLaunchRequest(
          mediaId: 'issue-290-scroll-media',
          title: 'Scroll Anchor Test',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          cues: <PlayerCueItem>[
            PlayerCueItem(
              index: 0,
              startMs: 0,
              endMs: 12000,
              text:
                  'Long after midnight when the coastal train finally vanished '
                  'beyond the silvery cliffs she opened the weathered notebook '
                  'and whispered bouncer while checking every single door along '
                  'the quiet harbor corridor before the lantern flickered out '
                  'across the cobblestone street tonight until dawn returned '
                  'through the misty garden gate beyond the ancient lighthouse '
                  'wall where fishermen gathered early every morning to repair '
                  'their wooden boats and sing old ballads across the bay '
                  'beneath drifting clouds.',
              translation:
                  '午夜过后很久，当沿海列车终于消失在银色悬崖之外时，她翻开风化的笔记本轻声念着保安这个词，在灯笼熄灭前逐一检查港口走廊上的每一扇门。',
            ),
          ],
        );

        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...requiredFakePlayerPortOverrides(),
              playerMediaEngineProvider.overrideWithValue(fakeEngine),
              audioSessionBridgeProvider
                  .overrideWithValue(FakeAudioSessionBridge()),
            ],
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.phone,
                orientation: ScreenOrientation.portrait,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(393, 852),
                    padding: EdgeInsets.only(top: 59, bottom: 34),
                    viewPadding: EdgeInsets.only(top: 59, bottom: 34),
                  ),
                  child: Scaffold(
                    body: IntensivePlayerView(
                      request: longRequest,
                      onBack: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final stageFinder =
            find.byKey(const ValueKey<String>('player_subtitle_stage'));
        final wordFinder = find.descendant(
          of: stageFinder,
          matching: find.text('bouncer'),
        );
        await tester.ensureVisible(wordFinder);
        await tester.pumpAndSettle();
        final wordRectBefore = tester.getRect(wordFinder);
        await tester.tap(wordFinder);
        await tester.pumpAndSettle();

        final popFinder =
            find.byKey(const ValueKey<String>('player_word_popover'));
        expect(popFinder, findsOneWidget);
        final frameBefore = tester.widget<AnchoredWordPopoverFrame>(
          find.byType(AnchoredWordPopoverFrame),
        );
        final popRectBefore = tester.getRect(popFinder);
        final arrowTipBefore = frameBefore.placement.placeBelow
            ? popRectBefore.top - 8.0
            : popRectBefore.bottom + 8.0;
        final anchorToArrowDeltaBefore = frameBefore.placement.placeBelow
            ? arrowTipBefore - wordRectBefore.bottom
            : wordRectBefore.top - arrowTipBefore;
        expect(
          anchorToArrowDeltaBefore,
          inInclusiveRange(2.0, 24.0),
          reason:
              'placeBelow=${frameBefore.placement.placeBelow} '
              'word=$wordRectBefore pop=$popRectBefore',
        );

        // Scroll the subtitle card slightly while popover stays open.
        final scrollFinder = find.descendant(
          of: stageFinder,
          matching: find.byType(Scrollable),
        );
        final scrollable = tester.state<ScrollableState>(scrollFinder);
        expect(scrollable.position.maxScrollExtent, greaterThan(40.0));
        final beforePixels = scrollable.position.pixels;
        final targetDelta =
            (scrollable.position.maxScrollExtent - beforePixels) >= 40.0
                ? 36.0
                : -36.0;
        scrollable.position.jumpTo(
          (beforePixels + targetDelta)
              .clamp(0.0, scrollable.position.maxScrollExtent),
        );
        await tester.pumpAndSettle();

        final wordRectAfter = tester.getRect(wordFinder);
        final actualWordDelta = wordRectAfter.top - wordRectBefore.top;
        expect(actualWordDelta.abs(), greaterThan(15.0));

        final frameAfter = tester.widget<AnchoredWordPopoverFrame>(
          find.byType(AnchoredWordPopoverFrame),
        );
        final popRectAfter = tester.getRect(popFinder);
        final arrowTipAfter = frameAfter.placement.placeBelow
            ? popRectAfter.top - 8.0
            : popRectAfter.bottom + 8.0;
        final anchorToArrowDeltaAfter = frameAfter.placement.placeBelow
            ? arrowTipAfter - wordRectAfter.bottom
            : wordRectAfter.top - arrowTipAfter;
        expect(
          anchorToArrowDeltaAfter,
          closeTo(anchorToArrowDeltaBefore, 2.0),
          reason:
              'Popover arrow must re-sync when the overflowing cue scrolls '
              '(word moved $actualWordDelta, before=$arrowTipBefore, after=$arrowTipAfter)',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
