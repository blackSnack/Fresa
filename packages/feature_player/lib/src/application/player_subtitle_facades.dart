import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:riverpod/riverpod.dart';

import 'player_providers.dart';
import 'player_subtitle_ops.dart';

/// UI-safe outcome of audio- or text-based subtitle alignment.
final class PlayerSubtitleAlignmentOutcome {
  const PlayerSubtitleAlignmentOutcome({
    required this.track,
    required this.appliedOffsetMs,
    this.segmentCount = 1,
    this.scale = 1.0,
    this.confidence = 0.0,
    this.isReliable = true,
  });

  final AlignedSubtitleTrack track;
  final int appliedOffsetMs;
  final int segmentCount;
  final double scale;
  final double confidence;
  final bool isReliable;
}

/// UI-safe outcome of secondary-track smart translation.
final class PlayerSmartTranslationOutcome {
  const PlayerSmartTranslationOutcome({
    required this.track,
    required this.fromLocalCache,
    required this.networkBatchCount,
  });

  final AlignedSubtitleTrack track;
  final bool fromLocalCache;
  final int networkBatchCount;
}

/// Pure-Dart smart translation facade so UI sheets never import
/// `SmartTranslationService` directly from `engine_subtitle`.
final class PlayerSmartTranslationFacade {
  const PlayerSmartTranslationFacade(this._service);

  final SmartTranslationService _service;

  Future<Result<PlayerSmartTranslationOutcome, EchoError>>
      translateMediaSecondaryTrack({
    required String mediaId,
    String targetLanguageCode = 'zh',
    CancelToken? cancelToken,
    void Function(TaskProgress progress)? onProgress,
  }) async {
    final res = await _service.translateMediaSecondaryTrack(
      mediaId: mediaId,
      targetLanguageCode: targetLanguageCode,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    return res.map(
      (outcome) => PlayerSmartTranslationOutcome(
        track: outcome.track,
        fromLocalCache: outcome.fromLocalCache,
        networkBatchCount: outcome.networkBatchCount,
      ),
    );
  }
}

/// Pure-Dart subtitle track repository facade isolating `feature_player/ui`
/// from `engine_subtitle`'s [SubtitleRepository].
final class PlayerSubtitleTrackFacade {
  const PlayerSubtitleTrackFacade(this._repository);

  final SubtitleRepository _repository;

  /// Exposed strictly within `application/` for composition helpers.
  SubtitleRepository get repository => _repository;

  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId, {
    StudyLibraryId? libraryId,
  }) =>
      _repository.loadAlignedTrack(mediaId, libraryId: libraryId);

  Future<Result<List<SubtitleTrackCandidate>, EchoError>> listSlotCandidates({
    required String mediaId,
    required SubtitleSlot slot,
  }) =>
      _repository.listSlotCandidates(mediaId: mediaId, slot: slot);

  Future<Result<AlignedSubtitleTrack, EchoError>> updateTrackOffset({
    required String mediaId,
    required SubtitleSlot slot,
    required int offsetMs,
  }) =>
      _repository.updateTrackOffset(
        mediaId: mediaId,
        slot: slot,
        offsetMs: offsetMs,
      );

  /// Plans subtitle-driven sparse multi-anchor probe windows for long media
  /// (`>= 3 min`), preferring the authoritative pre-`timelineMap` raw cues
  /// persisted in storage so scaled or multi-segment timeline maps never need
  /// lossy inverse arithmetic; falls back to subtracting [offsetMs] only when
  /// raw cues are unavailable (#263).
  AudioProbePlan planAudioProbeWindows({
    required AlignedSubtitleTrack? track,
    required SubtitleSlot slot,
    int? mediaDurationMs,
  }) {
    if (track == null) return AudioProbePlan.empty;
    final rawSlotCues = slot == SubtitleSlot.primaryTarget
        ? track.primaryRawCues
        : track.secondaryRawCues;
    if (rawSlotCues.isNotEmpty) {
      return AudioSubtitleAligner.planProbeWindows(
        cues: rawSlotCues,
        mediaDurationMs: mediaDurationMs,
      );
    }
    if (track.cues.isEmpty) return AudioProbePlan.empty;
    final currentOffsetMs = slot == SubtitleSlot.primaryTarget
        ? track.primaryOffsetMs
        : track.secondaryOffsetMs;
    final parsed = <ParsedSubtitleCue>[];
    var idx = 1;
    for (final cue in track.cues) {
      final text = slot == SubtitleSlot.primaryTarget
          ? (cue.text.trim().isNotEmpty ? cue.text : cue.translation)
          : (cue.translation.trim().isNotEmpty ? cue.translation : cue.text);
      if (text.trim().isEmpty) continue;
      final rawStart = cue.startMs - currentOffsetMs;
      final rawEnd = cue.endMs - currentOffsetMs;
      if (rawEnd <= 0) continue;
      parsed.add(
        ParsedSubtitleCue(
          index: idx++,
          startMs: rawStart < 0 ? 0 : rawStart,
          endMs: rawEnd,
          text: text,
        ),
      );
    }
    if (parsed.isEmpty) return AudioProbePlan.empty;
    return AudioSubtitleAligner.planProbeWindows(
      cues: parsed,
      mediaDurationMs: mediaDurationMs,
    );
  }

  /// Combines Pass-1 primary probe windows with Pass-2 escalated fallback
  /// probe windows without exposing `engine_subtitle` types to UI widgets.
  AudioSpeechEnvelope mergeSparseEnvelopes(
    AudioSpeechEnvelope primary,
    AudioSpeechEnvelope extra,
  ) {
    return AudioSpeechEnvelope.fromProbeWindows(
      <AudioSpeechWindow>[...primary.probeWindows, ...extra.probeWindows],
      frameMs: primary.frameMs,
    );
  }

  Future<Result<PlayerSubtitleAlignmentOutcome, EchoError>>
      autoAlignTrackWithAudio({
    required String mediaId,
    required SubtitleSlot slot,
    required AudioSpeechEnvelope envelope,
    CancelToken? cancelToken,
  }) async {
    final res = await _repository.autoAlignTrackWithAudio(
      mediaId: mediaId,
      slot: slot,
      envelope: envelope,
      cancelToken: cancelToken,
    );
    return res.map(
      (o) => PlayerSubtitleAlignmentOutcome(
        track: o.track,
        appliedOffsetMs: o.appliedOffsetMs,
        segmentCount: o.segmentCount,
        scale: o.scale,
        confidence: o.confidence,
        isReliable: o.isReliable,
      ),
    );
  }

  Future<Result<PlayerSubtitleAlignmentOutcome, EchoError>>
      autoAlignSecondaryTrack(String mediaId) async {
    final res = await _repository.autoAlignSecondaryTrack(mediaId);
    return res.map(
      (o) => PlayerSubtitleAlignmentOutcome(
        track: o.track,
        appliedOffsetMs: o.appliedOffsetMs,
      ),
    );
  }

  Future<Result<AlignedSubtitleTrack, EchoError>> activateSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  }) =>
      _repository.activateSlotCandidate(
        mediaId: mediaId,
        slot: slot,
        candidateId: candidateId,
      );

  Future<Result<AlignedSubtitleTrack, EchoError>> deactivateSlot({
    required String mediaId,
    required SubtitleSlot slot,
  }) =>
      _repository.deactivateSlot(mediaId: mediaId, slot: slot);

  Future<Result<AlignedSubtitleTrack, EchoError>> removeSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  }) =>
      _repository.removeSlotCandidate(
        mediaId: mediaId,
        slot: slot,
        candidateId: candidateId,
      );

  Future<Result<AlignedSubtitleTrack, EchoError>> bindLocalSubtitle({
    required String mediaId,
    required SubtitleSlot slot,
    required String languageCode,
    required Uint8List bytes,
    String? fileName,
    bool splitBilingual = false,
    String secondaryLanguageCode = 'und',
    SubtitleOriginType originType = SubtitleOriginType.localFile,
  }) =>
      _repository.bindLocalSubtitle(
        mediaId: mediaId,
        slot: slot,
        languageCode: languageCode,
        bytes: bytes,
        fileName: fileName,
        splitBilingual: splitBilingual,
        secondaryLanguageCode: secondaryLanguageCode,
        originType: originType,
      );
}

/// UI-safe subtitle search item wrapping [OnlineSubtitleCandidate].
final class PlayerSubtitleSearchItem {
  const PlayerSubtitleSearchItem({
    required this.id,
    required this.instanceId,
    required this.provider,
    required this.providerLabel,
    required this.title,
    required this.language,
    required this.format,
    required this.downloadToken,
    required this.downloadCount,
    this.matchHint,
    required OnlineSubtitleCandidate raw,
  }) : _raw = raw;

  final String id;
  final String instanceId;
  final String provider;
  final String providerLabel;
  final String title;
  final String language;
  final String format;
  final String downloadToken;
  final int downloadCount;
  final String? matchHint;
  final OnlineSubtitleCandidate _raw;

  factory PlayerSubtitleSearchItem.fromCandidate(OnlineSubtitleCandidate c) =>
      PlayerSubtitleSearchItem(
        id: c.id,
        instanceId: c.instanceId,
        provider: c.provider,
        providerLabel: c.providerLabel,
        title: c.title,
        language: c.language,
        format: c.format,
        downloadToken: c.downloadToken,
        downloadCount: c.downloadCount,
        matchHint: c.matchHint,
        raw: c,
      );
}

/// UI-safe downloaded subtitle payload decoupled from `engine_subtitle`.
final class PlayerSubtitleDownloadResult {
  const PlayerSubtitleDownloadResult({
    required this.fileName,
    required this.format,
    required this.bytes,
    this.quotaRemaining,
    this.quotaResetAtMs,
  });

  final String fileName;
  final String format;
  final Uint8List bytes;
  final int? quotaRemaining;
  final int? quotaResetAtMs;
}

/// UI-safe handle representing an enabled subtitle search provider.
final class PlayerSubtitleProviderHandle {
  const PlayerSubtitleProviderHandle(this._provider);

  final SubtitleSearchProvider _provider;

  String get instanceId => _provider.instance.instanceId;
  String get displayName => _provider.instance.displayName;
  ServiceProviderInstance get instance => _provider.instance;

  Future<Result<PlayerSubtitleDownloadResult, EchoError>> download(
    PlayerSubtitleSearchItem item, {
    CancelToken? cancelToken,
  }) async {
    final res = await _provider.download(item._raw, cancelToken: cancelToken);
    return res.map(
      (dl) => PlayerSubtitleDownloadResult(
        fileName: dl.fileName,
        format: dl.format,
        bytes: dl.bytes,
        quotaRemaining: dl.quotaRemaining,
        quotaResetAtMs: dl.quotaResetAtMs,
      ),
    );
  }
}

/// UI-safe progressive event emitted during multi-provider subtitle search.
sealed class PlayerSubtitleSearchEvent {
  const PlayerSubtitleSearchEvent();
}

final class PlayerSubtitleSearchStarted extends PlayerSubtitleSearchEvent {
  const PlayerSubtitleSearchStarted({
    required this.instanceId,
    required this.providerName,
  });

  final String instanceId;
  final String providerName;
}

final class PlayerSubtitleSearchSucceeded extends PlayerSubtitleSearchEvent {
  const PlayerSubtitleSearchSucceeded({
    required this.instanceId,
    required this.items,
    required this.warnings,
  });

  final String instanceId;
  final List<PlayerSubtitleSearchItem> items;
  final List<String> warnings;
}

final class PlayerSubtitleSearchFailed extends PlayerSubtitleSearchEvent {
  const PlayerSubtitleSearchFailed({
    required this.instanceId,
    required this.providerName,
    required this.error,
  });

  final String instanceId;
  final String providerName;
  final EchoError error;
}

final class PlayerSubtitleSearchAllDone extends PlayerSubtitleSearchEvent {
  const PlayerSubtitleSearchAllDone({required this.resolvedImdbId});

  final String? resolvedImdbId;
}

/// UI-safe search query sent through [PlayerSubtitleSearchFacade].
final class PlayerSubtitleSearchQuery {
  const PlayerSubtitleSearchQuery({
    required this.rawQuery,
    this.cleanedTitle = '',
    this.fallbackQueries = const <String>[],
    this.season,
    this.episode,
    this.language,
    this.imdbId,
    this.osdbHash,
    this.fileSizeBytes,
    this.limit = 20,
  });

  final String rawQuery;
  final String cleanedTitle;
  final List<String> fallbackQueries;
  final int? season;
  final int? episode;
  final String? language;
  final String? imdbId;
  final String? osdbHash;
  final int? fileSizeBytes;
  final int limit;

  SubtitleSearchQuery toEngineQuery() => SubtitleSearchQuery(
        rawQuery: rawQuery,
        cleanedTitle: cleanedTitle,
        fallbackQueries: fallbackQueries,
        season: season,
        episode: episode,
        language: language,
        imdbId: imdbId,
        osdbHash: osdbHash,
        fileSizeBytes: fileSizeBytes,
        limit: limit,
      );
}

/// Pure-Dart subtitle search facade wrapping provider store, registry,
/// aggregator, and download quota tracking for `OnlineSubtitleSearchDialog`.
final class PlayerSubtitleSearchFacade {
  const PlayerSubtitleSearchFacade({
    required this.store,
    required this.registry,
    required this.aggregator,
    this.quotaPort,
  });

  final ServiceProviderStorePort? store;
  final ServiceProviderRegistry registry;
  final SubtitleSearchAggregator aggregator;
  final ProviderQuotaPort? quotaPort;

  Future<
      ({
        bool needsKeylessConsent,
        List<PlayerSubtitleProviderHandle> providers,
      })> loadProviders() async {
    final s = store;
    if (s == null) {
      return (
        needsKeylessConsent: false,
        providers: const <PlayerSubtitleProviderHandle>[],
      );
    }
    await s.ensureSeededAndMigrated();
    final consentRes = await s.hasKeylessSubtitleConsent();
    final hasConsent = consentRes.valueOrNull ?? false;
    final listRes = await s.listByDomain(ServiceDomains.subtitleSearch);
    final instances = listRes.valueOrNull ?? const <ServiceProviderInstance>[];
    final built = registry.buildForDomain<SubtitleSearchProvider>(
      ServiceDomains.subtitleSearch,
      instances,
      enabledOnly: true,
    );
    return (
      needsKeylessConsent: !hasConsent && built.isEmpty,
      providers: built.map(PlayerSubtitleProviderHandle.new).toList(growable: false),
    );
  }

  Future<void> grantKeylessConsent(List<String> enableInstanceIds) async {
    final s = store;
    if (s == null) return;
    await s.grantKeylessSubtitleConsent(enableInstanceIds: enableInstanceIds);
  }

  Stream<PlayerSubtitleSearchEvent> searchStream({
    required List<PlayerSubtitleProviderHandle> providers,
    required PlayerSubtitleSearchQuery query,
    CancelToken? cancelToken,
  }) =>
      aggregator
          .searchStream(
            providers: providers.map((p) => p._provider).toList(growable: false),
            query: query.toEngineQuery(),
            cancelToken: cancelToken,
          )
          .map(_mapEvent);

  Future<PlayerSubtitleSearchEvent> retryProvider({
    required PlayerSubtitleProviderHandle provider,
    required PlayerSubtitleSearchQuery query,
    CancelToken? cancelToken,
  }) async {
    final event = await aggregator.retryProvider(
      provider: provider._provider,
      query: query.toEngineQuery(),
      cancelToken: cancelToken,
    );
    return _mapEvent(event);
  }

  Future<void> recordDownloadQuota(
    PlayerSubtitleProviderHandle provider,
    PlayerSubtitleDownloadResult download,
  ) async {
    final qp = quotaPort;
    if (qp == null) return;
    await qp.recordDownload(
      provider.instance,
      serverRemaining: download.quotaRemaining,
      serverResetAtMs: download.quotaResetAtMs,
    );
  }

  static PlayerSubtitleSearchEvent _mapEvent(ProviderSearchEvent event) =>
      switch (event) {
        ProviderSearchStarted(:final instanceId, :final providerName) =>
          PlayerSubtitleSearchStarted(
            instanceId: instanceId,
            providerName: providerName,
          ),
        ProviderSearchSucceeded(:final result) => PlayerSubtitleSearchSucceeded(
            instanceId: result.instanceId,
            items: result.items
                .map(PlayerSubtitleSearchItem.fromCandidate)
                .toList(growable: false),
            warnings: List<String>.unmodifiable(result.warnings),
          ),
        ProviderSearchFailed(
          :final instanceId,
          :final providerName,
          :final error
        ) =>
          PlayerSubtitleSearchFailed(
            instanceId: instanceId,
            providerName: providerName,
            error: error,
          ),
        ProviderSearchAllDone(:final resolvedImdbId) =>
          PlayerSubtitleSearchAllDone(resolvedImdbId: resolvedImdbId),
      };
}

/// Lists enabled subtitle translation provider instances without leaking
/// `ServiceProviderStorePort` call mechanics into UI widgets.
Future<List<ServiceProviderInstance>> listEnabledTranslationProviders(
  ServiceProviderStorePort? store,
) async {
  if (store == null) return const <ServiceProviderInstance>[];
  final listRes = await store.listByDomain(ServiceDomains.subtitleTranslation);
  return (listRes.valueOrNull ?? const <ServiceProviderInstance>[])
      .where((p) => p.enabled)
      .toList(growable: false);
}

/// Resolves the explicitly selected translation provider into a
/// [PlayerSmartTranslationFacade] without importing `engine_subtitle` in `ui/`.
Future<Result<PlayerSmartTranslationFacade, EchoError>>
    resolvePlayerSmartTranslationFacade({
  required PlayerSubtitleTrackFacade trackFacade,
  required ServiceProviderStorePort? store,
  required ServiceProviderRegistry registry,
  required String instanceId,
}) async {
  final resolved = await resolveSelectedTranslationProvider(
    store: store,
    registry: registry,
    instanceId: instanceId,
  );
  if (resolved.isErr) {
    return Err<PlayerSmartTranslationFacade, EchoError>(resolved.errorOrNull!);
  }
  return Ok<PlayerSmartTranslationFacade, EchoError>(
    PlayerSmartTranslationFacade(
      SmartTranslationService(
        repository: trackFacade.repository,
        translationProvider: resolved.valueOrNull!,
      ),
    ),
  );
}

/// Pure-Dart provider exposing [PlayerSubtitleTrackFacade] when
/// [subtitleRepositoryProvider] is mounted.
final playerSubtitleTrackFacadeProvider = Provider<PlayerSubtitleTrackFacade?>(
  (ref) {
    final repo = ref.watch(subtitleRepositoryProvider);
    return repo == null ? null : PlayerSubtitleTrackFacade(repo);
  },
);

/// Pure-Dart provider exposing [PlayerSubtitleSearchFacade].
final playerSubtitleSearchFacadeProvider = Provider<PlayerSubtitleSearchFacade>(
  (ref) => PlayerSubtitleSearchFacade(
    store: ref.watch(playerServiceProviderStoreProvider),
    registry: ref.watch(playerServiceProviderRegistryProvider),
    aggregator: ref.watch(playerSubtitleSearchAggregatorProvider),
    quotaPort: ref.watch(playerProviderQuotaPortProvider),
  ),
);

/// Pure-Dart provider exposing [PlayerPlaybackControlsFacade] for clipper UI.
final playerPlaybackControlsFacadeProvider =
    Provider<PlayerPlaybackControlsFacade>(
  (ref) => PlayerPlaybackControlsFacade(ref.watch(playerMediaEngineProvider)),
);

/// Pure-Dart provider exposing [PlayerShadowFacade] for shadowing studio UI.
final playerShadowFacadeProvider = Provider<PlayerShadowFacade>(
  (ref) => PlayerShadowFacade(ref.watch(shadowingEngineProvider)),
);
