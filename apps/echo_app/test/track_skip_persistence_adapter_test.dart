import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/track_skip_persistence_adapter.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_track_adapter_test_');
    bundle = SqliteStorageBundle.open(
      rootDir: tempDir,
      persistFiles: false,
    );
    await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
  });

  tearDown(() async {
    await bundle.closeAll();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'bridges AudioTrackSessionController and skip configs end-to-end against SQLite',
    () async {
      final container = (await bundle.containerAndGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Adapter Series',
      ))
          .valueOrNull!;

      final ep1 = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep 1',
          containerId: container.id,
          episodeOrder: 1,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: '/ep1.mkv',
          durationMs: 45 * 60 * 1000,
        ),
      ))
          .valueOrNull!;

      final ep2 = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep 2',
          containerId: container.id,
          episodeOrder: 2,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: '/ep2.mkv',
          durationMs: 50 * 60 * 1000,
        ),
      ))
          .valueOrNull!;

      final ep3 = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep 3',
          containerId: container.id,
          episodeOrder: 3,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: '/ep3.mkv',
          durationMs: 40 * 60 * 1000,
        ),
      ))
          .valueOrNull!;

      final adapter = LibraryTrackAndSkipPersistenceAdapter(
        libraryId: StudyLibraryId.en,
        mediaLibrary: bundle.mediaLibrary,
        containerAndGroup: bundle.containerAndGroup,
      );

      // Seed track metadata for ep1, ep2 (different track id for English), ep3 (Japanese only).
      await adapter.saveAudioTrackSetting(
        MediaAudioTrackSettingRecord(
          mediaId: ep1.id,
          trackId: '1',
          languageCode: 'en',
          title: 'English Main',
          isDefault: true,
          updatedAt: 1,
        ),
        selectAsActive: true,
      );
      await adapter.saveAudioTrackSetting(
        MediaAudioTrackSettingRecord(
          mediaId: ep2.id,
          trackId: '2',
          languageCode: 'en',
          title: 'English Dub',
          updatedAt: 1,
        ),
      );
      await adapter.saveAudioTrackSetting(
        MediaAudioTrackSettingRecord(
          mediaId: ep3.id,
          trackId: '1',
          languageCode: 'ja',
          title: 'Japanese Only',
          isDefault: true,
          updatedAt: 1,
        ),
        selectAsActive: true,
      );

      final controller = AudioTrackSessionController(
        mediaId: ep1.id,
        containerId: container.id,
        tracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(
            id: '1',
            title: 'English Main',
            languageCode: 'en',
            isDefault: true,
          ),
        ],
        persistence: adapter,
        initialActiveTrackId: '1',
      );
      addTearDown(controller.dispose);

      await controller.load();
      await controller.updateTrackAdjustment(
        trackId: '1',
        delayMs: 500,
        gainDb: 3,
      );

      final batchRes = await controller.applyActiveTrackToSeries();
      expect(batchRes.isOk, isTrue);
      expect(batchRes.valueOrNull!.updatedEpisodeCount, 2); // ep1 + ep2
      expect(batchRes.valueOrNull!.skippedEpisodeCount, 1); // ep3

      expect((await adapter.loadSelectedAudioTrackId(ep2.id)).valueOrNull, '2');
      final ep2Settings =
          (await adapter.loadAudioTrackSettings(ep2.id)).valueOrNull!;
      expect(ep2Settings.single.delayMs, 500);
      expect(ep2Settings.single.gainDb, 3);
      expect(ep2Settings.single.title, 'English Dub');
      expect((await adapter.loadSelectedAudioTrackId(ep3.id)).valueOrNull, '1');

      // Skip intro/outro batch sync: 45m at 43:00 -> 2m outro -> 50m skips at 48:00.
      final skipCfg = SkipIntroOutroConfig(
        introDurationMs: 90000,
        outroDurationMs: SkipIntroOutroRules.outroFromCurrentPosition(
          positionMs: 43 * 60 * 1000,
          totalDurationMs: 45 * 60 * 1000,
        ),
      );
      expect(skipCfg.outroDurationMs, 120000);
      final updatedCount = await adapter.applySeriesSkipConfig(
        containerId: container.id,
        config: skipCfg,
      );
      expect(updatedCount.valueOrNull, 3);
      final loadedEp2Skip = (await adapter.loadSkipConfig(ep2.id)).valueOrNull!;
      expect(loadedEp2Skip.outroStartMsFor(50 * 60 * 1000), 48 * 60 * 1000);

      // Verify launch context lookup returns containerId, skipConfig, and nextEpisodeId via port.
      final ep1Launch = (await adapter.loadEpisodeLaunchContext(ep1.id)).valueOrNull!;
      expect(ep1Launch.containerId, container.id);
      expect(ep1Launch.nextEpisodeId, ep2.id);
      expect(ep1Launch.skipConfig.introDurationMs, 90000);
      expect(ep1Launch.skipConfig.outroDurationMs, 120000);

      final ep3Launch = (await adapter.loadEpisodeLaunchContext(ep3.id)).valueOrNull!;
      expect(ep3Launch.nextEpisodeId, isNull);
    },
  );
}
