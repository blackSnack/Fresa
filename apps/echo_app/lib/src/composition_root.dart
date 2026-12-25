import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'platform_bookmarks.dart';
import 'providers.dart';
import 'study_library_switcher.dart';

/// Default physical study library opened on a clean install (no active pointer
/// persisted in `global.sqlite`).
const StudyLibraryId kDefaultInitialStudyLibraryId = StudyLibraryId.en;

/// Returns the lowest starting proficiency label for [libraryId] per D3.
String initialLevelLabelForLibrary(StudyLibraryId libraryId) {
  return switch (libraryId.value) {
    'en' => 'A1',
    'es' => 'A1',
    'ja' => 'N5',
    'zh' => 'HSK1',
    'ko' => 'TOPIK 1',
    _ => 'A1',
  };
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
  lemmaDifficultyPortProvider,
  contextSenseResolverPortProvider,
  contextGlossPortProvider,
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
    required this.subtitleGatewayBaseUrl,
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
  final String subtitleGatewayBaseUrl;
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

  final rawGatewayUrl =
      await readGlobal(SettingsRepository.subtitleGatewayBaseUrlKey);
  final subtitleGatewayBaseUrl = (_decodeJsonString(
            SettingsRepository.subtitleGatewayBaseUrlKey,
            rawGatewayUrl,
          ) ??
          '')
      .trim();

  final rawCoverEnabled =
      await readGlobal(SettingsRepository.coverScraperEnabledKey);
  final rawCoverAuto = await readGlobal(SettingsRepository.coverAutoScrapeKey);
  final rawCoverProvider =
      await readGlobal(SettingsRepository.coverScraperProviderKey);
  final coverProviderName = _decodeJsonString(
    SettingsRepository.coverScraperProviderKey,
    rawCoverProvider,
  );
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
    provider: switch (coverProviderName) {
      null || '' || 'auto' => CoverScraperSource.auto,
      'tvmaze' => CoverScraperSource.tvmaze,
      'itunes' => CoverScraperSource.itunes,
      'tmdb' => CoverScraperSource.tmdb,
      _ => throw FormatException(
          'Unsupported cover scraper source "$coverProviderName" in "${SettingsRepository.coverScraperProviderKey}".',
        ),
    },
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
    subtitleGatewayBaseUrl: subtitleGatewayBaseUrl,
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

/// Live handle returned by [bootstrapEchoCompositionRoot].
final class EchoCompositionRoot {
  EchoCompositionRoot._({
    required this.storageRoot,
    required this.bundle,
    required this.container,
    required this.activeLibraryId,
    required this.startupPrefs,
    required EchoDatabase? ownedTransitionalDb,
  }) : _ownedTransitionalDb = ownedTransitionalDb;

  final Directory storageRoot;
  final SqliteStorageBundle bundle;
  final ProviderContainer container;
  final StudyLibraryId activeLibraryId;
  final CompositionRootStartupPrefs startupPrefs;
  final EchoDatabase? _ownedTransitionalDb;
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

  /// Disposes the Riverpod container, transitional DB (if owned), and closes
  /// `global.sqlite` plus all open per-library background isolates.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _postFrameCancelToken.cancel('Composition root disposed');
    await _maintenanceProgressController.close();
    container.dispose();
    if (_ownedTransitionalDb != null) {
      await _ownedTransitionalDb.close();
    }
    await bundle.closeAll();
  }
}

Future<bool> _asyncSourceExists(
  SecurityBookmarkService bookmarks,
  MediaSourceScheme scheme,
  String uri,
) async {
  if (scheme == MediaSourceScheme.asset) return true;
  if (scheme == MediaSourceScheme.local) {
    if (uri.startsWith(SecurityBookmarkService.schemePrefix)) {
      return bookmarks.exists(uri);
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
  EchoLogger? logger,
  DomainEventBus? eventBus,
  IMediaEngine? mediaEngine,
  SecurityBookmarkService? securityBookmarkService,
  SubtitleGatewayClient? subtitleGatewayClient,
  SmbTransport? smbTransport,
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
    sourceExistsCheck: (scheme, uri) =>
        _asyncSourceExists(effectiveBookmarks, scheme, uri),
  );
  EchoDatabase? ownedTransitionalDb;
  ProviderContainer? container;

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

    // Transitional in-memory legacy DB strictly for unmigrated feature_* UI
    // until F1-06/F1-11..13 switch them off EchoDatabase. Never touches disk.
    final effectiveLegacyDb =
        transitionalDatabase ?? (ownedTransitionalDb = EchoDatabase.inMemory());

    container = ProviderContainer(
      overrides: <Override>[
        ...buildRootProviderOverrides(
          database: effectiveLegacyDb,
          storageBundle: bundle,
          initialActiveLibraryId: activeLibraryId,
          eventBus: effectiveEventBus,
          storageRoot: storageRoot,
          coreEnDictionary: coreEnDictionary,
          logger: logger,
          mediaEngine: mediaEngine,
          securityBookmarkService: effectiveBookmarks,
          subtitleGatewayClient: subtitleGatewayClient,
          smbTransport: smbTransport,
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
          initialSubtitleGatewayBaseUrl: startupPrefs.subtitleGatewayBaseUrl,
          initialCoverScraperSettings: startupPrefs.coverScraperSettings,
          initialStudyPlayback: startupPrefs.studyPlayback,
          onboardingCompleted: startupPrefs.onboardingCompleted,
          seedBundledDemo: false,
        ),
        settingsActiveLanguageProvider
            .overrideWith((_) => activeLibraryId.value),
        settingsLanguageLevelMirrorsProvider.overrideWith((ref) async {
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

    return EchoCompositionRoot._(
      storageRoot: storageRoot,
      bundle: bundle,
      container: container,
      activeLibraryId: activeLibraryId,
      startupPrefs: startupPrefs,
      ownedTransitionalDb: ownedTransitionalDb,
    );
  } catch (_) {
    container?.dispose();
    if (ownedTransitionalDb != null) {
      await ownedTransitionalDb.close();
    }
    await bundle.closeAll();
    rethrow;
  }
}
