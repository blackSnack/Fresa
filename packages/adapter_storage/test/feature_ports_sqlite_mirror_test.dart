import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late DomainEventBus bus;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_mirror_storage_');
    db = EchoDatabase.inMemory();
    bus = DomainEventBus();
  });

  tearDown(() async {
    await bus.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('SQLite mirror coverage for migrated feature tests', () {
    test('DemoSeeder seeds once, indexes FTS5 cues, and skips repeat runs',
        () async {
      final seeder = DemoSeeder(
        db: db,
        loadAssetString: (assetPath) async {
          if (assetPath.endsWith('_en.srt')) {
            return '1\n00:00:01,000 --> 00:00:03,000\nWelcome cartographer.\n';
          }
          return '1\n00:00:01,000 --> 00:00:03,000\n欢迎制图师。\n';
        },
      );

      final first = await seeder.seedIfNeeded();
      expect(first.isOk, isTrue);
      expect(first.valueOrNull, isTrue);
      expect(await db.searchSubtitleFts('cartographer'), hasLength(1));

      final second = await seeder.seedIfNeeded();
      expect(second.isOk, isTrue);
      expect(second.valueOrNull, isFalse);
      expect(await db.select(db.mediaItems).get(), hasLength(1));
    });

    test(
        'ImportRepository blocks duplicate paths/series, preserves und tags, and relinks missing media',
        () async {
      final video = File('${tempDir.path}${Platform.pathSeparator}sample.mp4')
        ..writeAsBytesSync(const <int>[0, 1, 2, 3]);
      final relocated =
          File('${tempDir.path}${Platform.pathSeparator}moved.mp4')
            ..writeAsBytesSync(const <int>[4, 5, 6, 7]);
      final srt = File('${tempDir.path}${Platform.pathSeparator}sample.srt')
        ..writeAsStringSync(
          '1\n00:00:01,000 --> 00:00:03,000\nPlain line without lang suffix.\n',
        );

      final repo = ImportRepository(db: db, eventBus: bus);
      final first = await repo.importSingleMedia(
        filePath: video.path,
        mediaType: 'video',
        sidecarSubtitlePath: srt.path,
        durationMs: 12000,
      );
      expect(first.isOk, isTrue);
      final mediaId = first.valueOrNull!;

      final binding = (await (db.select(db.subtitleBindings)
                ..where((t) => t.mediaId.equals(mediaId)))
              .get())
          .single;
      expect(binding.languageCode, 'und');

      final dup = await repo.importSingleMedia(
        filePath: video.path,
        mediaType: 'video',
        durationMs: 12000,
      );
      expect(dup.isErr, isTrue);

      final relink = await repo.relinkMissingMedia(
        mediaId: mediaId,
        newFilePath: relocated.path,
      );
      expect(relink.isOk, isTrue);
      final updated = (await (db.select(db.mediaItems)
                ..where((t) => t.id.equals(mediaId)))
              .get())
          .single;
      expect(updated.sourceUri, relocated.path);

      final series1 = await repo.createVirtualSeries(
        title: 'Season One',
        episodes: <SeriesEpisodeDraft>[
          SeriesEpisodeDraft(
            filePath: video.path,
            title: 'Ep1',
            mediaType: 'video',
          ),
        ],
      );
      expect(series1.isOk, isTrue);
      final seriesDup = await repo.createVirtualSeries(
        title: 'Season One',
        episodes: <SeriesEpisodeDraft>[
          SeriesEpisodeDraft(
            filePath: relocated.path,
            title: 'Ep2',
            mediaType: 'video',
          ),
        ],
      );
      expect(seriesDup.isErr, isTrue);
      expect(
        seriesDup.errorOrNull!.code,
        EchoErrorCode.duplicateSeriesName,
      );
    });

    test(
        'LibraryRepository supports custom groups, FTS5 search, missing-file status, and SmartDeleteService preserves disk files',
        () async {
      final video = File('${tempDir.path}${Platform.pathSeparator}keep_me.mp4')
        ..writeAsBytesSync(const <int>[10, 20, 30, 40]);
      final casStore = CasAssetStore(db: db, rootDir: tempDir);
      final blob = (await casStore.putBytes(
        bytes: Uint8List.fromList(const <int>[1, 2, 3, 4, 5, 6]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;

      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-lib',
              mediaType: 'video',
              title: 'Orbital Study',
              sourceScheme: 'local',
              sourceUri: video.path,
              updatedAt: now,
            ),
          );
      await db.insertSubtitleFtsCues(const <SubtitleFtsEntry>[
        SubtitleFtsEntry(
          mediaId: 'm-lib',
          cueIndex: 0,
          languageCode: 'en',
          cueText: 'The luminous nebula drifted past.',
          cueTrans: '发光的星云飘过。',
        ),
      ]);
      await db.into(db.clips).insert(
            ClipsCompanion.insert(
              id: 'clip-lib',
              mediaId: const Value('m-lib'),
              languageCode: 'en',
              title: 'Nebula Clip',
              startMs: 0,
              endMs: 2000,
              audioBlobHash: blob.sha256,
              transcriptJson: '{"text":"The luminous nebula drifted past."}',
              createdAt: now,
              updatedAt: now,
            ),
          );

      final libRepo = LibraryRepository(
        db: db,
        sourceExistsCheck: (_, __, {bookmarkRef}) async => false,
        eventBus: bus,
      );
      final groupRes = await libRepo.createCustomGroup('Favorites');
      expect(groupRes.isOk, isTrue);
      expect(
        (await libRepo.assignToCustomGroup(
          groupId: groupRes.valueOrNull!.id,
          memberKind: CustomGroupMemberKind.mediaItem,
          memberId: 'm-lib',
        ))
            .isOk,
        isTrue,
      );
      final searched = await libRepo.loadLibraryEntries(
        searchQuery: 'nebula',
      );
      expect(searched.isOk, isTrue);
      expect(searched.valueOrNull!.map((e) => e.id), contains('m-lib'));

      final detail = await libRepo.loadMediaDetail('m-lib');
      expect(detail.isOk, isTrue);
      expect(detail.valueOrNull!.sourceStatus, MediaSourceStatus.missing);

      final smartDelete = SmartDeleteService(
        db: db,
        casStore: casStore,
        eventBus: bus,
      );
      final del = await smartDelete.deleteMedia(
        mediaId: 'm-lib',
        mode: SmartDeleteMode.keepLearningRecords,
      );
      expect(del.isOk, isTrue);
      expect(del.valueOrNull!.detachedClipCount, 1);
      expect(video.existsSync(), isTrue);
      final clipAfter = (await (db.select(db.clips)
                ..where((t) => t.id.equals('clip-lib')))
              .get())
          .single;
      expect(clipAfter.isSourceDetached, isTrue);
      expect(clipAfter.mediaId, isNull);
    });

    test(
        'RemoteConnectionRepository encrypts credentials at rest and round-trips cleanly',
        () async {
      final repo = RemoteConnectionRepository(db: db);
      final saved = await repo.saveConnection(
        id: 'conn-webdav',
        protocol: VfsProtocol.webdav,
        name: 'Home WebDAV',
        endpointUrl: 'https://dav.example.test:443/media',
        credentials: const VfsCredentials(
          username: 'alice',
          password: 'super-secret-password',
        ),
      );
      expect(saved.isOk, isTrue);

      final rawRow = (await (db.select(db.remoteConnections)
                ..where((t) => t.id.equals('conn-webdav')))
              .get())
          .single;
      expect(
        utf8.decode(rawRow.authEncrypted ?? const <int>[], allowMalformed: true),
        isNot(contains('super-secret-password')),
      );

      final loadedCreds = await repo.loadCredentials('conn-webdav');
      expect(loadedCreds.isOk, isTrue);
      expect(loadedCreds.valueOrNull!.username, 'alice');
      expect(loadedCreds.valueOrNull!.password, 'super-secret-password');
    });

    test(
        'StorageMaintenanceService cleans TempCache and zero-ref orphans while preserving active CAS assets',
        () async {
      final tempCacheDir =
          Directory('${tempDir.path}${Platform.pathSeparator}TempCache')
            ..createSync(recursive: true);
      final tempFile =
          File('${tempCacheDir.path}${Platform.pathSeparator}scratch.tmp')
            ..writeAsBytesSync(const <int>[1, 2, 3, 4]);

      final casStore = CasAssetStore(db: db, rootDir: tempDir);
      final active = (await casStore.putBytes(
        bytes: Uint8List.fromList(const <int>[9, 9, 9, 9, 9]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;
      final orphan = (await casStore.putBytes(
        bytes: Uint8List.fromList(const <int>[8, 8, 8]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;
      await (db.update(db.assetBlobs)
            ..where((t) => t.sha256.equals(orphan.sha256)))
          .write(const AssetBlobsCompanion(refCount: Value(0)));

      final service = StorageMaintenanceService(db: db, storageRoot: tempDir);
      final reportRes = await service.cleanCacheAndOrphans();
      expect(reportRes.isOk, isTrue);
      final report = reportRes.valueOrNull!;
      expect(report.deletedTempBytes, 4);
      expect(report.deletedOrphanCount, 1);
      expect(report.preservedPersistentBytes, active.byteSize);
      expect(tempFile.existsSync(), isFalse);
      expect(
        File('${tempDir.path}/${active.localRelPath}').existsSync(),
        isTrue,
      );
      expect(
        File('${tempDir.path}/${orphan.localRelPath}').existsSync(),
        isFalse,
      );
    });

    test(
        'SettingsRepository persists style, onboarding, audio prefs, and emits LanguageChangedEvent',
        () async {
      final registry = LanguagePackRegistry.defaults();
      final repo = SettingsRepository(
        db: db,
        eventBus: bus,
        languagePackRegistry: registry,
      );
      final events = <LanguageChangedEvent>[];
      final sub = bus.on<LanguageChangedEvent>().listen(events.add);
      addTearDown(sub.cancel);

      expect((await repo.saveStyleId('editorial')).isOk, isTrue);
      expect((await repo.loadStyleId()).valueOrNull, 'editorial');
      expect((await repo.loadOnboardingCompleted()).valueOrNull, isFalse);
      expect((await repo.markOnboardingCompleted()).isOk, isTrue);
      expect((await repo.loadOnboardingCompleted()).valueOrNull, isTrue);

      expect(
        (await repo.saveAudioDevicePrefs(
          const AudioDevicePrefs(
            preferredInputDeviceId: 'mic-1',
            preferredOutputDeviceId: 'spk-1',
          ),
        ))
            .isOk,
        isTrue,
      );
      final audioPrefs = (await repo.loadAudioDevicePrefs()).valueOrNull!;
      expect(audioPrefs.preferredInputDeviceId, 'mic-1');
      expect(audioPrefs.preferredOutputDeviceId, 'spk-1');

      expect((await repo.updateCefrLevel('en', CefrLevel.b2)).isOk, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(events.single.languageCode, 'en');
      expect(events.single.cefrLevel, 'B2');
    });
  });
}
