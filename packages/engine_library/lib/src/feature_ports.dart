import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

export 'package:core_foundation/core_foundation.dart'
    show LibrarySort, MediaFilter, SubtitleLanguageMatchStatus;

// ---------------------------------------------------------------------------
// Library Catalog, Smart Delete & Demo Seeder Ports
// ---------------------------------------------------------------------------

/// Availability status of a media item's underlying source.
enum MediaSourceStatus {
  available,
  missing,
  offline,
  sourceUnavailable,
}

/// Polymorphic target type inside `custom_group_members`.
enum CustomGroupMemberKind {
  mediaItem('media_item'),
  container('container');

  const CustomGroupMemberKind(this.dbValue);
  final String dbValue;
}

/// Unified entry shown in Library representing either a standalone media item
/// or a virtual series/podcast container.
final class LibraryEntry {
  const LibraryEntry({
    required this.id,
    required this.isContainer,
    required this.mediaType,
    required this.title,
    required this.sourceScheme,
    required this.sourceLabel,
    required this.durationMs,
    required this.lastPositionMs,
    required this.updatedAt,
    required this.sourceStatus,
    this.episodeCount = 0,
    this.primaryLanguageCode,
    this.coverBlobHash,
    this.sourceUri,
    this.hostDeviceId,
  });

  final String id;
  final bool isContainer;
  final String mediaType;
  final String title;
  final String sourceScheme;
  final String sourceLabel;
  final int durationMs;
  final int lastPositionMs;
  final int updatedAt;
  final MediaSourceStatus sourceStatus;
  final int episodeCount;
  final String? primaryLanguageCode;
  final String? coverBlobHash;
  final String? sourceUri;
  final String? hostDeviceId;

  bool get isHostedOnRemotePeer =>
      hostDeviceId != null && hostDeviceId!.trim().isNotEmpty;

  double get progressFraction {
    if (durationMs <= 0) return 0.0;
    final ratio = lastPositionMs / durationMs;
    if (ratio < 0) return 0.0;
    if (ratio > 1) return 1.0;
    return ratio;
  }
}

/// Single subtitle cue displayed in Single Media Detail & player transcript.
final class LibrarySubtitleCue {
  const LibrarySubtitleCue({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.translation = '',
  });

  final int index;
  final int startMs;
  final int endMs;
  final String text;
  final String translation;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'startMs': startMs,
        'endMs': endMs,
        'text': text,
        'translation': translation,
      };

  factory LibrarySubtitleCue.fromJson(Map<String, dynamic> json) {
    return LibrarySubtitleCue(
      index: (json['index'] as num).toInt(),
      startMs: (json['startMs'] as num).toInt(),
      endMs: (json['endMs'] as num).toInt(),
      text: json['text'] as String? ?? '',
      translation: json['translation'] as String? ?? '',
    );
  }
}

/// Vocabulary flashcard summary associated with a media item.
final class MediaVocabItem {
  const MediaVocabItem({
    required this.id,
    required this.word,
    required this.meaning,
    this.cefrLevel,
    this.contextSentence,
  });

  final String id;
  final String word;
  final String meaning;
  final String? cefrLevel;
  final String? contextSentence;
}

/// Saved clip summary associated with a media item.
final class MediaClipSummary {
  const MediaClipSummary({
    required this.id,
    required this.title,
    required this.startMs,
    required this.endMs,
    required this.audioBlobHash,
    required this.isSourceDetached,
  });

  final String id;
  final String title;
  final int startMs;
  final int endMs;
  final String audioBlobHash;
  final bool isSourceDetached;
}

/// Episode summary displayed inside Series Detail.
final class SeriesEpisodeSummary {
  const SeriesEpisodeSummary({
    required this.id,
    required this.title,
    required this.episodeOrder,
    required this.durationMs,
    required this.lastPositionMs,
    required this.sourceStatus,
    this.primaryLanguageCode,
    this.sourceLabel = '',
  });

  final String id;
  final String title;
  final int episodeOrder;
  final int durationMs;
  final int lastPositionMs;
  final MediaSourceStatus sourceStatus;
  final String? primaryLanguageCode;
  final String sourceLabel;
}

/// Complete snapshot for Series Detail (`分集 | 单词 | 切片`).
final class SeriesDetailSnapshot {
  const SeriesDetailSnapshot({
    required this.id,
    required this.title,
    required this.episodes,
    required this.resumeEpisodeIndex,
    required this.words,
    required this.clips,
    this.kind = 'series',
    this.rssConnId,
    this.coverBlobHash,
    this.isRssConnectionMissing = false,
  });

  final String id;
  final String title;
  final String kind;
  final String? rssConnId;
  final String? coverBlobHash;
  final bool isRssConnectionMissing;
  final List<SeriesEpisodeSummary> episodes;
  final int resumeEpisodeIndex;
  final List<MediaVocabItem> words;
  final List<MediaClipSummary> clips;
}

/// Complete snapshot for Single Media Detail.
final class MediaDetailSnapshot {
  const MediaDetailSnapshot({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.sourceScheme,
    required this.sourceUri,
    required this.sourceLabel,
    required this.durationMs,
    required this.lastPositionMs,
    required this.sourceStatus,
    required this.cues,
    required this.words,
    required this.clips,
    this.primaryLanguageCode,
    this.primaryLanguageMatchStatus = SubtitleLanguageMatchStatus.unknown,
    this.sourceConnId,
    this.coverBlobHash,
    this.hostDeviceId,
  });

  final String id;
  final String mediaType;
  final String title;
  final String sourceScheme;
  final String sourceUri;
  final String sourceLabel;
  final int durationMs;
  final int lastPositionMs;
  final MediaSourceStatus sourceStatus;
  final List<LibrarySubtitleCue> cues;
  final List<MediaVocabItem> words;
  final List<MediaClipSummary> clips;
  final String? primaryLanguageCode;
  final SubtitleLanguageMatchStatus primaryLanguageMatchStatus;
  final String? sourceConnId;
  final String? coverBlobHash;
  final String? hostDeviceId;

  bool get isPrimaryLanguageMismatch =>
      primaryLanguageMatchStatus == SubtitleLanguageMatchStatus.mismatch;

  bool get isHostedOnRemotePeer =>
      hostDeviceId != null && hostDeviceId!.trim().isNotEmpty;

  bool get canPlay => sourceStatus == MediaSourceStatus.available;
  bool get hasProgress => lastPositionMs > 0;
}

/// Thin local/in-memory JSON store for normalized CAS subtitle content.
abstract interface class SubtitlePayloadStore {
  Future<Result<void, EchoError>> writePayload(String hash, String json);
  Future<Result<String?, EchoError>> readPayload(String hash);
}

/// In-memory [SubtitlePayloadStore] for unit/widget tests.
final class InMemorySubtitlePayloadStore implements SubtitlePayloadStore {
  final Map<String, String> _entries = <String, String>{};

  @override
  Future<Result<void, EchoError>> writePayload(String hash, String json) async {
    _entries[hash] = json;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<String?, EchoError>> readPayload(String hash) async =>
      Ok<String?, EchoError>(_entries[hash]);
}

/// Pure-Dart custom collection group model decoupled from Drift rows.
final class LibraryCustomGroup {
  const LibraryCustomGroup({
    required this.id,
    required this.title,
    this.sortOrder = 0,
  });

  final String id;
  final String title;
  final int sortOrder;
}

/// Counts of learning records attached to a target media item or series.
final class SmartDeleteImpact {
  const SmartDeleteImpact({
    required this.clipCount,
    required this.flashcardCount,
    required this.dictationCount,
    this.episodeCount = 1,
  });

  final int clipCount;
  final int flashcardCount;
  final int dictationCount;
  final int episodeCount;

  bool get hasLearningRecords =>
      clipCount > 0 || flashcardCount > 0 || dictationCount > 0;
}

/// Summary returned after Smart Delete completes.
final class SmartDeleteReport {
  const SmartDeleteReport({
    required this.removedMediaCount,
    required this.detachedClipCount,
    required this.deletedClipCount,
    required this.deletedFlashcardCount,
    required this.releasedBlobCount,
  });

  final int removedMediaCount;
  final int detachedClipCount;
  final int deletedClipCount;
  final int deletedFlashcardCount;
  final int releasedBlobCount;
}

/// Pure-Dart library query & mutation port isolating `feature_library` views
/// and widget tests from Drift and concrete database implementations.
abstract interface class LibraryDataPort {
  Future<Result<List<LibraryEntry>, EchoError>> loadLibraryEntries({
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  });

  Future<Result<void, EchoError>> renameLibraryEntry({
    required String entryId,
    required bool isContainer,
    required String title,
  });

  Future<Result<List<LibraryCustomGroup>, EchoError>> loadCustomGroups();

  Future<Result<LibraryCustomGroup, EchoError>> createCustomGroup(String title);

  Future<Result<void, EchoError>> deleteCustomGroup(String groupId);

  Future<Result<void, EchoError>> assignToCustomGroup({
    required String groupId,
    required CustomGroupMemberKind memberKind,
    required String memberId,
  });

  Future<Result<MediaDetailSnapshot, EchoError>> loadMediaDetail(
    String mediaId,
  );

  Future<Result<SeriesDetailSnapshot, EchoError>> loadSeriesDetail(
    String containerId,
  );
}

/// Pure-Dart Smart Delete port backing non-destructive removal UI.
abstract interface class SmartDeleteDataPort {
  Future<Result<SmartDeleteImpact, EchoError>> inspectMediaReferences(
    String mediaId,
  );

  Future<Result<SmartDeleteImpact, EchoError>> inspectSeriesReferences(
    String containerId,
  );

  Future<Result<SmartDeleteReport, EchoError>> deleteMedia({
    required String mediaId,
    required SmartDeleteMode mode,
  });

  Future<Result<SmartDeleteReport, EchoError>> deleteSeries({
    required String containerId,
    required SmartDeleteMode mode,
  });
}

/// Pure-Dart first-run demo seeder port.
abstract interface class DemoSeederPort {
  Future<Result<bool, EchoError>> seedIfNeeded();
}

// ---------------------------------------------------------------------------
// Import Center Ports
// ---------------------------------------------------------------------------

/// File selection payload returned by desktop/mobile pickers or drag-and-drop.
final class PickedLocalFiles {
  const PickedLocalFiles({
    required this.filePaths,
    this.failedCount = 0,
    this.failureMessage,
  });

  final List<String> filePaths;

  /// Number of selected items that failed to materialize (e.g. iCloud download
  /// failure during a multi-select Photos pick).
  final int failedCount;

  /// First native failure message when [failedCount] > 0.
  final String? failureMessage;
}

/// Auto-match summary for a single imported media item displayed in import
/// confirmation (D10 audio track selection, D12 primary subtitle matching).
final class ImportTrackMatchPreview {
  const ImportTrackMatchPreview({
    required this.mediaTitle,
    required this.selectedAudioLabel,
    required this.audioMatchedLanguage,
    this.primarySubtitleLabel,
    this.primarySubtitleLanguageCode,
    this.primarySubtitleMatched = false,
  });

  final String mediaTitle;
  final String selectedAudioLabel;
  final bool audioMatchedLanguage;
  final String? primarySubtitleLabel;
  final String? primarySubtitleLanguageCode;
  final bool primarySubtitleMatched;
}

/// Summary returned after importing a batch of individually selected media files.
final class SingleBatchImportResult {
  const SingleBatchImportResult({
    required this.importedMediaIds,
    required this.duplicatePaths,
    this.autoBoundSubtitleCount = 0,
    this.matchPreviews = const <ImportTrackMatchPreview>[],
  });

  final List<String> importedMediaIds;
  final List<String> duplicatePaths;
  final int autoBoundSubtitleCount;
  final List<ImportTrackMatchPreview> matchPreviews;
}

/// Discovered local media file alongside an optional paired sidecar subtitle.
final class ScannedMediaFile {
  const ScannedMediaFile({
    required this.filePath,
    required this.fileName,
    required this.title,
    required this.mediaType,
    this.sidecarSubtitlePath,
  });

  final String filePath;
  final String fileName;
  final String title;
  final String mediaType;
  final String? sidecarSubtitlePath;
}

/// Editable episode item queued for virtual series creation or append.
final class SeriesEpisodeDraft {
  const SeriesEpisodeDraft({
    required this.filePath,
    required this.title,
    required this.mediaType,
    this.sidecarSubtitlePath,
    this.sourceScheme = 'local',
    this.sourceConnId,
    this.durationMs = 0,
    this.preloadedSubtitleBytes,
    this.preloadedSubtitleFileName,
  });

  factory SeriesEpisodeDraft.fromScanned(ScannedMediaFile scanned) {
    return SeriesEpisodeDraft(
      filePath: scanned.filePath,
      title: scanned.title,
      mediaType: scanned.mediaType,
      sidecarSubtitlePath: scanned.sidecarSubtitlePath,
    );
  }

  final String filePath;
  final String title;
  final String mediaType;
  final String? sidecarSubtitlePath;
  final String sourceScheme;
  final String? sourceConnId;
  final int durationMs;
  final Uint8List? preloadedSubtitleBytes;
  final String? preloadedSubtitleFileName;
}

/// Summary of an existing virtual series container for duplicate/append UI.
final class ExistingSeriesSummary {
  const ExistingSeriesSummary({
    required this.id,
    required this.title,
    required this.episodeCount,
    required this.sourceKeys,
  });

  final String id;
  final String title;
  final int episodeCount;
  final Set<String> sourceKeys;
}

/// Result returned when appending episodes to an existing virtual series.
final class AppendEpisodesResult {
  const AppendEpisodesResult({
    required this.addedCount,
    required this.skippedDuplicateCount,
  });

  final int addedCount;
  final int skippedDuplicateCount;
}

/// Pure-Dart import port isolating Import Center & series wizard views and
/// widget tests from Drift and concrete database implementations.
abstract interface class ImportDataPort {
  Future<Result<String, EchoError>> importSingleMedia({
    required String filePath,
    required String mediaType,
    String? sidecarSubtitlePath,
    List<String> companionSubtitlePaths = const <String>[],
    int durationMs = 0,
  });

  Future<Result<String, EchoError>> importRemoteMedia({
    required String sourceScheme,
    required String sourceUri,
    required String title,
    required String mediaType,
    String? sourceConnId,
    int durationMs = 0,
    Uint8List? sidecarSubtitleBytes,
    String? sidecarSubtitleFileName,
  });

  Future<Result<SingleBatchImportResult, EchoError>> importPickedFiles(
    PickedLocalFiles picked, {
    String? fallbackMediaType,
    String? targetLanguageCode,
  });

  Future<Result<void, EchoError>> relinkMissingMedia({
    required String mediaId,
    required String newFilePath,
  });

  Future<Result<void, EchoError>> updateResolvedBookmark({
    required String mediaId,
    required String refreshedBookmark,
  });

  Future<Result<void, EchoError>> relinkMediaConnection({
    required String mediaId,
    required String connectionId,
  });

  Future<Result<void, EchoError>> relinkPodcastConnection({
    required String containerId,
    required String connectionId,
  });

  Future<Result<bool, EchoError>> isContainerNameTaken(
    String title, {
    String kind = 'series',
  });

  Future<Result<List<ExistingSeriesSummary>, EchoError>> listExistingSeries();

  Future<Result<String, EchoError>> createVirtualSeries({
    required String title,
    required List<SeriesEpisodeDraft> episodes,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  });

  Future<Result<AppendEpisodesResult, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraft> candidates,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  });
}

// ---------------------------------------------------------------------------
// Settings & Storage Maintenance Ports
// ---------------------------------------------------------------------------

/// Controls what happens when the intensive player is dismissed.
enum SettingsExitBehavior {
  pauseAndClose,
  miniFloatingPlayer,
}

/// Shared JSON contract under `app_settings` / `library_settings` key `'dictation.config.<lang>'`.
final class DictationDeckSettings {
  const DictationDeckSettings({
    this.batchSize = 10,
    this.enableClipsAndFavorites = true,
    this.enableIntensiveCues = true,
    this.enableMistakePool = true,
    this.excludedMediaIds = const <String>[],
    this.defaultInputMode = 'wordByWord',
  });

  final int batchSize;
  final bool enableClipsAndFavorites;
  final bool enableIntensiveCues;
  final bool enableMistakePool;
  final List<String> excludedMediaIds;
  final String defaultInputMode;

  DictationDeckSettings copyWith({
    int? batchSize,
    bool? enableClipsAndFavorites,
    bool? enableIntensiveCues,
    bool? enableMistakePool,
    List<String>? excludedMediaIds,
    String? defaultInputMode,
  }) {
    return DictationDeckSettings(
      batchSize: batchSize ?? this.batchSize,
      enableClipsAndFavorites:
          enableClipsAndFavorites ?? this.enableClipsAndFavorites,
      enableIntensiveCues: enableIntensiveCues ?? this.enableIntensiveCues,
      enableMistakePool: enableMistakePool ?? this.enableMistakePool,
      excludedMediaIds: excludedMediaIds ?? this.excludedMediaIds,
      defaultInputMode: defaultInputMode ?? this.defaultInputMode,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'batchSize': batchSize,
        'enableClipsAndFavorites': enableClipsAndFavorites,
        'enableIntensiveCues': enableIntensiveCues,
        'enableMistakePool': enableMistakePool,
        'excludedMediaIds': excludedMediaIds,
        'defaultInputMode': defaultInputMode,
      };

  factory DictationDeckSettings.fromJson(Map<String, dynamic> json) {
    final rawExcluded = json['excludedMediaIds'] as List<dynamic>? ?? const [];
    final modeRaw = json['defaultInputMode'] as String?;
    return DictationDeckSettings(
      batchSize: (json['batchSize'] as num?)?.toInt() ?? 10,
      enableClipsAndFavorites: json['enableClipsAndFavorites'] as bool? ?? true,
      enableIntensiveCues: json['enableIntensiveCues'] as bool? ?? true,
      enableMistakePool: json['enableMistakePool'] as bool? ?? true,
      excludedMediaIds:
          rawExcluded.map((e) => e.toString()).toList(growable: false),
      defaultInputMode:
          modeRaw == 'fullSentence' ? 'fullSentence' : 'wordByWord',
    );
  }
}

/// Active media option listed in Dictation Deck Configuration checkboxes.
final class DictationMediaOption {
  const DictationMediaOption({
    required this.id,
    required this.title,
  });

  final String id;
  final String title;
}

/// Persisted study playback preferences for tap-to-pause & background audio.
final class StudyPlaybackSettings {
  const StudyPlaybackSettings({
    this.autoPauseOnWordTap = true,
    this.backgroundPlayback = true,
  });

  final bool autoPauseOnWordTap;
  final bool backgroundPlayback;

  StudyPlaybackSettings copyWith({
    bool? autoPauseOnWordTap,
    bool? backgroundPlayback,
  }) {
    return StudyPlaybackSettings(
      autoPauseOnWordTap: autoPauseOnWordTap ?? this.autoPauseOnWordTap,
      backgroundPlayback: backgroundPlayback ?? this.backgroundPlayback,
    );
  }
}

/// Persisted independent input & output audio device IDs for Anti-HFP shadowing.
final class AudioDevicePrefs {
  const AudioDevicePrefs({
    this.preferredInputDeviceId,
    this.preferredOutputDeviceId,
  });

  final String? preferredInputDeviceId;
  final String? preferredOutputDeviceId;

  AudioDevicePrefs copyWith({
    String? preferredInputDeviceId,
    bool clearInput = false,
    String? preferredOutputDeviceId,
    bool clearOutput = false,
  }) {
    return AudioDevicePrefs(
      preferredInputDeviceId: clearInput
          ? null
          : (preferredInputDeviceId ?? this.preferredInputDeviceId),
      preferredOutputDeviceId: clearOutput
          ? null
          : (preferredOutputDeviceId ?? this.preferredOutputDeviceId),
    );
  }
}

/// Persisted configuration for optional TV series cover scraping.
final class CoverScraperSettings {
  const CoverScraperSettings({
    this.enabled = true,
    this.autoScrapeOnImport = true,
  });

  final bool enabled;
  final bool autoScrapeOnImport;

  CoverScraperSettings copyWith({
    bool? enabled,
    bool? autoScrapeOnImport,
  }) {
    return CoverScraperSettings(
      enabled: enabled ?? this.enabled,
      autoScrapeOnImport: autoScrapeOnImport ?? this.autoScrapeOnImport,
    );
  }
}

/// Current storage usage breakdown across `TempCache/` and `PersistentAssets/`.
final class StorageStats {
  const StorageStats({
    required this.tempCacheBytes,
    required this.persistentAssetBytes,
    required this.orphanBlobCount,
  });

  final int tempCacheBytes;
  final int persistentAssetBytes;
  final int orphanBlobCount;
}

/// Summary returned after cache and orphan cleanup.
final class StorageCleanupReport {
  const StorageCleanupReport({
    required this.deletedTempBytes,
    required this.deletedOrphanCount,
    required this.preservedPersistentBytes,
  });

  final int deletedTempBytes;
  final int deletedOrphanCount;
  final int preservedPersistentBytes;
}

/// Pure-Dart language proficiency profile snapshot decoupled from Drift rows.
final class SettingsLanguageProfile {
  const SettingsLanguageProfile({
    required this.languageCode,
    required this.levelLabel,
    this.packInstalled = false,
    this.packVersion,
    this.updatedAt = 0,
  });

  final String languageCode;
  final String levelLabel;
  final bool packInstalled;
  final String? packVersion;
  final int updatedAt;
}

/// Outcome returned after a study-language switch commits cleanly.
final class StudyLanguageSwitchOutcome {
  const StudyLanguageSwitchOutcome({
    required this.languageCode,
    required this.levelLabel,
    required this.cefrLevel,
    required this.vocabPrefs,
  });

  final String languageCode;
  final String levelLabel;
  final CefrLevel cefrLevel;
  final VocabRecognitionPrefs vocabPrefs;
}

/// Composition-root hook executing the verified `A -> B` study library switch.
typedef StudyLanguageSwitchCallback =
    Future<Result<StudyLanguageSwitchOutcome, EchoError>> Function(
  String languageCode,
);

/// Pure-Dart settings persistence port isolating `feature_settings` views and
/// widget tests from Drift and concrete database implementations.
abstract interface class SettingsPort {
  Future<Result<String, EchoError>> loadOrCreateInstallId();

  Future<Result<SettingsLanguageProfile, EchoError>> loadLanguageProfile(
    String languageCode,
  );

  Future<Result<SettingsLanguageProfile, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  );

  Future<Result<VocabRecognitionPrefs, EchoError>> loadVocabPrefs(
    String languageCode,
  );

  Future<Result<void, EchoError>> saveVocabPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  );

  Future<Result<StudyPlaybackSettings, EchoError>> loadStudyPlaybackSettings();
  Future<Result<void, EchoError>> saveStudyPlaybackSettings(
    StudyPlaybackSettings settings,
  );

  Future<Result<SettingsExitBehavior, EchoError>> loadExitBehavior();
  Future<Result<void, EchoError>> saveExitBehavior(
    SettingsExitBehavior behavior,
  );

  Future<Result<bool, EchoError>> loadShadowAutoCompare();
  Future<Result<void, EchoError>> saveShadowAutoCompare(bool enabled);

  Future<Result<int, EchoError>> loadClipMaxDurationSec();
  Future<Result<void, EchoError>> saveClipMaxDurationSec(int seconds);

  Future<Result<ShadowingConfig, EchoError>> loadShadowingConfig();
  Future<Result<void, EchoError>> saveShadowingConfig(ShadowingConfig config);

  Future<Result<AudioDevicePrefs, EchoError>> loadAudioDevicePrefs();
  Future<Result<void, EchoError>> saveAudioDevicePrefs(AudioDevicePrefs prefs);

  Future<Result<void, EchoError>> saveThemeModeName(String modeName);

  Future<Result<String?, EchoError>> loadStyleId();
  Future<Result<void, EchoError>> saveStyleId(String styleId);

  Future<Result<String, EchoError>> loadNativeLanguageCode();
  Future<Result<void, EchoError>> saveNativeLanguageCode(String code);

  Future<Result<bool, EchoError>> loadSubtitleAutoAlign();
  Future<Result<void, EchoError>> saveSubtitleAutoAlign(bool enabled);

  Future<Result<DictationSfxSettings, EchoError>> loadDictationSfx();
  Future<Result<void, EchoError>> saveDictationSfx(
    DictationSfxSettings settings,
  );

  Future<Result<bool, EchoError>> loadOnboardingCompleted();
  Future<Result<void, EchoError>> markOnboardingCompleted();

  Future<Result<CoverScraperSettings, EchoError>> loadCoverScraperSettings();
  Future<Result<void, EchoError>> saveCoverScraperSettings(
    CoverScraperSettings settings,
  );

  Future<Result<DictationDeckSettings, EchoError>> loadDictationConfig(
    String languageCode,
  );

  Future<Result<void, EchoError>> saveDictationConfig(
    String languageCode,
    DictationDeckSettings config,
  );

  Future<Result<List<DictationMediaOption>, EchoError>> loadMediaOptions(
    String languageCode,
  );
}

/// Pure-Dart storage maintenance port backing cache inspection and cleanup.
abstract interface class SettingsStorageMaintenancePort {
  Future<Result<StorageStats, EchoError>> inspectStorage();
  Future<Result<StorageCleanupReport, EchoError>> cleanCacheAndOrphans();
}

/// Pure-Dart provider catalog port isolating `SubtitleProvidersSettingsView`
/// from Drift.
abstract interface class SettingsProviderCatalogPort {
  Future<Result<void, EchoError>> ensureSeededAndMigrated();
  Future<Result<List<ServiceProviderInstance>, EchoError>> listByDomain(
    String domain,
  );
  Future<Result<void, EchoError>> setEnabled(String instanceId, bool enabled);
  Future<Result<ServiceProviderInstance, EchoError>> saveInstance(
    ServiceProviderInstance instance, {
    String? secretPlaintext,
  });
  Future<Result<void, EchoError>> deleteInstance(String instanceId);
  Future<Result<String?, EchoError>> loadQuotaLabel(
    ServiceProviderInstance instance,
  );
}

/// Narrow persistence port for composition-root metadata/cover backfill and
/// playback position writes (eliminating direct `db.update` outside
/// `adapter_storage`).
abstract interface class MediaMetadataWritePort {
  Future<Result<void, EchoError>> updateMediaMetadata({
    required String mediaId,
    int? durationMs,
    String? coverBlobHash,
  });

  Future<Result<void, EchoError>> updateContainerCover({
    required String containerId,
    required String coverBlobHash,
  });

  Future<Result<void, EchoError>> updatePlaybackPosition({
    required String mediaId,
    required int positionMs,
    int? durationMs,
  });
}
