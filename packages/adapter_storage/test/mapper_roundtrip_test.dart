import 'dart:typed_data';

import 'package:adapter_storage/src/storage_mappers.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  const shaA =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const shaB =
      'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

  group('StorageMappers bidirectional round-trip (zero field loss)', () {
    test('GlobalDatabase entities round-trip every field', () async {
      final db = GlobalDatabase.inMemory();
      addTearDown(db.close);

      // 1. RemoteConnectionRecord
      final conn = RemoteConnectionRecord(
        id: 'conn-1',
        protocol: RemoteProtocol.smb,
        name: 'Studio SMB',
        endpointUrl: 'smb://192.168.1.10/media',
        authEncrypted: Uint8List.fromList(<int>[10, 20, 30, 40]),
        lastBrowseDir: '/Shows/S01',
        updatedAt: 1700000001,
      );
      await db
          .into(db.globalRemoteConnections)
          .insert(StorageMappers.remoteConnectionToCompanion(conn));
      final connRow = await db.select(db.globalRemoteConnections).getSingle();
      expect(StorageMappers.remoteConnectionFromRow(connRow), conn);

      // 2. LanguageLevelMirrorRecord
      const mirror = LanguageLevelMirrorRecord(
        languageCode: 'ja',
        levelLabel: 'N3',
        updatedAt: 1700000002,
      );
      await db
          .into(db.languageLevelMirrors)
          .insert(StorageMappers.levelMirrorToCompanion(mirror));
      final mirrorRow = await db.select(db.languageLevelMirrors).getSingle();
      expect(StorageMappers.levelMirrorFromRow(mirrorRow), mirror);

      // 3. ServiceProviderInstance
      const provider = ServiceProviderInstance(
        instanceId: 'prov-1',
        domain: ServiceDomains.coverScraper,
        typeId: ProviderTypeIds.tmdbCover,
        displayName: 'TMDB Main',
        enabled: true,
        priority: 15,
        config: <String, Object?>{
          'baseUrl': 'https://api.themoviedb.org/3',
          'allowPrivateNetwork': false,
        },
        schemaVersion: 2,
        credentialRef: 'sec_123',
        syncScope: ProviderSyncScope.syncedWithoutSecret,
        updatedAt: 1700000003,
      );
      await db
          .into(db.globalServiceProviderInstances)
          .insert(StorageMappers.serviceProviderToCompanion(provider));
      final provRow =
          await db.select(db.globalServiceProviderInstances).getSingle();
      final mappedProv = StorageMappers.serviceProviderFromRow(provRow);
      expect(mappedProv.toJson(), provider.toJson());

      // 4. SharedDownloadRecord
      const dl = SharedDownloadRecord(
        id: 'dl-1',
        downloadKey: 'rss:ep-42',
        localRelPath: 'SharedDownloads/ep42.mp3',
        byteSize: 9876543,
        mimeType: 'audio/mpeg',
        sourceConnId: 'conn-1',
        sourceUri: 'https://podcast.example/ep42.mp3',
        createdAt: 1700000004,
        updatedAt: 1700000005,
      );
      await db
          .into(db.sharedDownloads)
          .insert(StorageMappers.sharedDownloadToCompanion(dl));
      final dlRow = await db.select(db.sharedDownloads).getSingle();
      expect(StorageMappers.sharedDownloadFromRow(dlRow), dl);

      // 5. SharedDownloadRefRecord
      const dlRef = SharedDownloadRefRecord(
        downloadId: 'dl-1',
        libraryId: StudyLibraryId.en,
        ownerId: 'media-uuid-1',
        createdAt: 1700000006,
      );
      await db
          .into(db.sharedDownloadRefs)
          .insert(StorageMappers.sharedDownloadRefToCompanion(dlRef));
      final dlRefRow = await db.select(db.sharedDownloadRefs).getSingle();
      expect(StorageMappers.sharedDownloadRefFromRow(dlRefRow), dlRef);
    });

    test('StudyLibraryDatabase all 15 entities round-trip every field', () async {
      final db = StudyLibraryDatabase.inMemory();
      addTearDown(db.close);

      // 6. AssetBlobRecord
      const blobA = AssetBlobRecord(
        sha256: shaA,
        mimeType: 'audio/mp4',
        byteSize: 81920,
        localRelPath: 'PersistentAssets/en/aa/$shaA.m4a',
        syncedRemote: true,
        createdAt: 100,
      );
      await db
          .into(db.studyAssetBlobs)
          .insert(StorageMappers.assetBlobToCompanion(blobA));
      final blobRow = await db.select(db.studyAssetBlobs).getSingle();
      expect(StorageMappers.assetBlobFromRow(blobRow), blobA);

      // 7. AssetBlobRef
      final blobRef = AssetBlobRef.create(
        libraryId: StudyLibraryId.en,
        blobSha256: shaA,
        ownerKind: AssetOwnerKind.subtitleCandidate,
        ownerId: 'cand-1',
      ).valueOrNull!;
      await db
          .into(db.studyAssetBlobRefs)
          .insert(StorageMappers.assetBlobRefToCompanion(blobRef));
      final blobRefRow = await db.select(db.studyAssetBlobRefs).getSingle();
      expect(
        StorageMappers.assetBlobRefFromRow(StudyLibraryId.en, blobRefRow),
        blobRef,
      );

      // 8. MediaContainerRecord
      const container = MediaContainerRecord(
        id: 'cont-1',
        kind: MediaContainerKind.podcast,
        title: 'Tech Daily',
        coverBlobHash: shaA,
        rssConnId: 'conn-rss-1',
        createdAt: 101,
        updatedAt: 102,
      );
      await db
          .into(db.studyMediaContainers)
          .insert(StorageMappers.mediaContainerToCompanion(container));
      final contRow = await db.select(db.studyMediaContainers).getSingle();
      expect(StorageMappers.mediaContainerFromRow(contRow), container);

      // 9. MediaItemRecord
      final mediaId = UuidV4.generate();
      final media = MediaItemRecord(
        id: mediaId,
        mediaType: 'video',
        title: 'Episode 01',
        containerId: 'cont-1',
        episodeOrder: 3,
        sourceScheme: MediaSourceScheme.webdav,
        sourceUri: 'https://dav.example/s01e03.mkv',
        sourceConnId: 'conn-dav-1',
        bookmarkRef: 'bm-opaque-token',
        hostDeviceId: 'dev-pc-1',
        contentFingerprint: 'fp-xyz-999',
        durationMs: 2700000,
        lastPositionMs: 420000,
        coverBlobHash: shaA,
        selectedAudioTrackId: 'track-2',
        skipIntroMs: 90000,
        skipOutroMs: 120000,
        createdAt: 103,
        updatedAt: 104,
      );
      await db
          .into(db.studyMediaItems)
          .insert(StorageMappers.mediaItemToCompanion(media));
      final mediaRow = await db.select(db.studyMediaItems).getSingle();
      expect(StorageMappers.mediaItemFromRow(mediaRow), media);

      // 10. MediaAudioTrackSettingRecord
      final trackSetting = MediaAudioTrackSettingRecord(
        mediaId: mediaId,
        trackId: 'track-2',
        delayMs: -250,
        gainDb: 4,
        languageCode: 'en',
        title: 'English Surround',
        isDefault: true,
        updatedAt: 105,
      );
      await db
          .into(db.studyMediaAudioTrackSettings)
          .insert(StorageMappers.audioTrackSettingToCompanion(trackSetting));
      final trackRow =
          await db.select(db.studyMediaAudioTrackSettings).getSingle();
      expect(StorageMappers.audioTrackSettingFromRow(trackRow), trackSetting);

      // 11. CustomGroupRecord
      const group = CustomGroupRecord(
        id: 'grp-1',
        title: '美剧精听',
        sortOrder: 7,
        createdAt: 106,
        updatedAt: 107,
      );
      await db
          .into(db.studyCustomGroups)
          .insert(StorageMappers.customGroupToCompanion(group));
      final groupRow = await db.select(db.studyCustomGroups).getSingle();
      expect(StorageMappers.customGroupFromRow(groupRow), group);

      // 12. CustomGroupMemberRecord
      const member = CustomGroupMemberRecord(
        id: 'gm-1',
        groupId: 'grp-1',
        memberKind: GroupMemberKind.container,
        memberId: 'cont-1',
        sortOrder: 2,
        createdAt: 108,
      );
      await db
          .into(db.studyCustomGroupMembers)
          .insert(StorageMappers.customGroupMemberToCompanion(member));
      final memberRow = await db.select(db.studyCustomGroupMembers).getSingle();
      expect(StorageMappers.customGroupMemberFromRow(memberRow), member);

      // 13. SubtitlePayloadRecord
      const payload = SubtitlePayloadRecord(
        sha256: shaB,
        format: 'json',
        payloadJson: '{"cues":[{"index":0,"text":"Hi"}]}',
        byteSize: 34,
        createdAt: 109,
        updatedAt: 110,
      );
      await db
          .into(db.studySubtitlePayloads)
          .insert(StorageMappers.subtitlePayloadToCompanion(payload));
      final payloadRow = await db.select(db.studySubtitlePayloads).getSingle();
      expect(StorageMappers.subtitlePayloadFromRow(payloadRow), payload);

      // 14. SubtitleBindingRecord
      final binding = SubtitleBindingRecord(
        id: 'bind-1',
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        originType: 'ai_translate',
        languageCode: 'zh-Hans',
        fileBlobHash: shaB,
        offsetMs: -100,
        timelineMapJson: '{"segments":[]}',
        updatedAt: 111,
      );
      await db
          .into(db.studySubtitleBindings)
          .insert(StorageMappers.subtitleBindingToCompanion(binding));
      final bindRow = await db.select(db.studySubtitleBindings).getSingle();
      expect(StorageMappers.subtitleBindingFromRow(bindRow), binding);

      // 15. SubtitlePatchRecord
      const patch = SubtitlePatchRecord(
        id: 'patch-1',
        bindingId: 'bind-1',
        cueIndex: 4,
        startMs: 5100,
        endMs: 7900,
        editedText: 'Edited cue',
        editedTrans: '编辑后的译文',
        updatedAt: 112,
      );
      await db
          .into(db.studySubtitlePatches)
          .insert(StorageMappers.subtitlePatchToCompanion(patch));
      final patchRow = await db.select(db.studySubtitlePatches).getSingle();
      expect(StorageMappers.subtitlePatchFromRow(patchRow), patch);

      // 16. ClipRecord
      final clip = ClipRecord(
        id: 'clip-1',
        mediaId: mediaId,
        languageCode: 'en',
        title: 'Key Quote',
        startMs: 10000,
        endMs: 13500,
        transcriptJson: '[{"text":"Hello"}]',
        audioBlobHash: shaA,
        thumbBlobHash: shaB,
        isSourceDetached: true,
        createdAt: 113,
        updatedAt: 114,
      );
      await db.into(db.studyClips).insert(StorageMappers.clipToCompanion(clip));
      final clipRow = await db.select(db.studyClips).getSingle();
      expect(StorageMappers.clipFromRow(clipRow), clip);

      // 17. FlashcardRecord
      final card = FlashcardRecord(
        id: 'card-1',
        languageCode: 'en',
        cardType: 'clip',
        frontText: 'serendipity',
        backMeaning: '意外发现',
        contextSentence: 'Pure serendipity.',
        contextTrans: '纯粹的机缘巧合。',
        mediaId: mediaId,
        clipId: 'clip-1',
        timestampMs: 10200,
        audioBlobHash: shaA,
        thumbBlobHash: shaB,
        cefrLevel: 'C1',
        status: 'active',
        fsrsStability: 4.75,
        fsrsDifficulty: 5.2,
        dueAt: 1700009999,
        reps: 6,
        lapses: 1,
        updatedAt: 115,
      );
      await db
          .into(db.studyFlashcards)
          .insert(StorageMappers.flashcardToCompanion(card));
      final cardRow = await db.select(db.studyFlashcards).getSingle();
      expect(StorageMappers.flashcardFromRow(cardRow), card);

      // 18. DictationItemRecord
      final dictation = DictationItemRecord(
        id: 'dict-1',
        languageCode: 'en',
        sourceKind: 'mistake',
        mediaId: mediaId,
        clipId: 'clip-1',
        cueIndex: 12,
        sentenceText: "I don't mind.",
        translationText: '我不介意。',
        audioBlobHash: shaA,
        mistakeCount: 3,
        lastPracticedAt: 116,
        updatedAt: 117,
      );
      await db
          .into(db.studyDictationItems)
          .insert(StorageMappers.dictationItemToCompanion(dictation));
      final dictRow = await db.select(db.studyDictationItems).getSingle();
      expect(StorageMappers.dictationItemFromRow(dictRow), dictation);

      // 19. ReviewLogRecord (both flashcard and dictation variants)
      final flashLog = ReviewLogRecord(
        id: 'rl-1',
        targetKind: ReviewTargetKind.flashcard,
        cardId: 'card-1',
        sourceModule: 'flashcard',
        rating: 3,
        elapsedMs: 950,
        reviewedAt: 118,
      );
      final dictLog = ReviewLogRecord(
        id: 'rl-2',
        targetKind: ReviewTargetKind.dictation,
        dictationItemId: 'dict-1',
        sourceModule: 'dictation',
        rating: 1,
        elapsedMs: 2400,
        reviewedAt: 119,
      );
      await db
          .into(db.studyReviewLogs)
          .insert(StorageMappers.reviewLogToCompanion(flashLog));
      await db
          .into(db.studyReviewLogs)
          .insert(StorageMappers.reviewLogToCompanion(dictLog));
      final logRows = await db.select(db.studyReviewLogs).get();
      final mappedLogs = logRows.map(StorageMappers.reviewLogFromRow).toSet();
      expect(mappedLogs, equals(<ReviewLogRecord>{flashLog, dictLog}));

      // 20. LanguageProfileRecord
      const profile = LanguageProfileRecord(
        languageCode: 'en',
        levelLabel: 'B2',
        packInstalled: true,
        packVersion: '2026.12.1',
        updatedAt: 120,
      );
      await db
          .into(db.studyLanguageProfiles)
          .insert(StorageMappers.languageProfileToCompanion(profile));
      final profileRow = await db.select(db.studyLanguageProfiles).getSingle();
      expect(StorageMappers.languageProfileFromRow(profileRow), profile);
    });
  });
}
