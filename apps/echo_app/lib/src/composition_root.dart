import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_providers/adapter_providers.dart';
import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'cover_asset_replacer.dart';
import 'library_backfill_quarantine_store.dart';
import 'platform_bookmarks.dart';
import 'providers.dart';
import 'remote_media_source_resolver.dart';
import 'study_library_switcher.dart';

/// Default physical study library opened on a clean install (no active pointer
/// persisted in `global.sqlite`).
const StudyLibraryId kDefaultInitialStudyLibraryId = StudyLibraryId.en;

/// Returns the lowest starting proficiency label for [libraryId] per D3.
String initialLevelLabelForLibrary(
  StudyLibraryId libraryId, {
  LanguagePackRegistry? registry,
}) {
  final effectiveRegistry = registry ?? LanguagePackRegistry.defaults();
  final summary = effectiveRegistry.summaryByCode(libraryId.value);
  return summary?.startingLevel.displayLabel ?? 'A1';
}

/// Parses [levelLabel] into [CefrLevel] without defaulting non-CEFR labels
/// to B1 (new profiles start at the lowest rank, A1, per D3).
CefrLevel cefrLevelFromLabel(String levelLabel) {
  return CefrLevel.parse(levelLabel, fallback: CefrLevel.a1);
}

/// Canonical list of fail-fast port placeholder providers that MUST be
/// overridden by the `apps/echo_app` composition root (ADR-0007).
final List<ProviderBase<Object?>> requiredCompositionRootPorts =
    List<ProviderBase<Object?>>.unmodifiable(<ProviderBase<Object?>>[
  activeStudyLibraryIdProvider,
  globalStoragePortProvider,
  studyLibraryLifecyclePortProvider,
  mediaLibraryPortProvider,
  containerAndGroupPortProvider,
  learningRecordPortProvider,
  assetLedgerPortProvider,
  smartDeletePortProvider,
  personalFamiliarityStorePortProvider,
  cueGlossCachePortProvider,
  languageResourcePackPortProvider,
  languagePackRegistryProvider,
  dictionaryPortProvider,
  basicLexiconGlossPortProvider,
  lemmaDifficultyPortProvider,
  contextSenseResolverPortProvider,
  contextGlossPortProvider,
  cueGlossBatchExecutorProvider,
  reviewSchedulerPortProvider,
  clipTimelineStrategyProvider,
  playbackTransportPortProvider,
  frameThumbnailPortProvider,
  audioExtractionPortProvider,
  deviceMediaControlPortProvider,
  backgroundTaskCenterProvider,
]);

/// Reads every required composition-root port placeholder immediately at startup.
///
/// Any missing override throws [UnboundPortError] instead of falling back
/// silently to a fake or uninitialized default (ADR-0007).
void verifyCompositionRootPorts(ProviderContainer container) {
  for (final port in requiredCompositionRootPorts) {
    container.read(port);
  }
}

/// Verifies every port overridden for the split-DB production composition root
/// (global + per-library bindings that replace legacy `EchoDatabase` sites).
///
/// Missing any override throws `UnboundPortError` or [StateError] instead of
/// silently falling back to `EchoDatabase.inMemory()` or null no-op defaults.
void verifySplitDbCompositionRootPorts(ProviderContainer container) {
  final splitDbPorts = <ProviderBase<Object?>>[
    appSettingStoreProvider,
    serviceProviderStoreProvider,
    providerQuotaPortProvider,
    settingsProviderCatalogPortProvider,
    remoteConnectionStoreProvider,
    contentProviderRegistryProvider,
    echoCasAssetStoreProvider,
    libraryCasAssetStoreProvider,
    importCasAssetStoreProvider,
    casAssetStoreProvider,
    flashcardsCasAssetStoreProvider,
    dictationCasAssetStoreProvider,
    echoSubtitleRepositoryProvider,
    mediaMetadataWritePortProvider,
    subtitlePayloadStoreProvider,
    libraryRepositoryProvider,
    smartDeleteServiceProvider,
    demoSeederProvider,
    libraryMetadataBackfillerProvider,
    importRepositoryProvider,
    podcastLibraryStoreProvider,
    languageProfileServiceProvider,
    flashcardRepositoryProvider,
    settingsPortProvider,
    settingsStorageMaintenancePortProvider,
    settingsActiveLanguageProvider,
    flashcardActiveLanguageProvider,
  ];
  for (final port in splitDbPorts) {
    container.read(port);
  }
  if (container.read(seriesCoverLedgerReplacerProvider) == null) {
    throw StateError(
      'seriesCoverLedgerReplacerProvider must be wired in split-DB composition root',
    );
  }
  if (container.read(libraryMetadataBackfillerProvider) == null) {
    throw StateError(
      'libraryMetadataBackfillerProvider must be wired in split-DB composition root',
    );
  }
}

/// First-frame preferences hydrated strictly from `global.sqlite` and the
/// active `study_<lang>.sqlite` before `runApp`.
final class CompositionRootStartupPrefs {
  const CompositionRootStartupPrefs({
    required this.themeMode,
    required this.styleId,
    required this.locale,
    required this.nativeLanguageCode,
    required this.dictationSfx,
    required this.levelLabel,
    required this.cefrLevel,
    required this.vocabPrefs,
    required this.coverScraperSettings,
    required this.studyPlayback,
    required this.onboardingCompleted,
  });

  final ThemeMode themeMode;
  final String styleId;
  final Locale locale;
  final String nativeLanguageCode;
  final DictationSfxSettings dictationSfx;
  final String levelLabel;
  final CefrLevel cefrLevel;
  final VocabRecognitionPrefs vocabPrefs;
  final CoverScraperSettings coverScraperSettings;
  final StudyPlaybackSettings studyPlayback;
  final bool onboardingCompleted;
}

/// Structured profile + vocabulary preference snapshot read from a study library.
typedef LibraryProfileAndVocabPrefs = ({
  String levelLabel,
  CefrLevel cefrLevel,
  VocabRecognitionPrefs vocabPrefs,
  int? profileUpdatedAt,
});

/// Shared strict reader for a library's authoritative language profile and
/// per-library `vocab.prefs.<lang>` setting.
///
/// Defaults apply ONLY when rows/keys are absent (`Ok(null)`). Storage errors
/// return [EchoErrorCode.storageError]; malformed JSON returns
/// [EchoErrorCode.storageError] preserving the underlying [FormatException] in
/// [EchoError.cause].
Future<Result<LibraryProfileAndVocabPrefs, EchoError>>
    readLibraryProfileAndVocabPrefs({
  required StudyLibraryLifecyclePort lifecycle,
  required StudyLibraryId libraryId,
}) async {
  final profileRes = await lifecycle.getLanguageProfile(libraryId);
  if (profileRes.isErr) {
    return Err<LibraryProfileAndVocabPrefs, EchoError>(
      profileRes.errorOrNull!,
    );
  }
  final profile = profileRes.valueOrNull;
  final levelLabel = profile?.levelLabel.trim().isNotEmpty == true
      ? profile!.levelLabel.trim()
      : initialLevelLabelForLibrary(libraryId);
  final cefrLevel = cefrLevelFromLabel(levelLabel);

  final vocabKey = 'vocab.prefs.${libraryId.value}';
  final vocabRes = await lifecycle.getLibrarySetting(libraryId, vocabKey);
  if (vocabRes.isErr) {
    return Err<LibraryProfileAndVocabPrefs, EchoError>(
      vocabRes.errorOrNull!,
    );
  }
  final rawVocab = vocabRes.valueOrNull;
  final VocabRecognitionPrefs vocabPrefs;
  if (rawVocab == null || rawVocab.trim().isEmpty) {
    vocabPrefs = const VocabRecognitionPrefs.defaults();
  } else {
    try {
      vocabPrefs = VocabRecognitionPrefs.fromJson(
        _decodeJsonMap(vocabKey, rawVocab),
      );
    } catch (e) {
      return Err<LibraryProfileAndVocabPrefs, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to decode library setting "$vocabKey"',
          cause: e,
        ),
      );
    }
  }

  return Ok<LibraryProfileAndVocabPrefs, EchoError>((
    levelLabel: levelLabel,
    cefrLevel: cefrLevel,
    vocabPrefs: vocabPrefs,
    profileUpdatedAt: profile?.updatedAt,
  ));
}

/// Reads startup preferences from `global.sqlite` and [activeLibraryId].
///
/// Documented defaults apply ONLY when a key is absent (`Ok(null)`). Storage
/// errors throw [StateError] and corrupt JSON throws [FormatException] so
/// misconfigured or corrupted state is never masked by silent fallback.
Future<CompositionRootStartupPrefs> hydrateCompositionRootStartupPrefs({
  required GlobalStoragePort globalStorage,
  required StudyLibraryLifecyclePort lifecycle,
  required StudyLibraryId activeLibraryId,
}) async {
  Future<String?> readGlobal(String key) async {
    final res = await globalStorage.getSetting(key);
    return res.fold(
      onOk: (value) => value,
      onErr: (err) => throw StateError(
        'Failed to read global setting "$key": ${err.message}',
      ),
    );
  }

  final rawTheme = await readGlobal(SettingsRepository.themeModeKey);
  final themeName = _decodeJsonString(SettingsRepository.themeModeKey, rawTheme);
  final themeMode = switch (themeName) {
    null || 'system' => ThemeMode.system,
    'dark' => ThemeMode.dark,
    'light' => ThemeMode.light,
    _ => throw FormatException(
        'Unsupported theme mode "$themeName" in "${SettingsRepository.themeModeKey}".',
      ),
  };

  final rawStyle = await readGlobal(SettingsRepository.styleIdKey);
  final savedStyle = _decodeJsonString(SettingsRepository.styleIdKey, rawStyle);
  final styleId = (savedStyle != null && savedStyle.isNotEmpty)
      ? savedStyle
      : EchoStyleRegistry.defaultStyleId;

  final rawLocale = await readGlobal(SettingsRepository.localeKey);
  final localeCode = _decodeJsonString(SettingsRepository.localeKey, rawLocale);
  final locale = switch (localeCode) {
    null || 'zh' => const Locale('zh'),
    'en' => const Locale('en'),
    _ => throw FormatException(
        'Unsupported locale "$localeCode" in "${SettingsRepository.localeKey}".',
      ),
  };

  final rawNativeLang = await readGlobal(SettingsRepository.nativeLanguageKey);
  final savedNativeLang =
      _decodeJsonString(SettingsRepository.nativeLanguageKey, rawNativeLang);
  final nativeLanguageCode =
      (savedNativeLang != null && savedNativeLang.isNotEmpty)
          ? savedNativeLang
          : (localeCode == 'en' ? 'en' : 'zh-Hans');

  final rawSfx = await readGlobal(DictationSfxSettings.storageKey);
  final dictationSfx = rawSfx == null || rawSfx.trim().isEmpty
      ? const DictationSfxSettings()
      : DictationSfxSettings.fromJson(
          _decodeJsonMap(DictationSfxSettings.storageKey, rawSfx),
        );

  final rawOnboarding =
      await readGlobal(SettingsRepository.onboardingCompletedKey);
  final onboardingCompleted = _decodeJsonBool(
        SettingsRepository.onboardingCompletedKey,
        rawOnboarding,
      ) ??
      false;

  final rawCoverEnabled =
      await readGlobal(SettingsRepository.coverScraperEnabledKey);
  final rawCoverAuto = await readGlobal(SettingsRepository.coverAutoScrapeKey);
  final coverScraperSettings = CoverScraperSettings(
    enabled: _decodeJsonBool(
          SettingsRepository.coverScraperEnabledKey,
          rawCoverEnabled,
        ) ??
        true,
    autoScrapeOnImport: _decodeJsonBool(
          SettingsRepository.coverAutoScrapeKey,
          rawCoverAuto,
        ) ??
        true,
  );

  final rawAutoPause = await readGlobal(SettingsRepository.studyAutoPauseKey);
  final rawBackground = await readGlobal(SettingsRepository.studyBackgroundKey);
  final studyPlayback = StudyPlaybackSettings(
    autoPauseOnWordTap: _decodeJsonBool(
          SettingsRepository.studyAutoPauseKey,
          rawAutoPause,
        ) ??
        true,
    backgroundPlayback: _decodeJsonBool(
          SettingsRepository.studyBackgroundKey,
          rawBackground,
        ) ??
        true,
  );

  final profileAndVocabRes = await readLibraryProfileAndVocabPrefs(
    lifecycle: lifecycle,
    libraryId: activeLibraryId,
  );
  final profileAndVocab = profileAndVocabRes.fold(
    onOk: (value) => value,
    onErr: (err) {
      final cause = err.cause;
      if (cause is FormatException) throw cause;
      throw StateError(
        'Failed to load language profile or prefs for ${activeLibraryId.value}: ${err.message}',
      );
    },
  );

  return CompositionRootStartupPrefs(
    themeMode: themeMode,
    styleId: styleId,
    locale: locale,
    nativeLanguageCode: nativeLanguageCode,
    dictationSfx: dictationSfx,
    levelLabel: profileAndVocab.levelLabel,
    cefrLevel: profileAndVocab.cefrLevel,
    vocabPrefs: profileAndVocab.vocabPrefs,
    coverScraperSettings: coverScraperSettings,
    studyPlayback: studyPlayback,
    onboardingCompleted: onboardingCompleted,
  );
}

String? _decodeJsonString(String key, String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final decoded = jsonDecode(raw);
  if (decoded == null) return null;
  if (decoded is String) return decoded;
  throw FormatException('Expected JSON string for setting "$key".');
}

bool? _decodeJsonBool(String key, String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final decoded = jsonDecode(raw);
  if (decoded == null) return null;
  if (decoded is bool) return decoded;
  throw FormatException('Expected JSON boolean for setting "$key".');
}

Map<String, dynamic> _decodeJsonMap(String key, String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is Map<String, dynamic>) return decoded;
  if (decoded is Map) return decoded.cast<String, dynamic>();
  throw FormatException('Expected JSON object for setting "$key".');
}

/// Ordered phases executed asynchronously after the first frame.
enum MaintenancePhase {
  demoCleanup('demo_cleanup'),
  levelMirrorBackfill('level_mirror_backfill'),
  orphanAssetSweep('orphan_asset_sweep');

  const MaintenancePhase(this.code);

  final String code;
}

/// Summary produced by post-first-frame asynchronous maintenance tasks.
final class PostFrameMaintenanceReport {
  const PostFrameMaintenanceReport({
    required this.deletedLegacyDemo,
    required this.preservedLegacyDemoWithRecords,
    required this.backfilledMirrorLanguages,
    required this.orphanSweepReport,
    required this.cancelled,
    required this.errors,
  });

  final bool deletedLegacyDemo;
  final bool preservedLegacyDemoWithRecords;
  final List<String> backfilledMirrorLanguages;
  final OrphanAssetSweepReport? orphanSweepReport;
  final bool cancelled;
  final List<EchoError> errors;

  bool get isClean => errors.isEmpty && !cancelled;
}

/// Candidate base study languages inspected during mirror backfill.
///
/// Only the active library and languages whose `study_<lang>.sqlite` file
/// already exists on disk are opened; unused languages are never pre-created.
final List<StudyLibraryId> kBaseStudyLibraryIds =
    List<StudyLibraryId>.unmodifiable(<StudyLibraryId>[
  StudyLibraryId.en,
  StudyLibraryId.es,
  StudyLibraryId.ja,
  StudyLibraryId.zh,
  StudyLibraryId.ko,
]);

/// Holds the latest post-first-frame maintenance state for observability.
final postFrameMaintenanceStateProvider =
    StateProvider<AsyncValue<PostFrameMaintenanceReport?>>(
  (ref) => const AsyncValue<PostFrameMaintenanceReport?>.data(null),
);

/// Executes deferred cold-start maintenance tasks strictly after first frame:
/// 1. Legacy `demo-sprite-fright` cleanup only when zero clips AND zero
///    flashcards reference it (#120 ruling 12, ui-rulings #10).
/// 2. Level mirror backfill for the active library and any already-existing
///    `study_<lang>.sqlite` files (never pre-creating unused language DBs).
/// 3. Orphan physical asset sweep scoped to [activeLibraryId].
Future<PostFrameMaintenanceReport> executePostFrameMaintenance({
  required Directory storageRoot,
  required StudyLibraryId activeLibraryId,
  required GlobalStoragePort globalStorage,
  required StudyLibraryLifecyclePort lifecycle,
  required MediaLibraryPort mediaLibrary,
  required LearningRecordPort learningRecords,
  required AssetLedgerPort assetLedger,
  required SmartDeletePort smartDelete,
  EchoLogger? logger,
  Duration orphanMinAge = const Duration(minutes: 5),
  CancelToken? cancelToken,
  List<StudyLibraryId>? candidateMirrorLibraries,
  void Function(MaintenancePhase phase)? onPhaseStarted,
  void Function(TaskProgress progress)? onProgress,
}) async {
  var deletedLegacyDemo = false;
  var preservedLegacyDemoWithRecords = false;
  final backfilledMirrorLanguages = <String>[];
  OrphanAssetSweepReport? orphanSweepReport;
  var cancelled = false;
  final errors = <EchoError>[];

  const totalSteps = 3;
  void emitProgress(int completed, String message, {bool isDone = false}) {
    onProgress?.call(
      TaskProgress(
        completed: completed,
        total: totalSteps,
        message: message,
        isDone: isDone,
      ),
    );
  }

  void recordError(String context, EchoError error) {
    errors.add(error);
    unawaited(logger?.error('$context: ${error.message}', error.cause));
  }

  // Phase 1: Legacy demo cleanup (zero new seeding, never delete user history).
  if (cancelToken?.isCancelled ?? false) {
    cancelled = true;
  } else {
    onPhaseStarted?.call(MaintenancePhase.demoCleanup);
    emitProgress(0, MaintenancePhase.demoCleanup.code);
    const demoId = DemoSeeder.demoMediaId;
    final demoRes = await mediaLibrary.getMediaItem(activeLibraryId, demoId);
    if (demoRes.isErr) {
      recordError('Legacy demo lookup failed', demoRes.errorOrNull!);
    } else if (demoRes.valueOrNull != null) {
      final clipsRes = await learningRecords.listClips(
        activeLibraryId,
        mediaId: demoId,
      );
      final cardsRes = await learningRecords.listFlashcards(
        activeLibraryId,
        mediaId: demoId,
      );
      if (clipsRes.isErr) {
        recordError('Legacy demo clip check failed', clipsRes.errorOrNull!);
      } else if (cardsRes.isErr) {
        recordError(
          'Legacy demo flashcard check failed',
          cardsRes.errorOrNull!,
        );
      } else {
        final hasClips = clipsRes.valueOrNull!.isNotEmpty;
        final hasCards = cardsRes.valueOrNull!.isNotEmpty;
        if (hasClips || hasCards) {
          preservedLegacyDemoWithRecords = true;
        } else {
          final deleteRes = await smartDelete.deleteMedia(
            activeLibraryId,
            demoId,
            SmartDeleteMode.deleteWithRecords,
          );
          if (deleteRes.isErr) {
            recordError(
              'Unused legacy demo cleanup failed',
              deleteRes.errorOrNull!,
            );
          } else {
            deletedLegacyDemo = true;
            final markRes = await lifecycle.setLibrarySetting(
              activeLibraryId,
              DemoSeeder.demoSeededSettingKey,
              'true',
            );
            if (markRes.isErr) {
              recordError(
                'Failed to persist demo cleanup marker',
                markRes.errorOrNull!,
              );
            }
          }
        }
      }
    }
  }

  // Phase 2: Level mirror backfill (active + existing study_*.sqlite only).
  if (!cancelled && (cancelToken?.isCancelled ?? false)) {
    cancelled = true;
  }
  if (!cancelled) {
    onPhaseStarted?.call(MaintenancePhase.levelMirrorBackfill);
    emitProgress(1, MaintenancePhase.levelMirrorBackfill.code);
    final mirrorsRes = await globalStorage.listLevelMirrors();
    if (mirrorsRes.isErr) {
      recordError('Failed to list level mirrors', mirrorsRes.errorOrNull!);
    } else {
      final mirrorsByLang = <String, LanguageLevelMirrorRecord>{
        for (final m in mirrorsRes.valueOrNull!) m.languageCode: m,
      };
      final paths = StoragePaths(storageRoot);
      final candidates = candidateMirrorLibraries ?? kBaseStudyLibraryIds;
      for (final langId in candidates) {
        if (cancelToken?.isCancelled ?? false) {
          cancelled = true;
          break;
        }
        final isActive = langId == activeLibraryId;
        final existsOnDisk = isActive || await paths.studyDbFile(langId).exists();
        if (!existsOnDisk) continue;

        final profileRes = await lifecycle.getLanguageProfile(langId);
        if (profileRes.isErr) {
          recordError(
            'Failed to read authoritative profile for ${langId.value}',
            profileRes.errorOrNull!,
          );
          continue;
        }
        final profile = profileRes.valueOrNull;
        final existing = mirrorsByLang[langId.value];

        LanguageLevelMirrorRecord? desired;
        if (profile != null) {
          final needsSync = existing == null ||
              existing.levelLabel != profile.levelLabel ||
              existing.updatedAt < profile.updatedAt;
          if (needsSync) {
            desired = LanguageLevelMirrorRecord(
              languageCode: langId.value,
              levelLabel: profile.levelLabel,
              updatedAt: profile.updatedAt,
            );
          }
        } else if (isActive && existing == null) {
          desired = LanguageLevelMirrorRecord(
            languageCode: langId.value,
            levelLabel: initialLevelLabelForLibrary(langId),
            updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
          );
        }

        if (desired != null) {
          final upsertRes = await globalStorage.upsertLevelMirror(desired);
          if (upsertRes.isErr) {
            recordError(
              'Failed to backfill level mirror for ${langId.value}',
              upsertRes.errorOrNull!,
            );
          } else {
            backfilledMirrorLanguages.add(langId.value);
          }
        }
      }
    }
  }

  // Phase 3: Orphan physical asset sweep scoped to activeLibraryId.
  if (!cancelled && (cancelToken?.isCancelled ?? false)) {
    cancelled = true;
  }
  if (!cancelled) {
    onPhaseStarted?.call(MaintenancePhase.orphanAssetSweep);
    emitProgress(2, MaintenancePhase.orphanAssetSweep.code);
    final sweepRes = await assetLedger.sweepOrphanAssetFiles(
      activeLibraryId,
      minAge: orphanMinAge,
      cancelToken: cancelToken,
    );
    if (sweepRes.isErr) {
      final err = sweepRes.errorOrNull!;
      if (err.code == EchoErrorCode.cancelled) {
        cancelled = true;
      } else {
        recordError(
          'Orphan asset sweep failed for ${activeLibraryId.value}',
          err,
        );
      }
    } else {
      orphanSweepReport = sweepRes.valueOrNull;
    }
  }

  emitProgress(
    cancelled ? 0 : totalSteps,
    cancelled ? 'cancelled' : 'completed',
    isDone: true,
  );

  return PostFrameMaintenanceReport(
    deletedLegacyDemo: deletedLegacyDemo,
    preservedLegacyDemoWithRecords: preservedLegacyDemoWithRecords,
    backfilledMirrorLanguages:
        List<String>.unmodifiable(backfilledMirrorLanguages),
    orphanSweepReport: orphanSweepReport,
    cancelled: cancelled,
    errors: List<EchoError>.unmodifiable(errors),
  );
}

Future<Result<MediaMetadata, EchoError>> _probeMediaSource({
  required MediaSourceScheme scheme,
  required String sourceUri,
  required String title,
  required String mediaType,
  required MediaMetadataProbe probe,
  required SecurityBookmarkService bookmarkService,
  required bool captureFrame,
  String? sourceConnId,
  RemoteConnectionStore? remoteConnectionStore,
  VfsAdapterFactory? vfsAdapterFactory,
  LocalVfsStreamProxy? streamProxy,
  CancelToken? cancelToken,
}) async {
  final platformBookmarks = bookmarkService is PlatformSecurityBookmarkService
      ? bookmarkService
      : null;

  // On iOS, probe `phasset://` directly via PhotoKit (`PHAsset.duration` +
  // downscaled `PHImageManager.requestImage`) without resolving/exporting an
  // `AVComposition`, downloading iCloud videos, or spawning headless `libmpv`
  // (#334).
  if (scheme == MediaSourceScheme.local &&
      MediaSourceHandle.isPhotoAssetReference(sourceUri) &&
      platformBookmarks != null &&
      platformBookmarks.supportsNativePhotoMetadataProbe) {
    final nativeOutcome = await platformBookmarks.probeNativeMediaMetadata(
      sourceUri,
      captureFrame: captureFrame,
      cancelToken: cancelToken,
    );
    if (nativeOutcome.supported) {
      if (nativeOutcome.error != null) {
        return Err<MediaMetadata, EchoError>(nativeOutcome.error!);
      }
      if (nativeOutcome.metadata != null) {
        return Ok<MediaMetadata, EchoError>(nativeOutcome.metadata!);
      }
    }
  }

  final resolvedRes = await resolvePlayableMediaSource(
    scheme: scheme,
    sourceUri: sourceUri,
    title: title,
    sourceConnId: sourceConnId,
    bookmarkService: bookmarkService,
    remoteConnectionStore: remoteConnectionStore,
    vfsAdapterFactory: vfsAdapterFactory,
    streamProxy: streamProxy,
    verifyProxyHealth: scheme == MediaSourceScheme.smb,
    cancelToken: cancelToken,
  );
  if (resolvedRes.isErr) {
    return Err<MediaMetadata, EchoError>(resolvedRes.errorOrNull!);
  }
  final resolved = resolvedRes.valueOrNull!;
  try {
    // On iOS, prefer hardware-accelerated AVFoundation (`AVURLAsset` +
    // downscaled `AVAssetImageGenerator`) for Apple-native local containers
    // (`.mp4`/`.mov`/`.m4v`) before falling back to headless `libmpv` (`.mkv`).
    if (scheme == MediaSourceScheme.local &&
        platformBookmarks != null &&
        platformBookmarks.supportsNativePhotoMetadataProbe) {
      final nativeOutcome = await platformBookmarks.probeNativeMediaMetadata(
        resolved.uri,
        captureFrame: captureFrame,
        cancelToken: cancelToken,
      );
      if (nativeOutcome.supported) {
        if (nativeOutcome.error != null) {
          return Err<MediaMetadata, EchoError>(nativeOutcome.error!);
        }
        if (nativeOutcome.metadata != null) {
          return Ok<MediaMetadata, EchoError>(nativeOutcome.metadata!);
        }
      }
    }
    if (probe is FrameThumbnailMetadataProbe) {
      return await probe.probe(
        resolved.uri,
        mediaType: mediaType,
        httpHeaders: resolved.httpHeaders,
        captureFrame: captureFrame,
        cancelToken: cancelToken,
      );
    }
    return await probe.probe(
      resolved.uri,
      mediaType: mediaType,
      cancelToken: cancelToken,
    );
  } finally {
    await resolved.release();
  }
}

bool _isProbeSupportedScheme(
  MediaSourceScheme scheme, {
  required bool hasRemoteResolver,
}) {
  return switch (scheme) {
    MediaSourceScheme.local => true,
    MediaSourceScheme.smb => hasRemoteResolver,
    MediaSourceScheme.webdav => hasRemoteResolver,
    MediaSourceScheme.stream || MediaSourceScheme.rss => true,
    MediaSourceScheme.asset => false,
  };
}

Future<bool> _attachAndSetContainerCover({
  required StudyLibraryId libraryId,
  required String containerId,
  required String blobSha256,
  required AssetLedgerPort assetLedger,
  required ContainerAndGroupPort containerAndGroup,
}) async {
  final refRes = AssetBlobRef.create(
    libraryId: libraryId,
    blobSha256: blobSha256,
    ownerKind: AssetOwnerKind.container,
    ownerId: containerId,
  );
  if (refRes.isErr) return false;
  final attachRes = await assetLedger.attachAssetRef(
    libraryId,
    refRes.valueOrNull!,
  );
  if (attachRes.isErr) return false;
  final coverRes = await containerAndGroup.updateContainerCover(
    libraryId,
    containerId,
    blobSha256,
  );
  return coverRes.isOk;
}

/// Persists only the backfilled cover/duration fields onto [mediaId] without
/// clobbering concurrent updates (such as playback `lastPositionMs`, skip
/// intro/outro, or selected audio track) made while a slow media probe was in
/// flight.
Future<Result<void, EchoError>> _persistBackfilledMediaMetadata({
  required StudyLibraryId libraryId,
  required MediaLibraryPort mediaLibrary,
  required String mediaId,
  int? durationToWrite,
  String? coverToWrite,
}) async {
  if (durationToWrite == null && coverToWrite == null) {
    return const Ok<void, EchoError>(null);
  }
  if (durationToWrite == null && coverToWrite != null) {
    return mediaLibrary.updateMediaCover(libraryId, mediaId, coverToWrite);
  }
  final latestRes = await mediaLibrary.getMediaItem(libraryId, mediaId);
  if (latestRes.isErr) {
    return Err<void, EchoError>(latestRes.errorOrNull!);
  }
  final latest = latestRes.valueOrNull;
  if (latest == null) {
    return const Err<void, EchoError>(
      EchoError(code: EchoErrorCode.notFound, message: '媒体不存在或已移除'),
    );
  }
  return mediaLibrary.updateMediaItem(
    libraryId,
    latest.copyWith(
      durationMs: latest.durationMs > 0 ? latest.durationMs : durationToWrite,
      coverBlobHash: coverToWrite ?? latest.coverBlobHash,
      updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
    ),
  );
}

/// Backfills missing duration and cover metadata directly through split-DB
/// ports and `asset_blob_refs` without touching legacy `EchoDatabase` or
/// ownerless `CasAssetStore`.
Future<bool> backfillSplitDbLibraryEntryMetadata({
  required StudyLibraryId libraryId,
  required MediaLibraryPort mediaLibrary,
  required ContainerAndGroupPort containerAndGroup,
  required AssetLedgerPort assetLedger,
  required ServiceProviderStorePort serviceProviderStore,
  required MediaMetadataProbe probe,
  required LibraryEntry entry,
  required SecurityBookmarkService bookmarkService,
  required CoverScraperService scraper,
  required CoverScraperSettings scraperSettings,
  required ServiceProviderRegistry contentRegistry,
  RemoteConnectionStore? remoteConnectionStore,
  VfsAdapterFactory? vfsAdapterFactory,
  LocalVfsStreamProxy? streamProxy,
  EchoLogger? logger,
  CancelToken? cancelToken,
  void Function()? onPartialUpdate,
  void Function(EchoError error)? onProbeError,
}) async {
  if (cancelToken?.isCancelled ?? false) return false;
  final hasRemoteResolver = remoteConnectionStore != null &&
      vfsAdapterFactory != null &&
      streamProxy != null;
  if (entry.isContainer && entry.mediaType == 'series') {
    final detailRes =
        await containerAndGroup.loadSeriesDetail(libraryId, entry.id);
    final detail = detailRes.valueOrNull;
    if (detail == null || detail.episodes.isEmpty) return false;

    final container = detail.container;
    var changed = false;
    final existingCoverHash = container.coverBlobHash;
    var hasContainerCover = existingCoverHash != null &&
        existingCoverHash.isNotEmpty &&
        (await assetLedger.readAssetBytes(libraryId, existingCoverHash))
                .valueOrNull !=
            null;

    // Preserve/promote an existing valid episode cover before scraping or probing.
    final validEpisodeCoverById = <String, String>{};
    for (final ep in detail.episodes) {
      if (cancelToken?.isCancelled ?? false) return changed;
      final epHash = ep.item.coverBlobHash;
      if (epHash == null || epHash.isEmpty) continue;
      final bytesRes = await assetLedger.readAssetBytes(libraryId, epHash);
      if (bytesRes.valueOrNull != null) {
        validEpisodeCoverById[ep.item.id] = epHash;
        if (!hasContainerCover) {
          final promoted = await _attachAndSetContainerCover(
            libraryId: libraryId,
            containerId: container.id,
            blobSha256: epHash,
            assetLedger: assetLedger,
            containerAndGroup: containerAndGroup,
          );
          if (promoted) {
            hasContainerCover = true;
            changed = true;
            onPartialUpdate?.call();
          }
        }
      }
    }

    if (!hasContainerCover &&
        scraperSettings.enabled &&
        scraperSettings.autoScrapeOnImport) {
      final seedRes = await serviceProviderStore.ensureSeededAndMigrated();
      if (seedRes.isOk) {
        final listRes = await serviceProviderStore
            .listByDomain(ServiceDomains.coverScraper);
        final coverInstances =
            listRes.valueOrNull ?? const <ServiceProviderInstance>[];
        final searchRes = await scraper.searchCandidates(
          seriesTitle: container.title,
          sampleEpisodeTitle: detail.episodes.first.item.title,
          registry: contentRegistry,
          instances: coverInstances,
          cancelToken: cancelToken,
        );
        if (searchRes.isErr) {
          unawaited(
            logger?.error(
              'Series cover scrape failed for container=${container.id}: '
              '${searchRes.errorOrNull!.message}',
              searchRes.errorOrNull!.cause,
            ),
          );
        }
        final candidates =
            searchRes.valueOrNull ?? const <ScrapedCoverCandidate>[];
        for (final candidate in candidates.take(3)) {
          if (cancelToken?.isCancelled ?? false) return changed;
          final imgRes = await scraper.downloadImage(
            candidate.imageUrl,
            cancelToken: cancelToken,
          );
          if (imgRes.isErr) {
            unawaited(
              logger?.error(
                'Series cover download failed for container=${container.id} '
                '(${candidate.sourceLabel}): ${imgRes.errorOrNull!.message}',
                imgRes.errorOrNull!.cause,
              ),
            );
            continue;
          }
          final bytes = imgRes.valueOrNull;
          if (bytes != null && bytes.isNotEmpty) {
            final fmt = sniffCoverImageFormat(bytes);
            final ledgerRes = await replaceContainerCoverWithLedger(
              libraryId: libraryId,
              containerId: container.id,
              bytes: bytes,
              mimeType: fmt.mimeType,
              extension: fmt.extension,
              assetLedger: assetLedger,
              containers: containerAndGroup,
            );
            if (ledgerRes.isOk && ledgerRes.valueOrNull != null) {
              hasContainerCover = true;
              changed = true;
              onPartialUpdate?.call();
              break;
            }
          }
        }
      }
    }

    var failedCoverProbes = 0;
    var attemptedProbes = 0;
    var failedProbes = 0;
    EchoError? lastProbeError;
    for (final ep in detail.episodes) {
      if (cancelToken?.isCancelled ?? false) return changed;
      final item = ep.item;
      if (item.sourceUri.isEmpty ||
          !_isProbeSupportedScheme(
            item.sourceScheme,
            hasRemoteResolver: hasRemoteResolver,
          )) {
        continue;
      }
      final epHasValidCover = validEpisodeCoverById.containsKey(item.id);
      final needsDuration = item.durationMs <= 0;
      final needsCover = !hasContainerCover &&
          !epHasValidCover &&
          item.mediaType == 'video' &&
          failedCoverProbes < 2;
      if (!needsDuration && !needsCover) continue;

      attemptedProbes++;
      final result = await _probeMediaSource(
        scheme: item.sourceScheme,
        sourceUri: item.sourceUri,
        title: item.title,
        mediaType: item.mediaType,
        sourceConnId: item.sourceConnId,
        probe: probe,
        bookmarkService: bookmarkService,
        captureFrame: needsCover,
        remoteConnectionStore: remoteConnectionStore,
        vfsAdapterFactory: vfsAdapterFactory,
        streamProxy: streamProxy,
        cancelToken: cancelToken,
      );
      if (result.isErr) {
        failedProbes++;
        lastProbeError = result.errorOrNull;
        if (needsCover) failedCoverProbes++;
        unawaited(
          logger?.error(
            'Series episode metadata probe failed for media=${item.id}: '
            '${result.errorOrNull!.message}',
            result.errorOrNull!.cause,
          ),
        );
        continue;
      }
      final metadata = result.valueOrNull!;

      int? epDurationToWrite;
      String? epCoverToWrite;
      var epChanged = false;
      if (needsDuration && metadata.durationMs > 0) {
        epDurationToWrite = metadata.durationMs;
        epChanged = true;
      }
      final frame = metadata.firstFrameJpeg;
      if (needsCover && frame != null && frame.isNotEmpty) {
        final stored = await assetLedger.putAssetBytes(
          libraryId,
          bytes: frame,
          mimeType: 'image/jpeg',
          extension: 'jpg',
          ownerKind: AssetOwnerKind.media,
          ownerId: item.id,
        );
        final blob = stored.valueOrNull;
        if (blob != null) {
          epCoverToWrite = blob.sha256;
          epChanged = true;
          final attached = await _attachAndSetContainerCover(
            libraryId: libraryId,
            containerId: container.id,
            blobSha256: blob.sha256,
            assetLedger: assetLedger,
            containerAndGroup: containerAndGroup,
          );
          if (attached) {
            hasContainerCover = true;
          }
        }
      } else if (needsCover) {
        failedCoverProbes++;
        unawaited(
          logger?.error(
            'Series episode cover extraction produced no frame for media=${item.id}: '
            '${metadata.thumbnailFailureReason ?? 'empty_frame'}',
          ),
        );
      }
      if (epChanged) {
        final updateRes = await _persistBackfilledMediaMetadata(
          libraryId: libraryId,
          mediaLibrary: mediaLibrary,
          mediaId: item.id,
          durationToWrite: epDurationToWrite,
          coverToWrite: epCoverToWrite,
        );
        if (updateRes.isOk) {
          changed = true;
          onPartialUpdate?.call();
        }
      }
    }
    if (!changed &&
        attemptedProbes > 0 &&
        failedProbes == attemptedProbes &&
        lastProbeError != null &&
        !(cancelToken?.isCancelled ?? false)) {
      onProbeError?.call(lastProbeError);
    }
    return changed;
  }

  final uri = entry.sourceUri;
  if (uri == null || uri.isEmpty) return false;
  final existingRes = await mediaLibrary.getMediaItem(libraryId, entry.id);
  final existing = existingRes.valueOrNull;
  if (existing == null ||
      !_isProbeSupportedScheme(
        existing.sourceScheme,
        hasRemoteResolver: hasRemoteResolver,
      )) {
    return false;
  }

  final existingCoverHash = existing.coverBlobHash;
  final hasCoverBytes = existingCoverHash != null &&
      existingCoverHash.isNotEmpty &&
      (await assetLedger.readAssetBytes(libraryId, existingCoverHash))
              .valueOrNull !=
          null;
  final needsDuration = existing.durationMs <= 0;
  final needsCover = existing.mediaType == 'video' && !hasCoverBytes;
  if (!needsDuration && !needsCover) return false;

  final result = await _probeMediaSource(
    scheme: existing.sourceScheme,
    sourceUri: uri,
    title: existing.title,
    mediaType: existing.mediaType,
    sourceConnId: existing.sourceConnId,
    probe: probe,
    bookmarkService: bookmarkService,
    captureFrame: needsCover,
    remoteConnectionStore: remoteConnectionStore,
    vfsAdapterFactory: vfsAdapterFactory,
    streamProxy: streamProxy,
    cancelToken: cancelToken,
  );
  if (result.isErr) {
    unawaited(
      logger?.error(
        'Media metadata probe failed for media=${existing.id}: '
        '${result.errorOrNull!.message}',
        result.errorOrNull!.cause,
      ),
    );
    if (!(cancelToken?.isCancelled ?? false)) {
      onProbeError?.call(result.errorOrNull!);
    }
    return false;
  }
  final metadata = result.valueOrNull!;

  int? durationToWrite;
  String? coverToWrite;
  var changed = false;
  if (needsDuration && metadata.durationMs > 0) {
    durationToWrite = metadata.durationMs;
    changed = true;
  }
  final frame = metadata.firstFrameJpeg;
  if (needsCover && frame != null && frame.isNotEmpty) {
    final stored = await assetLedger.putAssetBytes(
      libraryId,
      bytes: frame,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      ownerKind: AssetOwnerKind.media,
      ownerId: existing.id,
    );
    final blob = stored.valueOrNull;
    if (blob != null) {
      coverToWrite = blob.sha256;
      changed = true;
    }
  } else if (needsCover) {
    unawaited(
      logger?.error(
        'Video cover extraction produced no frame for media=${existing.id}: '
        '${metadata.thumbnailFailureReason ?? 'empty_frame'}',
      ),
    );
  }
  if (!changed) return false;
  final updateRes = await _persistBackfilledMediaMetadata(
    libraryId: libraryId,
    mediaLibrary: mediaLibrary,
    mediaId: existing.id,
    durationToWrite: durationToWrite,
    coverToWrite: coverToWrite,
  );
  return updateRes.isOk;
}

/// Thin composition-root decorator on [RemoteConnectionStore] that evicts
/// pooled SMB sessions whenever an SMB connection is deleted or updated
/// (endpoint/credential change) without interrupting in-flight reads.
final class SmbSessionEvictingConnectionStore
    implements RemoteConnectionStore {
  const SmbSessionEvictingConnectionStore({
    required RemoteConnectionStore inner,
    required Future<void> Function(String host, int port) onEvictSmbEndpoint,
  })  : _inner = inner,
        _onEvictSmbEndpoint = onEvictSmbEndpoint;

  final RemoteConnectionStore _inner;
  final Future<void> Function(String host, int port) _onEvictSmbEndpoint;

  Future<void> _evictUrlIfSmb(VfsProtocol protocol, String endpointUrl) async {
    if (protocol != VfsProtocol.smb) return;
    final parsed = validateSmbUrl(endpointUrl);
    final ep = parsed.valueOrNull;
    if (ep == null) return;
    await _onEvictSmbEndpoint(ep.host, ep.port);
  }

  @override
  Future<Result<List<VfsConnectionConfig>, EchoError>> listConnections({
    VfsProtocol? protocol,
  }) =>
      _inner.listConnections(protocol: protocol);

  @override
  Future<Result<VfsConnectionConfig?, EchoError>> getConnection(String id) =>
      _inner.getConnection(id);

  @override
  Future<Result<VfsConnectionConfig, EchoError>> saveConnection({
    String? id,
    required VfsProtocol protocol,
    required String name,
    required String endpointUrl,
    VfsCredentials? credentials,
    bool clearCredentials = false,
    String? lastBrowseDir,
  }) async {
    final previous = id == null
        ? null
        : (await _inner.getConnection(id)).valueOrNull;
    final res = await _inner.saveConnection(
      id: id,
      protocol: protocol,
      name: name,
      endpointUrl: endpointUrl,
      credentials: credentials,
      clearCredentials: clearCredentials,
      lastBrowseDir: lastBrowseDir,
    );
    if (res.isOk) {
      final seen = <String>{};
      Future<void> evictOnce(VfsProtocol proto, String url) async {
        if (proto != VfsProtocol.smb) return;
        final ep = validateSmbUrl(url).valueOrNull;
        if (ep == null) return;
        final key = '${ep.host.toLowerCase()}:${ep.port}';
        if (seen.add(key)) {
          await _onEvictSmbEndpoint(ep.host, ep.port);
        }
      }

      if (previous != null) {
        await evictOnce(previous.protocol, previous.endpointUrl);
      }
      await evictOnce(protocol, endpointUrl);
    }
    return res;
  }

  @override
  Future<Result<VfsCredentials?, EchoError>> loadCredentials(String id) =>
      _inner.loadCredentials(id);

  @override
  Future<Result<void, EchoError>> updateLastBrowseDir(
    String id,
    String dirPath,
  ) =>
      _inner.updateLastBrowseDir(id, dirPath);

  @override
  Future<Result<void, EchoError>> deleteConnection(String id) async {
    final existing = (await _inner.getConnection(id)).valueOrNull;
    final res = await _inner.deleteConnection(id);
    if (res.isOk && existing != null) {
      await _evictUrlIfSmb(existing.protocol, existing.endpointUrl);
    }
    return res;
  }
}

/// Live handle returned by [bootstrapEchoCompositionRoot].
final class EchoCompositionRoot {
  EchoCompositionRoot._({
    required this.storageRoot,
    required this.bundle,
    required this.container,
    required this.activeLibraryId,
    required this.startupPrefs,
    Future<void> Function()? disposeOwnedMediaAdapters,
    Future<void> Function()? disposeOwnedSmbTransport,
  })  : _disposeOwnedMediaAdapters = disposeOwnedMediaAdapters,
        _disposeOwnedSmbTransport = disposeOwnedSmbTransport;

  final Directory storageRoot;
  final SqliteStorageBundle bundle;
  final ProviderContainer container;
  final StudyLibraryId activeLibraryId;
  final CompositionRootStartupPrefs startupPrefs;
  final Future<void> Function()? _disposeOwnedMediaAdapters;
  final Future<void> Function()? _disposeOwnedSmbTransport;
  final CancelToken _postFrameCancelToken = CancelToken();
  final StreamController<TaskProgress> _maintenanceProgressController =
      StreamController<TaskProgress>.broadcast();
  Future<PostFrameMaintenanceReport>? _postFrameMaintenanceFuture;
  bool _disposed = false;

  /// Non-null once post-frame maintenance has started running.
  Future<PostFrameMaintenanceReport>? get postFrameMaintenanceFuture =>
      _postFrameMaintenanceFuture;

  /// Broadcast progress stream emitted by post-first-frame maintenance.
  Stream<TaskProgress> get maintenanceProgressStream =>
      _maintenanceProgressController.stream;

  /// Schedules deferred cold-start maintenance strictly after the next frame.
  void schedulePostFrameMaintenance({
    Duration orphanMinAge = const Duration(minutes: 5),
    List<StudyLibraryId>? candidateMirrorLibraries,
    void Function(MaintenancePhase phase)? onPhaseStarted,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || _postFrameCancelToken.isCancelled) return;
      unawaited(
        runPostFrameMaintenance(
          orphanMinAge: orphanMinAge,
          candidateMirrorLibraries: candidateMirrorLibraries,
          onPhaseStarted: onPhaseStarted,
        ),
      );
    });
  }

  /// Runs deferred maintenance asynchronously using the ports wired in
  /// [container] (single execution reused if called repeatedly).
  Future<PostFrameMaintenanceReport> runPostFrameMaintenance({
    Duration orphanMinAge = const Duration(minutes: 5),
    List<StudyLibraryId>? candidateMirrorLibraries,
    void Function(MaintenancePhase phase)? onPhaseStarted,
  }) {
    final existing = _postFrameMaintenanceFuture;
    if (existing != null) return existing;

    final currentLib = container.read(activeStudyLibraryIdProvider);
    final logger = container.read(echoLoggerProvider);
    container.read(postFrameMaintenanceStateProvider.notifier).state =
        const AsyncValue<PostFrameMaintenanceReport?>.loading();

    final future = executePostFrameMaintenance(
      storageRoot: storageRoot,
      activeLibraryId: currentLib,
      globalStorage: container.read(globalStoragePortProvider),
      lifecycle: container.read(studyLibraryLifecyclePortProvider),
      mediaLibrary: container.read(mediaLibraryPortProvider),
      learningRecords: container.read(learningRecordPortProvider),
      assetLedger: container.read(assetLedgerPortProvider),
      smartDelete: container.read(smartDeletePortProvider),
      logger: logger,
      orphanMinAge: orphanMinAge,
      cancelToken: _postFrameCancelToken,
      candidateMirrorLibraries: candidateMirrorLibraries,
      onPhaseStarted: onPhaseStarted,
      onProgress: (progress) {
        if (!_maintenanceProgressController.isClosed) {
          _maintenanceProgressController.add(progress);
        }
      },
    ).then((report) {
      if (!_disposed) {
        container.read(postFrameMaintenanceStateProvider.notifier).state =
            AsyncValue<PostFrameMaintenanceReport?>.data(report);
      }
      return report;
    }).catchError((Object err, StackTrace st) {
      if (!_disposed) {
        container.read(postFrameMaintenanceStateProvider.notifier).state =
            AsyncValue<PostFrameMaintenanceReport?>.error(err, st);
      }
      Error.throwWithStackTrace(err, st);
    });

    _postFrameMaintenanceFuture = future;
    return future;
  }

  /// Disposes the Riverpod container, transitional DB (if owned), closes
  /// pooled SMB sessions, and closes `global.sqlite` plus all open per-library
  /// background isolates.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _postFrameCancelToken.cancel('Composition root disposed');
    await _maintenanceProgressController.close();
    final disposeMedia = _disposeOwnedMediaAdapters;
    if (disposeMedia != null) {
      await disposeMedia();
    }
    container.dispose();
    final disposeSmb = _disposeOwnedSmbTransport;
    if (disposeSmb != null) {
      await disposeSmb();
    }
    await bundle.closeAll();
  }
}

Future<bool> _asyncSourceExists(
  SecurityBookmarkService bookmarks,
  MediaSourceScheme scheme,
  String uri, {
  EchoLogger? logger,
}) async {
  if (scheme == MediaSourceScheme.asset) return true;
  if (scheme == MediaSourceScheme.local) {
    if (MediaSourceHandle.isManagedLocalReference(uri)) {
      final existsRes = await bookmarks.exists(uri);
      if (existsRes.isErr) {
        unawaited(
          logger?.error(
            'Security bookmark exists check failed for "$uri": '
            '${existsRes.errorOrNull!.message}',
            existsRes.errorOrNull!.cause,
          ),
        );
        return false;
      }
      return existsRes.valueOrNull ?? false;
    }
    return File(uri).exists();
  }
  return true;
}

/// Opens ONLY `global.sqlite` and the active `study_<lang>.sqlite`, hydrates
/// first-frame preferences, mounts the single composition-root
/// [ProviderContainer], and runs [verifyCompositionRootPorts].
///
/// Unused study languages are never created here. Legacy `echo_speak.sqlite`
/// is never opened or migrated. Any failure cleans up open handles and rethrows.
Future<EchoCompositionRoot> bootstrapEchoCompositionRoot({
  required Directory storageRoot,
  CoreEnDictionary? coreEnDictionary,
  SqliteBaseEnLexiconBackend? baseEnLexicon,
  Map<StudyLibraryId, DictionaryPort>? dictionaryAdaptersByLanguage,
  LanguageResourcePackPort? languageResourcePackPort,
  LemmaDifficultyPort? lemmaDifficultyPort,
  ContextSenseResolverPort? contextSenseResolverPort,
  ContextGlossPort? contextGlossPort,
  CueGlossBatchExecutor? cueGlossBatchExecutor,
  bool enableCandidateSemanticPack = false,
  EchoLogger? logger,
  DomainEventBus? eventBus,
  IMediaEngine? mediaEngine,
  PlaybackTransportPort? playbackTransport,
  SecurityBookmarkService? securityBookmarkService,
  ServiceProviderRegistry? contentProviderRegistry,
  SmbTransport? smbTransport,
  Future<List<InternetAddress>> Function(String host)? outboundDnsLookup,
  HostOperatingSystem? hostOs,
  DeviceFormFactor? hostFormFactor,
  DevicePreviewOverride? initialDebugDeviceOverride,
  bool animateDictationBreathing = true,
  EchoDatabase? transitionalDatabase,
}) async {
  if (!await storageRoot.exists()) {
    await storageRoot.create(recursive: true);
  }
  final effectiveEventBus = eventBus ?? DomainEventBus();
  final effectiveBookmarks =
      securityBookmarkService ?? PlatformSecurityBookmarkService();
  final bundle = SqliteStorageBundle.open(
    rootDir: storageRoot,
    eventBus: effectiveEventBus,
    sourceExistsCheck: (scheme, uri) => _asyncSourceExists(
      effectiveBookmarks,
      scheme,
      uri,
      logger: logger,
    ),
  );
  ProviderContainer? container;
  CompositeSmbTransport? ownedSmbTransport;
  PlaybackTransportPort? ownedPlaybackTransport;
  FrameThumbnailPort? ownedFrameThumbnailPort;

  Future<void> disposeOwnedMediaAdapters() async {
    final ownedPlayback = ownedPlaybackTransport;
    ownedPlaybackTransport = null;
    if (ownedPlayback != null) {
      try {
        await ownedPlayback.dispose().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    final ownedThumb = ownedFrameThumbnailPort;
    ownedFrameThumbnailPort = null;
    if (ownedThumb != null) {
      try {
        await ownedThumb.dispose().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
  }

  Future<void> evictActiveSmbEndpoint(String host, int port) async {
    final active = smbTransport ?? ownedSmbTransport;
    if (active is SmbConnectTransport) {
      await active.evictEndpoint(host: host, port: port);
    } else if (active is CompositeSmbTransport) {
      await active.evictEndpoint(host: host, port: port);
    }
  }

  try {
    final activeIdRes = await bundle.globalStorage.getActiveLibraryId();
    final activeLibraryId = activeIdRes.fold(
      onOk: (id) => id ?? kDefaultInitialStudyLibraryId,
      onErr: (err) => throw StateError(
        'Failed to read active study library pointer: ${err.message}',
      ),
    );

    final verifyRes =
        await bundle.lifecycle.openAndVerifyLibrary(activeLibraryId);
    if (verifyRes.isErr) {
      throw StateError(
        'Failed to open and verify study_${activeLibraryId.value}.sqlite: '
        '${verifyRes.errorOrNull!.message}',
      );
    }

    final pinRes = await bundle.lifecycle.pinForegroundLibrary(activeLibraryId);
    if (pinRes.isErr) {
      throw StateError(
        'Failed to pin study_${activeLibraryId.value}.sqlite: '
        '${pinRes.errorOrNull!.message}',
      );
    }

    final startupPrefs = await hydrateCompositionRootStartupPrefs(
      globalStorage: bundle.globalStorage,
      lifecycle: bundle.lifecycle,
      activeLibraryId: activeLibraryId,
    );

    // Production split-DB composition root NEVER constructs an in-memory
    // legacy EchoDatabase. Global & per-library split-DB overrides come from
    // `buildRootProviderOverrides(storageBundle: bundle, database: null)` as
    // the single source of truth.
    container = ProviderContainer(
      overrides: <Override>[
        ...buildRootProviderOverrides(
          database: transitionalDatabase,
          storageBundle: bundle,
          initialActiveLibraryId: activeLibraryId,
          eventBus: effectiveEventBus,
          storageRoot: storageRoot,
          coreEnDictionary: coreEnDictionary,
          baseEnLexicon: baseEnLexicon,
          dictionaryAdaptersByLanguage: dictionaryAdaptersByLanguage,
          languageResourcePackPort: languageResourcePackPort,
          lemmaDifficultyPort: lemmaDifficultyPort,
          contextSenseResolverPort: contextSenseResolverPort,
          contextGlossPort: contextGlossPort,
          cueGlossBatchExecutor: cueGlossBatchExecutor,
          enableCandidateSemanticPack: enableCandidateSemanticPack,
          logger: logger,
          mediaEngine: mediaEngine,
          playbackTransport: playbackTransport,
          securityBookmarkService: effectiveBookmarks,
          contentProviderRegistry: contentProviderRegistry,
          smbTransport: smbTransport,
          outboundDnsLookup: outboundDnsLookup,
          hostOs: hostOs,
          hostFormFactor: hostFormFactor,
          initialDebugDeviceOverride: initialDebugDeviceOverride,
          animateDictationBreathing: animateDictationBreathing,
          initialThemeMode: startupPrefs.themeMode,
          initialStyleId: startupPrefs.styleId,
          initialLocale: startupPrefs.locale,
          initialNativeLanguageCode: startupPrefs.nativeLanguageCode,
          initialDictationSfx: startupPrefs.dictationSfx,
          initialCefrLevel: startupPrefs.cefrLevel,
          initialVocabPrefs: startupPrefs.vocabPrefs,
          initialCoverScraperSettings: startupPrefs.coverScraperSettings,
          initialStudyPlayback: startupPrefs.studyPlayback,
          onboardingCompleted: startupPrefs.onboardingCompleted,
          seedBundledDemo: false,
          onOwnedPlaybackTransportCreated: (adapter) {
            ownedPlaybackTransport = adapter;
          },
          onOwnedFrameThumbnailPortCreated: (adapter) {
            ownedFrameThumbnailPort = adapter;
          },
        ),
        // Keep `smbTransportProvider` unset (`null`) in production so
        // `EchoShell` continues to treat production Windows as loopback-proxy
        // eligible (`!isWindowsHost || injectedTransport == null`), while
        // sharing one owned `CompositeSmbTransport` across all SMB adapters
        // produced by `vfsAdapterFactoryProvider`.
        if (smbTransport == null)
          vfsAdapterFactoryProvider.overrideWith((ref) {
            final client = ref.watch(vfsHttpClientProvider);
            final isWindows = ref.watch(smbEnableWindowsUncProvider);
            final logger = ref.watch(echoLoggerProvider);
            final transport = CompositeSmbTransport(
              primary: SmbConnectTransport(
                onDiagnostic: (event) {
                  unawaited(logger.info('[SMB_DIAG] $event'));
                },
              ),
              enableWindowsUnc: isWindows,
              windowsUncFallback: TcpAndUncSmbTransport(
                enableWindowsUnc: isWindows,
              ),
            );
            ownedSmbTransport = transport;
            ref.onDispose(() {
              unawaited(transport.dispose());
            });
            return (config, credentials) {
              if (config.protocol == VfsProtocol.smb) {
                return SmbVfsAdapter(
                  config: config,
                  credentials: credentials,
                  transport: transport,
                  isWindows: isWindows,
                );
              }
              return WebDavVfsAdapter(
                config: config,
                credentials: credentials,
                httpClient: client,
              );
            };
          }),
        remoteConnectionStoreProvider.overrideWithValue(
          SmbSessionEvictingConnectionStore(
            inner: bundle.remoteConnections,
            onEvictSmbEndpoint: evictActiveSmbEndpoint,
          ),
        ),
        smbEvictIdleSessionsProvider.overrideWithValue(() async {
          final owned = ownedSmbTransport;
          if (owned != null) {
            await owned.evictIdleSessions();
            return;
          }
          if (smbTransport is CompositeSmbTransport) {
            await smbTransport.evictIdleSessions();
          } else if (smbTransport is SmbConnectTransport) {
            await smbTransport.evictIdleSessions();
          }
        }),
        if (transitionalDatabase == null)
          echoDatabaseProvider.overrideWith(
            (_) => throw StateError(
              'Legacy EchoDatabase is disabled in split-DB composition root',
            ),
          ),
        libraryBackfillQuarantineStoreProvider.overrideWithValue(
          FileLibraryBackfillQuarantineStore(storageRoot: storageRoot),
        ),
        libraryMetadataBackfillerProvider.overrideWith((ref) {
          final activeId = ref.watch(activeStudyLibraryIdProvider);
          final probe = ref.watch(importMediaMetadataProbeProvider);
          return (
            LibraryEntry entry, {
            CancelToken? cancelToken,
            LibraryBackfillProgressCallback? onPartialUpdate,
          }) async {
            EchoError? probeError;
            final changed = await backfillSplitDbLibraryEntryMetadata(
              libraryId: activeId,
              mediaLibrary: ref.read(mediaLibraryPortProvider),
              containerAndGroup: ref.read(containerAndGroupPortProvider),
              assetLedger: ref.read(assetLedgerPortProvider),
              serviceProviderStore: ref.read(serviceProviderStoreProvider),
              probe: probe,
              entry: entry,
              bookmarkService: effectiveBookmarks,
              scraper: ref.read(coverScraperServiceProvider),
              scraperSettings: ref.read(coverScraperSettingsProvider),
              contentRegistry: ref.read(contentProviderRegistryProvider),
              remoteConnectionStore: ref.read(remoteConnectionStoreProvider),
              vfsAdapterFactory: ref.read(vfsAdapterFactoryProvider),
              streamProxy: ref.read(localVfsStreamProxyProvider),
              logger: ref.read(echoLoggerProvider),
              cancelToken: cancelToken,
              onPartialUpdate: onPartialUpdate,
              onProbeError: (err) => probeError = err,
            );
            if (!changed &&
                probeError != null &&
                !(cancelToken?.isCancelled ?? false)) {
              throw probeError!;
            }
            return changed;
          };
        }),
        settingsActiveLanguageProvider
            .overrideWith((_) => activeLibraryId.value),
        flashcardActiveLanguageProvider
            .overrideWith((_) => activeLibraryId.value),
        settingsLanguageLevelMirrorsProvider.overrideWith((ref) async {
          ref.watch(activeStudyLibraryIdProvider);
          ref.watch(settingsRefreshTickProvider);
          final res =
              await ref.read(globalStoragePortProvider).listLevelMirrors();
          return res.fold(
            onOk: (mirrors) => <String, String>{
              for (final m in mirrors) m.languageCode: m.levelLabel,
            },
            onErr: (_) => const <String, String>{},
          );
        }),
        settingsOnSwitchStudyLanguageProvider.overrideWith(
          (ref) => (String languageCode) async {
            final parsed = StudyLibraryId.parse(languageCode);
            if (parsed.isErr) {
              return Err<StudyLanguageSwitchOutcome, EchoError>(
                parsed.errorOrNull!,
              );
            }
            final switchRes = await ref
                .read(studyLibrarySwitcherProvider.notifier)
                .switchTo(parsed.valueOrNull!);
            return switchRes.map(
              (result) => StudyLanguageSwitchOutcome(
                languageCode: result.activeLibraryId.value,
                levelLabel: result.levelLabel,
                cefrLevel: result.cefrLevel,
                vocabPrefs: result.vocabPrefs,
              ),
            );
          },
        ),
      ],
    );

    verifyCompositionRootPorts(container);
    if (transitionalDatabase == null) {
      verifySplitDbCompositionRootPorts(container);
    }

    return EchoCompositionRoot._(
      storageRoot: storageRoot,
      bundle: bundle,
      container: container,
      activeLibraryId: activeLibraryId,
      startupPrefs: startupPrefs,
      disposeOwnedMediaAdapters: disposeOwnedMediaAdapters,
      disposeOwnedSmbTransport: () async {
        final owned = ownedSmbTransport;
        ownedSmbTransport = null;
        if (owned != null) {
          await owned.dispose();
        }
      },
    );
  } catch (_) {
    await disposeOwnedMediaAdapters();
    container?.dispose();
    final owned = ownedSmbTransport;
    ownedSmbTransport = null;
    if (owned != null) {
      await owned.dispose();
    }
    await bundle.closeAll();
    rethrow;
  }
}
