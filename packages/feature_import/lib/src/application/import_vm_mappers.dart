import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';

import 'import_view_models.dart';

/// Pure-Dart mappers bridging `engine_library`/`engine_vfs` DTOs and UI view
/// models without re-exporting engine packages into presentation layers.
ImportTrackMatchPreviewVm importTrackMatchPreviewToVm(
  ImportTrackMatchPreview preview,
) =>
    ImportTrackMatchPreviewVm(
      mediaTitle: preview.mediaTitle,
      selectedAudioLabel: preview.selectedAudioLabel,
      audioMatchedLanguage: preview.audioMatchedLanguage,
      primarySubtitleLabel: preview.primarySubtitleLabel,
      primarySubtitleLanguageCode: preview.primarySubtitleLanguageCode,
      primarySubtitleMatched: preview.primarySubtitleMatched,
    );

BatchImportSummaryVm batchImportResultToVm(SingleBatchImportResult result) =>
    BatchImportSummaryVm(
      importedMediaIds: result.importedMediaIds,
      duplicatePaths: result.duplicatePaths,
      autoBoundSubtitleCount: result.autoBoundSubtitleCount,
      matchPreviews: result.matchPreviews
          .map(importTrackMatchPreviewToVm)
          .toList(growable: false),
    );

SeriesEpisodeDraftVm seriesEpisodeDraftToVm(SeriesEpisodeDraft draft) =>
    SeriesEpisodeDraftVm(
      filePath: draft.filePath,
      title: draft.title,
      mediaType: draft.mediaType,
      sidecarSubtitlePath: draft.sidecarSubtitlePath,
      sourceScheme: draft.sourceScheme,
      sourceConnId: draft.sourceConnId,
      durationMs: draft.durationMs,
      preloadedSubtitleBytes: draft.preloadedSubtitleBytes,
      preloadedSubtitleFileName: draft.preloadedSubtitleFileName,
    );

SeriesEpisodeDraft seriesEpisodeDraftFromVm(SeriesEpisodeDraftVm draft) =>
    SeriesEpisodeDraft(
      filePath: draft.filePath,
      title: draft.title,
      mediaType: draft.mediaType,
      sidecarSubtitlePath: draft.sidecarSubtitlePath,
      sourceScheme: draft.sourceScheme,
      sourceConnId: draft.sourceConnId,
      durationMs: draft.durationMs,
      preloadedSubtitleBytes: draft.preloadedSubtitleBytes,
      preloadedSubtitleFileName: draft.preloadedSubtitleFileName,
    );

SeriesEpisodeDraftVm scannedMediaToDraftVm(ScannedMediaFile scanned) =>
    SeriesEpisodeDraftVm(
      filePath: scanned.filePath,
      title: scanned.title,
      mediaType: scanned.mediaType,
      sidecarSubtitlePath: scanned.sidecarSubtitlePath,
    );

ExistingSeriesSummaryVm existingSeriesToVm(ExistingSeriesSummary summary) =>
    ExistingSeriesSummaryVm(
      id: summary.id,
      title: summary.title,
      episodeCount: summary.episodeCount,
      sourceKeys: summary.sourceKeys,
    );

AppendEpisodesResultVm appendEpisodesResultToVm(AppendEpisodesResult result) =>
    AppendEpisodesResultVm(
      addedCount: result.addedCount,
      skippedDuplicateCount: result.skippedDuplicateCount,
    );

RemotePodcastFeedVm podcastFeedToVm(ParsedPodcastFeed feed) =>
    RemotePodcastFeedVm(
      feedUrl: feed.feedUrl,
      title: feed.title,
      description: feed.description,
      artworkUrl: feed.artworkUrl,
      episodes: feed.episodes
          .map(
            (ep) => RemotePodcastEpisodeVm(
              title: ep.title,
              enclosureUrl: ep.enclosureUrl,
              mediaType: ep.mediaType,
              durationMs: ep.durationMs,
              publishedAtMs: ep.publishedAtMs,
              guid: ep.guid,
              summary: ep.summary,
            ),
          )
          .toList(growable: false),
    );

ParsedPodcastFeed podcastFeedFromVm(RemotePodcastFeedVm feed) =>
    ParsedPodcastFeed(
      feedUrl: feed.feedUrl,
      title: feed.title,
      description: feed.description,
      artworkUrl: feed.artworkUrl,
      episodes: feed.episodes
          .map(
            (ep) => ParsedPodcastEpisode(
              title: ep.title,
              enclosureUrl: ep.enclosureUrl,
              mediaType: ep.mediaType,
              durationMs: ep.durationMs,
              publishedAtMs: ep.publishedAtMs,
              guid: ep.guid,
              summary: ep.summary,
            ),
          )
          .toList(growable: false),
    );

StreamProbeVm streamProbeToVm(StreamProbeResult probe) => StreamProbeVm(
      canonicalUri: probe.canonicalUri,
      title: probe.title,
      mediaType: probe.mediaType,
      isHls: probe.isHls,
      supportsRange: probe.supportsRange,
      contentType: probe.contentType,
      contentLength: probe.contentLength,
    );
