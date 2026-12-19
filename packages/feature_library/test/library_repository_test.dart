import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:feature_library/feature_library.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late EchoDatabase db;
  late LibraryRepository repo;

  const sampleEnSrt = '''
1
00:00:01,000 --> 00:00:05,500
Hello, Mr. Snail! Look at this adorable creature.

2
00:00:06,000 --> 00:00:11,500
To take on board our new dark matter cartographer.
''';

  const sampleZhSrt = '''
1
00:00:01,000 --> 00:00:05,500
你好，蜗牛先生！快看这只可爱的小生物。

2
00:00:06,000 --> 00:00:11,500
欢迎我们新来的暗物质制图师登船。
''';

  setUp(() {
    db = EchoDatabase.inMemory();
    repo = LibraryRepository(
      db: db,
      sourceExistsCheck: (scheme, uri) async => scheme == 'asset',
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('DemoSeeder', () {
    test('seeds demo video and bilingual FTS5 cues once and never re-seeds after removal', () async {
      final seeder = DemoSeeder(
        db: db,
        loadAssetString: (path) async {
          if (path.endsWith('_en.srt')) return sampleEnSrt;
          if (path.endsWith('_zh.srt')) return sampleZhSrt;
          return '';
        },
      );

      final seeded1 = await seeder.seedIfNeeded();
      expect(seeded1.isOk, isTrue);
      expect(seeded1.valueOrNull, isTrue);

      final entries = await repo.loadLibraryEntries();
      expect(entries.isOk, isTrue);
      expect(entries.valueOrNull, hasLength(1));
      expect(entries.valueOrNull!.single.id, DemoSeeder.demoMediaId);

      // FTS5 cues are searchable immediately
      final ftsMatches = await db.searchSubtitleFts('cartographer');
      expect(ftsMatches, hasLength(1));
      expect(ftsMatches.single.mediaId, DemoSeeder.demoMediaId);

      // Remove demo item, then call seedIfNeeded again: MUST NOT re-seed
      await (db.update(db.mediaItems)
            ..where((t) => t.id.equals(DemoSeeder.demoMediaId)))
          .write(const MediaItemsCompanion(isDeleted: Value(true)));

      final seeded2 = await seeder.seedIfNeeded();
      expect(seeded2.isOk, isTrue);
      expect(seeded2.valueOrNull, isFalse);

      final afterDelete = await repo.loadLibraryEntries();
      expect(afterDelete.valueOrNull, isEmpty);
    });
  });

  group('LibraryRepository unified queries & custom groups', () {
    setUp(() async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: 'ser1',
              kind: 'series',
              title: 'Friends S01',
              createdAt: now,
              updatedAt: now + 30,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'ep1',
              mediaType: 'video',
              title: 'S01E01 Pilot',
              containerId: const Value('ser1'),
              episodeOrder: const Value(1),
              sourceScheme: 'local',
              sourceUri: '/videos/friends_e01.mp4',
              durationMs: const Value(1320000),
              lastPositionMs: const Value(660000),
              updatedAt: now + 30,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'vid_en',
              mediaType: 'video',
              title: 'Sprite Fright 2021',
              sourceScheme: 'asset',
              sourceUri: 'assets/demo/demo_sprite_fright.mp4',
              durationMs: const Value(30000),
              lastPositionMs: const Value(15000),
              updatedAt: now + 20,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'aud_ja',
              mediaType: 'audio',
              title: 'NHK Easy Japanese Podcast',
              sourceScheme: 'local',
              sourceUri: '/audio/nhk_ep1.mp3',
              durationMs: const Value(600000),
              updatedAt: now + 10,
            ),
          );
      await db.into(db.subtitleBindings).insert(
            SubtitleBindingsCompanion.insert(
              id: 'sb_en',
              mediaId: 'vid_en',
              slot: 'primary_target',
              originType: 'local_file',
              languageCode: 'en',
              updatedAt: now,
            ),
          );
      await db.into(db.subtitleBindings).insert(
            SubtitleBindingsCompanion.insert(
              id: 'sb_ja',
              mediaId: 'aud_ja',
              slot: 'primary_target',
              originType: 'local_file',
              languageCode: 'ja',
              updatedAt: now,
            ),
          );
      await db.insertSubtitleFtsCues(const [
        SubtitleFtsEntry(
          mediaId: 'vid_en',
          cueIndex: 0,
          languageCode: 'en',
          cueText: 'To take on board our new dark matter cartographer.',
          cueTrans: '欢迎新来的暗物质制图师登船。',
        ),
        SubtitleFtsEntry(
          mediaId: 'ep1',
          cueIndex: 0,
          languageCode: 'en',
          cueText: 'Welcome to the real world!',
          cueTrans: '欢迎来到现实世界！',
        ),
      ]);
    });

    test('never hides media by language and filters by type capsule & sort', () async {
      final allRes = await repo.loadLibraryEntries();
      expect(allRes.isOk, isTrue);
      final all = allRes.valueOrNull!;
      // Shows series container (Friends S01) + standalone video + Japanese audio
      expect(all.map((e) => e.title), containsAll(<String>[
        'Friends S01',
        'Sprite Fright 2021',
        'NHK Easy Japanese Podcast',
      ]));

      final onlyVideos = await repo.loadLibraryEntries(filter: MediaFilter.video);
      expect(onlyVideos.valueOrNull!.map((e) => e.id), ['vid_en']);

      final onlySeries = await repo.loadLibraryEntries(filter: MediaFilter.series);
      expect(onlySeries.valueOrNull!.single.episodeCount, 1);

      final onlyAudio = await repo.loadLibraryEntries(filter: MediaFilter.audio);
      expect(onlyAudio.valueOrNull!.map((e) => e.id), ['aud_ja']);

      final byTitle = await repo.loadLibraryEntries(sort: LibrarySort.title);
      expect(byTitle.valueOrNull!.map((e) => e.title).toList(), [
        'Friends S01',
        'NHK Easy Japanese Podcast',
        'Sprite Fright 2021',
      ]);
    });

    test('matches FTS5 subtitle text and supports custom groups for items & series', () async {
      // Search by subtitle keyword -> matches vid_en even though title doesn't say cartographer
      final searchRes = await repo.loadLibraryEntries(searchQuery: 'cartographer');
      expect(searchRes.valueOrNull!.map((e) => e.id), ['vid_en']);

      // Search by series episode cue -> surfaces Friends S01 container
      final seriesCueRes = await repo.loadLibraryEntries(searchQuery: 'Welcome');
      expect(seriesCueRes.valueOrNull!.map((e) => e.id), ['ser1']);

      // Create custom group, assign both series and standalone audio
      final grpRes = await repo.createCustomGroup('美剧精听');
      expect(grpRes.isOk, isTrue);
      final dupRes = await repo.createCustomGroup('美剧精听');
      expect(dupRes.isErr, isTrue);
      expect(dupRes.errorOrNull?.code, EchoErrorCode.invalidInput);

      final grpId = grpRes.valueOrNull!.id;
      await repo.assignToCustomGroup(
        groupId: grpId,
        memberKind: CustomGroupMemberKind.container,
        memberId: 'ser1',
      );
      await repo.assignToCustomGroup(
        groupId: grpId,
        memberKind: CustomGroupMemberKind.mediaItem,
        memberId: 'aud_ja',
      );

      final grouped = await repo.loadLibraryEntries(customGroupId: grpId);
      expect(grouped.valueOrNull!.map((e) => e.id), unorderedEquals(['ser1', 'aud_ja']));
    });

    test('loads Single Media Detail with missing-file detection while keeping words & clips', () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.assetBlobs).insert(
            AssetBlobsCompanion.insert(
              sha256: 'hash_audio_1',
              mimeType: 'audio/mp4',
              byteSize: 81920,
              localRelPath: 'PersistentAssets/hash_audio_1.m4a',
            ),
          );
      await db.into(db.clips).insert(
            ClipsCompanion.insert(
              id: 'clip_1',
              mediaId: const Value('aud_ja'),
              languageCode: 'ja',
              title: 'Intro sentence',
              startMs: 1000,
              endMs: 5000,
              transcriptJson: '{"en":"Hello"}',
              audioBlobHash: 'hash_audio_1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'fc_1',
              languageCode: 'ja',
              cardType: 'word',
              frontText: '先生',
              backMeaning: const Value('teacher'),
              mediaId: const Value('aud_ja'),
              dueAt: now,
              updatedAt: now,
            ),
          );

      // Missing local file because sourceExistsCheck returns false for local scheme
      final detailRes = await repo.loadMediaDetail('aud_ja');
      expect(detailRes.isOk, isTrue);
      final detail = detailRes.valueOrNull!;
      expect(detail.sourceStatus, MediaSourceStatus.missing);
      expect(detail.clips, hasLength(1));
      expect(detail.words, hasLength(1));
    });
  });
}
