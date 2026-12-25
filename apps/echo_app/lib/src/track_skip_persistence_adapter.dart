import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_player/feature_player.dart';

/// Bridges `feature_player`'s library-agnostic [TrackAndSkipPersistencePort] to
/// [MediaLibraryPort] and [ContainerAndGroupPort] bound explicitly to a single
/// [StudyLibraryId] (ADR-0007, ADR-0008).
final class LibraryTrackAndSkipPersistenceAdapter
    implements TrackAndSkipPersistencePort {
  const LibraryTrackAndSkipPersistenceAdapter({
    required this.libraryId,
    required this.mediaLibrary,
    required this.containerAndGroup,
  });

  final StudyLibraryId libraryId;
  final MediaLibraryPort mediaLibrary;
  final ContainerAndGroupPort containerAndGroup;

  @override
  Future<Result<EpisodeLaunchSkipContext, EchoError>> loadEpisodeLaunchContext(
    String mediaId,
  ) async {
    final itemRes = await mediaLibrary.getMediaItem(libraryId, mediaId);
    if (itemRes.isErr) {
      return Err<EpisodeLaunchSkipContext, EchoError>(itemRes.errorOrNull!);
    }
    final record = itemRes.valueOrNull;
    if (record == null) {
      return const Ok<EpisodeLaunchSkipContext, EchoError>(
        EpisodeLaunchSkipContext(),
      );
    }
    final skipRes = SkipIntroOutroConfig.create(
      introDurationMs: record.skipIntroMs,
      outroDurationMs: record.skipOutroMs,
    );
    if (skipRes.isErr) {
      return Err<EpisodeLaunchSkipContext, EchoError>(skipRes.errorOrNull!);
    }
    String? nextEpisodeId;
    final containerId = record.containerId;
    if (containerId != null && containerId.isNotEmpty) {
      final seriesRes =
          await containerAndGroup.loadSeriesDetail(libraryId, containerId);
      if (seriesRes.isErr) {
        return Err<EpisodeLaunchSkipContext, EchoError>(
          seriesRes.errorOrNull!,
        );
      }
      final eps = seriesRes.valueOrNull!.episodes;
      final idx = eps.indexWhere((e) => e.item.id == mediaId);
      if (idx >= 0 && idx + 1 < eps.length) {
        nextEpisodeId = eps[idx + 1].item.id;
      }
    }
    return Ok<EpisodeLaunchSkipContext, EchoError>(
      EpisodeLaunchSkipContext(
        containerId: containerId,
        skipConfig: skipRes.valueOrNull!,
        nextEpisodeId: nextEpisodeId,
      ),
    );
  }

  @override
  Future<Result<String?, EchoError>> loadSelectedAudioTrackId(
    String mediaId,
  ) async {
    final res = await mediaLibrary.getMediaItem(libraryId, mediaId);
    return res.fold(
      onOk: (item) => Ok<String?, EchoError>(item?.selectedAudioTrackId),
      onErr: (err) => Err<String?, EchoError>(err),
    );
  }

  @override
  Future<Result<List<MediaAudioTrackSettingRecord>, EchoError>>
      loadAudioTrackSettings(String mediaId) {
    return mediaLibrary.listAudioTrackSettings(libraryId, mediaId);
  }

  @override
  Future<Result<void, EchoError>> saveAudioTrackSetting(
    MediaAudioTrackSettingRecord setting, {
    bool selectAsActive = false,
  }) {
    return mediaLibrary.saveAudioTrackSetting(
      libraryId,
      setting,
      selectAsActive: selectAsActive,
    );
  }

  @override
  Future<Result<List<SeriesAudioEpisodeCandidate>, EchoError>>
      loadSeriesAudioCandidates(String containerId) async {
    final detailRes =
        await containerAndGroup.loadSeriesDetail(libraryId, containerId);
    if (detailRes.isErr) {
      return Err<List<SeriesAudioEpisodeCandidate>, EchoError>(
        detailRes.errorOrNull!,
      );
    }
    final detail = detailRes.valueOrNull!;
    final candidates = <SeriesAudioEpisodeCandidate>[];
    for (final ep in detail.episodes) {
      final settingsRes =
          await mediaLibrary.listAudioTrackSettings(libraryId, ep.item.id);
      if (settingsRes.isErr) {
        return Err<List<SeriesAudioEpisodeCandidate>, EchoError>(
          settingsRes.errorOrNull!,
        );
      }
      final tracks = settingsRes.valueOrNull!
          .map(
            (s) => AudioTrackDescriptor(
              id: s.trackId,
              title: s.title ?? s.trackId,
              languageCode: s.languageCode,
              isDefault: s.isDefault,
            ),
          )
          .toList(growable: false);
      candidates.add(
        SeriesAudioEpisodeCandidate(
          episodeId: ep.item.id,
          tracks: tracks,
        ),
      );
    }
    return Ok<List<SeriesAudioEpisodeCandidate>, EchoError>(candidates);
  }

  @override
  Future<Result<SeriesAudioBatchOutcome, EchoError>>
      applySeriesAudioTrackConfig({
    required String containerId,
    required AudioTrackConfig sourceConfig,
    required Map<String, String> resolvedTrackIdsByEpisode,
  }) async {
    final res = await mediaLibrary.applySeriesAudioTrackConfig(
      libraryId,
      containerId,
      trackId: sourceConfig.trackId,
      delayMs: sourceConfig.delayMs,
      gainDb: sourceConfig.gainDb,
      resolvedTrackIdsByEpisode: resolvedTrackIdsByEpisode,
    );
    return res.fold(
      onOk: (report) => Ok<SeriesAudioBatchOutcome, EchoError>(
        SeriesAudioBatchOutcome(
          updatedEpisodeCount: report.updatedEpisodeCount,
          skippedEpisodeCount: report.skippedEpisodeCount,
        ),
      ),
      onErr: (err) => Err<SeriesAudioBatchOutcome, EchoError>(err),
    );
  }

  @override
  Future<Result<SkipIntroOutroConfig, EchoError>> loadSkipConfig(
    String mediaId,
  ) async {
    final res = await mediaLibrary.getMediaItem(libraryId, mediaId);
    if (res.isErr) {
      return Err<SkipIntroOutroConfig, EchoError>(res.errorOrNull!);
    }
    final item = res.valueOrNull;
    if (item == null) {
      return const Ok<SkipIntroOutroConfig, EchoError>(
        SkipIntroOutroConfig.disabled,
      );
    }
    return SkipIntroOutroConfig.create(
      introDurationMs: item.skipIntroMs,
      outroDurationMs: item.skipOutroMs,
    );
  }

  @override
  Future<Result<void, EchoError>> saveSkipConfig(
    String mediaId,
    SkipIntroOutroConfig config,
  ) {
    return mediaLibrary.updateMediaSkipConfig(libraryId, mediaId, config);
  }

  @override
  Future<Result<int, EchoError>> applySeriesSkipConfig({
    required String containerId,
    required SkipIntroOutroConfig config,
  }) async {
    final res = await mediaLibrary.applySeriesSkipConfig(
      libraryId,
      containerId,
      config,
    );
    return res.fold(
      onOk: (report) => Ok<int, EchoError>(report.updatedEpisodeCount),
      onErr: (err) => Err<int, EchoError>(err),
    );
  }
}
