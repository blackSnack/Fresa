import 'dart:async';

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

const _desktopClass = DeviceClass(
  os: HostOperatingSystem.windows,
  formFactor: DeviceFormFactor.desktop,
  orientation: ScreenOrientation.landscape,
);

const _phoneClass = DeviceClass(
  os: HostOperatingSystem.ios,
  formFactor: DeviceFormFactor.phone,
  orientation: ScreenOrientation.portrait,
);

Widget _harness({
  required Widget child,
  required FakeMediaEngine engine,
  DeviceClass deviceClass = _desktopClass,
  MediaQueryData? mediaQuery,
  List<Override> overrides = const <Override>[],
}) {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
  final app = MaterialApp(
    theme: buildEchoTheme(tokens, Brightness.light),
    home: Scaffold(body: child),
  );
  return ProviderScope(
    overrides: <Override>[
      ...requiredFakePlayerPortOverrides(),
      playerMediaEngineProvider.overrideWithValue(engine),
      audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
      ...overrides,
    ],
    child: EchoDeviceClassScope(
      deviceClass: deviceClass,
      child: mediaQuery == null
          ? app
          : MediaQuery(data: mediaQuery, child: app),
    ),
  );
}

void main() {
  testWidgets('#127 playback error shows once in dismissible banner, not duplicated in toast',
      (tester) async {
    final engine = FakeMediaEngine();
    addTearDown(engine.dispose);

    const request = PlayerLaunchRequest(
      mediaId: 'err-1',
      title: 'Broken media',
      sourceScheme: 'local',
      sourceUri: '',
      cues: <PlayerCueItem>[],
    );

    await tester.pumpWidget(
      _harness(
        engine: engine,
        child: IntensivePlayerView(request: request, onBack: () {}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.byKey(const ValueKey<String>('player_media_error_banner')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    final dismissBtn =
        find.byKey(const ValueKey<String>('player_media_error_dismiss_btn'));
    expect(dismissBtn, findsOneWidget);
    await tester.tap(dismissBtn);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('player_media_error_banner')),
      findsNothing,
    );
  });

  testWidgets('#130 inline video stage height stays constant between 1-line and multiline bilingual cues',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final engine = FakeMediaEngine(duration: const Duration(seconds: 20));
    addTearDown(engine.dispose);

    const request = PlayerLaunchRequest(
      mediaId: 'jitter-1',
      title: 'Jitter test',
      sourceScheme: 'local',
      sourceUri: '/tmp/jitter.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 3000,
          text: 'Hi!',
          translation: '嗨！',
        ),
        PlayerCueItem(
          index: 1,
          startMs: 3000,
          endMs: 9000,
          text:
              'This is an intentionally very long English subtitle sentence designed specifically to wrap across three or four or five separate lines inside the inline subtitle stage card so we can verify that the video frame never shrinks or jitters between cues.',
          translation:
              '这是一条刻意写得很长的中文字幕，用来测试双语模式下非全屏字幕区从单行切换到多行时，上方视频画面高度是否会发生明显挤压和反复抖动。',
        ),
      ],
    );

    await tester.pumpWidget(
      _harness(
        engine: engine,
        child: IntensivePlayerView(request: request, onBack: () {}),
      ),
    );
    await tester.pumpAndSettle();

    final shortHeight =
        tester.getSize(find.byKey(const ValueKey<String>('player_video_stage'))).height;

    await tester.tap(find.textContaining('intentionally very long'));
    await tester.pumpAndSettle();

    final longHeight =
        tester.getSize(find.byKey(const ValueKey<String>('player_video_stage'))).height;

    expect(longHeight, equals(shortHeight));
  });

  testWidgets('#131 TrimSaveModal keeps cancel enabled while saving and closes cleanly',
      (tester) async {
    final completer = Completer<String?>();
    final engine = FakeMediaEngine();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      _harness(
        engine: engine,
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showEchoModal<void>(
              context: context,
              maxWidth: 420,
              builder: (_) => TrimSaveModal(
                initialName: 'Clip 1',
                onSave: (_) => completer.future,
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
    await tester.pump();

    final cancelBtn = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey<String>('trim_cancel_btn')),
    );
    expect(cancelBtn.onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey<String>('trim_cancel_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('trim_save_modal')), findsNothing);

    completer.complete(null);
    await tester.pumpAndSettle();
  });

  testWidgets('#134 TrimSaveModal does not double-apply keyboard viewInsets on phone sheet',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final engine = FakeMediaEngine();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      _harness(
        engine: engine,
        deviceClass: _phoneClass,
        mediaQuery: const MediaQueryData(
          size: Size(390, 844),
          viewInsets: EdgeInsets.only(bottom: 300),
          padding: EdgeInsets.only(bottom: 34),
        ),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showEchoModal<void>(
              context: context,
              maxWidth: 420,
              builder: (_) => TrimSaveModal(
                initialName: 'Short clip',
                onSave: (_) async => null,
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final modalTitleRect =
        tester.getRect(find.byKey(const ValueKey<String>('trim_save_modal')));
    final cancelBtnRect =
        tester.getRect(find.byKey(const ValueKey<String>('trim_cancel_btn')));
    final contentHeight = cancelBtnRect.bottom - modalTitleRect.top;
    // Content itself is compact (< 220px), and bottom of buttons must sit near
    // keyboard top (844 - 300 = 544), NOT pushed up by an extra 300px!
    expect(contentHeight, lessThan(240));
    expect(cancelBtnRect.bottom, greaterThan(450));
  });

  testWidgets('#135 FullscreenPlayerOverlay exits idempotently from shortcuts panel and clears panel state',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final engine = FakeMediaEngine(duration: const Duration(seconds: 30));
    addTearDown(engine.dispose);

    var exitCount = 0;
    const req = PlayerLaunchRequest(
      mediaId: 'fs-exit-1',
      title: 'Exit test',
      sourceScheme: 'local',
      sourceUri: '/tmp/exit.mp4',
      cues: <PlayerCueItem>[
        PlayerCueItem(index: 0, startMs: 0, endMs: 4000, text: 'Hello world.'),
      ],
    );

    await tester.pumpWidget(
      _harness(
        engine: engine,
        child: FullscreenPlayerOverlay(
          request: req,
          desktop: true,
          onExitFullscreen: () => exitCount++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('fullscreen_shortcuts_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('fullscreen_shortcuts_panel')),
      findsOneWidget,
    );

    // Double rapid click on exit button + Escape must fire onExitFullscreen once.
    final exitBtn = find.byKey(const ValueKey<String>('fullscreen_top_exit_btn'));
    await tester.tap(exitBtn);
    await tester.tap(exitBtn, warnIfMissed: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(exitCount, equals(1));
    expect(
      find.byKey(const ValueKey<String>('fullscreen_shortcuts_panel')),
      findsNothing,
    );
  });

  testWidgets('#270 SentenceStudySheet play button never starts main player, and flashcard menu never fakes toast when unmounted',
      (tester) async {
    final engine = FakeMediaEngine(duration: const Duration(seconds: 20));
    addTearDown(engine.dispose);
    await engine.seek(const Duration(milliseconds: 1200));

    const cue = PlayerCueItem(
      index: 1,
      startMs: 4500,
      endMs: 8000,
      text: 'Hold on, the gate is open.',
      translation: '等一下，门开着。',
    );

    await tester.pumpWidget(
      _harness(
        engine: engine,
        child: const SentenceStudySheet(
          cue: cue,
          mediaId: 'm-1',
          languageCode: 'en',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(engine.currentState.isPlaying, isFalse);
    expect(engine.currentState.position, const Duration(milliseconds: 1200));
    await tester.tap(find.byKey(const ValueKey<String>('sentence_cue_play_btn')));
    await tester.pumpAndSettle();

    // Isolated cue playback MUST NEVER start or seek the main player (#270).
    expect(engine.currentState.position, const Duration(milliseconds: 1200));
    expect(engine.currentState.isPlaying, isFalse);

    await tester.tap(find.byKey(const ValueKey<String>('sentence_more_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加到闪卡'));
    await tester.pump();

    expect(find.text('已添加到闪卡'), findsNothing);
    expect(find.textContaining('未挂载'), findsOneWidget);
  });
}
