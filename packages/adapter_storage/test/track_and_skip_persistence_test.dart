import 'dart:io';

import 'package:adapter_storage/src/database_connection_pool.dart';
import 'package:adapter_storage/src/sqlite_container_group_adapter.dart';
import 'package:adapter_storage/src/sqlite_media_library_adapter.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late Directory userMediaDir;
  late StorageDatabasePool pool;
  late SqliteMediaLibraryAdapter mediaLibrary;
  late SqliteContainerGroupAdapter containerGroup;

  Future<File> createDummyMedia(String name) async {
    final file = File(p.join(userMediaDir.path, name));
    await file.writeAsBytes(const <int>[1, 2, 3, 4]);
    return file;
  }

  Future<MediaItemRecord> importEpisode(
    StudyLibraryId libraryId, {
    required String title,
    required String fileName,
    String? containerId,
    int episodeOrder = 0,
    int durationMs = 0,
    String? selectedAudioTrackId,
  }) async {
    final file = await createDummyMedia(fileName);
    final res = await mediaLibrary.importMediaItem(
      libraryId,
      NewMediaItemRequest(
        mediaType: 'video',
        title: title,
        containerId: containerId,
        episodeOrder: episodeOrder,
        sourceScheme: MediaSourceScheme.local,
        sourceUri: file.path,
        durationMs: durationMs,
        selectedAudioTrackId: selectedAudioTrackId,
      ),
    );
    expect(res.isOk, isTrue, reason: 'Failed to import $title: ${res.errorOrNull}');
    return res.valueOrNull!;
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_track_skip_');
    userMediaDir =
        await Directory.systemTemp.createTemp('echo_track_skip_media_');
    pool = StorageDatabasePool(rootDir: tempDir);
    mediaLibrary = SqliteMediaLibraryAdapter(pool: pool);
    containerGroup = SqliteContainerGroupAdapter(pool: pool);
  });

  tearDown(() async {
    await pool.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
    if (await userMediaDir.exists()) {
      await userMediaDir.delete(recursive: true);
    }
  });

  group('saveAudioTrackSetting bounds and per-track isolation', () {
    test('rejects out-of-range delay/gain and accepts exact boundaries',
        () async {
      final item = await importEpisode(
        StudyLibraryId.en,
        title: 'Boundary Clip',
        fileName: 'boundary.mp4',
      );

      for (final badDelay in const <int>[-10001, 10001]) {
        final res = await mediaLibrary.saveAudioTrackSetting(
          StudyLibraryId.en,
          MediaAudioTrackSettingRecord(
            mediaId: item.id,
            trackId: '1',
            delayMs: badDelay,
            gainDb: 0,
            updatedAt: 1,
          ),
        );
        expect(res.isErr, isTrue, reason: 'delayMs=$badDelay should fail');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      }

      for (final badGain in const <int>[-21, 21]) {
        final res = await mediaLibrary.saveAudioTrackSetting(
          StudyLibraryId.en,
          MediaAudioTrackSettingRecord(
            mediaId: item.id,
            trackId: '1',
            delayMs: 0,
            gainDb: badGain,
            updatedAt: 1,
          ),
        );
        expect(res.isErr, isTrue, reason: 'gainDb=$badGain should fail');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      }

      final minRes = await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: item.id,
          trackId: '1',
          delayMs: -10000,
          gainDb: -20,
          updatedAt: 2,
        ),
      );
      expect(minRes.isOk, isTrue);

      final maxRes = await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: item.id,
          trackId: '2',
          delayMs: 10000,
          gainDb: 20,
          updatedAt: 3,
        ),
      );
      expect(maxRes.isOk, isTrue);

      final saved = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.en,
        item.id,
      ))
          .valueOrNull!;
      expect(saved, hasLength(2));
      expect(saved[0].trackId, '1');
      expect(saved[0].delayMs, -10000);
      expect(saved[0].gainDb, -20);
      expect(saved[1].trackId, '2');
      expect(saved[1].delayMs, 10000);
      expect(saved[1].gainDb, 20);
    });

    test('isolates track 1 edits and delay reset from track 2, gain, and selection',
        () async {
      final item = await importEpisode(
        StudyLibraryId.en,
        title: 'Dual Track Show',
        fileName: 'dual_track.mp4',
      );

      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: item.id,
          trackId: '1',
          delayMs: 350,
          gainDb: 8,
          languageCode: 'en',
          title: 'English',
          isDefault: true,
          updatedAt: 10,
        ),
        selectAsActive: true,
      );
      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: item.id,
          trackId: '2',
          delayMs: -250,
          gainDb: -4,
          languageCode: 'ja',
          title: 'Japanese',
          isDefault: false,
          updatedAt: 11,
        ),
      );

      // Update track 1 delay/gain without selecting track 2.
      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: item.id,
          trackId: '1',
          delayMs: 600,
          gainDb: 12,
          languageCode: 'en',
          title: 'English',
          isDefault: true,
          updatedAt: 20,
        ),
      );

      var tracks = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.en,
        item.id,
      ))
          .valueOrNull!;
      expect(tracks[0].delayMs, 600);
      expect(tracks[0].gainDb, 12);
      expect(tracks[1].delayMs, -250);
      expect(tracks[1].gainDb, -4);

      // Reset track 1 delay to 0 while keeping gain and active selection.
      final reset = AudioTrackConfig(
        trackId: tracks[0].trackId,
        delayMs: tracks[0].delayMs,
        gainDb: tracks[0].gainDb,
      ).resetDelay();
      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: item.id,
          trackId: reset.trackId,
          delayMs: reset.delayMs,
          gainDb: reset.gainDb,
          languageCode: tracks[0].languageCode,
          title: tracks[0].title,
          isDefault: tracks[0].isDefault,
          updatedAt: 30,
        ),
      );

      tracks = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.en,
        item.id,
      ))
          .valueOrNull!;
      final reloadedItem = (await mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        item.id,
      ))
          .valueOrNull!;
      expect(tracks[0].delayMs, 0);
      expect(tracks[0].gainDb, 12);
      expect(tracks[1].delayMs, -250);
      expect(tracks[1].gainDb, -4);
      expect(reloadedItem.selectedAudioTrackId, '1');
    });
  });

  group('applySeriesAudioTrackConfig with resolvedTrackIdsByEpisode', () {
    test('maps distinct target tracks per episode, skips unmapped, and preserves existing metadata',
        () async {
      final series = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Multi-Track Series',
      ))
          .valueOrNull!;

      final ep1 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 1',
        fileName: 'ep1.mp4',
        containerId: series.id,
        episodeOrder: 1,
        selectedAudioTrackId: '1',
      );
      final ep2 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 2',
        fileName: 'ep2.mp4',
        containerId: series.id,
        episodeOrder: 2,
        selectedAudioTrackId: '2',
      );
      final ep3 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 3',
        fileName: 'ep3.mp4',
        containerId: series.id,
        episodeOrder: 3,
        selectedAudioTrackId: '9',
      );
      final ep4 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 4',
        fileName: 'ep4.mp4',
        containerId: series.id,
        episodeOrder: 4,
        selectedAudioTrackId: '1',
      );

      // Pre-populate metadata on target tracks for ep1 ('2') and ep2 ('1').
      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: ep1.id,
          trackId: '2',
          delayMs: 100,
          gainDb: -2,
          languageCode: 'en',
          title: 'English Commentary',
          isDefault: true,
          updatedAt: 10,
        ),
      );
      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: ep2.id,
          trackId: '1',
          delayMs: 50,
          gainDb: 1,
          languageCode: 'en',
          title: 'English Original',
          isDefault: true,
          updatedAt: 10,
        ),
      );
      // Pre-populate ep3 so skipping must preserve selection and adjustments.
      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: ep3.id,
          trackId: '9',
          delayMs: -400,
          gainDb: 5,
          languageCode: 'fr',
          title: 'French Dub',
          isDefault: false,
          updatedAt: 10,
        ),
        selectAsActive: true,
      );

      final applyRes = await mediaLibrary.applySeriesAudioTrackConfig(
        StudyLibraryId.en,
        series.id,
        trackId: '2',
        delayMs: 450,
        gainDb: 6,
        matchingEpisodeIds: <String>{ep3.id}, // Ignored when map is supplied.
        resolvedTrackIdsByEpisode: <String, String>{
          ep1.id: '2',
          ep2.id: '1',
          ep4.id: '3',
        },
      );
      expect(applyRes.isOk, isTrue, reason: '${applyRes.errorOrNull}');
      expect(applyRes.valueOrNull!.updatedEpisodeCount, 3);
      expect(applyRes.valueOrNull!.skippedEpisodeCount, 1);

      // ep1 -> track '2' with preserved metadata.
      final ep1After =
          (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep1.id))
              .valueOrNull!;
      final ep1Track2 = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.en,
        ep1.id,
      ))
          .valueOrNull!
          .single;
      expect(ep1After.selectedAudioTrackId, '2');
      expect(ep1Track2.delayMs, 450);
      expect(ep1Track2.gainDb, 6);
      expect(ep1Track2.languageCode, 'en');
      expect(ep1Track2.title, 'English Commentary');
      expect(ep1Track2.isDefault, isTrue);

      // ep2 -> track '1' with preserved metadata.
      final ep2After =
          (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep2.id))
              .valueOrNull!;
      final ep2Track1 = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.en,
        ep2.id,
      ))
          .valueOrNull!
          .single;
      expect(ep2After.selectedAudioTrackId, '1');
      expect(ep2Track1.delayMs, 450);
      expect(ep2Track1.gainDb, 6);
      expect(ep2Track1.languageCode, 'en');
      expect(ep2Track1.title, 'English Original');
      expect(ep2Track1.isDefault, isTrue);

      // ep3 omitted -> skipped and fully preserved.
      final ep3After =
          (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep3.id))
              .valueOrNull!;
      final ep3Track9 = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.en,
        ep3.id,
      ))
          .valueOrNull!
          .single;
      expect(ep3After.selectedAudioTrackId, '9');
      expect(ep3Track9.delayMs, -400);
      expect(ep3Track9.gainDb, 5);
      expect(ep3Track9.languageCode, 'fr');
      expect(ep3Track9.title, 'French Dub');
      expect(ep3Track9.isDefault, isFalse);

      // ep4 had no prior row -> defaults to null/null/false metadata.
      final ep4After =
          (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep4.id))
              .valueOrNull!;
      final ep4Track3 = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.en,
        ep4.id,
      ))
          .valueOrNull!
          .single;
      expect(ep4After.selectedAudioTrackId, '3');
      expect(ep4Track3.delayMs, 450);
      expect(ep4Track3.gainDb, 6);
      expect(ep4Track3.languageCode, isNull);
      expect(ep4Track3.title, isNull);
      expect(ep4Track3.isDefault, isFalse);
    });

    test('rejects blank resolved trackId atomically and rolls back prior episode writes',
        () async {
      final series = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Rollback Series',
      ))
          .valueOrNull!;
      final ep1 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 1',
        fileName: 'rb1.mp4',
        containerId: series.id,
        episodeOrder: 1,
        selectedAudioTrackId: '1',
      );
      final ep2 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 2',
        fileName: 'rb2.mp4',
        containerId: series.id,
        episodeOrder: 2,
        selectedAudioTrackId: '1',
      );

      final res = await mediaLibrary.applySeriesAudioTrackConfig(
        StudyLibraryId.en,
        series.id,
        trackId: '1',
        delayMs: 200,
        gainDb: 3,
        resolvedTrackIdsByEpisode: <String, String>{
          ep1.id: '2',
          ep2.id: '   ',
        },
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      expect(
        (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep1.id))
            .valueOrNull!
            .selectedAudioTrackId,
        '1',
      );
      expect(
        (await mediaLibrary.listAudioTrackSettings(StudyLibraryId.en, ep1.id))
            .valueOrNull,
        isEmpty,
      );
    });

    test('empty resolvedTrackIdsByEpisode skips all episodes', () async {
      final series = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Empty Map Series',
      ))
          .valueOrNull!;
      final ep1 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 1',
        fileName: 'empty1.mp4',
        containerId: series.id,
        episodeOrder: 1,
        selectedAudioTrackId: '1',
      );

      final res = await mediaLibrary.applySeriesAudioTrackConfig(
        StudyLibraryId.en,
        series.id,
        trackId: '2',
        delayMs: 200,
        gainDb: 3,
        resolvedTrackIdsByEpisode: const <String, String>{},
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.updatedEpisodeCount, 0);
      expect(res.valueOrNull!.skippedEpisodeCount, 1);
      expect(
        (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep1.id))
            .valueOrNull!
            .selectedAudioTrackId,
        '1',
      );
    });

    test('legacy matchingEpisodeIds path also preserves existing metadata',
        () async {
      final series = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Legacy Path Series',
      ))
          .valueOrNull!;
      final ep1 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 1',
        fileName: 'leg1.mp4',
        containerId: series.id,
        episodeOrder: 1,
      );
      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: ep1.id,
          trackId: '2',
          delayMs: 0,
          gainDb: 0,
          languageCode: 'ja',
          title: 'Director Commentary',
          isDefault: true,
          updatedAt: 5,
        ),
      );

      final res = await mediaLibrary.applySeriesAudioTrackConfig(
        StudyLibraryId.en,
        series.id,
        trackId: '2',
        delayMs: -150,
        gainDb: 4,
        matchingEpisodeIds: <String>{ep1.id},
      );
      expect(res.isOk, isTrue);
      final track = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.en,
        ep1.id,
      ))
          .valueOrNull!
          .single;
      expect(track.delayMs, -150);
      expect(track.gainDb, 4);
      expect(track.languageCode, 'ja');
      expect(track.title, 'Director Commentary');
      expect(track.isDefault, isTrue);
    });
  });

  group('applySeriesSkipConfig and cross-library isolation', () {
    test('stores outro duration from 45m episode (43:00 -> 120000ms) and applies to 50m episode (48:00)',
        () async {
      const min43Ms = 43 * 60 * 1000;
      const min45Ms = 45 * 60 * 1000;
      const min48Ms = 48 * 60 * 1000;
      const min50Ms = 50 * 60 * 1000;

      final series = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Skip Series',
      ))
          .valueOrNull!;
      final ep45 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 45m',
        fileName: 'ep45.mp4',
        containerId: series.id,
        episodeOrder: 1,
        durationMs: min45Ms,
      );
      final ep50 = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 50m',
        fileName: 'ep50.mp4',
        containerId: series.id,
        episodeOrder: 2,
        durationMs: min50Ms,
      );

      final outroConfig = SkipIntroOutroConfig(
        introDurationMs: 30000,
        outroDurationMs: min45Ms - min43Ms,
      );
      expect(outroConfig.outroDurationMs, 120000);

      // Single-episode update must not touch sibling episodes.
      final singleRes = await mediaLibrary.updateMediaSkipConfig(
        StudyLibraryId.en,
        ep45.id,
        outroConfig,
      );
      expect(singleRes.isOk, isTrue);
      expect(
        (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep45.id))
            .valueOrNull!
            .skipOutroMs,
        120000,
      );
      expect(
        (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep50.id))
            .valueOrNull!
            .skipOutroMs,
        0,
      );

      // Explicit batch apply updates sibling 50m episode to 120000ms outro duration.
      final batchRes = await mediaLibrary.applySeriesSkipConfig(
        StudyLibraryId.en,
        series.id,
        outroConfig,
      );
      expect(batchRes.isOk, isTrue);
      expect(batchRes.valueOrNull!.updatedEpisodeCount, 2);

      final ep50After =
          (await mediaLibrary.getMediaItem(StudyLibraryId.en, ep50.id))
              .valueOrNull!;
      expect(ep50After.skipIntroMs, 30000);
      expect(ep50After.skipOutroMs, 120000);
      expect(
        SkipIntroOutroConfig(
          introDurationMs: ep50After.skipIntroMs,
          outroDurationMs: ep50After.skipOutroMs,
        ).outroStartMsFor(min50Ms),
        min48Ms,
      );
    });

    test('isolates audio track and skip settings across en and es study libraries',
        () async {
      final enSeries = (await containerGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Shared Show',
      ))
          .valueOrNull!;
      final esSeries = (await containerGroup.createContainer(
        StudyLibraryId.es,
        kind: MediaContainerKind.series,
        title: 'Shared Show',
      ))
          .valueOrNull!;

      final enEp = await importEpisode(
        StudyLibraryId.en,
        title: 'Ep 1 EN',
        fileName: 'shared_ep1.mp4',
        containerId: enSeries.id,
        episodeOrder: 1,
        durationMs: 45 * 60 * 1000,
        selectedAudioTrackId: '1',
      );
      final esEp = await importEpisode(
        StudyLibraryId.es,
        title: 'Ep 1 ES',
        fileName: 'shared_ep1_es.mp4',
        containerId: esSeries.id,
        episodeOrder: 1,
        durationMs: 45 * 60 * 1000,
        selectedAudioTrackId: '1',
      );

      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.es,
        MediaAudioTrackSettingRecord(
          mediaId: esEp.id,
          trackId: '1',
          delayMs: 100,
          gainDb: -1,
          languageCode: 'es',
          title: 'Spanish',
          isDefault: true,
          updatedAt: 1,
        ),
        selectAsActive: true,
      );
      await mediaLibrary.updateMediaSkipConfig(
        StudyLibraryId.es,
        esEp.id,
        SkipIntroOutroConfig(introDurationMs: 15000, outroDurationMs: 60000),
      );

      // Mutate en library tracks and skip config.
      await mediaLibrary.saveAudioTrackSetting(
        StudyLibraryId.en,
        MediaAudioTrackSettingRecord(
          mediaId: enEp.id,
          trackId: '2',
          delayMs: 900,
          gainDb: 10,
          languageCode: 'en',
          title: 'English',
          isDefault: true,
          updatedAt: 2,
        ),
        selectAsActive: true,
      );
      await mediaLibrary.applySeriesAudioTrackConfig(
        StudyLibraryId.en,
        enSeries.id,
        trackId: '2',
        delayMs: 1200,
        gainDb: 11,
        resolvedTrackIdsByEpisode: <String, String>{enEp.id: '2'},
      );
      await mediaLibrary.applySeriesSkipConfig(
        StudyLibraryId.en,
        enSeries.id,
        SkipIntroOutroConfig(introDurationMs: 45000, outroDurationMs: 120000),
      );

      // Verify es library is completely untouched.
      final esEpAfter =
          (await mediaLibrary.getMediaItem(StudyLibraryId.es, esEp.id))
              .valueOrNull!;
      final esTrackAfter = (await mediaLibrary.listAudioTrackSettings(
        StudyLibraryId.es,
        esEp.id,
      ))
          .valueOrNull!
          .single;
      expect(esEpAfter.selectedAudioTrackId, '1');
      expect(esEpAfter.skipIntroMs, 15000);
      expect(esEpAfter.skipOutroMs, 60000);
      expect(esTrackAfter.trackId, '1');
      expect(esTrackAfter.delayMs, 100);
      expect(esTrackAfter.gainDb, -1);
      expect(esTrackAfter.languageCode, 'es');
      expect(esTrackAfter.title, 'Spanish');
      expect(esTrackAfter.isDefault, isTrue);
    });
  });
}
