import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';

/// Pure bidirectional mappers between Drift split-database rows and
/// `core_foundation` immutable domain models (zero field loss, ADR-0007).
abstract final class StorageMappers {
  // 1. RemoteConnections (global.sqlite)
  static RemoteConnectionRecord remoteConnectionFromRow(
    GlobalRemoteConnectionRow row,
  ) {
    final protocol = RemoteProtocol.tryParse(row.protocol) ??
        (throw StateError('Unknown remote connection protocol: ${row.protocol}'));
    return RemoteConnectionRecord(
      id: row.id,
      protocol: protocol,
      name: row.name,
      endpointUrl: row.endpointUrl,
      authEncrypted: row.authEncrypted,
      lastBrowseDir: row.lastBrowseDir,
      updatedAt: row.updatedAt,
    );
  }

  static GlobalRemoteConnectionsCompanion remoteConnectionToCompanion(
    RemoteConnectionRecord record,
  ) {
    return GlobalRemoteConnectionsCompanion.insert(
      id: record.id,
      protocol: record.protocol.dbValue,
      name: record.name,
      endpointUrl: record.endpointUrl,
      authEncrypted: Value(record.authEncrypted),
      lastBrowseDir: Value(record.lastBrowseDir),
      updatedAt: record.updatedAt,
    );
  }

  // 2. LanguageLevelMirrors (global.sqlite)
  static LanguageLevelMirrorRecord levelMirrorFromRow(
    LanguageLevelMirrorRow row,
  ) {
    return LanguageLevelMirrorRecord(
      languageCode: row.languageCode,
      levelLabel: row.levelLabel,
      updatedAt: row.updatedAt,
    );
  }

  static LanguageLevelMirrorsCompanion levelMirrorToCompanion(
    LanguageLevelMirrorRecord record,
  ) {
    return LanguageLevelMirrorsCompanion.insert(
      languageCode: record.languageCode,
      levelLabel: record.levelLabel,
      updatedAt: record.updatedAt,
    );
  }

  // 3. ServiceProviderInstances (global.sqlite)
  static ServiceProviderInstance serviceProviderFromRow(
    GlobalServiceProviderInstanceRow row,
  ) {
    return ServiceProviderInstance(
      instanceId: row.instanceId,
      domain: row.domain,
      typeId: row.typeId,
      displayName: row.displayName,
      enabled: row.enabled,
      priority: row.priority,
      config: ServiceProviderInstance.decodeConfigJson(row.configJson),
      schemaVersion: row.schemaVersion,
      credentialRef: row.credentialRef,
      syncScope: ProviderSyncScope.fromDbValue(row.syncScope),
      updatedAt: row.updatedAt,
    );
  }

  static GlobalServiceProviderInstancesCompanion serviceProviderToCompanion(
    ServiceProviderInstance record,
  ) {
    return GlobalServiceProviderInstancesCompanion.insert(
      instanceId: record.instanceId,
      domain: record.domain,
      typeId: record.typeId,
      displayName: record.displayName,
      enabled: Value(record.enabled),
      priority: Value(record.priority),
      configJson: Value(record.configJson),
      schemaVersion: Value(record.schemaVersion),
      credentialRef: Value(record.credentialRef),
      syncScope: Value(record.syncScope.dbValue),
      updatedAt: record.updatedAt,
    );
  }

  // 4. SharedDownloads (global.sqlite)
  static SharedDownloadRecord sharedDownloadFromRow(SharedDownloadRow row) {
    return SharedDownloadRecord(
      id: row.id,
      downloadKey: row.downloadKey,
      localRelPath: row.localRelPath,
      byteSize: row.byteSize,
      mimeType: row.mimeType,
      sourceConnId: row.sourceConnId,
      sourceUri: row.sourceUri,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  static SharedDownloadsCompanion sharedDownloadToCompanion(
    SharedDownloadRecord record,
  ) {
    return SharedDownloadsCompanion.insert(
      id: record.id,
      downloadKey: record.downloadKey,
      localRelPath: record.localRelPath,
      byteSize: record.byteSize,
      mimeType: record.mimeType,
      sourceConnId: Value(record.sourceConnId),
      sourceUri: record.sourceUri,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }

  // 5. SharedDownloadRefs (global.sqlite)
  static SharedDownloadRefRecord sharedDownloadRefFromRow(
    SharedDownloadRefRow row,
  ) {
    return SharedDownloadRefRecord(
      downloadId: row.downloadId,
      libraryId: StudyLibraryId(row.libraryId),
      ownerId: row.ownerId,
      createdAt: row.createdAt,
    );
  }

  static SharedDownloadRefsCompanion sharedDownloadRefToCompanion(
    SharedDownloadRefRecord record,
  ) {
    return SharedDownloadRefsCompanion.insert(
      downloadId: record.downloadId,
      libraryId: record.libraryId.value,
      ownerId: record.ownerId,
      createdAt: record.createdAt,
    );
  }

  // 6. MediaContainers (study_<lang>.sqlite)
  static MediaContainerRecord mediaContainerFromRow(
    StudyMediaContainerRow row,
  ) {
    final kind = MediaContainerKind.tryParse(row.kind) ??
        (throw StateError('Unknown media container kind: ${row.kind}'));
    return MediaContainerRecord(
      id: row.id,
      kind: kind,
      title: row.title,
      coverBlobHash: row.coverBlobHash,
      rssConnId: row.rssConnId,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  static StudyMediaContainersCompanion mediaContainerToCompanion(
    MediaContainerRecord record,
  ) {
    return StudyMediaContainersCompanion.insert(
      id: record.id,
      kind: record.kind.dbValue,
      title: record.title,
      coverBlobHash: Value(record.coverBlobHash),
      rssConnId: Value(record.rssConnId),
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }

  // 7. MediaItems (study_<lang>.sqlite)
  static MediaItemRecord mediaItemFromRow(StudyMediaItemRow row) {
    final scheme = MediaSourceScheme.tryParse(row.sourceScheme) ??
        (throw StateError('Unknown media source scheme: ${row.sourceScheme}'));
    return MediaItemRecord(
      id: row.id,
      mediaType: row.mediaType,
      title: row.title,
      containerId: row.containerId,
      episodeOrder: row.episodeOrder,
      sourceScheme: scheme,
      sourceUri: row.sourceUri,
      sourceConnId: row.sourceConnId,
      bookmarkRef: row.bookmarkRef,
      hostDeviceId: row.hostDeviceId,
      contentFingerprint: row.contentFingerprint,
      durationMs: row.durationMs,
      lastPositionMs: row.lastPositionMs,
      coverBlobHash: row.coverBlobHash,
      selectedAudioTrackId: row.selectedAudioTrackId,
      skipIntroMs: row.skipIntroMs,
      skipOutroMs: row.skipOutroMs,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  static StudyMediaItemsCompanion mediaItemToCompanion(MediaItemRecord record) {
    return StudyMediaItemsCompanion.insert(
      id: record.id,
      mediaType: record.mediaType,
      title: record.title,
      containerId: Value(record.containerId),
      episodeOrder: Value(record.episodeOrder),
      sourceScheme: record.sourceScheme.dbValue,
      sourceUri: record.sourceUri,
      sourceConnId: Value(record.sourceConnId),
      bookmarkRef: Value(record.bookmarkRef),
      hostDeviceId: Value(record.hostDeviceId),
      contentFingerprint: Value(record.contentFingerprint),
      durationMs: Value(record.durationMs),
      lastPositionMs: Value(record.lastPositionMs),
      coverBlobHash: Value(record.coverBlobHash),
      selectedAudioTrackId: Value(record.selectedAudioTrackId),
      skipIntroMs: Value(record.skipIntroMs),
      skipOutroMs: Value(record.skipOutroMs),
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }

  // 8. MediaAudioTrackSettings (study_<lang>.sqlite)
  static MediaAudioTrackSettingRecord audioTrackSettingFromRow(
    StudyMediaAudioTrackSettingRow row,
  ) {
    return MediaAudioTrackSettingRecord(
      mediaId: row.mediaId,
      trackId: row.trackId,
      delayMs: row.delayMs,
      gainDb: row.gainDb,
      languageCode: row.languageCode,
      title: row.title,
      isDefault: row.isDefault,
      updatedAt: row.updatedAt,
    );
  }

  static StudyMediaAudioTrackSettingsCompanion audioTrackSettingToCompanion(
    MediaAudioTrackSettingRecord record,
  ) {
    return StudyMediaAudioTrackSettingsCompanion.insert(
      mediaId: record.mediaId,
      trackId: record.trackId,
      delayMs: Value(record.delayMs),
      gainDb: Value(record.gainDb),
      languageCode: Value(record.languageCode),
      title: Value(record.title),
      isDefault: Value(record.isDefault),
      updatedAt: record.updatedAt,
    );
  }

  // 9. CustomGroups (study_<lang>.sqlite)
  static CustomGroupRecord customGroupFromRow(StudyCustomGroupRow row) {
    return CustomGroupRecord(
      id: row.id,
      title: row.title,
      sortOrder: row.sortOrder,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  static StudyCustomGroupsCompanion customGroupToCompanion(
    CustomGroupRecord record,
  ) {
    return StudyCustomGroupsCompanion.insert(
      id: record.id,
      title: record.title,
      sortOrder: Value(record.sortOrder),
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }

  // 10. CustomGroupMembers (study_<lang>.sqlite)
  static CustomGroupMemberRecord customGroupMemberFromRow(
    StudyCustomGroupMemberRow row,
  ) {
    final kind = GroupMemberKind.tryParse(row.memberKind) ??
        (throw StateError('Unknown group member kind: ${row.memberKind}'));
    return CustomGroupMemberRecord(
      id: row.id,
      groupId: row.groupId,
      memberKind: kind,
      memberId: row.memberId,
      sortOrder: row.sortOrder,
      createdAt: row.createdAt,
    );
  }

  static StudyCustomGroupMembersCompanion customGroupMemberToCompanion(
    CustomGroupMemberRecord record,
  ) {
    return StudyCustomGroupMembersCompanion.insert(
      id: record.id,
      groupId: record.groupId,
      memberKind: record.memberKind.dbValue,
      memberId: record.memberId,
      sortOrder: Value(record.sortOrder),
      createdAt: record.createdAt,
    );
  }

  // 11. SubtitleBindings (study_<lang>.sqlite)
  static SubtitleBindingRecord subtitleBindingFromRow(
    StudySubtitleBindingRow row,
  ) {
    final slot = SubtitleSlot.tryParse(row.slot) ??
        (throw StateError('Unknown subtitle slot: ${row.slot}'));
    return SubtitleBindingRecord(
      id: row.id,
      mediaId: row.mediaId,
      slot: slot,
      originType: row.originType,
      languageCode: row.languageCode,
      fileBlobHash: row.fileBlobHash,
      offsetMs: row.offsetMs,
      timelineMapJson: row.timelineMapJson,
      updatedAt: row.updatedAt,
    );
  }

  static StudySubtitleBindingsCompanion subtitleBindingToCompanion(
    SubtitleBindingRecord record,
  ) {
    return StudySubtitleBindingsCompanion.insert(
      id: record.id,
      mediaId: record.mediaId,
      slot: record.slot.dbValue,
      originType: record.originType,
      languageCode: record.languageCode,
      fileBlobHash: Value(record.fileBlobHash),
      offsetMs: Value(record.offsetMs),
      timelineMapJson: Value(record.timelineMapJson),
      updatedAt: record.updatedAt,
    );
  }

  // 12. SubtitlePayloads (study_<lang>.sqlite)
  static SubtitlePayloadRecord subtitlePayloadFromRow(
    StudySubtitlePayloadRow row,
  ) {
    return SubtitlePayloadRecord(
      sha256: row.sha256,
      format: row.format,
      payloadJson: row.payloadJson,
      byteSize: row.byteSize,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  static StudySubtitlePayloadsCompanion subtitlePayloadToCompanion(
    SubtitlePayloadRecord record,
  ) {
    return StudySubtitlePayloadsCompanion.insert(
      sha256: record.sha256,
      format: Value(record.format),
      payloadJson: record.payloadJson,
      byteSize: record.byteSize,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }

  // 13. SubtitlePatches (study_<lang>.sqlite)
  static SubtitlePatchRecord subtitlePatchFromRow(StudySubtitlePatchRow row) {
    return SubtitlePatchRecord(
      id: row.id,
      bindingId: row.bindingId,
      cueIndex: row.cueIndex,
      startMs: row.startMs,
      endMs: row.endMs,
      editedText: row.editedText,
      editedTrans: row.editedTrans,
      updatedAt: row.updatedAt,
    );
  }

  static StudySubtitlePatchesCompanion subtitlePatchToCompanion(
    SubtitlePatchRecord record,
  ) {
    return StudySubtitlePatchesCompanion.insert(
      id: record.id,
      bindingId: record.bindingId,
      cueIndex: record.cueIndex,
      startMs: Value(record.startMs),
      endMs: Value(record.endMs),
      editedText: Value(record.editedText),
      editedTrans: Value(record.editedTrans),
      updatedAt: record.updatedAt,
    );
  }

  // 14. AssetBlobs (study_<lang>.sqlite)
  static AssetBlobRecord assetBlobFromRow(StudyAssetBlobRow row) {
    return AssetBlobRecord(
      sha256: row.sha256,
      mimeType: row.mimeType,
      byteSize: row.byteSize,
      localRelPath: row.localRelPath,
      syncedRemote: row.syncedRemote,
      createdAt: row.createdAt,
    );
  }

  static StudyAssetBlobsCompanion assetBlobToCompanion(AssetBlobRecord record) {
    return StudyAssetBlobsCompanion.insert(
      sha256: record.sha256,
      mimeType: record.mimeType,
      byteSize: record.byteSize,
      localRelPath: record.localRelPath,
      syncedRemote: Value(record.syncedRemote),
      createdAt: record.createdAt,
    );
  }

  // 15. AssetBlobRefs (study_<lang>.sqlite)
  static AssetBlobRef assetBlobRefFromRow(
    StudyLibraryId libraryId,
    StudyAssetBlobRefRow row,
  ) {
    final kind = AssetOwnerKind.tryParse(row.ownerKind) ??
        (throw StateError('Unknown asset owner kind: ${row.ownerKind}'));
    final created = AssetBlobRef.create(
      libraryId: libraryId,
      blobSha256: row.blobSha256,
      ownerKind: kind,
      ownerId: row.ownerId,
    );
    return created.fold(
      onOk: (value) => value,
      onErr: (error) => throw StateError(error.message),
    );
  }

  static StudyAssetBlobRefsCompanion assetBlobRefToCompanion(AssetBlobRef ref) {
    return StudyAssetBlobRefsCompanion.insert(
      blobSha256: ref.blobSha256,
      ownerKind: ref.ownerKind.dbValue,
      ownerId: ref.ownerId,
    );
  }

  // 16. Clips (study_<lang>.sqlite)
  static ClipRecord clipFromRow(StudyClipRow row) {
    return ClipRecord(
      id: row.id,
      mediaId: row.mediaId,
      languageCode: row.languageCode,
      title: row.title,
      startMs: row.startMs,
      endMs: row.endMs,
      transcriptJson: row.transcriptJson,
      audioBlobHash: row.audioBlobHash,
      thumbBlobHash: row.thumbBlobHash,
      isSourceDetached: row.isSourceDetached,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  static StudyClipsCompanion clipToCompanion(ClipRecord record) {
    return StudyClipsCompanion.insert(
      id: record.id,
      mediaId: Value(record.mediaId),
      languageCode: record.languageCode,
      title: record.title,
      startMs: record.startMs,
      endMs: record.endMs,
      transcriptJson: record.transcriptJson,
      audioBlobHash: record.audioBlobHash,
      thumbBlobHash: Value(record.thumbBlobHash),
      isSourceDetached: Value(record.isSourceDetached),
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }

  // 17. Flashcards (study_<lang>.sqlite)
  static FlashcardRecord flashcardFromRow(StudyFlashcardRow row) {
    return FlashcardRecord(
      id: row.id,
      languageCode: row.languageCode,
      cardType: row.cardType,
      frontText: row.frontText,
      backMeaning: row.backMeaning,
      contextSentence: row.contextSentence,
      contextTrans: row.contextTrans,
      mediaId: row.mediaId,
      clipId: row.clipId,
      timestampMs: row.timestampMs,
      audioBlobHash: row.audioBlobHash,
      thumbBlobHash: row.thumbBlobHash,
      cefrLevel: row.cefrLevel,
      status: row.status,
      fsrsStability: row.fsrsStability,
      fsrsDifficulty: row.fsrsDifficulty,
      dueAt: row.dueAt,
      reps: row.reps,
      lapses: row.lapses,
      updatedAt: row.updatedAt,
    );
  }

  static StudyFlashcardsCompanion flashcardToCompanion(FlashcardRecord record) {
    return StudyFlashcardsCompanion.insert(
      id: record.id,
      languageCode: record.languageCode,
      cardType: record.cardType,
      frontText: record.frontText,
      backMeaning: Value(record.backMeaning),
      contextSentence: Value(record.contextSentence),
      contextTrans: Value(record.contextTrans),
      mediaId: Value(record.mediaId),
      clipId: Value(record.clipId),
      timestampMs: Value(record.timestampMs),
      audioBlobHash: Value(record.audioBlobHash),
      thumbBlobHash: Value(record.thumbBlobHash),
      cefrLevel: Value(record.cefrLevel),
      status: Value(record.status),
      fsrsStability: Value(record.fsrsStability),
      fsrsDifficulty: Value(record.fsrsDifficulty),
      dueAt: record.dueAt,
      reps: Value(record.reps),
      lapses: Value(record.lapses),
      updatedAt: record.updatedAt,
    );
  }

  // 18. DictationItems (study_<lang>.sqlite)
  static DictationItemRecord dictationItemFromRow(StudyDictationItemRow row) {
    return DictationItemRecord(
      id: row.id,
      languageCode: row.languageCode,
      sourceKind: row.sourceKind,
      mediaId: row.mediaId,
      clipId: row.clipId,
      cueIndex: row.cueIndex,
      sentenceText: row.sentenceText,
      translationText: row.translationText,
      audioBlobHash: row.audioBlobHash,
      mistakeCount: row.mistakeCount,
      lastPracticedAt: row.lastPracticedAt,
      updatedAt: row.updatedAt,
    );
  }

  static StudyDictationItemsCompanion dictationItemToCompanion(
    DictationItemRecord record,
  ) {
    return StudyDictationItemsCompanion.insert(
      id: record.id,
      languageCode: record.languageCode,
      sourceKind: record.sourceKind,
      mediaId: Value(record.mediaId),
      clipId: Value(record.clipId),
      cueIndex: Value(record.cueIndex),
      sentenceText: record.sentenceText,
      translationText: Value(record.translationText),
      audioBlobHash: Value(record.audioBlobHash),
      mistakeCount: Value(record.mistakeCount),
      lastPracticedAt: Value(record.lastPracticedAt),
      updatedAt: record.updatedAt,
    );
  }

  // 19. ReviewLogs (study_<lang>.sqlite)
  static ReviewLogRecord reviewLogFromRow(StudyReviewLogRow row) {
    final kind = ReviewTargetKind.tryParse(row.targetKind) ??
        (throw StateError('Unknown review target kind: ${row.targetKind}'));
    final created = ReviewLogRecord.create(
      id: row.id,
      targetKind: kind,
      cardId: row.cardId,
      dictationItemId: row.dictationItemId,
      sourceModule: row.sourceModule,
      rating: row.rating,
      elapsedMs: row.elapsedMs,
      reviewedAt: row.reviewedAt,
    );
    return created.fold(
      onOk: (value) => value,
      onErr: (error) => throw StateError(error.message),
    );
  }

  static StudyReviewLogsCompanion reviewLogToCompanion(ReviewLogRecord record) {
    return StudyReviewLogsCompanion.insert(
      id: record.id,
      targetKind: record.targetKind.dbValue,
      cardId: Value(record.cardId),
      dictationItemId: Value(record.dictationItemId),
      sourceModule: record.sourceModule,
      rating: record.rating,
      elapsedMs: Value(record.elapsedMs),
      reviewedAt: record.reviewedAt,
    );
  }

  // 20. LanguageProfiles (study_<lang>.sqlite)
  static LanguageProfileRecord languageProfileFromRow(
    StudyLanguageProfileRow row,
  ) {
    return LanguageProfileRecord(
      languageCode: row.languageCode,
      levelLabel: row.levelLabel,
      packInstalled: row.packInstalled,
      packVersion: row.packVersion,
      updatedAt: row.updatedAt,
    );
  }

  static StudyLanguageProfilesCompanion languageProfileToCompanion(
    LanguageProfileRecord record,
  ) {
    return StudyLanguageProfilesCompanion.insert(
      languageCode: record.languageCode,
      levelLabel: record.levelLabel,
      packInstalled: Value(record.packInstalled),
      packVersion: Value(record.packVersion),
      updatedAt: record.updatedAt,
    );
  }
}
