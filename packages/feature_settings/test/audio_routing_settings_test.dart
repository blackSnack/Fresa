import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Stage 2D Audio Routing Settings (#26)', () {
    late EchoDatabase db;
    late DomainEventBus bus;
    late FakeAudioSessionBridge audioBridge;

    setUp(() {
      db = EchoDatabase.inMemory();
      bus = DomainEventBus();
      audioBridge = FakeAudioSessionBridge();
    });

    tearDown(() async {
      await bus.dispose();
      await db.close();
    });

    testWidgets(
      'displays independent input/output audio device selectors, persists choices, and warns on Bluetooth HFP input',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        String? syncedIn;
        String? syncedOut;
        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsDatabaseProvider.overrideWithValue(db),
              settingsEventBusProvider.overrideWithValue(bus),
              settingsAudioSessionBridgeProvider.overrideWithValue(audioBridge),
              settingsOnAudioDevicesChangedProvider.overrideWithValue(
                (inId, outId) {
                  syncedIn = inId;
                  syncedOut = outId;
                },
              ),
            ],
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: const Scaffold(body: SettingsView()),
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

        // Select AirPods A2DP as output independently
        final outDropdown = find.byKey(
          const ValueKey<String>('settings_audio_output_dropdown'),
        );
        await tester.ensureVisible(outDropdown);
        await tester.tap(outDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('AirPods Stereo (A2DP)').last);
        await tester.pumpAndSettle();
        expect(syncedOut, 'out_airpods_a2dp');

        // Select HFP microphone -> triggers explicit HFP quality downgrade warning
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

        final persisted = await SettingsRepository(db: db).loadAudioDevicePrefs();
        expect(persisted.preferredInputDeviceId, 'in_airpods_hfp');
        expect(persisted.preferredOutputDeviceId, 'out_airpods_a2dp');
      },
    );

    testWidgets(
      'delegates audio routing to the system on mobile',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsDatabaseProvider.overrideWithValue(db),
              settingsEventBusProvider.overrideWithValue(bus),
              settingsAudioSessionBridgeProvider.overrideWithValue(audioBridge),
              settingsIsDesktopPlatformProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: const Scaffold(body: SettingsView()),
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
  });
}
