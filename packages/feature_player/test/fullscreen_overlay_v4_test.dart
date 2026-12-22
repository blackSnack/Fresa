import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
    List<Override> overrides = const <Override>[],
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        ...overrides,
      ],
      child: MaterialApp(
        theme: buildEchoTheme(tokens, Brightness.light),
        home: FullscreenPlayerOverlay(
          request: request,
          desktop: true,
          onExitFullscreen: onExit,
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
          playerMediaEngineProvider.overrideWithValue(fakeEngine),
        ],
        child: Builder(
          builder: (ctx) {
            container = ProviderScope.containerOf(ctx);
            final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
            return MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: FullscreenPlayerOverlay(
                request: req,
                desktop: true,
                onExitFullscreen: () {},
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
    // Unfamiliar word `resilient.` IS revealed as a blind-mode hint.
    expect(find.text('resilient.'), findsOneWidget);
  });
}
