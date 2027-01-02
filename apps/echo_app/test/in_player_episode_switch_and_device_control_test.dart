import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/platform_device_media_control.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_dictionary_port.dart';

Future<void> _settleDbWork(
  WidgetTester tester, {
  int rounds = 30,
}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MethodChannelDeviceMediaControlPort (ADR-0005 / ADR-0013 / #366)', () {
    test('unsupported platform declares false and returns explicit Err', () async {
      final port = MethodChannelDeviceMediaControlPort(
        supportsVolumeOverride: false,
        supportsBrightnessOverride: false,
      );
      expect(port.supportsVolumeControl, isFalse);
      expect(port.supportsBrightnessControl, isFalse);
      expect(
        (await port.getVolume()).errorOrNull?.code,
        EchoErrorCode.resourceUnavailable,
      );
      expect(
        (await port.setVolume(0.5)).errorOrNull?.code,
        EchoErrorCode.resourceUnavailable,
      );
      expect(
        (await port.getBrightness()).errorOrNull?.code,
        EchoErrorCode.resourceUnavailable,
      );
      expect(
        (await port.setBrightness(0.5)).errorOrNull?.code,
        EchoErrorCode.resourceUnavailable,
      );
    });

    test('supported iOS channel reads, writes, and clamps volume [0..1] and brightness [0.1..1]', () async {
      const channel = MethodChannel('app.echospeak/device_media_control_test');
      var nativeVolume = 0.65;
      var nativeBrightness = 0.72;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getVolume':
            return nativeVolume;
          case 'setVolume':
            nativeVolume = ((call.arguments as Map)['volume'] as num).toDouble();
            return nativeVolume;
          case 'getBrightness':
            return nativeBrightness;
          case 'setBrightness':
            nativeBrightness =
                ((call.arguments as Map)['brightness'] as num).toDouble();
            return nativeBrightness;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final port = MethodChannelDeviceMediaControlPort(
        channel: channel,
        supportsVolumeOverride: true,
        supportsBrightnessOverride: true,
      );
      expect((await port.getVolume()).valueOrNull, closeTo(0.65, 1e-6));
      expect((await port.setVolume(1.5)).valueOrNull, 1.0);
      expect((await port.setVolume(-0.3)).valueOrNull, 0.0);

      expect((await port.getBrightness()).valueOrNull, closeTo(0.72, 1e-6));
      expect((await port.setBrightness(0.01)).valueOrNull, 0.1);
      expect((await port.setBrightness(1.4)).valueOrNull, 1.0);
      expect(
        (await port.setVolume(double.nan)).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
    });
  });

  group('EchoShell in-player episode switching (ADR-0012 / #354)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('echo_ep_switch_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'flushes old position, restarts >=95% episode from 00:00, keeps IntensivePlayerView in place, stays put on offline SMB, and preserves learning records',
      timeout: const Timeout(Duration(seconds: 60)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final engine = FakeMediaEngine(duration: const Duration(seconds: 120));
        addTearDown(engine.dispose);
        final ep1File = File('${tempDir.path}/ep1.mp4')
          ..writeAsBytesSync(<int>[1, 2, 3, 4]);
        final ep2File = File('${tempDir.path}/ep2.mp4')
          ..writeAsBytesSync(<int>[5, 6, 7, 8]);
        final ep3MissingPath = '${tempDir.path}/missing_ep3.mp4';

        late String ep1Id;
        late String ep2Id;
        late String ep3Id;
        late EchoCompositionRoot root;

        await tester.runAsync(() async {
          final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await seedBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          final containerRes =
              await seedBundle.containerAndGroup.createContainer(
            StudyLibraryId.en,
            kind: MediaContainerKind.series,
            title: 'Friends S01',
          );
          expect(containerRes.isOk, isTrue);
          final containerId = containerRes.valueOrNull!.id;

          final r1 = await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Ep1 Pilot',
              containerId: containerId,
              episodeOrder: 1,
              sourceScheme: MediaSourceScheme.local,
              sourceUri: ep1File.path,
              durationMs: 120000,
            ),
          );
          final r2 = await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Ep2 Sonogram',
              containerId: containerId,
              episodeOrder: 2,
              sourceScheme: MediaSourceScheme.local,
              sourceUri: ep2File.path,
              durationMs: 120000,
            ),
          );
          final r3 = await seedBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            NewMediaItemRequest(
              mediaType: 'video',
              title: 'Ep3 Offline',
              containerId: containerId,
              episodeOrder: 3,
              sourceScheme: MediaSourceScheme.local,
              sourceUri: ep3MissingPath,
              durationMs: 120000,
            ),
          );
          ep1Id = r1.valueOrNull!.id;
          ep2Id = r2.valueOrNull!.id;
          ep3Id = r3.valueOrNull!.id;

          // Mark Ep1 as 98% watched (>=95% -> must restart at 00:00 on switch)
          await seedBundle.mediaLibrary.updatePlaybackPosition(
            StudyLibraryId.en,
            ep1Id,
            118000,
            durationMs: 120000,
          );
          // Mark Ep2 at 10s initially and attach a flashcard learning record
          await seedBundle.mediaLibrary.updatePlaybackPosition(
            StudyLibraryId.en,
            ep2Id,
            10000,
            durationMs: 120000,
          );
          final now = DateTime.now().millisecondsSinceEpoch;
          await seedBundle.learningRecords.saveFlashcard(
            StudyLibraryId.en,
            FlashcardRecord(
              id: 'fc-ep2-1',
              languageCode: 'en',
              cardType: 'word',
              frontText: 'acoustics',
              backMeaning: '声学效果',
              mediaId: ep2Id,
              timestampMs: 10000,
              dueAt: now,
              updatedAt: now,
            ),
          );
          await seedBundle.closeAll();

          root = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageRoot: tempDir,
            mediaEngine: engine,
            playbackTransport: InMemoryPlaybackTransportPort(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            animateDictationBreathing: false,
          );
        });

        addTearDown(() => tester.runAsync(root.dispose));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root.container,
            child: ProviderScope(
              overrides: <Override>[
                playerVideoRenderSurfaceProvider.overrideWithValue(null),
              ],
              child: const EchoApp(),
            ),
          ),
        );
        await tester.pump();
        await _settleDbWork(tester);
        await _settleDbWork(tester);

        // Open series -> Ep2 -> play
        await tester.tap(find.text('Friends S01'));
        await _settleDbWork(tester);
        await tester.tap(find.text('Ep2 Sonogram'));
        await _settleDbWork(tester);
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await _settleDbWork(tester);

        expect(find.byType(IntensivePlayerView), findsOneWidget);
        final elementBefore =
            tester.element(find.byType(IntensivePlayerView));
        final initialPlayer = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        expect(initialPlayer.request.mediaId, ep2Id);
        expect(initialPlayer.request.seriesEpisodes.length, 3);
        expect(initialPlayer.request.seriesEpisodes[2].isOffline, isTrue);

        // Advance Ep2 playback to 45s
        await engine.seek(const Duration(seconds: 45));
        await engine.play();
        await tester.pump();

        // Open episode selector from normal player header
        await tester.tap(
          find.byKey(const ValueKey<String>('player_header_episodes_btn')),
        );
        await tester.pumpAndSettle();

        // Attempt to tap missing/offline Ep3 -> stays on Ep2 transactionally
        await tester.tap(
          find.byKey(ValueKey<String>('episode_selector_row_$ep3Id')),
        );
        await tester.pump();
        expect(
          tester
              .widget<IntensivePlayerView>(find.byType(IntensivePlayerView))
              .request
              .mediaId,
          ep2Id,
        );

        // Now tap Ep1 (98% watched) -> switches in-place, restarts at 00:00, auto-plays!
        await tester.tap(
          find.byKey(ValueKey<String>('episode_selector_row_$ep1Id')),
        );
        await _settleDbWork(tester);
        await _settleDbWork(tester);

        final playerAfter = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        expect(playerAfter.request.mediaId, ep1Id);
        expect(playerAfter.request.initialPositionMs, 0);
        expect(playerAfter.request.autoPlayOnOpen, isTrue);
        expect(engine.currentState.isPlaying, isTrue);

        // Stable key keeps IntensivePlayerView mounted in-place (zero remount flicker!)
        expect(
          tester.element(find.byType(IntensivePlayerView)),
          same(elementBefore),
        );

        // Ep2's 45s progress was flushed atomically before switching
        await tester.runAsync(() async {
          final ep2Detail = await root.bundle.mediaLibrary
              .loadMediaDetail(StudyLibraryId.en, ep2Id);
          expect(ep2Detail.valueOrNull!.item.lastPositionMs, 45000);

          // Ep2's flashcard learning record is 100% preserved
          final cardsRes =
              await root.bundle.learningRecords.listFlashcards(StudyLibraryId.en);
          expect(
            cardsRes.valueOrNull!.any((c) => c.id == 'fc-ep2-1'),
            isTrue,
          );
        });
      },
    );
  });
}
