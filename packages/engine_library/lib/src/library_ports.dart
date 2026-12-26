import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'library_models.dart';

/// Port owning `global.sqlite` preferences, level mirrors, source configs,
/// service provider instances, encrypted secrets, and shared downloads.
abstract interface class GlobalStoragePort {
  Future<Result<String?, EchoError>> getSetting(String key);

  Future<Result<void, EchoError>> setSetting(
    String key,
    String valueJson, {
    int? updatedAtMs,
  });

  Future<Result<void, EchoError>> deleteSetting(String key);

  Future<Result<StudyLibraryId?, EchoError>> getActiveLibraryId();

  Future<Result<void, EchoError>> setActiveLibraryId(StudyLibraryId libraryId);

  Future<Result<List<LanguageLevelMirrorRecord>, EchoError>> listLevelMirrors();

  Future<Result<void, EchoError>> upsertLevelMirror(
    LanguageLevelMirrorRecord mirror,
  );

  Future<Result<List<RemoteConnectionRecord>, EchoError>> listRemoteConnections({
    RemoteProtocol? protocol,
  });

  Future<Result<RemoteConnectionRecord?, EchoError>> getRemoteConnection(
    String id,
  );

  Future<Result<void, EchoError>> saveRemoteConnection(
    RemoteConnectionRecord connection,
  );

  /// Deletes the global connection without scanning unopened study libraries.
  Future<Result<void, EchoError>> deleteRemoteConnection(String id);

  Future<Result<List<ServiceProviderInstance>, EchoError>> listServiceProviders({
    String? domain,
  });

  Future<Result<ServiceProviderInstance?, EchoError>> getServiceProvider(
    String instanceId,
  );

  Future<Result<void, EchoError>> saveServiceProvider(
    ServiceProviderInstance instance,
  );

  Future<Result<void, EchoError>> setServiceProviderEnabled(
    String instanceId,
    bool enabled,
  );

  Future<Result<void, EchoError>> deleteServiceProvider(String instanceId);

  Future<Result<String, EchoError>> putSecret({
    String? existingRef,
    required String plaintext,
  });

  Future<Result<String?, EchoError>> getSecret(String ref);

  Future<Result<void, EchoError>> deleteSecret(String ref);

  /// Registers a shared complete download and records a reference for
  /// `(libraryId, ownerId)` atomically in `global.sqlite`.
  Future<Result<SharedDownloadRecord, EchoError>> upsertSharedDownloadWithRef({
    required SharedDownloadRecord download,
    required StudyLibraryId libraryId,
    required String ownerId,
  });

  Future<Result<List<SharedDownloadRecord>, EchoError>> listSharedDownloads();

  Future<Result<SharedDownloadRecord?, EchoError>> getSharedDownloadByKey(
    String downloadKey,
  );

  Future<Result<List<SharedDownloadRefRecord>, EchoError>>
      listSharedDownloadRefs(String downloadId);

  /// Releases `(downloadId, libraryId, ownerId)` and asynchronously deletes the
  /// shared file only after the last reference is removed. Returns remaining
  /// reference count.
  Future<Result<int, EchoError>> releaseSharedDownloadRef({
    required String downloadId,
    required StudyLibraryId libraryId,
    required String ownerId,
  });
}

/// Port managing per-library database lifecycle, connection pooling,
/// authoritative language profiles, and library-scoped settings.
abstract interface class StudyLibraryLifecyclePort {
  Future<Result<void, EchoError>> openAndVerifyLibrary(
    StudyLibraryId libraryId,
  );

  Future<Result<void, EchoError>> pinForegroundLibrary(
    StudyLibraryId libraryId,
  );

  Future<Result<void, EchoError>> unpinForegroundLibrary(
    StudyLibraryId libraryId,
  );

  bool isLibraryOpen(StudyLibraryId libraryId);

  int activeLeaseCount(StudyLibraryId libraryId);

  List<StudyLibraryId> openLibraryIds();

  Future<Result<void, EchoError>> closeAll();

  Future<Result<LanguageProfileRecord?, EchoError>> getLanguageProfile(
    StudyLibraryId libraryId,
  );

  Future<Result<void, EchoError>> saveLanguageProfile(
    StudyLibraryId libraryId,
    LanguageProfileRecord profile,
  );

  Future<Result<String?, EchoError>> getLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  );

  Future<Result<void, EchoError>> setLibrarySetting(
    StudyLibraryId libraryId,
    String key,
    String valueJson, {
    int? updatedAtMs,
  });

  Future<Result<void, EchoError>> deleteLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  );
}

/// Port for unified media queries, imports, track/skip configs, subtitles,
/// patches, and FTS5 inside an explicitly addressed Study Library.
abstract interface class MediaLibraryPort {
  Future<Result<MediaItemRecord, EchoError>> importMediaItem(
    StudyLibraryId libraryId,
    NewMediaItemRequest request,
  );

  Future<Result<MediaItemRecord?, EchoError>> getMediaItem(
    StudyLibraryId libraryId,
    String mediaId,
  );

  Future<Result<void, EchoError>> updateMediaItem(
    StudyLibraryId libraryId,
    MediaItemRecord item, {
    MediaTaskExpectation? expectation,
  });

  Future<Result<void, EchoError>> updateMediaCover(
    StudyLibraryId libraryId,
    String mediaId,
    String? coverBlobHash,
  );

  Future<Result<void, EchoError>> updatePlaybackPosition(
    StudyLibraryId libraryId,
    String mediaId,
    int positionMs, {
    int? durationMs,
  });

  Future<Result<void, EchoError>> updateMediaSkipConfig(
    StudyLibraryId libraryId,
    String mediaId,
    SkipIntroOutroConfig config,
  );

  Future<Result<SeriesSkipApplyReport, EchoError>> applySeriesSkipConfig(
    StudyLibraryId libraryId,
    String containerId,
    SkipIntroOutroConfig config,
  );

  Future<Result<void, EchoError>> saveAudioTrackSetting(
    StudyLibraryId libraryId,
    MediaAudioTrackSettingRecord setting, {
    bool selectAsActive = false,
  });

  Future<Result<List<MediaAudioTrackSettingRecord>, EchoError>>
      listAudioTrackSettings(
    StudyLibraryId libraryId,
    String mediaId,
  );

  /// Applies audio track delay/gain settings across episodes in [containerId].
  ///
  /// When [resolvedTrackIdsByEpisode] is provided (non-null), each matched
  /// episode uses its mapped value as the target `trackId` (taking precedence
  /// over [matchingEpisodeIds]); episodes omitted from the map are skipped and
  /// keep their original selected track and settings. When
  /// [resolvedTrackIdsByEpisode] is `null`, the existing [trackId] and
  /// [matchingEpisodeIds] behavior is preserved.
  Future<Result<SeriesAudioApplyReport, EchoError>> applySeriesAudioTrackConfig(
    StudyLibraryId libraryId,
    String containerId, {
    required String trackId,
    required int delayMs,
    required int gainDb,
    Set<String>? matchingEpisodeIds,
    Map<String, String>? resolvedTrackIdsByEpisode,
  });

  Future<Result<void, EchoError>> renameMedia(
    StudyLibraryId libraryId,
    String mediaId,
    String title,
  );

  Future<Result<List<LibraryEntrySummary>, EchoError>> listLibraryEntries(
    StudyLibraryId libraryId, {
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  });

  Future<Result<LibraryMediaDetail, EchoError>> loadMediaDetail(
    StudyLibraryId libraryId,
    String mediaId,
  );

  Future<Result<MediaItemRecord, EchoError>> validateTaskTarget(
    StudyLibraryId libraryId,
    MediaTaskExpectation expectation,
  );

  /// Saves a subtitle binding for `(mediaId, slot)`.
  ///
  /// Reusing the existing binding `id` preserves attached `subtitle_patches`;
  /// supplying a different `id` replaces the slot binding and cascades its
  /// previous patches.
  Future<Result<void, EchoError>> saveSubtitleBinding(
    StudyLibraryId libraryId,
    SubtitleBindingRecord binding, {
    SubtitlePayloadRecord? payload,
    List<SubtitleFtsDocument>? ftsCues,
    MediaTaskExpectation? expectation,
  });

  Future<Result<SubtitleBindingRecord?, EchoError>> getSubtitleBinding(
    StudyLibraryId libraryId,
    String mediaId,
    SubtitleSlot slot,
  );

  Future<Result<List<SubtitleBindingRecord>, EchoError>> listSubtitleBindings(
    StudyLibraryId libraryId,
    String mediaId,
  );

  Future<Result<SubtitlePayloadRecord?, EchoError>> getSubtitlePayload(
    StudyLibraryId libraryId,
    String sha256,
  );

  Future<Result<void, EchoError>> saveSubtitlePatch(
    StudyLibraryId libraryId,
    SubtitlePatchRecord patch,
  );

  Future<Result<List<SubtitlePatchRecord>, EchoError>> listSubtitlePatches(
    StudyLibraryId libraryId,
    String bindingId,
  );

  Future<Result<void, EchoError>> replaceSubtitleFtsCues(
    StudyLibraryId libraryId,
    String mediaId,
    List<SubtitleFtsDocument> cues, {
    MediaTaskExpectation? expectation,
  });

  Future<Result<List<SubtitleFtsHit>, EchoError>> searchSubtitleFts(
    StudyLibraryId libraryId,
    String query, {
    int limit = 100,
  });
}

/// Port for virtual series/podcast containers and custom collection groups.
abstract interface class ContainerAndGroupPort {
  Future<Result<MediaContainerRecord, EchoError>> createContainer(
    StudyLibraryId libraryId, {
    required MediaContainerKind kind,
    required String title,
    String? coverBlobHash,
    String? rssConnId,
  });

  Future<Result<MediaContainerRecord?, EchoError>> getContainer(
    StudyLibraryId libraryId,
    String containerId,
  );

  Future<Result<List<MediaContainerRecord>, EchoError>> listContainers(
    StudyLibraryId libraryId, {
    MediaContainerKind? kind,
  });

  Future<Result<void, EchoError>> renameContainer(
    StudyLibraryId libraryId,
    String containerId,
    String title,
  );

  Future<Result<void, EchoError>> updateContainerCover(
    StudyLibraryId libraryId,
    String containerId,
    String? coverBlobHash,
  );

  Future<Result<LibrarySeriesDetail, EchoError>> loadSeriesDetail(
    StudyLibraryId libraryId,
    String containerId,
  );

  Future<Result<List<CustomGroupRecord>, EchoError>> listCustomGroups(
    StudyLibraryId libraryId,
  );

  Future<Result<CustomGroupRecord, EchoError>> createCustomGroup(
    StudyLibraryId libraryId,
    String title, {
    int sortOrder = 0,
  });

  Future<Result<void, EchoError>> deleteCustomGroup(
    StudyLibraryId libraryId,
    String groupId,
  );

  Future<Result<void, EchoError>> assignToCustomGroup(
    StudyLibraryId libraryId, {
    required String groupId,
    required GroupMemberKind memberKind,
    required String memberId,
    int sortOrder = 0,
  });

  Future<Result<void, EchoError>> removeFromCustomGroup(
    StudyLibraryId libraryId, {
    required String groupId,
    required GroupMemberKind memberKind,
    required String memberId,
  });
}

/// Atomic write payload persisting a stripped clip audio blob alongside its
/// `clips`, `flashcards` (`clip`), and `dictation_items` (`intensive`) rows
/// and their independent `asset_blob_refs` ledger entries in one transaction.
final class AtomicClipCommitRequest {
  const AtomicClipCommitRequest({
    required this.audioBytes,
    required this.mimeType,
    required this.extension,
    required this.clip,
    required this.flashcard,
    required this.dictationItem,
    this.syncedRemote = false,
  });

  final Uint8List audioBytes;
  final String mimeType;
  final String extension;
  final ClipRecord clip;
  final FlashcardRecord flashcard;
  final DictationItemRecord dictationItem;
  final bool syncedRemote;
}

/// Persisted entities returned by [LearningRecordPort.saveClipBundleAtomically].
final class AtomicClipCommitResult {
  const AtomicClipCommitResult({
    required this.assetBlob,
    required this.clip,
    required this.flashcard,
    required this.dictationItem,
  });

  final AssetBlobRecord assetBlob;
  final ClipRecord clip;
  final FlashcardRecord flashcard;
  final DictationItemRecord dictationItem;
}

/// Port for clips, flashcards, dictation sentences, and decoupled review logs.
abstract interface class LearningRecordPort {
  /// Atomically writes the clip's CAS audio blob, independent `asset_blob_refs`
  /// rows (`clip`, `flashcard`, `dictation`), and business rows (`clips`,
  /// `flashcards`, `dictation_items`) inside a single SQLite transaction.
  ///
  /// If the transaction rolls back, any newly materialized physical audio file
  /// is removed immediately so zero orphan bytes or dirty ledger rows remain.
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  });

  Future<Result<void, EchoError>> saveClip(
    StudyLibraryId libraryId,
    ClipRecord clip, {
    MediaTaskExpectation? expectation,
  });

  Future<Result<ClipRecord?, EchoError>> getClip(
    StudyLibraryId libraryId,
    String clipId,
  );

  Future<Result<List<ClipRecord>, EchoError>> listClips(
    StudyLibraryId libraryId, {
    String? mediaId,
  });

  Future<Result<void, EchoError>> saveFlashcard(
    StudyLibraryId libraryId,
    FlashcardRecord card,
  );

  Future<Result<FlashcardRecord?, EchoError>> getFlashcard(
    StudyLibraryId libraryId,
    String cardId,
  );

  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? status,
    String? cardType,
    String? mediaId,
  });

  Future<Result<void, EchoError>> saveDictationItem(
    StudyLibraryId libraryId,
    DictationItemRecord item,
  );

  Future<Result<DictationItemRecord?, EchoError>> getDictationItem(
    StudyLibraryId libraryId,
    String itemId,
  );

  Future<Result<List<DictationItemRecord>, EchoError>> listDictationItems(
    StudyLibraryId libraryId, {
    String? sourceKind,
    String? mediaId,
  });

  Future<Result<void, EchoError>> appendReviewLog(
    StudyLibraryId libraryId,
    ReviewLogRecord log,
  );

  /// Atomically persists an optional [dictationItem] upsert (intensive or
  /// mistake row) together with its paired [reviewLog] inside a single storage
  /// transaction.
  ///
  /// Idempotent by `reviewLog.id`: replaying the same review log ID skips both
  /// mutations so retries never double-increment `mistakeCount` or duplicate
  /// `review_logs`.
  Future<Result<void, EchoError>> saveDictationAttemptAtomically(
    StudyLibraryId libraryId, {
    DictationItemRecord? dictationItem,
    required ReviewLogRecord reviewLog,
  });

  Future<Result<List<ReviewLogRecord>, EchoError>> listReviewLogs(
    StudyLibraryId libraryId, {
    ReviewTargetKind? targetKind,
    String? targetId,
  });
}

/// Port owning a Study Library's CAS blobs and explicit `asset_blob_refs` ledger.
abstract interface class AssetLedgerPort {
  Future<Result<AssetBlobRecord, EchoError>> putAssetBytes(
    StudyLibraryId libraryId, {
    required Uint8List bytes,
    required String mimeType,
    required String extension,
    required AssetOwnerKind ownerKind,
    required String ownerId,
    bool syncedRemote = false,
  });

  Future<Result<void, EchoError>> attachAssetRef(
    StudyLibraryId libraryId,
    AssetBlobRef ref,
  );

  /// Removes [ref] and asynchronously cleans the blob file if refs drop to zero.
  /// Returns remaining reference count for `ref.blobSha256`.
  Future<Result<int, EchoError>> releaseAssetRef(
    StudyLibraryId libraryId,
    AssetBlobRef ref,
  );

  Future<Result<List<AssetBlobRef>, EchoError>> listAssetRefs(
    StudyLibraryId libraryId,
    String blobSha256,
  );

  Future<Result<List<AssetBlobRef>, EchoError>> listAssetRefsByOwner(
    StudyLibraryId libraryId,
    AssetOwnerKind ownerKind,
    String ownerId,
  );

  Future<Result<AssetBlobRecord?, EchoError>> getAssetBlob(
    StudyLibraryId libraryId,
    String blobSha256,
  );

  Future<Result<Uint8List?, EchoError>> readAssetBytes(
    StudyLibraryId libraryId,
    String blobSha256,
  );

  /// Asynchronously removes unreferenced CAS files and zero-ref metadata rows
  /// inside `libraryId`'s isolated asset directory.
  Future<Result<OrphanAssetSweepReport, EchoError>> sweepOrphanAssetFiles(
    StudyLibraryId libraryId, {
    Duration minAge = const Duration(minutes: 5),
    CancelToken? cancelToken,
  });
}

/// Port executing single-transaction Smart Delete for media items and series.
///
/// Guarantees original user files on disk and other libraries' shared downloads
/// are never deleted.
abstract interface class SmartDeletePort {
  Future<Result<LibrarySmartDeleteImpact, EchoError>> inspectMediaImpact(
    StudyLibraryId libraryId,
    String mediaId,
  );

  Future<Result<LibrarySmartDeleteImpact, EchoError>> inspectSeriesImpact(
    StudyLibraryId libraryId,
    String containerId,
  );

  Future<Result<LibrarySmartDeleteReport, EchoError>> deleteMedia(
    StudyLibraryId libraryId,
    String mediaId,
    SmartDeleteMode mode,
  );

  Future<Result<LibrarySmartDeleteReport, EchoError>> deleteSeries(
    StudyLibraryId libraryId,
    String containerId,
    SmartDeleteMode mode,
  );
}

/// Storage port owning each library's `personal_familiarity` table (ADR-0009).
///
/// Only learning behaviors ([FamiliaritySource]) may write records; Layer 0
/// CEFR difficulty filters are never permitted to auto-write `mastered`.
abstract interface class PersonalFamiliarityStorePort {
  Future<Result<PersonalFamiliarityRecord?, EchoError>> getFamiliarity(
    StudyLibraryId libraryId,
    String lemma,
  );

  Future<Result<Map<String, PersonalFamiliarityState>, EchoError>>
      getFamiliarityMap(
    StudyLibraryId libraryId,
    Iterable<String> lemmas,
  );

  Future<Result<List<PersonalFamiliarityRecord>, EchoError>> listFamiliarities(
    StudyLibraryId libraryId, {
    PersonalFamiliarityState? state,
  });

  Future<Result<void, EchoError>> upsertFamiliarity(
    StudyLibraryId libraryId,
    PersonalFamiliarityRecord record,
  );

  Future<Result<void, EchoError>> deleteFamiliarity(
    StudyLibraryId libraryId,
    String lemma,
  );
}

/// Storage port owning each library's derived `cue_gloss_cache` table (ADR-0009).
abstract interface class CueGlossCachePort {
  /// Persists [snapshot] inside [libraryId]'s `cue_gloss_cache`.
  ///
  /// When [expectation] is provided, verifies D24 media ownership and source
  /// identity inside the same SQLite write transaction before writing.
  /// When [verifyLiveSubtitle] is true, reloads the live primary subtitle
  /// snapshot inside the same transaction (using [subtitleCefrLevel]) and
  /// rejects the write with [EchoErrorCode.staleTarget] if the primary binding
  /// changed/disappeared, study analysis is paused for language mismatch, or
  /// the live effective subtitle digest no longer matches [snapshot].
  Future<Result<void, EchoError>> putSnapshot(
    StudyLibraryId libraryId,
    CueGlossSnapshot snapshot, {
    MediaTaskExpectation? expectation,
    bool verifyLiveSubtitle = false,
    String subtitleCefrLevel = 'B1',
  });

  Future<Result<CueGlossSnapshot?, EchoError>> getSnapshot(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
    String cueId,
  );

  /// Lists cue IDs already persisted for the exact 6-tuple [revision].
  Future<Result<Set<String>, EchoError>> listCachedCueIds(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  );

  Future<Result<int, EchoError>> deleteByRevision(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  );

  Future<Result<int, EchoError>> deleteByMedia(
    StudyLibraryId libraryId,
    String mediaId,
  );

  Future<Result<int, EchoError>> deleteByResourcePackVersion(
    StudyLibraryId libraryId,
    String? packVersion,
  );

  Future<Result<int, EchoError>> deleteAllForLibrary(
    StudyLibraryId libraryId,
  );
}
