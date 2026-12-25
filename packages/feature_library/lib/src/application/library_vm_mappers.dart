import 'package:engine_library/engine_library.dart';

import 'library_view_models.dart';

/// Pure-Dart mappers bridging `engine_library` DTOs and UI view models without
/// re-exporting `engine_library` into the presentation layer.
LibrarySourceStatusVm mediaSourceStatusToVm(MediaSourceStatus status) =>
    switch (status) {
      MediaSourceStatus.available => LibrarySourceStatusVm.available,
      MediaSourceStatus.missing => LibrarySourceStatusVm.missing,
      MediaSourceStatus.offline => LibrarySourceStatusVm.offline,
      MediaSourceStatus.sourceUnavailable =>
        LibrarySourceStatusVm.sourceUnavailable,
    };

MediaSourceStatus librarySourceStatusFromVm(LibrarySourceStatusVm status) =>
    switch (status) {
      LibrarySourceStatusVm.available => MediaSourceStatus.available,
      LibrarySourceStatusVm.missing => MediaSourceStatus.missing,
      LibrarySourceStatusVm.offline => MediaSourceStatus.offline,
      LibrarySourceStatusVm.sourceUnavailable =>
        MediaSourceStatus.sourceUnavailable,
    };

LibraryEntryVm libraryEntryToVm(LibraryEntry entry) => LibraryEntryVm(
      id: entry.id,
      isContainer: entry.isContainer,
      mediaType: entry.mediaType,
      title: entry.title,
      sourceScheme: entry.sourceScheme,
      sourceLabel: entry.sourceLabel,
      durationMs: entry.durationMs,
      lastPositionMs: entry.lastPositionMs,
      updatedAt: entry.updatedAt,
      sourceStatus: mediaSourceStatusToVm(entry.sourceStatus),
      episodeCount: entry.episodeCount,
      primaryLanguageCode: entry.primaryLanguageCode,
      coverBlobHash: entry.coverBlobHash,
      sourceUri: entry.sourceUri,
      hostDeviceId: entry.hostDeviceId,
    );

LibraryEntry libraryEntryFromVm(LibraryEntryVm entry) => LibraryEntry(
      id: entry.id,
      isContainer: entry.isContainer,
      mediaType: entry.mediaType,
      title: entry.title,
      sourceScheme: entry.sourceScheme,
      sourceLabel: entry.sourceLabel,
      durationMs: entry.durationMs,
      lastPositionMs: entry.lastPositionMs,
      updatedAt: entry.updatedAt,
      sourceStatus: librarySourceStatusFromVm(entry.sourceStatus),
      episodeCount: entry.episodeCount,
      primaryLanguageCode: entry.primaryLanguageCode,
      coverBlobHash: entry.coverBlobHash,
      sourceUri: entry.sourceUri,
      hostDeviceId: entry.hostDeviceId,
    );

LibraryCustomGroupVm libraryCustomGroupToVm(LibraryCustomGroup group) =>
    LibraryCustomGroupVm(
      id: group.id,
      title: group.title,
      sortOrder: group.sortOrder,
    );

MediaVocabItemVm mediaVocabItemToVm(MediaVocabItem item) => MediaVocabItemVm(
      id: item.id,
      word: item.word,
      meaning: item.meaning,
      cefrLevel: item.cefrLevel,
      contextSentence: item.contextSentence,
    );

MediaClipSummaryVm mediaClipSummaryToVm(MediaClipSummary clip) =>
    MediaClipSummaryVm(
      id: clip.id,
      title: clip.title,
      startMs: clip.startMs,
      endMs: clip.endMs,
      audioBlobHash: clip.audioBlobHash,
      isSourceDetached: clip.isSourceDetached,
    );

MediaDetailVm mediaDetailToVm(MediaDetailSnapshot detail) => MediaDetailVm(
      id: detail.id,
      mediaType: detail.mediaType,
      title: detail.title,
      sourceScheme: detail.sourceScheme,
      sourceUri: detail.sourceUri,
      sourceLabel: detail.sourceLabel,
      durationMs: detail.durationMs,
      lastPositionMs: detail.lastPositionMs,
      sourceStatus: mediaSourceStatusToVm(detail.sourceStatus),
      cues: detail.cues
          .map(
            (cue) => LibrarySubtitleCueVm(
              index: cue.index,
              startMs: cue.startMs,
              endMs: cue.endMs,
              text: cue.text,
              translation: cue.translation,
            ),
          )
          .toList(growable: false),
      words: detail.words.map(mediaVocabItemToVm).toList(growable: false),
      clips: detail.clips.map(mediaClipSummaryToVm).toList(growable: false),
      primaryLanguageCode: detail.primaryLanguageCode,
      primaryLanguageMatchStatus: detail.primaryLanguageMatchStatus,
      sourceConnId: detail.sourceConnId,
      coverBlobHash: detail.coverBlobHash,
      hostDeviceId: detail.hostDeviceId,
    );

SeriesDetailVm seriesDetailToVm(SeriesDetailSnapshot series) => SeriesDetailVm(
      id: series.id,
      title: series.title,
      kind: series.kind,
      rssConnId: series.rssConnId,
      coverBlobHash: series.coverBlobHash,
      isRssConnectionMissing: series.isRssConnectionMissing,
      episodes: series.episodes
          .map(
            (ep) => SeriesEpisodeSummaryVm(
              id: ep.id,
              title: ep.title,
              episodeOrder: ep.episodeOrder,
              durationMs: ep.durationMs,
              lastPositionMs: ep.lastPositionMs,
              sourceStatus: mediaSourceStatusToVm(ep.sourceStatus),
              primaryLanguageCode: ep.primaryLanguageCode,
              sourceLabel: ep.sourceLabel,
            ),
          )
          .toList(growable: false),
      resumeEpisodeIndex: series.resumeEpisodeIndex,
      words: series.words.map(mediaVocabItemToVm).toList(growable: false),
      clips: series.clips.map(mediaClipSummaryToVm).toList(growable: false),
    );

SmartDeleteImpactVm smartDeleteImpactToVm(SmartDeleteImpact impact) =>
    SmartDeleteImpactVm(
      clipCount: impact.clipCount,
      flashcardCount: impact.flashcardCount,
      dictationCount: impact.dictationCount,
      episodeCount: impact.episodeCount,
    );
