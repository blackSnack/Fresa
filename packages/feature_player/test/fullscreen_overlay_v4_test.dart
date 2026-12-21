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
}
