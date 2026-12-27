import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late SqliteStorageBundle storageBundle;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_stage2d_e2e_');
    db = EchoDatabase.inMemory();
    storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
  });

  tearDown(() async {
    await storageBundle.closeAll();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget pumpApp({
    required FakeMediaEngine engine,
    required SmbTransport smbTransport,
    required FakeAudioSessionBridge audioBridge,
    required SimulatedShadowAudioRecorder recorder,
    SecurityBookmarkService? bookmarkService,
  }) {
    return ProviderScope(
      overrides: buildRootProviderOverrides(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        database: db,
        storageBundle: storageBundle,
        storageRoot: tempDir,
        initialActiveLibraryId: StudyLibraryId.en,
        assetStringLoader: (path) async => File(path).readAsStringSync(),
        mediaEngine: engine,
        smbTransport: smbTransport,
        audioSessionBridge: audioBridge,
        shadowAudioRecorder: recorder,
        securityBookmarkService: bookmarkService,
        onPlayCasAudioBytes: (bytes, speed) async {},
        animateDictationBreathing: false,
      ),
      child: const EchoApp(),
    );
  }

  group('Stage 2D E2E (#25, #26)', () {
    testWidgets(
      'SMB import + Windows UNC / player launch + Anti-HFP Shadowing Studio + Audio Routing Settings',
      timeout: const Timeout(Duration(seconds: 10)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final engine = FakeMediaEngine(duration: const Duration(seconds: 30));
        final audioBridge = FakeAudioSessionBridge();
        final recorder = SimulatedShadowAudioRecorder(emitInitialBurst: true);
        addTearDown(() async {
          await recorder.dispose();
          await engine.dispose();
        });

        final smbTransport = InMemorySmbTransport(
          expectedCredentials: const VfsCredentials(
            username: 'studio',
            password: 'pw',
          ),
          directories: <String, List<VfsEntry>>{
            '/': const <VfsEntry>[
              VfsEntry(path: '/Show', name: 'Show', isDirectory: true),
            ],
            '/Show': const <VfsEntry>[
              VfsEntry(
                path: '/Show/Lesson1.mp4',
                name: 'Lesson1.mp4',
                isDirectory: false,
                sizeBytes: 2048,
              ),
              VfsEntry(
                path: '/Show/Lesson1.srt',
                name: 'Lesson1.srt',
                isDirectory: false,
                sizeBytes: 256,
              ),
            ],
          },
          files: <String, Uint8List>{
            '/Show/Lesson1.srt': Uint8List.fromList(
              utf8.encode(
                '1\n00:00:01,000 --> 00:00:03,000\nShadowing across SMB share.\n',
              ),
            ),
          },
        );

        await tester.pumpWidget(
          pumpApp(
            engine: engine,
            smbTransport: smbTransport,
            audioBridge: audioBridge,
            recorder: recorder,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Switch to Tab 4 (导入) -> configure SMB -> browse -> import Lesson1.mp4
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('导入'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('import_smb_card')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_name')),
          'Studio SMB',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_url')),
          'smb://192.168.1.42/media',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_user')),
          'studio',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('webdav_form_pass')),
          'pw',
        );
        await tester.tap(find.byKey(const ValueKey<String>('webdav_form_save_btn')));
        await tester.pumpAndSettle();

        final conn = await db.select(db.remoteConnections).getSingle();
        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_open_${conn.id}')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('remote_entry_Show')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('remote_entry_Lesson1.mp4')),
        );
        await tester.pumpAndSettle();

        // 2. Switch to Tab 1 (资料库) -> open Lesson1 -> launch player -> open Shadowing Studio
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('资料库'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Lesson1'), findsOneWidget);
        await tester.tap(find.text('Lesson1'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await tester.pumpAndSettle();
        expect(find.byType(IntensivePlayerView), findsOneWidget);
        if (Platform.isWindows) {
          expect(
            engine.currentState.sourceUri,
            r'\\192.168.1.42\media\Show\Lesson1.mp4',
          );
        }

        // The V6 mic is one-tap recording: start directly, then stop without
        // settling while the live waveform animation is active.
        final shadowToggle =
            find.byKey(const ValueKey<String>('player_shadow_toggle_btn'));
        await tester.tap(shadowToggle);
        await tester.pump(const Duration(milliseconds: 160));
        expect(recorder.isRecording, isTrue);
        expect(audioBridge.currentState.mode, AudioRouteMode.shadowingAntiHfp);
        expect(audioBridge.currentState.isHfpProtected, isTrue);

        await tester.tap(shadowToggle);
        await tester.pump(const Duration(milliseconds: 160));
        for (var i = 0; i < 8 && recorder.isRecording; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(recorder.isRecording, isFalse);
        expect(
          audioBridge.currentState.mode,
          isNot(AudioRouteMode.shadowingAntiHfp),
        );
        for (var i = 0; i < 24; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        // Exit under the default PlayerExitBehavior.pauseAndClose and verify
        // that playback is paused before entering Settings.
        await engine.play();
        await tester.pump();
        final backFinder = find.byKey(const ValueKey<String>('player_back_btn'));
        await tester.tap(backFinder);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(find.byType(IntensivePlayerView), findsNothing);
        expect(engine.currentState.isPlaying, isFalse);

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
            matching: find.text('我的'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('profile_open_settings_btn')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_nav_audio_btn')),
        );
        await tester.pumpAndSettle();

        final routingCard = find.byKey(
          const ValueKey<String>('settings_audio_routing_card'),
        );
        await tester.ensureVisible(routingCard);
        await tester.pumpAndSettle();
        expect(routingCard, findsOneWidget);

        final inDropdown = find.byKey(
          const ValueKey<String>('settings_audio_input_dropdown'),
        );
        await tester.ensureVisible(inDropdown);
        await tester.tap(inDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('AirPods Hands-Free AG Audio').last);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('settings_audio_hfp_warning')),
          findsOneWidget,
        );
      },
    );
  });
}
