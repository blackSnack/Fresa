import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_providers/adapter_providers.dart';
import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'adapters/base_en_lexicon_port_adapter.dart';
import 'adapters/dictionary_basic_gloss_adapter.dart';
import 'adapters/media_kit_cas_backend.dart';
import 'adapters/notifying_personal_familiarity_store_port.dart';
import 'adapters/persistent_clip_save_task_store.dart';
import 'adapters/unavailable_blind_gloss_adapters.dart';
import 'candidate_semantic_pack_worker.dart';
import 'cas_audio_player.dart';
import 'cover_asset_replacer.dart';
import 'device_identity_source.dart';
import 'dictation_sfx_player.dart';
import 'platform_audio_extractor.dart';
import 'platform_audio_session.dart';
import 'platform_bookmarks.dart';
import 'platform_device_media_control.dart';
import 'platform_file_pickers.dart';
import 'platform_pronunciation_speaker.dart';
import 'platform_shadow_recorder.dart';
import 'remote_media_source_resolver.dart';
import 'track_skip_persistence_adapter.dart';

/// Fills in missing duration/cover metadata for legacy library rows and
/// deferred series imports without blocking the list render or import dialog.
Future<bool> _backfillLibraryEntryMetadata({
  required EchoDatabase db,
  required MediaMetadataProbe probe,
  required CasAssetStore casStore,
  required LibraryEntry entry,
  SecurityBookmarkService? bookmarkService,
  CoverScraperService? scraper,
  CoverScraperSettings? scraperSettings,
  ServiceProviderRegistry? contentRegistry,
  AssetLedgerPort? assetLedgerPort,
  ContainerAndGroupPort? containerPort,
  StudyLibraryId? libraryId,
}) async {
  if (entry.isContainer && entry.mediaType == 'series') {
    return _backfillSeriesContainerMetadata(
      db: db,
      probe: probe,
      casStore: casStore,
      entry: entry,
      bookmarkService: bookmarkService,
      scraper: scraper,
      scraperSettings: scraperSettings,
      contentRegistry: contentRegistry,
      assetLedgerPort: assetLedgerPort,
      containerPort: containerPort,
      libraryId: libraryId,
    );
  }
  final uri = entry.sourceUri;
  if (uri == null || uri.isEmpty) return false;
  final existingCoverHash = entry.coverBlobHash;
  final hasCoverBytes = existingCoverHash != null &&
      existingCoverHash.isNotEmpty &&
      (await casStore.readBytes(existingCoverHash)).valueOrNull != null;
  final needsDuration = entry.durationMs <= 0;
  final needsCover = entry.mediaType == 'video' && !hasCoverBytes;
  if (!needsDuration && !needsCover) return false;

  final result = (bookmarkService != null &&
          MediaSourceHandle.isManagedLocalReference(uri))
      ? await bookmarkService.withAccess<MediaMetadata>(
          uri,
          (access) => probe.probe(
            access.resolvedPath,
            mediaType: entry.mediaType,
          ),
        )
      : await probe.probe(uri, mediaType: entry.mediaType);
  final metadata = result.valueOrNull;
  if (metadata == null) return false;

  int? durationToWrite;
  String? coverToWrite;
  var changed = false;
  if (needsDuration && metadata.durationMs > 0) {
    durationToWrite = metadata.durationMs;
    changed = true;
  }
  final frame = metadata.firstFrameJpeg;
  if (needsCover && frame != null && frame.isNotEmpty) {
    final stored = await casStore.putBytes(
      bytes: frame,
      mimeType: 'image/jpeg',
      extension: 'jpg',
    );
    final blob = stored.valueOrNull;
    if (blob != null) {
      coverToWrite = blob.sha256;
      changed = true;
    }
  }
  if (!changed) return false;
  await DriftMediaMetadataWriteAdapter(db).updateMediaMetadata(
    mediaId: entry.id,
    durationMs: durationToWrite,
    coverBlobHash: coverToWrite,
  );
  return true;
}

Future<bool> _backfillSeriesContainerMetadata({
  required EchoDatabase db,
  required MediaMetadataProbe probe,
  required CasAssetStore casStore,
  required LibraryEntry entry,
  SecurityBookmarkService? bookmarkService,
  CoverScraperService? scraper,
  CoverScraperSettings? scraperSettings,
  ServiceProviderRegistry? contentRegistry,
  AssetLedgerPort? assetLedgerPort,
  ContainerAndGroupPort? containerPort,
  StudyLibraryId? libraryId,
}) async {
  final container = await (db.select(db.mediaContainers)
        ..where((t) => t.id.equals(entry.id)))
      .getSingleOrNull();
  if (container == null) return false;

  final episodes = (await (db.select(db.mediaItems)
        ..where((t) => t.containerId.equals(entry.id)))
      .get())
    .where((e) => !e.isDeleted)
    .toList()
    ..sort((a, b) {
      final orderCmp = a.episodeOrder.compareTo(b.episodeOrder);
      return orderCmp != 0 ? orderCmp : a.title.compareTo(b.title);
    });
  if (episodes.isEmpty) return false;

  final writer = DriftMediaMetadataWriteAdapter(db);
  var changed = false;
  var containerCoverHash = container.coverBlobHash;
  var hasContainerCover = containerCoverHash != null &&
      containerCoverHash.isNotEmpty &&
      (await casStore.readBytes(containerCoverHash)).valueOrNull != null;

  if (!hasContainerCover &&
      scraper != null &&
      contentRegistry != null &&
      scraperSettings != null &&
      scraperSettings.enabled &&
      scraperSettings.autoScrapeOnImport) {
    final store = ServiceProviderStore(db: db);
    final seedRes = await store.ensureSeededAndMigrated();
    if (seedRes.isErr) return false;
    final listRes = await store.listByDomain(ServiceDomains.coverScraper);
    if (listRes.isErr) return false;
    final coverInstances = listRes.valueOrNull!;
    final searchRes = await scraper.searchCandidates(
      seriesTitle: container.title,
      sampleEpisodeTitle: episodes.first.title,
      registry: contentRegistry,
      instances: coverInstances,
    );
    final candidates = searchRes.valueOrNull ?? const <ScrapedCoverCandidate>[];
    if (candidates.isNotEmpty) {
      final imgRes = await scraper.downloadImage(candidates.first.imageUrl);
      final bytes = imgRes.valueOrNull;
      if (bytes != null && bytes.isNotEmpty) {
        final fmt = sniffCoverImageFormat(bytes);
        if (assetLedgerPort != null &&
            containerPort != null &&
            libraryId != null) {
          final ledgerRes = await replaceContainerCoverWithLedger(
            libraryId: libraryId,
            containerId: container.id,
            bytes: bytes,
            mimeType: fmt.mimeType,
            extension: fmt.extension,
            assetLedger: assetLedgerPort,
            containers: containerPort,
          );
          if (ledgerRes.isErr) {
            return false;
          }
        }
        // Transitional read mirror for feature_library until F1-11 migrates it
        // off EchoDatabase / CasAssetStore.
        final stored = await casStore.putBytes(
          bytes: bytes,
          mimeType: fmt.mimeType,
          extension: fmt.extension,
        );
        final blob = stored.valueOrNull;
        if (blob == null) return false;
        containerCoverHash = blob.sha256;
        hasContainerCover = true;
        await writer.updateContainerCover(
          containerId: container.id,
          coverBlobHash: blob.sha256,
        );
        changed = true;
      }
    }
  }

  for (final ep in episodes) {
    if (ep.sourceScheme != 'local' || ep.sourceUri.isEmpty) continue;
    final needsDuration = ep.durationMs <= 0;
    final needsCover = !hasContainerCover && ep.mediaType == 'video';
    if (!needsDuration && !needsCover) continue;

    final result = (bookmarkService != null &&
            MediaSourceHandle.isManagedLocalReference(ep.sourceUri))
        ? await bookmarkService.withAccess<MediaMetadata>(
            ep.sourceUri,
            (access) => probe.probe(
              access.resolvedPath,
              mediaType: ep.mediaType,
            ),
          )
        : await probe.probe(ep.sourceUri, mediaType: ep.mediaType);
    final metadata = result.valueOrNull;
    if (metadata == null) continue;

    int? epDurationToWrite;
    String? epCoverToWrite;
    var epChanged = false;
    if (needsDuration && metadata.durationMs > 0) {
      epDurationToWrite = metadata.durationMs;
      epChanged = true;
    }
    final frame = metadata.firstFrameJpeg;
    if (needsCover && frame != null && frame.isNotEmpty) {
      final stored = await casStore.putBytes(
        bytes: frame,
        mimeType: 'image/jpeg',
        extension: 'jpg',
      );
      final blob = stored.valueOrNull;
      if (blob != null) {
        epCoverToWrite = blob.sha256;
        epChanged = true;
        containerCoverHash = blob.sha256;
        hasContainerCover = true;
        await writer.updateContainerCover(
          containerId: container.id,
          coverBlobHash: blob.sha256,
        );
      }
    }
    if (epChanged) {
      await writer.updateMediaMetadata(
        mediaId: ep.id,
        durationMs: epDurationToWrite,
        coverBlobHash: epCoverToWrite,
      );
      changed = true;
    }
  }

  return changed;
}

/// Primary 5-Tab navigation destinations (frozen product invariant).
enum EchoNavTab {
  library,
  dictation,
  flashcards,
  importCenter,
  profile,
}

/// Optional root directory for `PersistentAssets/`, `TempCache/`, and logs.
final appStorageRootProvider = Provider<Directory?>((ref) => null);

/// Rolling credential-redacting logger shared across app & Settings.
final echoLoggerProvider = Provider<EchoLogger>((ref) {
  final root = ref.watch(appStorageRootProvider);
  final dir = root != null
      ? Directory('${root.path}/logs')
      : Directory('${Directory.systemTemp.path}/echo_speak_logs');
  final logger = EchoLogger(logDirectory: dir);
  ref.onDispose(() {
    unawaited(logger.dispose());
  });
  return logger;
});

/// Shared Content-Addressed Asset Store port (`PersistentAssets/`) used across
/// all modules. Fails fast unless overridden by the composition root (ADR-0007).
final echoCasAssetStoreProvider = Provider<CasAssetStorePort>(
  (ref) => requirePortOverride('echoCasAssetStore', moduleName: 'echo_app'),
);

/// Transitional concrete [CasAssetStore] used strictly by legacy
/// `database != null` test wiring inside [buildRootProviderOverrides].
final _legacyEchoCasAssetStoreProvider = Provider<CasAssetStore>((ref) {
  return CasAssetStore(
    db: ref.watch(echoDatabaseProvider),
    rootDir: ref.watch(appStorageRootProvider),
  );
});

/// Shared transitional [SubtitleSnapshotPort] backed by [echoDatabaseProvider].
final echoSubtitleRepositoryProvider = Provider<SubtitleRepository>(
  (ref) => DriftSubtitleRepository(db: ref.watch(echoDatabaseProvider)),
);

final echoSubtitleSnapshotPortProvider = Provider<SubtitleSnapshotPort>(
  (ref) => ref.watch(echoSubtitleRepositoryProvider),
);

/// Composition-root HTTP client used for WebDAV, RSS, stream probing, and
/// content provider adapters (moved out of `feature_import` per ADR-0007).
final vfsHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Shared [ServiceProviderStorePort] backed by [echoDatabaseProvider].
final serviceProviderStoreProvider = Provider<ServiceProviderStorePort>(
  (ref) => ServiceProviderStore(db: ref.watch(echoDatabaseProvider)),
);

/// Shared [ProviderQuotaPort] backed by [echoDatabaseProvider].
final providerQuotaPortProvider = Provider<ProviderQuotaPort>(
  (ref) => ProviderQuotaTracker(db: ref.watch(echoDatabaseProvider)),
);

/// Shared [MediaMetadataWritePort] backed by [echoDatabaseProvider].
final mediaMetadataWritePortProvider = Provider<MediaMetadataWritePort>(
  (ref) => DriftMediaMetadataWriteAdapter(ref.watch(echoDatabaseProvider)),
);

/// Shared [AppSettingStorePort] backed by [echoDatabaseProvider].
final appSettingStoreProvider = Provider<AppSettingStorePort>(
  (ref) => DriftAppSettingsStore(ref.watch(echoDatabaseProvider)),
);

/// Active physical study library pointer owned by the composition root.
/// Fails fast with [UnboundPortError] if read without root override (ADR-0007).
final activeStudyLibraryIdProvider = StateProvider<StudyLibraryId>(
  (ref) => requirePortOverride('activeStudyLibraryId', moduleName: 'echo_app'),
);

/// Bumped after semantic resource pack install/uninstall/reload so active
/// pack availability re-verifies disk state immediately.
final semanticResourcePackRefreshTickProvider =
    StateProvider<int>((ref) => 0);

/// Monotonic counter bumped whenever personal familiarity state is mutated so
/// composite gloss revision fingerprints immediately invalidate stale caches
/// and trigger background recomputation (ADR-0010 Q4).
final personalFamiliarityRevisionProvider = StateProvider<int>((ref) => 0);

/// Tracks enhanced semantic pack versions that failed runtime health checks
/// (e.g. half-corrupt pack passing `inspectPack` yet failing `analyzeCue`),
/// preventing unbounded retry loops and latching automatic Basic Mode fallback
/// until a different pack version is installed or the state is cleared.
final degradedEnhancedPackVersionsProvider =
    StateProvider<Map<StudyLibraryId, String>>(
  (ref) => const <StudyLibraryId, String>{},
);

/// Reactive basic offline lexicon status for [activeStudyLibraryIdProvider].
final activeBasicLexiconStatusProvider =
    FutureProvider<BasicLexiconStatus>((ref) async {
  final activeId = ref.watch(activeStudyLibraryIdProvider);
  ref.watch(semanticResourcePackRefreshTickProvider);
  final basicPort = ref.watch(basicLexiconGlossPortProvider);
  final res = await basicPort.inspectBasicLexicon(activeId);
  return res.fold(
    onOk: (status) => status,
    onErr: (err) => BasicLexiconStatus.unavailable(
      studyLanguage: activeId,
      reason: err.cause is ResourceUnavailableReason
          ? err.cause! as ResourceUnavailableReason
          : ResourceUnavailableReason.integrityCheckFailed,
    ),
  );
});

/// Reactive semantic resource pack availability for [activeStudyLibraryIdProvider].
///
/// Logs unexpected storage errors and fails closed to `integrityCheckFailed`
/// so enhanced pack corruption triggers automatic downgrade to Basic Mode.
final activeLanguageResourcePackAvailabilityProvider =
    FutureProvider<LanguageResourcePackAvailability>((ref) async {
  final activeId = ref.watch(activeStudyLibraryIdProvider);
  ref.watch(semanticResourcePackRefreshTickProvider);
  final packPort = ref.watch(languageResourcePackPortProvider);
  final res = await packPort.inspectPack(activeId);
  return res.fold(
    onOk: (availability) => availability,
    onErr: (err) {
      unawaited(
        ref.read(echoLoggerProvider).error(
              'Semantic resource pack inspect failed for "${activeId.value}": '
              '${err.message}',
              err.cause,
            ),
      );
      return LanguageResourcePackAvailability.unavailable(
        studyLanguage: activeId,
        reason: ResourceUnavailableReason.integrityCheckFailed,
      );
    },
  );
});

final EnglishLemmatizer _pureEnglishLemmatizer = EnglishLemmatizer();

String _pureBlindGlossLemmatizer(String surface, {String? pos}) =>
    _pureEnglishLemmatizer.lemmatize(surface);

/// Automatic capability snapshot resolving Enhanced vs Basic vs Unavailable
/// strictly from current language resources with zero user strategy toggle
/// (ADR-0010).
final activeGlossCapabilityProvider = Provider<GlossCapabilitySnapshot>((ref) {
  final activeId = ref.watch(activeStudyLibraryIdProvider);
  final packState = ref.watch(activeLanguageResourcePackAvailabilityProvider);
  final basicState = ref.watch(activeBasicLexiconStatusProvider);
  final basicPort = ref.watch(basicLexiconGlossPortProvider);
  final difficultyPort = ref.watch(lemmaDifficultyPortProvider);
  final senseResolver = ref.watch(contextSenseResolverPortProvider);
  final batchExecutor = ref.watch(cueGlossBatchExecutorProvider);
  final glossLanguage =
      LanguageTag.parse(ref.watch(settingsNativeLanguageProvider)).valueOrNull;
  final adapter = LanguageBlindAdapterRegistry.defaults().forLanguage(activeId);
  final adapterVersion = adapter?.adapterVersion ?? 'v1';

  final BasicLexiconStatus? basicStatus = basicState.valueOrNull ??
      (basicPort is DictionaryBasicGlossAdapter
          ? basicPort.inspectBasicLexiconSync(activeId)
          : null);
  final bool hasBasic = basicStatus != null &&
      basicStatus.isAvailable &&
      basicStatus.studyLanguage == activeId &&
      basicStatus.lexiconId != null &&
      basicStatus.version != null;

  final bool enhancedRuntimeReady =
      difficultyPort is! UnavailableLemmaDifficultyPort &&
          senseResolver is! UnavailableContextSenseResolverPort &&
          batchExecutor is! UnavailableCueGlossBatchExecutor;

  final LanguageResourcePackAvailability? packAvail =
      packState.hasError ? null : packState.valueOrNull;
  final manifest = packAvail?.manifest;
  final degradedVersions = ref.watch(degradedEnhancedPackVersionsProvider);
  final bool isPackDegraded =
      manifest != null && degradedVersions[activeId] == manifest.version;
  final bool glossCompatible = glossLanguage == null ||
      glossLanguage.isUndetermined ||
      manifest == null ||
      manifest.glossLanguage == glossLanguage;

  if (enhancedRuntimeReady &&
      !isPackDegraded &&
      packAvail != null &&
      packAvail.isAvailable &&
      packAvail.studyLanguage == activeId &&
      manifest != null &&
      glossCompatible) {
    return GlossCapabilitySnapshot.enhanced(
      studyLanguage: activeId,
      enhancedManifest: manifest,
      baseLexiconId: hasBasic ? basicStatus.lexiconId : null,
      baseLexiconVersion: hasBasic ? basicStatus.version : null,
      languageAdapterVersion: adapterVersion,
    );
  }

  if (hasBasic) {
    final fallbackReason = (packState.hasError || isPackDegraded)
        ? ResourceUnavailableReason.integrityCheckFailed
        : !enhancedRuntimeReady
            ? ResourceUnavailableReason.tierUnavailable
            : (packAvail != null && !packAvail.isAvailable)
                ? (packAvail.unavailableReason ??
                    ResourceUnavailableReason.packMissing)
                : (!glossCompatible
                    ? ResourceUnavailableReason.unsupportedLanguage
                    : ResourceUnavailableReason.packMissing);
    return GlossCapabilitySnapshot.basic(
      studyLanguage: activeId,
      baseLexiconId: basicStatus.lexiconId!,
      baseLexiconVersion: basicStatus.version!,
      languageAdapterVersion: adapterVersion,
      enhancedFallbackReason: fallbackReason,
    );
  }

  final unavailableReason = packState.hasError
      ? ResourceUnavailableReason.integrityCheckFailed
      : (basicStatus?.unavailableReason ??
          packAvail?.unavailableReason ??
          ResourceUnavailableReason.packMissing);
  return GlossCapabilitySnapshot.unavailable(
    studyLanguage: activeId,
    reason: unavailableReason,
    languageAdapterVersion: adapterVersion,
  );
});

LanguageResourcePackAvailability _resolveEffectiveBlindGlossAvailability({
  required GlossCapabilitySnapshot capability,
  required LanguageTag? glossLanguage,
  required ObjectiveCefrLevel userLevel,
  required int familiarityRevision,
}) =>
    capability.toResourceAvailability(
      glossLanguage: glossLanguage,
      userLevel: userLevel,
      familiarityRevision: familiarityRevision,
    );

String _languageScopedPreAnalysisLemmatizer(
  String surface, {
  StudyLibraryId? studyLanguage,
  String? pos,
}) {
  if (studyLanguage == StudyLibraryId.en) {
    return _pureEnglishLemmatizer.lemmatize(surface);
  }
  return surface.trim().toLowerCase();
}

/// Diagnostic summary provider key for blind-gloss pre-analysis counters.
const String kBlindGlossDiagnosticSummaryKey = 'blind_gloss';

/// Composition-root two-tier background blind-gloss pre-analyzer (ADR-0009,
/// ADR-0010).
///
/// Clears in-memory ready snapshots and cancels active work immediately on
/// study-library switch, gloss-language change, level change, familiarity
/// update, or resource-pack refresh.
final blindGlossPreAnalyzerProvider = Provider<BlindGlossPreAnalyzer>((ref) {
  final cachePort = ref.watch(cueGlossCachePortProvider);
  final familiarityPort = ref.watch(personalFamiliarityStorePortProvider);
  final logger = ref.read(echoLoggerProvider);
  final analyzer = BlindGlossPreAnalyzer(
    packPort: ref.watch(languageResourcePackPortProvider),
    executor: ref.watch(cueGlossBatchExecutorProvider),
    basicLexiconPort: ref.watch(basicLexiconGlossPortProvider),
    adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
    lemmatizer: _languageScopedPreAnalysisLemmatizer,
    familiarityLookup: familiarityPort.getFamiliarityMap,
    writeSnapshot: cachePort.putSnapshot,
    readSnapshot: cachePort.getSnapshot,
    listCachedCueIds: cachePort.listCachedCueIds,
    deleteByRevision: cachePort.deleteByRevision,
    onWarning: (message, cause) {
      unawaited(ref.read(echoLoggerProvider).error(message, cause));
    },
    onEnhancedHealthDegraded: (studyLanguage, enhancedVersion) {
      scheduleMicrotask(() {
        try {
          if (enhancedVersion != null && enhancedVersion.isNotEmpty) {
            final current = ref.read(degradedEnhancedPackVersionsProvider);
            if (current[studyLanguage] == enhancedVersion) {
              return;
            }
            ref.read(degradedEnhancedPackVersionsProvider.notifier).state =
                Map<StudyLibraryId, String>.unmodifiable(<StudyLibraryId, String>{
              ...current,
              studyLanguage: enhancedVersion,
            });
          }
          ref.read(semanticResourcePackRefreshTickProvider.notifier).state++;
        } catch (_) {
          // Container already disposed.
        }
      });
    },
  );
  ref.listen<StudyLibraryId>(activeStudyLibraryIdProvider, (prev, next) {
    if (prev != next) {
      unawaited(analyzer.invalidateRevision(purgeCache: false));
    }
  });
  ref.listen<String>(settingsNativeLanguageProvider, (prev, next) {
    if (prev != next) {
      unawaited(analyzer.invalidateRevision(purgeCache: false));
    }
  });
  ref.listen<CefrLevel>(activeCefrLevelProvider, (prev, next) {
    if (prev != next) {
      unawaited(analyzer.invalidateRevision(purgeCache: false));
    }
  });
  ref.listen<int>(personalFamiliarityRevisionProvider, (prev, next) {
    if (prev != next) {
      unawaited(analyzer.invalidateRevision(purgeCache: false));
    }
  });
  ref.listen<int>(semanticResourcePackRefreshTickProvider, (prev, next) {
    if (prev != next) {
      unawaited(analyzer.invalidateRevision(purgeCache: false));
    }
  });
  logger.registerDiagnosticSummaryProvider(
    kBlindGlossDiagnosticSummaryKey,
    () => analyzer.diagnosticSummary.toDiagnosticLine(),
  );
  ref.onDispose(() {
    logger.unregisterDiagnosticSummaryProvider(
      kBlindGlossDiagnosticSummaryKey,
    );
    unawaited(analyzer.dispose());
  });
  return analyzer;
});

/// Root legacy database seam.
///
/// Fails fast unless explicitly overridden by transitional `database:` wiring;
/// never falls back to `EchoDatabase.inMemory()` (ADR-0007, ADR-0008).
final echoDatabaseProvider = Provider<EchoDatabase>(
  (ref) => requirePortOverride('echoDatabase', moduleName: 'echo_app'),
);

/// Shared cross-feature domain event bus.
final domainEventBusProvider = Provider<DomainEventBus>((ref) {
  final bus = DomainEventBus();
  ref.onDispose(() {
    bus.dispose();
  });
  return bus;
});

/// Silent commercial/stage feature flag seam.
final featureFlagsProvider = Provider<FeatureFlags>((ref) {
  return const FeatureFlags.stage1Defaults();
});

/// Active theme mode (defaults to system per V7 baseline).
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

/// Active style preset identifier (Stage 1 locks to Cobalt Paper).
final styleIdProvider =
    StateProvider<String>((ref) => EchoStyleRegistry.defaultStyleId);

/// Active UI locale (defaults to Simplified Chinese per V6 baseline).
final localeProvider = StateProvider<Locale>((ref) => const Locale('zh'));

/// Active navigation tab index preserved across layout/breakpoint changes.
final activeTabProvider =
    StateProvider<EchoNavTab>((ref) => EchoNavTab.library);

/// Cross-tab jump request from Flashcards source thumbnail into Tab 1 Player.
final pendingSourceJumpProvider =
    StateProvider<({String mediaId, int timestampMs})?>((ref) => null);

/// Requests Tab 5 (`我的`) to open directly on `设置`.
final profileOpenSettingsRequestProvider = StateProvider<bool>((ref) => false);

/// Controls whether Dictation entry runs continuous ambient breathing animation
/// (overridden to `false` in widget tests using `pumpAndSettle`).
final dictationAnimateBreathingProvider = Provider<bool>((ref) => true);

/// Whether the 3-step first-launch onboarding flow has been completed/skipped.
/// Defaults to `true` in isolated test harnesses unless explicitly overridden.
final onboardingCompletedProvider = StateProvider<bool>((ref) => true);

/// Dedicated `media_kit`-backed CAS byte-buffer audio player shared by
/// Dictation and Flashcards offline playback.
final casAudioBytesPlayerProvider = Provider<CasAudioBytesPlayer>((ref) {
  final coordinator = ref.watch(echoAudioFocusCoordinatorProvider);
  final logger = ref.watch(echoLoggerProvider);
  final player = CasAudioBytesPlayer(
    storageRoot: ref.watch(appStorageRootProvider),
    backendFactory: MediaKitCasPlaybackBackend.create,
    onError: (err) {
      unawaited(
        logger.error('CAS audio playback error: ${err.message}', err.cause),
      );
    },
  );
  coordinator.bindHandlers(
    onStopCasPlayback: () async {
      await player.stop();
      return const Ok<void, EchoError>(null);
    },
  );
  void onPlayingChanged() {
    if (!player.playingListenable.value) {
      coordinator.releaseChannel(AudioFocusChannel.casPlayback);
    }
  }
  player.playingListenable.addListener(onPlayingChanged);
  ref.onDispose(() {
    player.playingListenable.removeListener(onPlayingChanged);
    unawaited(player.dispose());
  });
  return player;
});

/// Composition-root 5-channel audio focus coordinator governing main playback,
/// CAS replay, shadowing capture, dictation SFX, and offline dictionary TTS.
final echoAudioFocusCoordinatorProvider = Provider<AudioFocusCoordinator>((ref) {
  final bridge = ref.watch(audioSessionBridgeProvider);
  final coordinator = AudioFocusCoordinator(sessionBridge: bridge);
  ref.onDispose(() {
    unawaited(coordinator.dispose());
  });
  return coordinator;
});

/// Dedicated lightweight WAV SFX player so short typing/error feedback never
/// interrupts active dictation sentence audio playback.
final dictationSfxBytesPlayerProvider = Provider<CasAudioBytesPlayer>((ref) {
  final player = CasAudioBytesPlayer(
    storageRoot: ref.watch(appStorageRootProvider),
    backendFactory: MediaKitCasPlaybackBackend.create,
  );
  ref.onDispose(() {
    unawaited(player.dispose());
  });
  return player;
});

/// Low-latency dictation SFX player (`winmm.dll` persistent `waveOut` pool on
/// Windows, with [dictationSfxBytesPlayerProvider] fallback elsewhere).
///
/// Strictly follows the system default output device boundary.
final dictationSfxPlayerProvider = Provider<DictationSfxPlayer>((ref) {
  final fallback = ref.watch(dictationSfxBytesPlayerProvider);
  final coordinator = ref.watch(echoAudioFocusCoordinatorProvider);
  final logger = ref.watch(echoLoggerProvider);
  final isWindows =
      ref.watch(hostOperatingSystemProvider) == HostOperatingSystem.windows;
  final player = DictationSfxPlayer(
    isWindows: isWindows,
    fallbackPlayBytes: (bytes, volume) =>
        fallback.playBytes(bytes, 1.0, volume: volume.toDouble()),
    onStopFallback: fallback.stop,
    onError: (err, st) {
      unawaited(
        logger.error(
          'Low-latency dictation SFX playback failed',
          err,
        ),
      );
    },
  );
  coordinator.bindHandlers(
    onStopDictationSfx: () async {
      await player.stop();
      return const Ok<void, EchoError>(null);
    },
  );
  ref.onDispose(player.dispose);
  return player;
});

/// In-memory cache + low-latency asset playback callback for the 6 bundled dictation SFX sets.
final dictationSfxAssetPlayerProvider =
    Provider<Future<void> Function(String assetPath, int volume)>((ref) {
  final sfxPlayer = ref.watch(dictationSfxPlayerProvider);
  final coordinator = ref.watch(echoAudioFocusCoordinatorProvider);
  final logger = ref.watch(echoLoggerProvider);
  final cache = <String, Uint8List>{};
  final loading = <String, Future<Uint8List?>>{};

  Future<Uint8List?> loadAsset(String assetPath) {
    final existing = loading[assetPath];
    if (existing != null) return existing;
    final future = () async {
      try {
        final data = await rootBundle.load(assetPath);
        final bytes =
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        cache[assetPath] = bytes;
        return bytes;
      } catch (err) {
        unawaited(
          logger.error(
            'Failed to load SFX asset "$assetPath"',
            err,
          ),
        );
        return null;
      } finally {
        loading.remove(assetPath)?.ignore();
      }
    }();
    loading[assetPath] = future;
    return future;
  }

  return (String assetPath, int volume) async {
    if (volume <= 0 || assetPath.isEmpty) return;
    final focusRes = await coordinator.requestDictationSfx();
    if (focusRes.isErr) {
      unawaited(
        logger.error(
          'Dictation SFX audio focus denied: ${focusRes.errorOrNull!.message}',
          focusRes.errorOrNull!.cause,
        ),
      );
      return;
    }
    try {
      final cached = cache[assetPath];
      if (cached != null) {
        await sfxPlayer.playWavBytes(cached, volume, cacheKey: assetPath);
        return;
      }
      final bytes = await loadAsset(assetPath);
      if (bytes == null) return;
      await sfxPlayer.playWavBytes(bytes, volume, cacheKey: assetPath);
    } finally {
      coordinator.releaseChannel(AudioFocusChannel.dictationSfx);
    }
  };
});

/// Persisted series cover scraper toggle settings shared across Settings & Library.
final coverScraperSettingsProvider =
    StateProvider<CoverScraperSettings>((ref) => const CoverScraperSettings());

/// Composition-root registry containing all concrete subtitle search,
/// translation, and cover scraper adapters from `adapter_providers`.
final contentProviderRegistryProvider =
    Provider<ServiceProviderRegistry>((ref) {
  final db = ref.watch(echoDatabaseProvider);
  final registry = ServiceProviderRegistry();
  registerAllBuiltInContentProviders(
    registry,
    secretStore: DriftSecretStore(db: db),
    httpClient: ref.watch(vfsHttpClientProvider),
  );
  return registry;
});

/// Concrete cover scraping & poster image downloader reusing the root HTTP seam.
final coverScraperServiceProvider = Provider<CoverScraperService>((ref) {
  return CoverScraperService(
    httpClient: ref.watch(vfsHttpClientProvider),
  );
});

/// Optional ledger-backed container cover replacer wired only when
/// [SqliteStorageBundle] is mounted.
typedef SeriesCoverLedgerReplacer = Future<Result<String?, EchoError>> Function({
  required String containerId,
  required Uint8List bytes,
  required String mimeType,
  required String extension,
});

final seriesCoverLedgerReplacerProvider =
    Provider<SeriesCoverLedgerReplacer?>((ref) => null);

/// Shared loopback HTTP Range proxy so `media_kit` (`libmpv`) can play and
/// seek authenticated SMB streams identically on Windows and iOS/iPadOS.
final localVfsStreamProxyProvider = Provider<LocalVfsStreamProxy>((ref) {
  final logger = ref.watch(echoLoggerProvider);
  final proxy = LocalVfsStreamProxy(
    onRequestError: (error, _) {
      unawaited(logger.error('Loopback stream proxy error', error));
    },
    onDiagnostic: (event) {
      unawaited(logger.info('[SMB_DIAG] $event'));
    },
  );
  ref.onDispose(() {
    unawaited(proxy.dispose());
  });
  return proxy;
});

/// Optional hook wired by the composition root to evict idle pooled SMB
/// connections after OS background/screen-lock suspension so foreground
/// recovery opens a fresh TCP socket immediately instead of stalling on a
/// half-open socket.
final smbEvictIdleSessionsProvider =
    Provider<Future<void> Function()?>((ref) => null);

/// Playback callback wired into [DictationTabView] and [FlashcardsView].
final casAudioPlayBytesProvider =
    Provider<Future<void> Function(Uint8List m4aBytes, double speed)>((ref) {
  final player = ref.watch(casAudioBytesPlayerProvider);
  final coordinator = ref.watch(echoAudioFocusCoordinatorProvider);
  final logger = ref.watch(echoLoggerProvider);
  return (bytes, speed) async {
    final focusRes = await coordinator.requestCasPlayback();
    if (focusRes.isErr) {
      unawaited(
        logger.error(
          'CAS playback audio focus denied: ${focusRes.errorOrNull!.message}',
          focusRes.errorOrNull!.cause,
        ),
      );
      return;
    }
    await player.playBytes(bytes, speed);
  };
});

/// Thin decorator routing main playback start/pause/natural-stop transitions
/// through [AudioFocusCoordinator] without recursion in `onPauseMainPlayback`.
final class _CoordinatedMediaEngine implements IMediaEngine {
  _CoordinatedMediaEngine({
    required IMediaEngine inner,
    required AudioFocusCoordinator coordinator,
  })  : _inner = inner,
        _coordinator = coordinator {
    _stateSub = _inner.stateStream.listen((next) {
      if (!next.isPlaying) {
        _coordinator.releaseChannel(AudioFocusChannel.mainPlayback);
      }
    });
  }

  final IMediaEngine _inner;
  final AudioFocusCoordinator _coordinator;
  StreamSubscription<MediaPlaybackState>? _stateSub;

  @override
  MediaPlaybackState get currentState => _inner.currentState;

  @override
  Stream<MediaPlaybackState> get stateStream => _inner.stateStream;

  @override
  Stream<Duration> get positionStream => _inner.positionStream;

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) =>
      _inner.open(
        uri,
        initialPosition: initialPosition,
        httpHeaders: httpHeaders,
      );

  @override
  Future<Result<void, EchoError>> play() async {
    final focusRes = await _coordinator.requestMainPlayback();
    if (focusRes.isErr) {
      return focusRes;
    }
    return _inner.play();
  }

  @override
  Future<Result<void, EchoError>> pause() {
    _coordinator.releaseChannel(AudioFocusChannel.mainPlayback);
    return _inner.pause();
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) =>
      _inner.seek(position);

  @override
  Future<Result<void, EchoError>> setRate(double rate) => _inner.setRate(rate);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) =>
      _inner.selectAudioTrack(trackId);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) =>
      _inner.setAbLoop(start, end);

  @override
  Future<Result<void, EchoError>> clearAbLoop() => _inner.clearAbLoop();

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) =>
      _inner.captureCurrentFrame(maxWidth: maxWidth);

  @override
  Future<void> dispose() async {
    await _stateSub?.cancel();
    _stateSub = null;
    await _inner.dispose();
  }
}

/// Wires root database, CAS store, logger, settings callbacks, and event bus into
/// all feature packages in a single top-level [ProviderScope].
List<Override> buildRootProviderOverrides({
  EchoDatabase? database,
  SqliteStorageBundle? storageBundle,
  BackgroundTaskCenterPort? backgroundTaskCenter,
  StudyLibraryId? initialActiveLibraryId,
  LanguagePackRegistry? languagePackRegistry,
  Map<StudyLibraryId, DictionaryPort>? dictionaryAdaptersByLanguage,
  BasicLexiconGlossPort? basicLexiconGlossPort,
  Map<StudyLibraryId, BasicLexiconMetadata>? basicLexiconMetadataByLanguage,
  LanguageBlindAdapterRegistry? languageBlindAdapterRegistry,
  LanguageResourcePackPort? languageResourcePackPort,
  LemmaDifficultyPort? lemmaDifficultyPort,
  ContextSenseResolverPort? contextSenseResolverPort,
  ContextGlossPort? contextGlossPort,
  CueGlossBatchExecutor? cueGlossBatchExecutor,
  bool enableCandidateSemanticPack = false,
  DomainEventBus? eventBus,
  Directory? storageRoot,
  CoreEnDictionary? coreEnDictionary,
  SqliteBaseEnLexiconBackend? baseEnLexicon,
  EchoLogger? logger,
  AssetStringLoader? assetStringLoader,
  IMediaEngine? mediaEngine,
  PlaybackTransportPort? playbackTransport,
  FrameThumbnailPort? frameThumbnailPort,
  AudioExtractionPort? audioExtractionPort,
  DeviceMediaControlPort? deviceMediaControlPort,
  ClipTimelineStrategy? clipTimelineStrategy,
  MediaMetadataProbe? mediaMetadataProbe,
  LocalSubtitlePicker? localSubtitlePicker,
  LocalMediaPicker? localMediaPicker,
  LocalFolderPicker? localFolderPicker,
  LocalGalleryPicker? localGalleryPicker,
  PronunciationSpeaker? pronunciationSpeaker,
  AudioExtractor? audioExtractor,
  ReviewSchedulerPort? reviewScheduler,
  http.Client? vfsHttpClient,
  ServiceProviderRegistry? contentProviderRegistry,
  SmbTransport? smbTransport,
  SecurityBookmarkService? securityBookmarkService,
  AudioSessionPlatformBridge? audioSessionBridge,
  ShadowAudioRecorder? shadowAudioRecorder,
  Future<void> Function(Uint8List m4aBytes, double speed)? onPlayCasAudioBytes,
  bool animateDictationBreathing = true,
  ThemeMode? initialThemeMode,
  String? initialStyleId,
  Locale? initialLocale,
  String? initialNativeLanguageCode,
  DictationSfxSettings? initialDictationSfx,
  CefrLevel? initialCefrLevel,
  VocabRecognitionPrefs? initialVocabPrefs,
  CoverScraperSettings? initialCoverScraperSettings,
  StudyPlaybackSettings? initialStudyPlayback,
  bool onboardingCompleted = true,
  bool seedBundledDemo = true,
  Future<List<InternetAddress>> Function(String host)? outboundDnsLookup,
  HostOperatingSystem? hostOs,
  DeviceFormFactor? hostFormFactor,
  DevicePreviewOverride? initialDebugDeviceOverride,
  void Function(PlaybackTransportPort adapter)? onOwnedPlaybackTransportCreated,
  void Function(FrameThumbnailPort adapter)? onOwnedFrameThumbnailPortCreated,
}) {
  final effectiveBookmarks =
      securityBookmarkService ?? PlatformSecurityBookmarkService();
  final effectiveClipStrategy =
      clipTimelineStrategy ?? const MagneticClipTimelineStrategy();
  final hasExplicitMetadataProbe = mediaMetadataProbe != null;
  final fallbackMetadataProbe = mediaMetadataProbe ??
      const UnavailableMediaMetadataProbe();

  final SemanticResourcePackManager? defaultPackManager =
      (storageBundle != null && languageResourcePackPort == null)
          ? SemanticResourcePackManager(
              packsRootDir: storageBundle.paths.semanticResourcePacksDir,
              maxExpandedBytes: enableCandidateSemanticPack
                  ? kSemanticPackTier1MaxExpandedBytes
                  : kSemanticPackDefaultMaxExpandedBytes,
              isolatedDirs: <Directory>[
                storageBundle.paths.persistentAssetsRootDir,
                storageBundle.paths.sharedDownloadsDir,
              ],
              // Never pre-create unused study_<lang>.sqlite files when
              // uninstalling an unsupported or never-opened language.
              onClearCueGlossCache: (StudyLibraryId lang) async {
                if (!storageBundle.lifecycle.isLibraryOpen(lang) &&
                    !await storageBundle.paths.studyDbFile(lang).exists()) {
                  return const Ok<int, EchoError>(0);
                }
                return storageBundle.cueGlossCache.deleteAllForLibrary(lang);
              },
            )
          : null;
  final LanguageResourcePackPort? effectivePackPort =
      languageResourcePackPort ?? defaultPackManager;
  // ADR-0010: Auto-detect enhanced semantic pack capability without a user
  // strategy gate whenever a SemanticResourcePackManager is active.
  final SemanticResourcePackManager? activePackManager =
      effectivePackPort is SemanticResourcePackManager
          ? effectivePackPort
          : null;
  final effectiveBlindAdapters =
      languageBlindAdapterRegistry ?? LanguageBlindAdapterRegistry.defaults();

  return <Override>[
    languagePackRegistryProvider.overrideWithValue(
      languagePackRegistry ?? LanguagePackRegistry.defaults(),
    ),
    dictionaryPortProvider.overrideWith((ref) {
      final adapters = dictionaryAdaptersByLanguage ??
          <StudyLibraryId, DictionaryPort>{
            StudyLibraryId.en: baseEnLexicon != null
                ? BaseEnLexiconPortAdapter(baseEnLexicon)
                : throw StateError(
                    'baseEnLexicon must be supplied to the composition root when '
                    'dictionaryAdaptersByLanguage is not overridden.',
                  ),
          };
      return LanguageRoutingDictionaryPort(
        registry: ref.watch(languagePackRegistryProvider),
        adaptersByLanguage: adapters,
      );
    }),
    basicLexiconGlossPortProvider.overrideWith((ref) {
      if (basicLexiconGlossPort != null) return basicLexiconGlossPort;
      final dictPort = ref.watch(dictionaryPortProvider);
      final registry = ref.watch(languagePackRegistryProvider);
      final Map<StudyLibraryId, BasicLexiconMetadata> metadata;
      if (basicLexiconMetadataByLanguage != null) {
        metadata = basicLexiconMetadataByLanguage;
      } else if (dictionaryAdaptersByLanguage != null) {
        metadata = <StudyLibraryId, BasicLexiconMetadata>{
          for (final lang in dictionaryAdaptersByLanguage.keys)
            lang: BasicLexiconMetadata(
              lexiconId: '${lang.value}-basic-lexicon',
              version: '1',
            ),
        };
      } else if (baseEnLexicon != null) {
        metadata = <StudyLibraryId, BasicLexiconMetadata>{
          StudyLibraryId.en: BasicLexiconMetadata(
            lexiconId: baseEnLexicon.packId.isNotEmpty
                ? baseEnLexicon.packId
                : 'echo-en-base-lexicon-v1',
            version: baseEnLexicon.packVersion.isNotEmpty
                ? baseEnLexicon.packVersion
                : '1.0.0',
          ),
        };
      } else {
        metadata = const <StudyLibraryId, BasicLexiconMetadata>{};
      }
      return DictionaryBasicGlossAdapter(
        dictionaryPort: dictPort,
        registry: registry,
        lexiconMetadataByLanguage: metadata,
      );
    }),
    clipTimelineStrategyProvider.overrideWithValue(effectiveClipStrategy),
    reviewSchedulerPortProvider.overrideWithValue(
      reviewScheduler ?? const FsrsReviewScheduler(),
    ),
    frameThumbnailPortProvider.overrideWith((ref) {
      if (frameThumbnailPort != null) return frameThumbnailPort;
      // Keep iOS bounded to 1 pooled headless thumbnail worker (main player +
      // 1 worker instead of 4 concurrent libmpv/TextureSW instances), preventing
      // native memory/teardown contention during rapid source switches (#131).
      final isIos = (hostOs ?? ref.watch(hostOperatingSystemProvider)) ==
          HostOperatingSystem.ios;
      final adapter = MediaKitFrameThumbnailAdapter(
        workerCount: isIos ? 1 : 3,
      );
      onOwnedFrameThumbnailPortCreated?.call(adapter);
      ref.onDispose(() {
        unawaited(adapter.dispose());
      });
      return adapter;
    }),
    if (playbackTransport != null)
      playbackTransportPortProvider.overrideWithValue(playbackTransport)
    else if (mediaEngine == null)
      playbackTransportPortProvider.overrideWith((ref) {
        final logger = ref.watch(echoLoggerProvider);
        final adapter = MediaKitEngineAdapter(
          thumbnailPort: ref.watch(frameThumbnailPortProvider),
          onRecoverableLog: (log) {
            unawaited(
              logger.warn(
                'mpv recoverable [${log.prefix.trim()}]: ${log.text.trim()}',
              ),
            );
          },
          onDiagnostic: (event) {
            unawaited(logger.info('[SMB_DIAG] $event'));
          },
        );
        onOwnedPlaybackTransportCreated?.call(adapter);
        ref.onDispose(() {
          unawaited(adapter.dispose());
        });
        return adapter;
      }),
    audioExtractionPortProvider.overrideWith((ref) {
      if (audioExtractionPort != null) return audioExtractionPort;
      final root = ref.watch(appStorageRootProvider);
      final streamProxy = ref.watch(localVfsStreamProxyProvider);
      return PlatformAudioExtractor(
        tempDirectory: root != null
            ? Directory('${root.path}${Platform.pathSeparator}TempCache')
            : null,
        bookmarkService: effectiveBookmarks,
        loopbackUriRefresher: (rawUri, {bool forceRebind = false}) async {
          final parsed = Uri.tryParse(rawUri);
          if (parsed == null ||
              parsed.scheme != 'http' ||
              parsed.host != '127.0.0.1') {
            return rawUri;
          }
          if (!streamProxy.isRegisteredUri(parsed)) {
            final segs = parsed.pathSegments;
            final looksLikeProxy = segs.length >= 2 &&
                RegExp(r'^[0-9a-f]{32}$').hasMatch(segs[0]) &&
                RegExp(r'^\d+$').hasMatch(segs[1]);
            return looksLikeProxy ? null : rawUri;
          }
          final refreshed = await streamProxy.resolveOrRebindUri(
            parsed,
            forceRebind: forceRebind,
          );
          return refreshed?.toString();
        },
      ).port;
    }),
    videoSurfaceWidgetBuilderProvider.overrideWithValue(
      (context, surface, overlayBuilder) => buildMediaKitVideoSurface(
        context,
        surface as VideoRenderSurface,
        overlayBuilder,
      ),
    ),
    playerVideoRenderSurfaceProvider.overrideWith((ref) {
      if (mediaEngine != null && playbackTransport == null) return null;
      return ref.watch(playbackTransportPortProvider).renderSurface;
    }),
    playerPlaybackTransportProvider.overrideWith((ref) {
      if (mediaEngine != null && playbackTransport == null) return null;
      return ref.watch(playbackTransportPortProvider);
    }),
    deviceMediaControlPortProvider.overrideWithValue(
      deviceMediaControlPort ?? MethodChannelDeviceMediaControlPort(),
    ),
    playerDeviceMediaControlPortProvider.overrideWith(
      (ref) => ref.watch(deviceMediaControlPortProvider),
    ),
    if (storageBundle != null)
      playerTrackAndSkipPersistenceProvider.overrideWith(
        (ref) => LibraryTrackAndSkipPersistenceAdapter(
          libraryId: ref.watch(activeStudyLibraryIdProvider),
          mediaLibrary: ref.watch(mediaLibraryPortProvider),
          containerAndGroup: ref.watch(containerAndGroupPortProvider),
        ),
      ),
    if (hostOs != null) hostOperatingSystemProvider.overrideWithValue(hostOs),
    if (hostFormFactor != null)
      hostDeviceFormFactorProvider.overrideWithValue(hostFormFactor),
    if (initialDebugDeviceOverride != null)
      settingsDebugDevicePreviewProvider
          .overrideWith((_) => initialDebugDeviceOverride),
    smbEnableWindowsUncProvider.overrideWith(
      (ref) =>
          ref.watch(hostOperatingSystemProvider) == HostOperatingSystem.windows,
    ),
    settingsIsDesktopPlatformProvider.overrideWith(
      (ref) => ref.watch(hostOperatingSystemProvider) != HostOperatingSystem.ios,
    ),
    if (database != null) ...<Override>[
      echoDatabaseProvider.overrideWithValue(database),
      echoCasAssetStoreProvider.overrideWith(
        (ref) => ref.watch(_legacyEchoCasAssetStoreProvider),
      ),
    ],
    if (storageBundle != null) ...<Override>[
      globalStoragePortProvider.overrideWithValue(storageBundle.globalStorage),
      studyLibraryLifecyclePortProvider
          .overrideWithValue(storageBundle.lifecycle),
      mediaLibraryPortProvider.overrideWithValue(storageBundle.mediaLibrary),
      containerAndGroupPortProvider
          .overrideWithValue(storageBundle.containerAndGroup),
      learningRecordPortProvider
          .overrideWithValue(storageBundle.learningRecords),
      assetLedgerPortProvider.overrideWithValue(storageBundle.assetLedger),
      smartDeletePortProvider.overrideWithValue(storageBundle.smartDelete),
      personalFamiliarityStorePortProvider.overrideWith(
        (ref) => NotifyingPersonalFamiliarityStorePort(
          delegate: storageBundle.personalFamiliarity,
          onMutated: () {
            try {
              ref.read(personalFamiliarityRevisionProvider.notifier).state++;
            } catch (_) {
              // Container already disposed.
            }
          },
        ),
      ),
      cueGlossCachePortProvider.overrideWithValue(storageBundle.cueGlossCache),
    ],
    if (effectivePackPort != null) ...<Override>[
      languageResourcePackPortProvider.overrideWithValue(effectivePackPort),
      lemmaDifficultyPortProvider.overrideWithValue(
        lemmaDifficultyPort ??
            (activePackManager != null
                ? SemanticPackLayer0DifficultyAdapter(
                    packManager: activePackManager,
                  )
                : const UnavailableLemmaDifficultyPort()),
      ),
      contextSenseResolverPortProvider.overrideWithValue(
        contextSenseResolverPort ??
            (activePackManager != null
                ? SemanticPackTier1SenseResolverAdapter(
                    packManager: activePackManager,
                  )
                : const UnavailableContextSenseResolverPort()),
      ),
      contextGlossPortProvider.overrideWith(
        (ref) {
          if (contextGlossPort != null) return contextGlossPort;
          final pipeline = BlindGlossPipeline(
            packPort: ref.watch(languageResourcePackPortProvider),
            difficultyPort: ref.watch(lemmaDifficultyPortProvider),
            senseResolver: ref.watch(contextSenseResolverPortProvider),
            basicLexiconPort: ref.watch(basicLexiconGlossPortProvider),
            adapterRegistry: effectiveBlindAdapters,
            lemmatizer: _pureBlindGlossLemmatizer,
          );
          if (activePackManager != null) {
            return ScopedSemanticPackContextGlossPort(
              packManager: activePackManager,
              delegate: pipeline,
            );
          }
          return pipeline;
        },
      ),
      if (cueGlossBatchExecutor != null)
        cueGlossBatchExecutorProvider.overrideWithValue(cueGlossBatchExecutor)
      else
        cueGlossBatchExecutorProvider.overrideWith((ref) {
          final diskLexiconPath = baseEnLexicon?.sourceFilePath;
          final canUseIsolateWorker = dictionaryAdaptersByLanguage == null &&
              basicLexiconGlossPort == null &&
              contextGlossPort == null &&
              lemmaDifficultyPort == null &&
              contextSenseResolverPort == null &&
              (diskLexiconPath != null && diskLexiconPath.isNotEmpty);
          if (canUseIsolateWorker) {
            final executor = IsolateCueGlossExecutor<UniversalGlossWorkerConfig>(
              factory: buildUniversalGlossWorker,
              config: UniversalGlossWorkerConfig(
                packsRootPath: activePackManager?.packsRootDir.path,
                maxExpandedBytes: activePackManager?.maxExpandedBytes ??
                    kSemanticPackDefaultMaxExpandedBytes,
                enBaseDictPath: diskLexiconPath,
                enBaseLexiconOverlayPath:
                    baseEnLexicon?.isolatedOctanoveCsvPath,
                enBaseLexiconId: baseEnLexicon!.packId.isNotEmpty
                    ? baseEnLexicon.packId
                    : 'echo-en-base-lexicon-v1',
                enBaseLexiconVersion: baseEnLexicon.packVersion.isNotEmpty
                    ? baseEnLexicon.packVersion
                    : '1.0.0',
              ),
            );
            ref.onDispose(() {
              unawaited(executor.dispose());
            });
            return executor;
          }
          final executor =
              InProcessCueGlossExecutor(ref.watch(contextGlossPortProvider));
          ref.onDispose(() {
            unawaited(executor.dispose());
          });
          return executor;
        }),
      playerBlindGlossPackAvailabilityProvider.overrideWith(
        (ref) {
          final capability = ref.watch(activeGlossCapabilityProvider);
          final glossLang =
              LanguageTag.parse(ref.watch(settingsNativeLanguageProvider))
                  .valueOrNull;
          final userLevel = ObjectiveCefrLevel.tryParse(
                ref.watch(activeCefrLevelProvider).label,
              ) ??
              ObjectiveCefrLevel.b1;
          final famRev = ref.watch(personalFamiliarityRevisionProvider);
          return _resolveEffectiveBlindGlossAvailability(
            capability: capability,
            glossLanguage: glossLang,
            userLevel: userLevel,
            familiarityRevision: famRev,
          );
        },
      ),
      playerBlindGlossGlossLanguageProvider.overrideWith(
        (ref) => LanguageTag.parse(ref.watch(settingsNativeLanguageProvider))
            .valueOrNull,
      ),
      playerBlindGlossPreAnalyzerProvider.overrideWith(
        (ref) => ref.watch(blindGlossPreAnalyzerProvider),
      ),
      settingsBlindGlossPackAvailabilityProvider.overrideWith(
        (ref) {
          final capability = ref.watch(activeGlossCapabilityProvider);
          final glossLang =
              LanguageTag.parse(ref.watch(settingsNativeLanguageProvider))
                  .valueOrNull;
          final userLevel = ObjectiveCefrLevel.tryParse(
                ref.watch(activeCefrLevelProvider).label,
              ) ??
              ObjectiveCefrLevel.b1;
          final famRev = ref.watch(personalFamiliarityRevisionProvider);
          return _resolveEffectiveBlindGlossAvailability(
            capability: capability,
            glossLanguage: glossLang,
            userLevel: userLevel,
            familiarityRevision: famRev,
          );
        },
      ),
    ],
    if (storageBundle == null &&
        languageResourcePackPort == null &&
        lemmaDifficultyPort != null)
      lemmaDifficultyPortProvider.overrideWithValue(lemmaDifficultyPort),
    if (storageBundle == null &&
        languageResourcePackPort == null &&
        contextSenseResolverPort != null)
      contextSenseResolverPortProvider
          .overrideWithValue(contextSenseResolverPort),
    if (storageBundle == null &&
        languageResourcePackPort == null &&
        contextGlossPort != null)
      contextGlossPortProvider.overrideWithValue(contextGlossPort),
    if (storageBundle == null &&
        languageResourcePackPort == null &&
        cueGlossBatchExecutor != null)
      cueGlossBatchExecutorProvider.overrideWithValue(cueGlossBatchExecutor),
    if (backgroundTaskCenter != null)
      backgroundTaskCenterProvider.overrideWithValue(backgroundTaskCenter)
    else if (storageBundle != null)
      backgroundTaskCenterProvider.overrideWith((ref) {
        final manager = BackgroundTaskManager(
          mediaLibrary: ref.watch(mediaLibraryPortProvider),
          learningRecords: ref.watch(learningRecordPortProvider),
          eventBus: ref.watch(domainEventBusProvider),
        );
        ref.onDispose(() {
          unawaited(manager.dispose());
        });
        return manager;
      }),
    if (initialActiveLibraryId != null) ...<Override>[
      activeStudyLibraryIdProvider.overrideWith(
        (_) => initialActiveLibraryId,
      ),
      dictationActiveLanguageProvider.overrideWith(
        (_) => initialActiveLibraryId.value,
      ),
    ],
    if (eventBus != null) domainEventBusProvider.overrideWithValue(eventBus),
    if (storageRoot != null)
      appStorageRootProvider.overrideWithValue(storageRoot),
    if (baseEnLexicon != null)
      coreEnDictionaryProvider.overrideWith((ref) {
        final dict = CoreEnDictionary.withBackend(baseEnLexicon);
        ref.onDispose(dict.dispose);
        return dict;
      })
    else if (coreEnDictionary != null)
      coreEnDictionaryProvider.overrideWithValue(coreEnDictionary)
    else
      coreEnDictionaryProvider.overrideWith((ref) {
        final dict = CoreEnDictionary.inMemory();
        ref.onDispose(dict.dispose);
        return dict;
      }),
    if (logger != null) echoLoggerProvider.overrideWithValue(logger),
    if (assetStringLoader != null)
      assetStringLoaderProvider.overrideWithValue(assetStringLoader)
    else
      assetStringLoaderProvider.overrideWithValue(rootBundle.loadString),
    playerMediaEngineProvider.overrideWith((ref) {
      final coordinator = ref.watch(echoAudioFocusCoordinatorProvider);
      final raw = mediaEngine ??
          TransportMediaEngineBridge(ref.watch(playbackTransportPortProvider));
      final ownsRaw = mediaEngine == null;
      coordinator.bindHandlers(
        onPauseMainPlayback: () => raw.pause(),
      );
      final wrapped = _CoordinatedMediaEngine(
        inner: raw,
        coordinator: coordinator,
      );
      ref.onDispose(() {
        if (ownsRaw) {
          unawaited(raw.dispose());
        }
      });
      return wrapped;
    }),
    onboardingCompletedProvider.overrideWith((_) => onboardingCompleted),
    if (initialThemeMode != null) ...<Override>[
      themeModeProvider.overrideWith((_) => initialThemeMode),
      settingsThemeModeProvider.overrideWith((_) => initialThemeMode),
    ],
    if (initialStyleId != null) ...<Override>[
      styleIdProvider.overrideWith((_) => initialStyleId),
      settingsStyleIdProvider.overrideWith((_) => initialStyleId),
    ],
    if (initialLocale != null) ...<Override>[
      localeProvider.overrideWith((_) => initialLocale),
      settingsLocaleProvider.overrideWith((_) => initialLocale),
    ],
    if (initialNativeLanguageCode != null)
      settingsNativeLanguageProvider.overrideWith(
        (_) => initialNativeLanguageCode,
      ),
    if (initialDictationSfx != null) ...<Override>[
      settingsDictationSfxProvider.overrideWith((_) => initialDictationSfx),
      dictationSfxSettingsProvider.overrideWith((_) => initialDictationSfx),
    ],
    dictationSfxPlayAssetProvider.overrideWith(
      (ref) => ref.watch(dictationSfxAssetPlayerProvider),
    ),
    settingsPlaySfxAssetProvider.overrideWith(
      (ref) => ref.watch(dictationSfxAssetPlayerProvider),
    ),
    settingsOnDictationSfxChangedProvider.overrideWith(
      (ref) => (next) {
        ref.read(dictationSfxSettingsProvider.notifier).state = next;
      },
    ),
    if (initialCefrLevel != null) ...<Override>[
      activeCefrLevelProvider.overrideWith((_) => initialCefrLevel),
      settingsCefrLevelProvider.overrideWith((_) => initialCefrLevel),
      dictationCefrLevelProvider.overrideWith((_) => initialCefrLevel),
    ],
    if (initialVocabPrefs != null) ...<Override>[
      vocabRecognitionPrefsProvider.overrideWith((_) => initialVocabPrefs),
      settingsVocabPrefsProvider.overrideWith((_) => initialVocabPrefs),
    ],
    if (initialCoverScraperSettings != null) ...<Override>[
      coverScraperSettingsProvider.overrideWith(
        (_) => initialCoverScraperSettings,
      ),
      settingsCoverScraperProvider.overrideWith(
        (_) => initialCoverScraperSettings,
      ),
    ],
    if (initialStudyPlayback != null) ...<Override>[
      playerAutoPauseOnWordTapProvider.overrideWith(
        (_) => initialStudyPlayback.autoPauseOnWordTap,
      ),
      playerBackgroundPlaybackProvider.overrideWith(
        (_) => initialStudyPlayback.backgroundPlayback,
      ),
    ],
    if (onPlayCasAudioBytes != null)
      casAudioPlayBytesProvider.overrideWith((ref) {
        final coordinator = ref.watch(echoAudioFocusCoordinatorProvider);
        final logger = ref.watch(echoLoggerProvider);
        return (bytes, speed) async {
          final focusRes = await coordinator.requestCasPlayback();
          if (focusRes.isErr) {
            unawaited(
              logger.error(
                'CAS playback audio focus denied: ${focusRes.errorOrNull!.message}',
                focusRes.errorOrNull!.cause,
              ),
            );
            return;
          }
          try {
            await onPlayCasAudioBytes(bytes, speed);
          } finally {
            coordinator.releaseChannel(AudioFocusChannel.casPlayback);
          }
        };
      }),
    playerPlayAudioBytesProvider.overrideWith(
      (ref) => ref.watch(casAudioPlayBytesProvider),
    ),
    playerPlayAudioBytesWithResultProvider.overrideWith((ref) {
      final player = ref.watch(casAudioBytesPlayerProvider);
      final coordinator = ref.watch(echoAudioFocusCoordinatorProvider);
      final logger = ref.watch(echoLoggerProvider);
      return (bytes, speed) async {
        final focusRes = await coordinator.requestCasPlayback();
        if (focusRes.isErr) {
          final err = focusRes.errorOrNull!;
          unawaited(
            logger.error(
              'CAS cue playback audio focus denied: ${err.message}',
              err.cause,
            ),
          );
          return Err<void, EchoError>(err);
        }
        if (onPlayCasAudioBytes != null) {
          try {
            await onPlayCasAudioBytes(bytes, speed);
            return const Ok<void, EchoError>(null);
          } catch (e) {
            return Err<void, EchoError>(
              EchoError(
                code: EchoErrorCode.unknown,
                message: '播放当前句原声失败：$e',
                cause: e,
              ),
            );
          } finally {
            coordinator.releaseChannel(AudioFocusChannel.casPlayback);
          }
        }
        try {
          return await player.playBytesWithResult(bytes, speed);
        } finally {
          coordinator.releaseChannel(AudioFocusChannel.casPlayback);
        }
      };
    }),
    playerStopAudioBytesProvider.overrideWith(
      (ref) => ref.watch(casAudioBytesPlayerProvider).stop,
    ),
    playerPauseAudioBytesProvider.overrideWith(
      (ref) => ref.watch(casAudioBytesPlayerProvider).pause,
    ),
    playerResumeAudioBytesProvider.overrideWith(
      (ref) => ref.watch(casAudioBytesPlayerProvider).resume,
    ),
    playerAudioBytesCompletedStreamProvider.overrideWith(
      (ref) => ref.watch(casAudioBytesPlayerProvider).completedStream,
    ),
    playerAudioExtractionPortProvider.overrideWith(
      (ref) => ref.watch(audioExtractionPortProvider),
    ),
    dictationAnimateBreathingProvider.overrideWithValue(
      animateDictationBreathing,
    ),
    localSubtitlePickerProvider.overrideWithValue(
      localSubtitlePicker ?? platformSubtitlePicker,
    ),
    localMediaPickerProvider.overrideWithValue(
      localMediaPicker ?? platformMediaPicker,
    ),
    localFolderPickerProvider.overrideWithValue(
      localFolderPicker ?? platformFolderPicker,
    ),
    localGalleryPickerProvider.overrideWithValue(
      localGalleryPicker ?? platformGalleryPicker,
    ),
    if (vfsHttpClient != null)
      vfsHttpClientProvider.overrideWithValue(vfsHttpClient),
    if (contentProviderRegistry != null)
      contentProviderRegistryProvider.overrideWithValue(
        contentProviderRegistry,
      )
    else if (storageBundle != null && database == null)
      contentProviderRegistryProvider.overrideWith((ref) {
        final registry = ServiceProviderRegistry();
        registerAllBuiltInContentProviders(
          registry,
          secretStore: storageBundle.globalSecretStore,
          httpClient: ref.watch(vfsHttpClientProvider),
          dnsLookup: outboundDnsLookup,
        );
        return registry;
      })
    else if (outboundDnsLookup != null)
      contentProviderRegistryProvider.overrideWith((ref) {
        final db = ref.watch(echoDatabaseProvider);
        final registry = ServiceProviderRegistry();
        registerAllBuiltInContentProviders(
          registry,
          secretStore: DriftSecretStore(db: db),
          httpClient: ref.watch(vfsHttpClientProvider),
          dnsLookup: outboundDnsLookup,
        );
        return registry;
      }),
    if (storageBundle != null && database == null)
      seriesCoverLedgerReplacerProvider.overrideWith(
        (ref) => ({
          required String containerId,
          required Uint8List bytes,
          required String mimeType,
          required String extension,
        }) =>
            replaceContainerCoverWithLedger(
          libraryId: ref.read(activeStudyLibraryIdProvider),
          containerId: containerId,
          bytes: bytes,
          mimeType: mimeType,
          extension: extension,
          assetLedger: storageBundle.assetLedger,
          containers: storageBundle.containerAndGroup,
        ),
      ),
    playerServiceProviderRegistryProvider.overrideWith(
      (ref) => ref.watch(contentProviderRegistryProvider),
    ),
    playerSubtitleSearchAggregatorProvider.overrideWith(
      (ref) => SubtitleSearchAggregator(
        imdbResolver: HttpImdbIdResolver(
          httpClient: ref.watch(vfsHttpClientProvider),
          dnsLookup: outboundDnsLookup,
        ),
      ),
    ),
    if (smbTransport != null)
      smbTransportProvider.overrideWithValue(smbTransport),
    securityBookmarkServiceProvider.overrideWithValue(effectiveBookmarks),
    audioSessionBridgeProvider.overrideWith((ref) {
      if (audioSessionBridge != null) return audioSessionBridge;
      final native = MethodChannelAudioSessionBridge();
      ref.onDispose(() {
        unawaited(native.dispose());
      });
      return native;
    }),
    settingsAudioSessionBridgeProvider.overrideWith(
      (ref) => ref.watch(audioSessionBridgeProvider),
    ),
    settingsAudioFocusCoordinatorProvider.overrideWith(
      (ref) => ref.watch(echoAudioFocusCoordinatorProvider),
    ),
    audioFocusCoordinatorProvider.overrideWith(
      (ref) => ref.watch(echoAudioFocusCoordinatorProvider),
    ),
    shadowAudioRecorderProvider.overrideWith((ref) {
      if (shadowAudioRecorder != null) return shadowAudioRecorder;
      final recorder = PlatformShadowAudioRecorder();
      ref.onDispose(() {
        unawaited(recorder.dispose());
      });
      return recorder;
    }),
    audioExtractorProvider.overrideWith((ref) {
      if (audioExtractor != null) return audioExtractor;
      if (audioExtractionPort != null) {
        return AudioExtractionPortAdapter(audioExtractionPort);
      }
      final root = ref.watch(appStorageRootProvider);
      return PlatformAudioExtractor(
        tempDirectory: root != null
            ? Directory('${root.path}${Platform.pathSeparator}TempCache')
            : null,
        bookmarkService: effectiveBookmarks,
      );
    }),
    playerAudioEnvelopeExtractorProvider.overrideWith((ref) {
      final root = ref.watch(appStorageRootProvider);
      final streamProxy = ref.watch(localVfsStreamProxyProvider);
      final logger = ref.watch(echoLoggerProvider);
      return PlatformAudioEnvelopeExtractor(
        bookmarkService: effectiveBookmarks,
        cacheDirectory: root != null
            ? Directory('${root.path}${Platform.pathSeparator}TempCache')
            : null,
        onDiagnostic: (event) => unawaited(logger.info('[SMB_DIAG] $event')),
        loopbackUriRefresher: (rawUri, {bool forceRebind = false}) async {
          final parsed = Uri.tryParse(rawUri);
          if (parsed == null ||
              parsed.scheme != 'http' ||
              parsed.host != '127.0.0.1') {
            return rawUri;
          }
          if (!streamProxy.isRegisteredUri(parsed)) {
            // Distinguish an unregistered/expired loopback proxy URL
            // (`/<32-hex-token>/<numeric-id>/...`) from unrelated local HTTP
            // endpoints.
            final segs = parsed.pathSegments;
            final looksLikeProxy = segs.length >= 2 &&
                RegExp(r'^[0-9a-f]{32}$').hasMatch(segs[0]) &&
                RegExp(r'^\d+$').hasMatch(segs[1]);
            return looksLikeProxy ? null : rawUri;
          }
          final refreshed = await streamProxy.resolveOrRebindUri(
            parsed,
            forceRebind: forceRebind,
          );
          return refreshed?.toString();
        },
      );
    }),
    sourceExistsCheckProvider.overrideWith(
      (ref) => (scheme, uri, {String? bookmarkRef}) async {
        if (scheme == 'asset') return true;
        if (scheme == 'local') {
          final target = (bookmarkRef != null && bookmarkRef.isNotEmpty)
              ? bookmarkRef
              : uri;
          if (MediaSourceHandle.isManagedLocalReference(target)) {
            final existsRes = await effectiveBookmarks.exists(target);
            if (existsRes.isErr) {
              unawaited(
                ref.read(echoLoggerProvider).error(
                      'Security bookmark exists check failed for "$target": '
                      '${existsRes.errorOrNull!.message}',
                      existsRes.errorOrNull!.cause,
                    ),
              );
              return false;
            }
            return existsRes.valueOrNull ?? false;
          }
          return File(target).existsSync();
        }
        return true;
      },
    ),
    pronunciationSpeakerProvider.overrideWith((ref) {
      final coordinator = ref.watch(echoAudioFocusCoordinatorProvider);
      if (pronunciationSpeaker != null) {
        coordinator.bindHandlers(
          onStopDictionaryTts: () async {
            await pronunciationSpeaker.stop();
            return const Ok<void, EchoError>(null);
          },
        );
        return pronunciationSpeaker;
      }
      final speaker = PlatformPronunciationSpeaker(
        onBeforeSpeak: coordinator.requestDictionaryTts,
        onAfterStop: () =>
            coordinator.releaseChannel(AudioFocusChannel.dictionaryTts),
      );
      coordinator.bindHandlers(
        onStopDictionaryTts: () async {
          await speaker.stop();
          return const Ok<void, EchoError>(null);
        },
      );
      ref.onDispose(() {
        unawaited(speaker.stop());
      });
      return speaker;
    }),
    flashcardsPronunciationProvider.overrideWith(
      (ref) => ref.watch(pronunciationSpeakerProvider),
    ),
    dictationPronunciationProvider.overrideWith(
      (ref) => ref.watch(pronunciationSpeakerProvider),
    ),
    // Tab 1: Library
    librarySubtitleSnapshotPortProvider
        .overrideWith((ref) => ref.watch(echoSubtitleSnapshotPortProvider)),
    libraryEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
    libraryCasAssetStoreProvider
        .overrideWith((ref) => ref.watch(echoCasAssetStoreProvider)),
    subtitlePayloadStoreProvider.overrideWith(
      (ref) => DriftSubtitlePayloadStore(ref.watch(echoDatabaseProvider)),
    ),
    libraryRepositoryProvider.overrideWith(
      (ref) => LibraryRepository(
        db: ref.watch(echoDatabaseProvider),
        snapshotPort: ref.watch(echoSubtitleSnapshotPortProvider),
        activeLanguageCode: ref.watch(settingsActiveLanguageProvider),
        cefrLevel: ref.watch(activeCefrLevelProvider).label,
        sourceExistsCheck: ref.watch(sourceExistsCheckProvider),
        eventBus: ref.watch(domainEventBusProvider),
      ),
    ),
    smartDeleteServiceProvider.overrideWith(
      (ref) => SmartDeleteService(
        db: ref.watch(echoDatabaseProvider),
        casStore: ref.watch(_legacyEchoCasAssetStoreProvider),
        eventBus: ref.watch(domainEventBusProvider),
      ),
    ),
    demoSeederProvider.overrideWith(
      (ref) => DemoSeeder(
        db: ref.watch(echoDatabaseProvider),
        loadAssetString: ref.watch(assetStringLoaderProvider),
      ),
    ),
    libraryActiveLanguageCodeProvider.overrideWith(
      (ref) => ref.watch(settingsActiveLanguageProvider),
    ),
    libraryActiveLanguageNameProvider.overrideWith(
      (ref) {
        final code = ref.watch(settingsActiveLanguageProvider);
        return ref.watch(languagePackRegistryProvider).displayNameOrNull(code) ??
            code;
      },
    ),
    libraryActiveLevelLabelProvider.overrideWith((ref) {
      final code = ref.watch(settingsActiveLanguageProvider);
      final cefr = ref.watch(activeCefrLevelProvider);
      return ref
          .watch(languagePackRegistryProvider)
          .requireSummaryByCode(code)
          .displayLabelForCefr(cefr.label);
    }),
    seedBundledDemoProvider.overrideWithValue(seedBundledDemo),
    if (database != null)
      libraryMetadataBackfillerProvider.overrideWith((ref) {
        final db = ref.watch(echoDatabaseProvider);
        final casStore = ref.watch(_legacyEchoCasAssetStoreProvider);
        final probe = hasExplicitMetadataProbe
            ? fallbackMetadataProbe
            : (mediaEngine == null
                ? FrameThumbnailMetadataProbe(
                    thumbnailPort: ref.watch(frameThumbnailPortProvider),
                  )
                : fallbackMetadataProbe);
        return (
          LibraryEntry entry, {
          CancelToken? cancelToken,
          LibraryBackfillProgressCallback? onPartialUpdate,
        }) =>
            _backfillLibraryEntryMetadata(
              db: db,
              probe: probe,
              casStore: casStore,
              entry: entry,
              bookmarkService: effectiveBookmarks,
              scraper: ref.read(coverScraperServiceProvider),
              scraperSettings: ref.read(coverScraperSettingsProvider),
              contentRegistry: ref.read(contentProviderRegistryProvider),
              assetLedgerPort: storageBundle?.assetLedger,
              containerPort: storageBundle?.containerAndGroup,
              libraryId: storageBundle != null
                  ? ref.read(activeStudyLibraryIdProvider)
                  : null,
            );
      }),
    // Tab 4: Import
    importEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
    importCasAssetStoreProvider
        .overrideWith((ref) => ref.watch(echoCasAssetStoreProvider)),
    importRepositoryProvider.overrideWith(
      (ref) => ImportRepository(
        db: ref.watch(echoDatabaseProvider),
        bookmarkService: effectiveBookmarks,
        casStore: ref.watch(_legacyEchoCasAssetStoreProvider),
        metadataProbe: ref.watch(importMediaMetadataProbeProvider),
        eventBus: ref.watch(domainEventBusProvider),
        languagePackRegistry: ref.watch(languagePackRegistryProvider),
      ),
    ),
    remoteConnectionStoreProvider.overrideWith(
      (ref) => RemoteConnectionRepository(
        db: ref.watch(echoDatabaseProvider),
      ),
    ),
    podcastLibraryStoreProvider.overrideWith(
      (ref) => DriftPodcastLibraryStore(
        db: ref.watch(echoDatabaseProvider),
      ),
    ),
    importActiveLanguageCodeProvider.overrideWith(
      (ref) => ref.watch(settingsActiveLanguageProvider),
    ),
    importActiveLanguageNameProvider.overrideWith(
      (ref) {
        final code = ref.watch(settingsActiveLanguageProvider);
        return ref.watch(languagePackRegistryProvider).displayNameOrNull(code) ??
            code;
      },
    ),
    importMediaMetadataProbeProvider.overrideWith((ref) {
      if (hasExplicitMetadataProbe) return fallbackMetadataProbe;
      if (mediaEngine == null) {
        return FrameThumbnailMetadataProbe(
          thumbnailPort: ref.watch(frameThumbnailPortProvider),
        );
      }
      return fallbackMetadataProbe;
    }),
    vfsAdapterFactoryProvider.overrideWith((ref) {
      final client = ref.watch(vfsHttpClientProvider);
      final injectedSmb = ref.watch(smbTransportProvider);
      final isWindows = ref.watch(smbEnableWindowsUncProvider);
      return (config, credentials) {
        if (config.protocol == VfsProtocol.smb) {
          return SmbVfsAdapter(
            config: config,
            credentials: credentials,
            transport: injectedSmb,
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
    streamUrlValidatorProvider.overrideWith(
      (ref) => HttpStreamUrlValidator(
        httpClient: ref.watch(vfsHttpClientProvider),
        dnsLookup: outboundDnsLookup,
      ),
    ),
    rssFeedClientProvider.overrideWith(
      (ref) => HttpRssFeedClient(
        httpClient: ref.watch(vfsHttpClientProvider),
        dnsLookup: outboundDnsLookup,
      ),
    ),
    // Player
    subtitleRepositoryProvider
        .overrideWith((ref) => ref.watch(echoSubtitleRepositoryProvider)),
    playerSubtitleSnapshotPortProvider
        .overrideWith((ref) => ref.watch(echoSubtitleSnapshotPortProvider)),
    playerServiceProviderStoreProvider
        .overrideWith((ref) => ref.watch(serviceProviderStoreProvider)),
    playerProviderQuotaPortProvider
        .overrideWith((ref) => ref.watch(providerQuotaPortProvider)),
    playerMediaMetadataWritePortProvider
        .overrideWith((ref) => ref.watch(mediaMetadataWritePortProvider)),
    languageProfileServiceProvider.overrideWith(
      (ref) => DriftLanguageProfileService(
        db: ref.watch(echoDatabaseProvider),
        eventBus: ref.watch(domainEventBusProvider),
        languagePackRegistry: ref.watch(languagePackRegistryProvider),
      ),
    ),
    playerActiveLibraryIdProvider
        .overrideWith((ref) => ref.watch(activeStudyLibraryIdProvider)),
    if (storageBundle != null) ...<Override>[
      clipSaveDiagnosticSinkProvider.overrideWith((ref) {
        final logger = ref.watch(echoLoggerProvider);
        return (line) {
          unawaited(logger.info(line));
        };
      }),
      clipSaveTaskStoreProvider.overrideWith(
        (ref) => PersistentClipSaveTaskStore(
          globalStorage: storageBundle.globalStorage,
          storageRoot: ref.watch(appStorageRootProvider),
        ),
      ),
      clipSaveSourceResolverProvider.overrideWith((ref) {
        final mediaLibrary = ref.watch(mediaLibraryPortProvider);
        final remoteConnections = ref.watch(remoteConnectionStoreProvider);
        final vfsFactory = ref.watch(vfsAdapterFactoryProvider);
        final streamProxy = ref.watch(localVfsStreamProxyProvider);
        final preferUnc = ref.watch(smbEnableWindowsUncProvider);
        return (PersistedClipSaveTask task) async {
          final itemRes = await mediaLibrary.getMediaItem(
            task.libraryId,
            task.mediaId,
          );
          if (itemRes.isErr) {
            return Err<ClipSaveResolvedSource, EchoError>(itemRes.errorOrNull!);
          }
          final item = itemRes.valueOrNull;
          if (item == null) {
            return const Err<ClipSaveResolvedSource, EchoError>(
              EchoError(
                code: EchoErrorCode.fileMoved,
                message: '原媒体已移除，切片未能完成，请重试',
              ),
            );
          }
          final scheme = item.sourceScheme;
          final resolvedRes = await resolvePlayableMediaSource(
            scheme: scheme,
            sourceUri: item.sourceUri,
            title: item.title,
            sourceConnId: item.sourceConnId,
            bookmarkService: effectiveBookmarks,
            remoteConnectionStore: remoteConnections,
            vfsAdapterFactory: vfsFactory,
            streamProxy: streamProxy,
            preferWindowsUnc: preferUnc,
          );
          if (resolvedRes.isErr) {
            return Err<ClipSaveResolvedSource, EchoError>(
              resolvedRes.errorOrNull!,
            );
          }
          final resolved = resolvedRes.valueOrNull!;
          final handleRes = MediaSourceHandle.create(
            uri: resolved.uri,
            scheme: scheme,
            httpHeaders: resolved.httpHeaders,
            bookmarkRef: MediaSourceHandle.isManagedLocalReference(item.sourceUri)
                ? item.sourceUri
                : null,
          );
          if (handleRes.isErr) {
            await resolved.release();
            return Err<ClipSaveResolvedSource, EchoError>(
              handleRes.errorOrNull!,
            );
          }
          return Ok<ClipSaveResolvedSource, EchoError>(
            ClipSaveResolvedSource(
              source: handleRes.valueOrNull!,
              release: resolved.release,
            ),
          );
        };
      }),
      clipSaveDeferredDeleteExecutorProvider.overrideWith(
        (ref) => ({
          required StudyLibraryId libraryId,
          required String mediaId,
          required SmartDeleteMode mode,
        }) async {
          final res = await storageBundle.smartDelete.deleteMedia(
            libraryId,
            mediaId,
            mode,
          );
          return res.map((_) {});
        },
      ),
      clipSaveDeferredSeriesDeleteExecutorProvider.overrideWith(
        (ref) => ({
          required StudyLibraryId libraryId,
          required String containerId,
          required SmartDeleteMode mode,
        }) async {
          final res = await storageBundle.smartDelete.deleteSeries(
            libraryId,
            containerId,
            mode,
          );
          return res.map((_) {});
        },
      ),
      clipUseCaseProvider.overrideWith(
        (ref) {
          final logger = ref.watch(echoLoggerProvider);
          return ClipUseCase(
            audioExtractionPort: ref.watch(audioExtractionPortProvider),
            learningRecords: ref.watch(learningRecordPortProvider),
            eventBus: ref.watch(domainEventBusProvider),
            onTiming: ({
              required libraryId,
              required mediaId,
              required sourceScheme,
              required clipMs,
              required extractMs,
              required dbMs,
              required totalMs,
            }) {
              unawaited(
                logger.info(
                  '[E131_SAVE_COMMIT] lib=${libraryId.value} media=$mediaId '
                  'scheme=$sourceScheme clipMs=$clipMs extractMs=$extractMs '
                  'dbMs=$dbMs totalMs=$totalMs',
                ),
              );
            },
          );
        },
      ),
      clipSaveCoordinatorProvider.overrideWith((ref) {
        final useCase = ref.watch(clipUseCaseProvider);
        if (useCase == null) return null;
        final coordinator = ClipSaveCoordinator(
          useCase: useCase,
          taskStore: ref.watch(clipSaveTaskStoreProvider),
          sourceResolver: ref.watch(clipSaveSourceResolverProvider),
          deferredDeleteExecutor:
              ref.watch(clipSaveDeferredDeleteExecutorProvider),
          deferredSeriesDeleteExecutor:
              ref.watch(clipSaveDeferredSeriesDeleteExecutorProvider),
          onDiagnostic: ref.watch(clipSaveDiagnosticSinkProvider),
        );
        ref.onDispose(() {
          unawaited(coordinator.dispose());
        });
        return coordinator;
      }),
      sentenceFlashcardUseCaseProvider.overrideWith(
        (ref) => SentenceFlashcardUseCase(
          learningRecords: ref.watch(learningRecordPortProvider),
          eventBus: ref.watch(domainEventBusProvider),
        ),
      ),
    ],
    playerEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
    casAssetStoreProvider
        .overrideWith((ref) => ref.watch(echoCasAssetStoreProvider)),
    // Tab 3: Flashcards
    flashcardsAppSettingStoreProvider
        .overrideWith((ref) => ref.watch(appSettingStoreProvider)),
    flashcardRepositoryProvider.overrideWith(
      (ref) => DriftFlashcardRepository(
        db: ref.watch(echoDatabaseProvider),
        casStore: ref.watch(_legacyEchoCasAssetStoreProvider),
        eventBus: ref.watch(domainEventBusProvider),
        scheduler: ref.watch(reviewSchedulerPortProvider),
      ),
    ),
    flashcardsEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
    flashcardsCasAssetStoreProvider
        .overrideWith((ref) => ref.watch(echoCasAssetStoreProvider)),
    // Tab 2: Dictation
    dictationLibraryIdProvider
        .overrideWith((ref) => ref.watch(activeStudyLibraryIdProvider)),
    dictationLearningRecordPortProvider
        .overrideWith((ref) => ref.watch(learningRecordPortProvider)),
    dictationMediaLibraryPortProvider
        .overrideWith((ref) => ref.watch(mediaLibraryPortProvider)),
    dictationContainerAndGroupPortProvider
        .overrideWith((ref) => ref.watch(containerAndGroupPortProvider)),
    dictationStudyLibraryLifecyclePortProvider
        .overrideWith((ref) => ref.watch(studyLibraryLifecyclePortProvider)),
    dictationSubtitleSnapshotPortProvider
        .overrideWith((ref) => ref.watch(echoSubtitleSnapshotPortProvider)),
    dictationEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
    dictationCasAssetStoreProvider
        .overrideWith((ref) => ref.watch(echoCasAssetStoreProvider)),
    dictationDictionaryPortProvider
        .overrideWith((ref) => ref.watch(dictionaryPortProvider)),
    dictationGlossLanguageProvider.overrideWith(
      (ref) => LanguageTag.parse(ref.watch(settingsNativeLanguageProvider))
          .valueOrNull,
    ),
    // Tab 5: Profile & Settings
    settingsPortProvider.overrideWith(
      (ref) => SettingsRepository(
        db: ref.watch(echoDatabaseProvider),
        eventBus: ref.watch(domainEventBusProvider),
        languagePackRegistry: ref.watch(languagePackRegistryProvider),
      ),
    ),
    settingsStorageMaintenancePortProvider.overrideWith(
      (ref) => StorageMaintenanceService(
        db: ref.watch(echoDatabaseProvider),
        storageRoot: ref.watch(appStorageRootProvider),
      ),
    ),
    settingsProviderCatalogPortProvider.overrideWith(
      (ref) => DriftSettingsProviderCatalog(
        db: ref.watch(echoDatabaseProvider),
      ),
    ),
    settingsProviderReorderCallbackProvider.overrideWith(
      (ref) => (domain, ids) => ref
          .read(serviceProviderStoreProvider)
          .reorderDomainPriorities(domain, ids),
    ),
    settingsExportLogsProvider.overrideWith(
      (ref) => () {
        final root = ref.read(appStorageRootProvider);
        final logger = ref.read(echoLoggerProvider);
        final analyzer = ref.read(blindGlossPreAnalyzerProvider);
        logger.registerDiagnosticSummaryProvider(
          kBlindGlossDiagnosticSummaryKey,
          () => analyzer.diagnosticSummary.toDiagnosticLine(),
        );
        final base = root ?? logger.logDirectory.parent;
        return logger.exportSanitizedArchive(
          Directory('${base.path}${Platform.pathSeparator}exported_logs'),
        );
      },
    ),
    settingsEventBusProvider
        .overrideWith((ref) => ref.watch(domainEventBusProvider)),
    settingsFeatureFlagsProvider
        .overrideWith((ref) => ref.watch(featureFlagsProvider)),
    settingsLoggerProvider.overrideWith((ref) => ref.watch(echoLoggerProvider)),
    settingsOnThemeModeChangedProvider.overrideWith(
      (ref) => (mode) => ref.read(themeModeProvider.notifier).state = mode,
    ),
    settingsOnStyleIdChangedProvider.overrideWith(
      (ref) => (styleId) => ref.read(styleIdProvider.notifier).state = styleId,
    ),
    settingsOnLocaleChangedProvider.overrideWith(
      (ref) => (locale) => ref.read(localeProvider.notifier).state = locale,
    ),
    settingsOnCefrChangedProvider.overrideWith(
      (ref) => (cefr) {
        ref.read(activeCefrLevelProvider.notifier).state = cefr;
        ref.read(dictationCefrLevelProvider.notifier).state = cefr;
      },
    ),
    settingsOnVocabPrefsChangedProvider.overrideWith(
      (ref) => (prefs) =>
          ref.read(vocabRecognitionPrefsProvider.notifier).state = prefs,
    ),
    settingsOnBlindGlossEnabledChangedProvider.overrideWith(
      (ref) => (enabled) {
        final current = ref.read(subtitleAppearancePrefsProvider);
        ref.read(subtitleAppearancePrefsProvider.notifier).state =
            current.copyWith(blindShowGloss: enabled);
      },
    ),
    playerOnBlindGlossEnabledChangedProvider.overrideWith(
      (ref) => (enabled) {
        ref.read(settingsBlindGlossEnabledProvider.notifier).state = enabled;
      },
    ),
    settingsOnReplayOnboardingProvider.overrideWith(
      (ref) =>
          () => ref.read(onboardingCompletedProvider.notifier).state = false,
    ),
    settingsShadowAudioRecorderProvider.overrideWith(
      (ref) => ref.watch(shadowAudioRecorderProvider),
    ),
    settingsPlayTestAudioProvider.overrideWith(
      (ref) => (bytes) => ref.read(casAudioPlayBytesProvider)(bytes, 1.0),
    ),
    settingsStopTestAudioProvider.overrideWith(
      (ref) => ref.read(casAudioBytesPlayerProvider).stop,
    ),
    settingsOnStudyPlaybackChangedProvider.overrideWith(
      (ref) => (prefs) {
        ref.read(playerAutoPauseOnWordTapProvider.notifier).state =
            prefs.autoPauseOnWordTap;
        ref.read(playerBackgroundPlaybackProvider.notifier).state =
            prefs.backgroundPlayback;
      },
    ),
    settingsApplyAudioDeviceSelectionProvider.overrideWith(
      (ref) => ({
        String? inputId,
        String? inputName,
        String? outputId,
        String? outputName,
      }) async {
        final logger = ref.read(echoLoggerProvider);
        final errors = <String>[];
        if (mediaEngine == null || playbackTransport != null) {
          final transport = ref.read(playbackTransportPortProvider);
          final mainRes = await transport.setPreferredOutputDevice(
            outputId,
            deviceName: outputName,
          );
          if (mainRes.isErr) {
            final msg = mainRes.errorOrNull!.message;
            errors.add('主播放：$msg');
            unawaited(logger.error('Main playback output routing failed', msg));
          }
        }
        final casRes = await ref
            .read(casAudioBytesPlayerProvider)
            .setPreferredOutputDevice(outputId, deviceName: outputName);
        if (casRes.isErr) {
          final msg = casRes.errorOrNull!.message;
          errors.add('CAS 回放：$msg');
          unawaited(logger.error('CAS playback output routing failed', msg));
        }
        if (errors.isNotEmpty) {
          return Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.notFound,
              message: '输出设备切换失败（${errors.join('；')}），请检查设备连接或改选系统默认输出',
            ),
          );
        }
        ref.read(selectedAudioInputDeviceIdProvider.notifier).state = inputId;
        ref.read(selectedAudioOutputDeviceIdProvider.notifier).state = outputId;
        return const Ok<void, EchoError>(null);
      },
    ),
    settingsOnAudioDevicesChangedProvider.overrideWith(
      (ref) => (inputId, outputId) {
        ref.read(selectedAudioInputDeviceIdProvider.notifier).state = inputId;
        ref.read(selectedAudioOutputDeviceIdProvider.notifier).state = outputId;
        final logger = ref.read(echoLoggerProvider);
        if (mediaEngine == null || playbackTransport != null) {
          final transport = ref.read(playbackTransportPortProvider);
          unawaited(
            transport.setPreferredOutputDevice(outputId).then((res) {
              if (res.isErr) {
                unawaited(
                  logger.error(
                    'Main playback output routing failed',
                    res.errorOrNull!.message,
                  ),
                );
              }
            }),
          );
        }
        unawaited(
          ref
              .read(casAudioBytesPlayerProvider)
              .setPreferredOutputDevice(outputId)
              .then((res) {
            if (res.isErr) {
              unawaited(
                logger.error(
                  'CAS playback output routing failed',
                  res.errorOrNull!.message,
                ),
              );
            }
          }),
        );
      },
    ),
    settingsOnExitBehaviorChangedProvider.overrideWith(
      (ref) => (behavior) {
        ref.read(playerExitBehaviorProvider.notifier).state =
            behavior == SettingsExitBehavior.miniFloatingPlayer
                ? PlayerExitBehavior.miniFloatingPlayer
                : PlayerExitBehavior.pauseAndClose;
      },
    ),
    settingsOnShadowAutoCompareChangedProvider.overrideWith(
      (ref) => (enabled) {
        ref.read(playerShadowAutoCompareProvider.notifier).state = enabled;
      },
    ),
    settingsOnClipMaxDurationSecChangedProvider.overrideWith(
      (ref) => (seconds) {
        ref.read(playerClipMaxDurationSecProvider.notifier).state = seconds;
      },
    ),
    settingsOnShadowingConfigChangedProvider.overrideWith(
      (ref) => (config) {
        ref.read(shadowingConfigProvider.notifier).state = config;
      },
    ),
    settingsOnCoverScraperChangedProvider.overrideWith(
      (ref) => (config) =>
          ref.read(coverScraperSettingsProvider.notifier).state = config,
    ),
    settingsProviderHealthCheckerProvider.overrideWith(
      (ref) => (instance) => probeProviderHealth(
            ref.read(contentProviderRegistryProvider),
            instance,
          ),
    ),
    playerComputeOsdbHashProvider.overrideWith(
      (ref) => (mediaId, sourceScheme, sourceUri) async {
        if (sourceScheme.toLowerCase() == 'local' && sourceUri.isNotEmpty) {
          final hashRes = await effectiveBookmarks
              .withAccess<({String? hash, int? fileSize})>(
            sourceUri,
            (access) async {
              final file = File(access.resolvedPath);
              if (!await file.exists()) {
                return const Err<({String? hash, int? fileSize}), EchoError>(
                  EchoError(
                    code: EchoErrorCode.fileMoved,
                    message: '原文件已移动或丢失',
                  ),
                );
              }
              final size = await file.length();
              final res = await OsdbFileHasher.hashFile(file);
              if (res.isErr) {
                return Err<({String? hash, int? fileSize}), EchoError>(
                  res.errorOrNull!,
                );
              }
              return Ok<({String? hash, int? fileSize}), EchoError>(
                (hash: res.valueOrNull, fileSize: size),
              );
            },
          );
          if (hashRes.isOk) {
            return hashRes.valueOrNull!;
          }
        }
        return (hash: null, fileSize: null);
      },
    ),
    if (storageBundle != null && database == null) ...<Override>[
      if (initialActiveLibraryId != null) ...<Override>[
        settingsActiveLanguageProvider
            .overrideWith((_) => initialActiveLibraryId.value),
        flashcardActiveLanguageProvider
            .overrideWith((_) => initialActiveLibraryId.value),
      ],
      appSettingStoreProvider
          .overrideWithValue(storageBundle.globalSettingsStore),
      serviceProviderStoreProvider
          .overrideWithValue(storageBundle.serviceProviderStore),
      providerQuotaPortProvider.overrideWithValue(storageBundle.providerQuota),
      settingsProviderCatalogPortProvider
          .overrideWithValue(storageBundle.settingsProviderCatalog),
      remoteConnectionStoreProvider
          .overrideWithValue(storageBundle.remoteConnections),
      echoCasAssetStoreProvider.overrideWith(
        (ref) => storageBundle
            .casAssetStoreFor(ref.watch(activeStudyLibraryIdProvider)),
      ),
      echoSubtitleRepositoryProvider.overrideWith(
        (ref) => storageBundle
            .subtitleRepositoryFor(ref.watch(activeStudyLibraryIdProvider)),
      ),
      mediaMetadataWritePortProvider.overrideWith(
        (ref) => storageBundle
            .mediaMetadataWriteFor(ref.watch(activeStudyLibraryIdProvider)),
      ),
      subtitlePayloadStoreProvider.overrideWith(
        (ref) => storageBundle
            .subtitlePayloadStoreFor(ref.watch(activeStudyLibraryIdProvider)),
      ),
      libraryRepositoryProvider.overrideWith(
        (ref) => storageBundle.libraryDataFor(
          ref.watch(activeStudyLibraryIdProvider),
          cefrLevel: ref.watch(activeCefrLevelProvider).label,
        ),
      ),
      smartDeleteServiceProvider.overrideWith(
        (ref) => storageBundle
            .smartDeleteDataFor(ref.watch(activeStudyLibraryIdProvider)),
      ),
      demoSeederProvider.overrideWithValue(const NoOpDemoSeeder()),
      importRepositoryProvider.overrideWith(
        (ref) => storageBundle.importDataFor(
          ref.watch(activeStudyLibraryIdProvider),
          bookmarkService: effectiveBookmarks,
          metadataProbe: ref.watch(importMediaMetadataProbeProvider),
          languagePackRegistry: ref.watch(languagePackRegistryProvider),
        ),
      ),
      podcastLibraryStoreProvider.overrideWith(
        (ref) => storageBundle
            .podcastLibraryStoreFor(ref.watch(activeStudyLibraryIdProvider)),
      ),
      languageProfileServiceProvider.overrideWith(
        (ref) => storageBundle.languageProfileService(
          languagePackRegistry: ref.watch(languagePackRegistryProvider),
        ),
      ),
      flashcardRepositoryProvider.overrideWith(
        (ref) => storageBundle.flashcardRepositoryFor(
          ref.watch(activeStudyLibraryIdProvider),
          scheduler: ref.watch(reviewSchedulerPortProvider),
        ),
      ),
      settingsPortProvider.overrideWith(
        (ref) => storageBundle.settingsPort(
          languagePackRegistry: ref.watch(languagePackRegistryProvider),
        ),
      ),
      settingsStorageMaintenancePortProvider.overrideWith(
        (ref) => storageBundle
            .storageMaintenanceFor(ref.watch(activeStudyLibraryIdProvider)),
      ),
    ],
  ];
}
