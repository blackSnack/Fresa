import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_ports.dart';

void main() {
  group('Stage 2D Audio Routing Settings (#26)', () {
    late FakeSettingsPort settingsPort;

    setUp(() {
      settingsPort = FakeSettingsPort();
    });

    testWidgets(
      'displays independent input/output audio device selectors, persists choices, and warns on Bluetooth HFP input',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final audioBridge = FakeAudioSessionBridge();
        final coordinator = AudioFocusCoordinator(sessionBridge: audioBridge);
        addTearDown(() {
          // Match apps/echo_app/lib/src/providers.dart: unawaited disposal avoids
          // blocking FakeAsync on broadcast StreamSubscription.cancel().
          unawaited(coordinator.dispose());
          unawaited(audioBridge.dispose());
        });

        String? syncedIn;
        String? syncedOut;
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildBaseSettingsOverrides(
                settingsPort: settingsPort,
                audioBridge: audioBridge,
                audioFocusCoordinator: coordinator,
              ),
              settingsIsDesktopPlatformProvider.overrideWithValue(true),
              settingsOnAudioDevicesChangedProvider.overrideWithValue(
                (inId, outId) {
                  syncedIn = inId;
                  syncedOut = outId;
                },
              ),
            ],
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: const Scaffold(body: SettingsView()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_audio_btn')),
        );
        await tester.pumpAndSettle();

        final routingCard = find.byKey(
          const ValueKey<String>('audio_routing_card'),
        );
        await tester.ensureVisible(routingCard);
        await tester.pumpAndSettle();
        expect(routingCard, findsOneWidget);

        // Select AirPods A2DP as output independently.
        final outDropdown = find.byKey(
          const ValueKey<String>('settings_audio_output_dropdown'),
        );
        await tester.ensureVisible(outDropdown);
        await tester.tap(outDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('AirPods Stereo (A2DP)').last);
        await tester.pumpAndSettle();
        expect(syncedOut, 'out_airpods_a2dp');

        // Select HFP microphone -> triggers explicit HFP quality downgrade warning.
        final inDropdown = find.byKey(
          const ValueKey<String>('settings_audio_input_dropdown'),
        );
        await tester.ensureVisible(inDropdown);
        await tester.tap(inDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('AirPods Hands-Free AG Audio').last);
        await tester.pumpAndSettle();

        expect(syncedIn, 'in_airpods_hfp');
        expect(
          find.byKey(const ValueKey<String>('settings_audio_hfp_warning')),
          findsOneWidget,
        );

        final persisted =
            (await settingsPort.loadAudioDevicePrefs()).valueOrNull!;
        expect(persisted.preferredInputDeviceId, 'in_airpods_hfp');
        expect(persisted.preferredOutputDeviceId, 'out_airpods_a2dp');
      },
    );

    testWidgets(
      'delegates audio routing to the system on mobile',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final audioBridge = FakeAudioSessionBridge();
        final coordinator = AudioFocusCoordinator(sessionBridge: audioBridge);
        addTearDown(() {
          unawaited(coordinator.dispose());
          unawaited(audioBridge.dispose());
        });

        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildBaseSettingsOverrides(
                settingsPort: settingsPort,
                audioBridge: audioBridge,
                audioFocusCoordinator: coordinator,
              ),
              settingsIsDesktopPlatformProvider.overrideWithValue(false),
            ],
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.phone,
                orientation: ScreenOrientation.portrait,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: const Scaffold(body: SettingsView()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_audio_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('audio_routing_input_dropdown')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('audio_routing_output_dropdown')),
          findsNothing,
        );
        expect(
          find.textContaining('手机端由系统音频路由自动托管'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'removes redundant anti-HFP toggle, places study switches in 播放与退出, and runs speaker/mic self-tests',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 960));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final audioBridge = FakeAudioSessionBridge();
        final coordinator = AudioFocusCoordinator(sessionBridge: audioBridge);
        final recorder = SimulatedShadowAudioRecorder(emitInitialBurst: true);
        addTearDown(() {
          unawaited(recorder.dispose());
          unawaited(coordinator.dispose());
          unawaited(audioBridge.dispose());
        });
        final playedWavs = <Uint8List>[];
        StudyPlaybackSettings? syncedStudy;

        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildBaseSettingsOverrides(
                settingsPort: settingsPort,
                audioBridge: audioBridge,
                audioFocusCoordinator: coordinator,
                shadowRecorder: recorder,
              ),
              settingsIsDesktopPlatformProvider.overrideWithValue(true),
              settingsPlayTestAudioProvider.overrideWithValue((bytes) async {
                playedWavs.add(bytes);
              }),
              settingsOnStudyPlaybackChangedProvider.overrideWithValue(
                (prefs) => syncedStudy = prefs,
              ),
            ],
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: const Scaffold(body: SettingsView()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_audio_btn')),
        );
        await tester.pumpAndSettle();

        // Redundant anti-HFP toggle is removed (protection defaults on).
        expect(
          find.byKey(const ValueKey<String>('settings_shadow_anti_hfp_switch')),
          findsNothing,
        );
        // Study switches live inside 播放与退出 (outside audio_routing_card).
        final routingCard =
            find.byKey(const ValueKey<String>('audio_routing_card'));
        expect(
          find.descendant(
            of: routingCard,
            matching: find.byKey(
              const ValueKey<String>('audio_routing_auto_pause_switch'),
            ),
          ),
          findsNothing,
        );
        final autoPause =
            find.byKey(const ValueKey<String>('audio_routing_auto_pause_switch'));
        await tester.ensureVisible(autoPause);
        await tester.tap(autoPause);
        await tester.pumpAndSettle();
        expect(syncedStudy?.autoPauseOnWordTap, isFalse);

        // Speaker chime test emits valid RIFF/WAVE bytes.
        final spkBtn =
            find.byKey(const ValueKey<String>('settings_test_speaker_btn'));
        await tester.ensureVisible(spkBtn);
        await tester.tap(spkBtn);
        await tester.pumpAndSettle();
        expect(playedWavs, hasLength(1));
        expect(String.fromCharCodes(playedWavs.first.sublist(0, 4)), 'RIFF');
        expect(
          find.byKey(const ValueKey<String>('settings_speaker_test_status')),
          findsOneWidget,
        );

        // Mic test captures PCM burst, shows status, and plays back normalized WAV.
        final micBtn =
            find.byKey(const ValueKey<String>('settings_test_mic_btn'));
        await tester.ensureVisible(micBtn);
        await tester.tap(micBtn);
        await tester.pump();
        expect(find.text('停止并回放'), findsOneWidget);
        recorder.pushTestPcmChunk(
          Int16List.fromList(List<int>.filled(640, 12000)),
        );
        await tester.pump();
        final stopBtn = find.text('停止并回放');
        await tester.ensureVisible(stopBtn);
        await tester.tap(stopBtn);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(playedWavs, hasLength(2));
        expect(String.fromCharCodes(playedWavs.last.sublist(0, 4)), 'RIFF');
        expect(find.textContaining('麦克风正常'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
      },
    );
  });
}
