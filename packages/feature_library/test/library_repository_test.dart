import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_library_ports.dart';

void main() {
  group('LibraryDataPort & DemoSeederPort orchestration', () {
    test('seeds demo entry once via demoSeederProvider and never re-seeds on reload',
        () async {
      final port = FakeLibraryDataPort();
      final seeder = FakeDemoSeederPort(
        libraryPort: port,
        demoEntry: const LibraryEntry(
          id: 'demo-sprite-fright',
          isContainer: false,
          mediaType: 'video',
          title: 'Sprite Fright 2021',
          sourceScheme: 'asset',
          sourceLabel: '内置',
          durationMs: 30000,
          lastPositionMs: 0,
          updatedAt: 100,
          sourceStatus: MediaSourceStatus.available,
        ),
        searchTokens: const <String>['cartographer'],
      );

      final container = ProviderContainer(
        overrides: <Override>[
          libraryDataPortProvider.overrideWithValue(port),
          demoSeederProvider.overrideWithValue(seeder),
          seedBundledDemoProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);

      final first = await container.read(libraryEntriesProvider.future);
      expect(first.map((e) => e.id), <String>['demo-sprite-fright']);
      expect(seeder.seeded, isTrue);

      // Remove demo entry, bump refresh tick: seeder MUST NOT re-insert it.
      port.entries.clear();
      container.read(libraryRefreshTickProvider.notifier).state++;
      final afterDelete = await container.read(libraryEntriesProvider.future);
      expect(afterDelete, isEmpty);
    });

    test('never hides media by language, filters by type/group/search, and sorts cleanly',
        () async {
      final port = FakeLibraryDataPort(
        entries: const <LibraryEntry>[
          LibraryEntry(
            id: 'ser1',
            isContainer: true,
            mediaType: 'series',
            title: 'Friends S01',
            sourceScheme: 'local',
            sourceLabel: '本地',
            durationMs: 1320000,
            lastPositionMs: 660000,
            updatedAt: 30,
            sourceStatus: MediaSourceStatus.available,
            episodeCount: 1,
            primaryLanguageCode: 'en',
          ),
          LibraryEntry(
            id: 'vid_en',
            isContainer: false,
            mediaType: 'video',
            title: 'Sprite Fright 2021',
            sourceScheme: 'asset',
            sourceLabel: '内置',
            durationMs: 30000,
            lastPositionMs: 15000,
            updatedAt: 20,
            sourceStatus: MediaSourceStatus.available,
            primaryLanguageCode: 'en',
          ),
          LibraryEntry(
            id: 'aud_ja',
            isContainer: false,
            mediaType: 'audio',
            title: 'NHK Easy Japanese Podcast',
            sourceScheme: 'local',
            sourceLabel: '本地',
            durationMs: 600000,
            lastPositionMs: 0,
            updatedAt: 10,
            sourceStatus: MediaSourceStatus.missing,
            primaryLanguageCode: 'ja',
          ),
        ],
        searchTokensByEntryId: const <String, List<String>>{
          'vid_en': <String>['cartographer'],
          'ser1': <String>['Welcome to the real world!'],
        },
        mediaDetails: const <String, MediaDetailSnapshot>{
          'aud_ja': MediaDetailSnapshot(
            id: 'aud_ja',
            mediaType: 'audio',
            title: 'NHK Easy Japanese Podcast',
            sourceScheme: 'local',
            sourceUri: '/audio/nhk_ep1.mp3',
            sourceLabel: '本地',
            durationMs: 600000,
            lastPositionMs: 0,
            sourceStatus: MediaSourceStatus.missing,
            cues: <LibrarySubtitleCue>[],
            words: <MediaVocabItem>[
              MediaVocabItem(id: 'fc_1', word: '先生', meaning: 'teacher'),
            ],
            clips: <MediaClipSummary>[
              MediaClipSummary(
                id: 'clip_1',
                title: 'Intro sentence',
                startMs: 1000,
                endMs: 5000,
                audioBlobHash: 'hash_audio_1',
                isSourceDetached: false,
              ),
            ],
          ),
        },
      );

      final all = (await port.loadLibraryEntries()).valueOrNull!;
      expect(
        all.map((e) => e.title),
        containsAll(<String>[
          'Friends S01',
          'Sprite Fright 2021',
          'NHK Easy Japanese Podcast',
        ]),
      );

      final onlyVideos =
          (await port.loadLibraryEntries(filter: MediaFilter.video))
              .valueOrNull!;
      expect(onlyVideos.map((e) => e.id), <String>['vid_en']);

      final onlySeries =
          (await port.loadLibraryEntries(filter: MediaFilter.series))
              .valueOrNull!;
      expect(onlySeries.single.episodeCount, 1);

      final onlyAudio =
          (await port.loadLibraryEntries(filter: MediaFilter.audio))
              .valueOrNull!;
      expect(onlyAudio.map((e) => e.id), <String>['aud_ja']);

      final byTitle =
          (await port.loadLibraryEntries(sort: LibrarySort.title)).valueOrNull!;
      expect(byTitle.map((e) => e.title).toList(), <String>[
        'Friends S01',
        'NHK Easy Japanese Podcast',
        'Sprite Fright 2021',
      ]);

      final searchVid =
          (await port.loadLibraryEntries(searchQuery: 'cartographer'))
              .valueOrNull!;
      expect(searchVid.map((e) => e.id), <String>['vid_en']);

      final searchSeries =
          (await port.loadLibraryEntries(searchQuery: 'Welcome')).valueOrNull!;
      expect(searchSeries.map((e) => e.id), <String>['ser1']);

      final grpRes = await port.createCustomGroup('美剧精听');
      expect(grpRes.isOk, isTrue);
      final dupRes = await port.createCustomGroup('美剧精听');
      expect(dupRes.isErr, isTrue);
      expect(dupRes.errorOrNull?.code, EchoErrorCode.invalidInput);

      final grpId = grpRes.valueOrNull!.id;
      await port.assignToCustomGroup(
        groupId: grpId,
        memberKind: CustomGroupMemberKind.container,
        memberId: 'ser1',
      );
      await port.assignToCustomGroup(
        groupId: grpId,
        memberKind: CustomGroupMemberKind.mediaItem,
        memberId: 'aud_ja',
      );

      final grouped =
          (await port.loadLibraryEntries(customGroupId: grpId)).valueOrNull!;
      expect(
        grouped.map((e) => e.id),
        unorderedEquals(<String>['ser1', 'aud_ja']),
      );

      final detail = (await port.loadMediaDetail('aud_ja')).valueOrNull!;
      expect(detail.sourceStatus, MediaSourceStatus.missing);
      expect(detail.clips, hasLength(1));
      expect(detail.words, hasLength(1));
    });
  });
}
