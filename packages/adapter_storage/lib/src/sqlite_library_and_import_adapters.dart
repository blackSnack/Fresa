import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:path/path.dart' as p;

import 'database_connection_pool.dart';
import 'local_media_scanner.dart';
import 'natural_sort.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';
import 'sqlite_subtitle_repository_adapter.dart';

/// Read-only [CasAssetStorePort] adapter scoped to a single Study Library.
///
/// Direct ownerless writes/releases are rejected explicitly so every CAS blob
/// remains tracked in `asset_blob_refs` (ADR-0008).
final class SqliteCasAssetStoreAdapter implements CasAssetStorePort {
  const SqliteCasAssetStoreAdapter({
    required this.libraryId,
    required this.assetLedger,
  });

  final StudyLibraryId libraryId;
  final AssetLedgerPort assetLedger;

  @override
  Future<Result<AssetBlobRecord, EchoError>> putBytes({
    required Uint8List bytes,
    required String mimeType,
    required String extension,
  }) async =>
      const Err<AssetBlobRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '分库模式禁止无主 CAS 写入，请使用 AssetLedgerPort 指定 ownerKind/ownerId',
        ),
      );

  @override
  Future<Result<int, EchoError>> releaseRef(String sha256Hash) async =>
      const Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '分库模式禁止无主 CAS 释放，请使用 AssetLedgerPort.releaseAssetRef',
        ),
      );

  @override
  Future<Result<Uint8List?, EchoError>> readBytes(String sha256Hash) =>
      assetLedger.readAssetBytes(libraryId, sha256Hash);
}

/// Split-DB [MediaMetadataWritePort] scoped to a single [StudyLibraryId]
/// (ADR-0007, ADR-0008).
final class SqliteMediaMetadataWriteAdapter implements MediaMetadataWritePort {
  const SqliteMediaMetadataWriteAdapter({
    required this.libraryId,
    required this.mediaLibrary,
    required this.containerAndGroup,
  });

  final StudyLibraryId libraryId;
  final MediaLibraryPort mediaLibrary;
  final ContainerAndGroupPort containerAndGroup;

  @override
  Future<Result<void, EchoError>> updateMediaMetadata({
    required String mediaId,
    int? durationMs,
    String? coverBlobHash,
  }) async {
    final existingRes = await mediaLibrary.getMediaItem(libraryId, mediaId);
    if (existingRes.isErr) {
      return Err<void, EchoError>(existingRes.errorOrNull!);
    }
    final existing = existingRes.valueOrNull;
    if (existing == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '媒体不存在或已移除'),
      );
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    return mediaLibrary.updateMediaItem(
      libraryId,
      existing.copyWith(
        durationMs: durationMs ?? existing.durationMs,
        coverBlobHash: coverBlobHash ?? existing.coverBlobHash,
        updatedAt: now,
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> updateContainerCover({
    required String containerId,
    required String coverBlobHash,
  }) =>
      containerAndGroup.updateContainerCover(
        libraryId,
        containerId,
        coverBlobHash,
      );

  @override
  Future<Result<void, EchoError>> updatePlaybackPosition({
    required String mediaId,
    required int positionMs,
    int? durationMs,
  }) =>
      mediaLibrary.updatePlaybackPosition(
        libraryId,
        mediaId,
        positionMs,
        durationMs: durationMs,
      );
}

/// Production no-op [DemoSeederPort] complying with #120 ruling 12 (never
/// seeds new demo items or touches any database file).
final class NoOpDemoSeeder implements DemoSeederPort {
  const NoOpDemoSeeder();

  @override
  Future<Result<bool, EchoError>> seedIfNeeded() async =>
      const Ok<bool, EchoError>(false);
}

/// Split-DB [LibraryDataPort] backed strictly by [MediaLibraryPort],
/// [ContainerAndGroupPort], and [SubtitleSnapshotPort] (ADR-0007, ADR-0008).
final class SqliteLibraryDataAdapter implements LibraryDataPort {
  const SqliteLibraryDataAdapter({
    required this.libraryId,
    required this.mediaLibrary,
    required this.containerAndGroup,
    required this.snapshotPort,
    this.cefrLevel = 'B1',
  });

  final StudyLibraryId libraryId;
  final MediaLibraryPort mediaLibrary;
  final ContainerAndGroupPort containerAndGroup;
  final SubtitleSnapshotPort snapshotPort;
  final String cefrLevel;

  static MediaSourceStatus _mapAvailability(MediaSourceAvailability a) =>
      switch (a) {
        MediaSourceAvailability.available => MediaSourceStatus.available,
        MediaSourceAvailability.missing => MediaSourceStatus.missing,
        MediaSourceAvailability.offline => MediaSourceStatus.offline,
        MediaSourceAvailability.sourceUnavailable =>
          MediaSourceStatus.sourceUnavailable,
      };

  static String _humanScheme(MediaSourceScheme scheme) => switch (scheme) {
        MediaSourceScheme.asset => '内置演示',
        MediaSourceScheme.local => '本地',
        MediaSourceScheme.smb => 'SMB',
        MediaSourceScheme.webdav => 'WebDAV',
        MediaSourceScheme.rss => 'RSS 播客',
        MediaSourceScheme.stream => '流式',
      };

  @override
  Future<Result<List<LibraryEntry>, EchoError>> loadLibraryEntries({
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  }) async {
    final res = await mediaLibrary.listLibraryEntries(
      libraryId,
      filter: filter,
      customGroupId: customGroupId,
      sort: sort,
      searchQuery: searchQuery,
    );
    return res.map(
      (rows) => rows
          .map(
            (e) => LibraryEntry(
              id: e.id,
              isContainer: e.isContainer,
              mediaType: e.mediaType,
              title: e.title,
              sourceScheme: e.sourceScheme.dbValue,
              sourceLabel: e.isContainer && e.episodeCount == 0
                  ? '剧集'
                  : _humanScheme(e.sourceScheme),
              durationMs: e.durationMs,
              lastPositionMs: e.lastPositionMs,
              updatedAt: e.updatedAt,
              sourceStatus: _mapAvailability(e.sourceAvailability),
              episodeCount: e.episodeCount,
              primaryLanguageCode: e.primaryLanguageCode,
              coverBlobHash: e.coverBlobHash,
              sourceUri: e.sourceUri,
              hostDeviceId: e.hostDeviceId,
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Future<Result<void, EchoError>> renameLibraryEntry({
    required String entryId,
    required bool isContainer,
    required String title,
  }) =>
      isContainer
          ? containerAndGroup.renameContainer(libraryId, entryId, title)
          : mediaLibrary.renameMedia(libraryId, entryId, title);

  @override
  Future<Result<List<LibraryCustomGroup>, EchoError>> loadCustomGroups() async {
    final res = await containerAndGroup.listCustomGroups(libraryId);
    return res.map(
      (rows) => rows
          .map(
            (g) => LibraryCustomGroup(
              id: g.id,
              title: g.title,
              sortOrder: g.sortOrder,
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Future<Result<LibraryCustomGroup, EchoError>> createCustomGroup(
    String title,
  ) async {
    final res = await containerAndGroup.createCustomGroup(libraryId, title);
    return res.map(
      (g) => LibraryCustomGroup(
        id: g.id,
        title: g.title,
        sortOrder: g.sortOrder,
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> deleteCustomGroup(String groupId) =>
      containerAndGroup.deleteCustomGroup(libraryId, groupId);

  @override
  Future<Result<void, EchoError>> assignToCustomGroup({
    required String groupId,
    required CustomGroupMemberKind memberKind,
    required String memberId,
  }) =>
      containerAndGroup.assignToCustomGroup(
        libraryId,
        groupId: groupId,
        memberKind: memberKind == CustomGroupMemberKind.container
            ? GroupMemberKind.container
            : GroupMemberKind.mediaItem,
        memberId: memberId,
      );

  @override
  Future<Result<MediaDetailSnapshot, EchoError>> loadMediaDetail(
    String mediaId,
  ) async {
    final detailRes = await mediaLibrary.loadMediaDetail(libraryId, mediaId);
    if (detailRes.isErr) {
      return Err<MediaDetailSnapshot, EchoError>(detailRes.errorOrNull!);
    }
    final detail = detailRes.valueOrNull!;
    final snapRes = await snapshotPort.loadEffectiveSnapshot(
      libraryId,
      mediaId,
      cefrLevel: cefrLevel,
    );
    if (snapRes.isErr) {
      return Err<MediaDetailSnapshot, EchoError>(snapRes.errorOrNull!);
    }
    final snap = snapRes.valueOrNull!;
    final item = detail.item;
    return Ok<MediaDetailSnapshot, EchoError>(
      MediaDetailSnapshot(
        id: item.id,
        mediaType: item.mediaType,
        title: item.title,
        sourceScheme: item.sourceScheme.dbValue,
        sourceUri: item.sourceUri,
        sourceLabel: _humanScheme(item.sourceScheme),
        durationMs: item.durationMs,
        lastPositionMs: item.lastPositionMs,
        sourceStatus: _mapAvailability(detail.sourceAvailability),
        primaryLanguageCode: snap.primaryLanguageCode,
        primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
        sourceConnId: item.sourceConnId,
        coverBlobHash: detail.effectiveCoverBlobHash,
        hostDeviceId: item.hostDeviceId,
        cues: snap.cues
            .map(
              (c) => LibrarySubtitleCue(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false),
        words: detail.words
            .map(
              (w) => MediaVocabItem(
                id: w.id,
                word: w.frontText,
                meaning: w.backMeaning ?? '',
                cefrLevel: w.cefrLevel,
                contextSentence: w.contextSentence,
              ),
            )
            .toList(growable: false),
        clips: detail.clips
            .map(
              (c) => MediaClipSummary(
                id: c.id,
                title: c.title,
                startMs: c.startMs,
                endMs: c.endMs,
                audioBlobHash: c.audioBlobHash,
                isSourceDetached: c.isSourceDetached,
              ),
            )
            .toList(growable: false),
      ),
    );
  }

  @override
  Future<Result<SeriesDetailSnapshot, EchoError>> loadSeriesDetail(
    String containerId,
  ) async {
    final res = await containerAndGroup.loadSeriesDetail(libraryId, containerId);
    if (res.isErr) {
      return Err<SeriesDetailSnapshot, EchoError>(res.errorOrNull!);
    }
    final detail = res.valueOrNull!;
    final container = detail.container;
    final isRssMissing = container.kind == MediaContainerKind.podcast &&
        (container.rssConnId == null ||
            container.rssConnId!.isEmpty ||
            detail.episodes.any(
              (e) =>
                  e.item.sourceScheme == MediaSourceScheme.rss &&
                  e.sourceAvailability ==
                      MediaSourceAvailability.sourceUnavailable,
            ));
    return Ok<SeriesDetailSnapshot, EchoError>(
      SeriesDetailSnapshot(
        id: container.id,
        title: container.title,
        kind: container.kind.dbValue,
        rssConnId: container.rssConnId,
        coverBlobHash: container.coverBlobHash,
        isRssConnectionMissing: isRssMissing,
        resumeEpisodeIndex: detail.resumeEpisodeIndex,
        episodes: detail.episodes
            .map(
              (e) => SeriesEpisodeSummary(
                id: e.item.id,
                title: e.item.title,
                episodeOrder: e.item.episodeOrder,
                durationMs: e.item.durationMs,
                lastPositionMs: e.item.lastPositionMs,
                sourceStatus: _mapAvailability(e.sourceAvailability),
                primaryLanguageCode: e.primaryLanguageCode,
                sourceLabel: _humanScheme(e.item.sourceScheme),
              ),
            )
            .toList(growable: false),
        words: detail.words
            .map(
              (w) => MediaVocabItem(
                id: w.id,
                word: w.frontText,
                meaning: w.backMeaning ?? '',
                cefrLevel: w.cefrLevel,
                contextSentence: w.contextSentence,
              ),
            )
            .toList(growable: false),
        clips: detail.clips
            .map(
              (c) => MediaClipSummary(
                id: c.id,
                title: c.title,
                startMs: c.startMs,
                endMs: c.endMs,
                audioBlobHash: c.audioBlobHash,
                isSourceDetached: c.isSourceDetached,
              ),
            )
            .toList(growable: false),
      ),
    );
  }
}

/// Split-DB [SmartDeleteDataPort] delegating strictly to [SmartDeletePort].
final class SqliteSmartDeleteDataAdapter implements SmartDeleteDataPort {
  const SqliteSmartDeleteDataAdapter({
    required this.libraryId,
    required this.smartDelete,
  });

  final StudyLibraryId libraryId;
  final SmartDeletePort smartDelete;

  static SmartDeleteImpact _mapImpact(LibrarySmartDeleteImpact i) =>
      SmartDeleteImpact(
        clipCount: i.clipCount,
        flashcardCount: i.flashcardCount,
        dictationCount: i.dictationCount,
        episodeCount: i.episodeCount,
      );

  static SmartDeleteReport _mapReport(LibrarySmartDeleteReport r) =>
      SmartDeleteReport(
        removedMediaCount: r.removedMediaCount,
        detachedClipCount: r.detachedClipCount,
        deletedClipCount: r.deletedClipCount,
        deletedFlashcardCount: r.deletedFlashcardCount,
        releasedBlobCount: r.releasedBlobRefCount,
      );

  @override
  Future<Result<SmartDeleteImpact, EchoError>> inspectMediaReferences(
    String mediaId,
  ) async =>
      (await smartDelete.inspectMediaImpact(libraryId, mediaId))
          .map(_mapImpact);

  @override
  Future<Result<SmartDeleteImpact, EchoError>> inspectSeriesReferences(
    String containerId,
  ) async =>
      (await smartDelete.inspectSeriesImpact(libraryId, containerId))
          .map(_mapImpact);

  @override
  Future<Result<SmartDeleteReport, EchoError>> deleteMedia({
    required String mediaId,
    required SmartDeleteMode mode,
  }) async =>
      (await smartDelete.deleteMedia(libraryId, mediaId, mode)).map(_mapReport);

  @override
  Future<Result<SmartDeleteReport, EchoError>> deleteSeries({
    required String containerId,
    required SmartDeleteMode mode,
  }) async =>
      (await smartDelete.deleteSeries(libraryId, containerId, mode))
          .map(_mapReport);
}

/// Split-DB [PodcastLibraryStore] backed strictly by `study_<lang>.sqlite`
/// (hard-delete schema, UUIDv4 IDs).
final class SqlitePodcastLibraryStoreAdapter implements PodcastLibraryStore {
  const SqlitePodcastLibraryStoreAdapter({
    required this.pool,
    required this.libraryId,
  });

  final StorageDatabasePool pool;
  final StudyLibraryId libraryId;

  @override
  Future<Result<bool, EchoError>> hasContainerNamed(String title) async {
    try {
      final dup = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyMediaContainers)
              ..where(
                (t) =>
                    t.kind.equals(MediaContainerKind.podcast.dbValue) &
                    t.title.equals(title),
              ))
            .getSingleOrNull(),
      );
      return Ok<bool, EchoError>(dup != null);
    } catch (e) {
      return Err<bool, EchoError>(
        mapStorageError(e, fallbackMessage: '检查播客名称失败'),
      );
    }
  }

  @override
  Future<Result<String, EchoError>> createPodcastSubscription({
    required String title,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final containerId = UuidV4.generate();
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          await db.into(db.studyMediaContainers).insert(
                StudyMediaContainersCompanion.insert(
                  id: containerId,
                  kind: MediaContainerKind.podcast.dbValue,
                  title: title,
                  rssConnId: Value(rssConnId),
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          var order = 0;
          for (final ep in episodesOldestFirst) {
            final dup = await (db.select(db.studyMediaItems)
                  ..where(
                    (t) =>
                        t.sourceScheme.equals(MediaSourceScheme.rss.dbValue) &
                        t.sourceUri.equals(ep.enclosureUrl),
                  ))
                .getSingleOrNull();
            if (dup != null) continue;
            order++;
            await db.into(db.studyMediaItems).insert(
                  StudyMediaItemsCompanion.insert(
                    id: UuidV4.generate(),
                    mediaType: ep.mediaType,
                    title: ep.title,
                    containerId: Value(containerId),
                    episodeOrder: Value(order),
                    sourceScheme: MediaSourceScheme.rss.dbValue,
                    sourceUri: ep.enclosureUrl,
                    sourceConnId: Value(rssConnId),
                    durationMs: Value(ep.durationMs),
                    createdAt: now,
                    updatedAt: now,
                  ),
                );
          }
        }),
      );
      return Ok<String, EchoError>(containerId);
    } catch (e) {
      return Err<String, EchoError>(
        mapStorageError(e, fallbackMessage: '订阅播客失败'),
      );
    }
  }

  @override
  Future<Result<List<String>, EchoError>> importStandaloneEpisodes(
    List<ParsedPodcastEpisode> episodes,
  ) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final insertedIds = <String>[];
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          for (final ep in episodes) {
            final dup = await (db.select(db.studyMediaItems)
                  ..where(
                    (t) =>
                        t.sourceScheme.equals(MediaSourceScheme.rss.dbValue) &
                        t.sourceUri.equals(ep.enclosureUrl),
                  ))
                .getSingleOrNull();
            if (dup != null) continue;
            final mediaId = UuidV4.generate();
            await db.into(db.studyMediaItems).insert(
                  StudyMediaItemsCompanion.insert(
                    id: mediaId,
                    mediaType: ep.mediaType,
                    title: ep.title,
                    sourceScheme: MediaSourceScheme.rss.dbValue,
                    sourceUri: ep.enclosureUrl,
                    durationMs: Value(ep.durationMs),
                    createdAt: now,
                    updatedAt: now,
                  ),
                );
            insertedIds.add(mediaId);
          }
        }),
      );
      return Ok<List<String>, EchoError>(insertedIds);
    } catch (e) {
      return Err<List<String>, EchoError>(
        mapStorageError(e, fallbackMessage: '导入播客单集失败'),
      );
    }
  }

  @override
  Future<Result<PodcastContainerSnapshot?, EchoError>> loadPodcastContainer(
    String containerId,
  ) async {
    try {
      final snapshot = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final container = await (db.select(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .getSingleOrNull();
          if (container == null) return null;
          final existingRows = await (db.select(db.studyMediaItems)
                ..where((t) => t.containerId.equals(containerId)))
              .get();
          final maxOrder = existingRows.fold<int>(
            0,
            (maxVal, e) => e.episodeOrder > maxVal ? e.episodeOrder : maxVal,
          );
          return PodcastContainerSnapshot(
            id: container.id,
            title: container.title,
            rssConnId: container.rssConnId,
            existingEpisodeUris: existingRows.map((e) => e.sourceUri).toSet(),
            maxEpisodeOrder: maxOrder,
          );
        },
      );
      return Ok<PodcastContainerSnapshot?, EchoError>(snapshot);
    } catch (e) {
      return Err<PodcastContainerSnapshot?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取播客容器失败'),
      );
    }
  }

  @override
  Future<Result<int, EchoError>> appendPodcastEpisodes({
    required String containerId,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final added = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final existingRows = await (db.select(db.studyMediaItems)
                ..where((t) => t.containerId.equals(containerId)))
              .get();
          final existingUris = existingRows.map((e) => e.sourceUri).toSet();
          var nextOrder = existingRows.fold<int>(
            0,
            (maxVal, e) => e.episodeOrder > maxVal ? e.episodeOrder : maxVal,
          );
          var count = 0;
          for (final ep in episodesOldestFirst) {
            if (existingUris.contains(ep.enclosureUrl)) continue;
            final globalDup = await (db.select(db.studyMediaItems)
                  ..where(
                    (t) =>
                        t.sourceScheme.equals(MediaSourceScheme.rss.dbValue) &
                        t.sourceUri.equals(ep.enclosureUrl),
                  ))
                .getSingleOrNull();
            if (globalDup != null) continue;
            nextOrder++;
            await db.into(db.studyMediaItems).insert(
                  StudyMediaItemsCompanion.insert(
                    id: UuidV4.generate(),
                    mediaType: ep.mediaType,
                    title: ep.title,
                    containerId: Value(containerId),
                    episodeOrder: Value(nextOrder),
                    sourceScheme: MediaSourceScheme.rss.dbValue,
                    sourceUri: ep.enclosureUrl,
                    sourceConnId: Value(rssConnId),
                    durationMs: Value(ep.durationMs),
                    createdAt: now,
                    updatedAt: now,
                  ),
                );
            existingUris.add(ep.enclosureUrl);
            count++;
          }
          if (count > 0) {
            await (db.update(db.studyMediaContainers)
                  ..where((t) => t.id.equals(containerId)))
                .write(
              StudyMediaContainersCompanion(updatedAt: Value(now)),
            );
          }
          return count;
        }),
      );
      return Ok<int, EchoError>(added);
    } catch (e) {
      return Err<int, EchoError>(
        mapStorageError(e, fallbackMessage: '刷新播客更新失败'),
      );
    }
  }
}

final class _ResolvedLocalMetadata {
  const _ResolvedLocalMetadata({
    required this.durationMs,
    this.firstFrameJpeg,
  });

  final int durationMs;
  final Uint8List? firstFrameJpeg;
}

/// Split-DB [ImportDataPort] writing media & sidecar subtitles strictly into
/// `study_<lang>.sqlite` with explicit `asset_blob_refs` while reading global
/// remote connections and `import.last_browse_dir` from `global.sqlite`
/// (ADR-0007, ADR-0008).
final class SqliteImportDataAdapter implements ImportDataPort {
  SqliteImportDataAdapter({
    required this.pool,
    required this.libraryId,
    required this.globalStorage,
    required this.assetLedger,
    required this.subtitleRepo,
    this.eventBus,
    SecurityBookmarkService? bookmarkService,
    MediaMetadataProbe? metadataProbe,
    LanguagePackRegistry? languagePackRegistry,
  })  : _bookmarkService = bookmarkService ?? const LocalPathBookmarkService(),
        _metadataProbe = metadataProbe,
        _languagePackRegistry = languagePackRegistry;

  static const String lastBrowseDirSettingKey = 'import.last_browse_dir';

  final StorageDatabasePool pool;
  final StudyLibraryId libraryId;
  final GlobalStoragePort globalStorage;
  final AssetLedgerPort assetLedger;
  final SqliteSubtitleRepositoryAdapter subtitleRepo;
  final DomainEventBus? eventBus;
  final SecurityBookmarkService _bookmarkService;
  final MediaMetadataProbe? _metadataProbe;
  final LanguagePackRegistry? _languagePackRegistry;

  @override
  Future<Result<String, EchoError>> importSingleMedia({
    required String filePath,
    required String mediaType,
    String? sidecarSubtitlePath,
    List<String> companionSubtitlePaths = const <String>[],
    int durationMs = 0,
    bool splitBilingual = false,
  }) async {
    try {
      final bookmarkRes = await _bookmarkService.createBookmark(filePath);
      if (bookmarkRes.isErr) {
        return Err<String, EchoError>(bookmarkRes.errorOrNull!);
      }
      final storedUri = bookmarkRes.valueOrNull!;
      final dup = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyMediaItems)
              ..where(
                (t) =>
                    t.sourceScheme.equals(MediaSourceScheme.local.dbValue) &
                    t.sourceUri.equals(storedUri),
              ))
            .getSingleOrNull(),
      );
      if (dup != null) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.duplicatePath,
            message: '资料库中已存在',
          ),
        );
      }

      final metadata = await _resolveLocalMetadata(
        filePath: filePath,
        mediaType: mediaType,
        fallbackDurationMs: durationMs,
      );
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final mediaId = UuidV4.generate();
      final title = p.basenameWithoutExtension(filePath);

      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.into(db.studyMediaItems).insert(
              StudyMediaItemsCompanion.insert(
                id: mediaId,
                mediaType: mediaType,
                title: title.isEmpty ? p.basename(filePath) : title,
                sourceScheme: MediaSourceScheme.local.dbValue,
                sourceUri: storedUri,
                durationMs: Value(metadata.durationMs),
                createdAt: now,
                updatedAt: now,
              ),
            ),
      );

      await _attachFirstFrame(
        mediaId: mediaId,
        firstFrameJpeg: metadata.firstFrameJpeg,
      );

      final sidecar = sidecarSubtitlePath ??
          LocalMediaScanner.findMatchingSidecarSubtitle(
            filePath,
            companionSubtitlePaths: companionSubtitlePaths,
          );
      await _bindSidecarOrBytes(
        mediaId: mediaId,
        sidecarPath: sidecar,
        splitBilingual: splitBilingual,
      );

      eventBus?.emit(
        MediaLibraryChangedEvent(mediaId: mediaId, reason: 'import_single'),
      );
      return Ok<String, EchoError>(mediaId);
    } catch (e) {
      return Err<String, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '导入本地媒体失败',
          duplicatePathMessage: '资料库中已存在',
        ),
      );
    }
  }

  @override
  Future<Result<String, EchoError>> importRemoteMedia({
    required String sourceScheme,
    required String sourceUri,
    required String title,
    required String mediaType,
    String? sourceConnId,
    int durationMs = 0,
    Uint8List? sidecarSubtitleBytes,
    String? sidecarSubtitleFileName,
  }) async {
    final trimmedUri = sourceUri.trim();
    if (trimmedUri.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '媒体地址不能为空'),
      );
    }
    try {
      final dup = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyMediaItems)
              ..where(
                (t) =>
                    t.sourceScheme.equals(sourceScheme) &
                    t.sourceUri.equals(trimmedUri),
              ))
            .getSingleOrNull(),
      );
      if (dup != null) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.duplicatePath,
            message: '资料库中已存在',
          ),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final mediaId = UuidV4.generate();
      final cleanTitle = title.trim().isEmpty ? trimmedUri : title.trim();

      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.into(db.studyMediaItems).insert(
              StudyMediaItemsCompanion.insert(
                id: mediaId,
                mediaType: mediaType,
                title: cleanTitle,
                sourceScheme: sourceScheme,
                sourceUri: trimmedUri,
                sourceConnId: Value(sourceConnId),
                durationMs: Value(durationMs),
                createdAt: now,
                updatedAt: now,
              ),
            ),
      );

      await _bindSidecarOrBytes(
        mediaId: mediaId,
        bytes: sidecarSubtitleBytes,
        fileName: sidecarSubtitleFileName,
      );

      eventBus?.emit(
        MediaLibraryChangedEvent(mediaId: mediaId, reason: 'import_remote'),
      );
      return Ok<String, EchoError>(mediaId);
    } catch (e) {
      return Err<String, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '导入远程媒体失败',
          duplicatePathMessage: '资料库中已存在',
        ),
      );
    }
  }

  @override
  Future<Result<SingleBatchImportResult, EchoError>> importPickedFiles(
    PickedLocalFiles picked, {
    String? fallbackMediaType,
    String? targetLanguageCode,
    bool splitBilingual = false,
  }) async {
    final mediaPaths = <String>[];
    final subtitlePaths = <String>[];
    for (final rawPath in picked.filePaths) {
      if (LocalMediaScanner.isSubtitleFile(rawPath)) {
        subtitlePaths.add(rawPath);
      } else if (LocalMediaScanner.classifyMediaType(rawPath) != null ||
          fallbackMediaType != null) {
        mediaPaths.add(rawPath);
      }
    }

    final targetPack =
        _languagePackRegistry?.requireByCode(targetLanguageCode) ??
            BaseLanguagePacks.requireByCode(targetLanguageCode);
    final importedIds = <String>[];
    final duplicatePaths = <String>[];
    final previews = <ImportTrackMatchPreview>[];
    EchoError? firstFailure;
    var boundSubs = 0;

    for (final mediaPath in mediaPaths) {
      final inferred =
          LocalMediaScanner.classifyMediaType(mediaPath) ?? fallbackMediaType;
      if (inferred == null) continue;
      final sidecar = LocalMediaScanner.findMatchingSidecarSubtitle(
        mediaPath,
        companionSubtitlePaths: subtitlePaths,
      );
      final res = await importSingleMedia(
        filePath: mediaPath,
        mediaType: inferred,
        sidecarSubtitlePath: sidecar,
        companionSubtitlePaths: subtitlePaths,
        splitBilingual: splitBilingual,
      );
      if (res.isOk) {
        final id = res.valueOrNull!;
        importedIds.add(id);
        final boundPrimary = await pool.withLibraryDb(
          libraryId,
          (StudyLibraryDatabase db) => (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(id) &
                      t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
                ))
              .getSingleOrNull(),
        );
        final sidecarName = sidecar == null ? null : p.basename(sidecar);
        final subLang = boundPrimary?.languageCode;
        final subMatched =
            subLang != null && targetPack.matchesSubtitleTag(subLang);
        if (boundPrimary != null) boundSubs++;
        previews.add(
          ImportTrackMatchPreview(
            mediaTitle: p.basenameWithoutExtension(mediaPath),
            selectedAudioLabel: '默认音轨（未检测到语种元数据）',
            audioMatchedLanguage: false,
            primarySubtitleLabel: boundPrimary != null ? sidecarName : null,
            primarySubtitleLanguageCode: subLang,
            primarySubtitleMatched: subMatched,
          ),
        );
      } else if (res.errorOrNull?.code == EchoErrorCode.duplicatePath) {
        duplicatePaths.add(mediaPath);
      } else {
        firstFailure ??= res.errorOrNull;
      }
    }

    if (importedIds.isEmpty && duplicatePaths.isEmpty && firstFailure != null) {
      return Err<SingleBatchImportResult, EchoError>(firstFailure);
    }

    return Ok<SingleBatchImportResult, EchoError>(
      SingleBatchImportResult(
        importedMediaIds: importedIds,
        duplicatePaths: duplicatePaths,
        autoBoundSubtitleCount: boundSubs,
        matchPreviews: previews,
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> relinkMissingMedia({
    required String mediaId,
    required String newFilePath,
  }) async {
    try {
      final bookmarkRes = await _bookmarkService.createBookmark(newFilePath);
      if (bookmarkRes.isErr) {
        return Err<void, EchoError>(bookmarkRes.errorOrNull!);
      }
      final newUri = bookmarkRes.valueOrNull!;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final conflict = await (db.select(db.studyMediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals(MediaSourceScheme.local.dbValue) &
                      t.sourceUri.equals(newUri) &
                      t.id.isNotIn(<String>[mediaId]),
                ))
              .getSingleOrNull();
          if (conflict != null) {
            throw const EchoError(
              code: EchoErrorCode.duplicatePath,
              message: '目标路径已被其他媒体条目占用',
            );
          }
          final updatedRows = await (db.update(db.studyMediaItems)
                ..where((t) => t.id.equals(mediaId)))
              .write(
            StudyMediaItemsCompanion(
              sourceUri: Value(newUri),
              updatedAt: Value(now),
            ),
          );
          if (updatedRows == 0) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '未找到待重新定位的媒体条目',
            );
          }
        },
      );
      eventBus?.emit(MediaLibraryChangedEvent(mediaId: mediaId, reason: 'relink'));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '重新定位原文件失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateResolvedBookmark({
    required String mediaId,
    required String refreshedBookmark,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.update(db.studyMediaItems)
              ..where((t) => t.id.equals(mediaId)))
            .write(
          StudyMediaItemsCompanion(
            sourceUri: Value(refreshedBookmark),
            updatedAt: Value(now),
          ),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新安全书签失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> relinkMediaConnection({
    required String mediaId,
    required String connectionId,
  }) async {
    try {
      final connRes = await globalStorage.getRemoteConnection(connectionId);
      if (connRes.isErr) {
        return Err<void, EchoError>(connRes.errorOrNull!);
      }
      final conn = connRes.valueOrNull;
      if (conn == null) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '所选远程连接不存在'),
        );
      }

      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final item = await (db.select(db.studyMediaItems)
                ..where((t) => t.id.equals(mediaId)))
              .getSingleOrNull();
          if (item == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '媒体条目不存在',
            );
          }
          if (conn.protocol.dbValue != item.sourceScheme) {
            throw const EchoError(
              code: EchoErrorCode.invalidInput,
              message: '所选连接协议与该媒体来源不匹配',
            );
          }
          if (item.sourceScheme == 'webdav') {
            final itemUri = Uri.tryParse(item.sourceUri);
            final connUri = Uri.tryParse(conn.endpointUrl);
            if (itemUri == null ||
                connUri == null ||
                itemUri.scheme.toLowerCase() != connUri.scheme.toLowerCase() ||
                itemUri.host.toLowerCase() != connUri.host.toLowerCase() ||
                itemUri.port != connUri.port) {
              throw const EchoError(
                code: EchoErrorCode.invalidInput,
                message: '所选 WebDAV 连接的协议、主机或端口与原媒体地址不一致',
              );
            }
          } else if (item.sourceScheme == 'smb') {
            final itemEp = validateSmbUrl(item.sourceUri).valueOrNull;
            final connEp = validateSmbUrl(conn.endpointUrl).valueOrNull;
            if (itemEp == null ||
                connEp == null ||
                itemEp.host != connEp.host ||
                itemEp.port != connEp.port ||
                itemEp.share != connEp.share) {
              throw const EchoError(
                code: EchoErrorCode.invalidInput,
                message: '所选 SMB 连接的主机、端口或共享名与原媒体地址不一致',
              );
            }
          }
          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          await (db.update(db.studyMediaItems)
                ..where((t) => t.id.equals(mediaId)))
              .write(
            StudyMediaItemsCompanion(
              sourceConnId: Value(conn.id),
              updatedAt: Value(now),
            ),
          );
        },
      );
      eventBus?.emit(
        MediaLibraryChangedEvent(
          mediaId: mediaId,
          reason: 'relink_connection',
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '重新关联远程连接失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> relinkPodcastConnection({
    required String containerId,
    required String connectionId,
  }) async {
    try {
      final connRes = await globalStorage.getRemoteConnection(connectionId);
      if (connRes.isErr) {
        return Err<void, EchoError>(connRes.errorOrNull!);
      }
      final conn = connRes.valueOrNull;
      if (conn == null || conn.protocol != RemoteProtocol.rss) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '请选择有效的 RSS 订阅连接',
          ),
        );
      }

      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final container = await (db.select(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .getSingleOrNull();
          if (container == null ||
              container.kind != MediaContainerKind.podcast.dbValue) {
            throw const EchoError(
              code: EchoErrorCode.invalidInput,
              message: '目标不是有效的播客订阅',
            );
          }
          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          await (db.update(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .write(
            StudyMediaContainersCompanion(
              rssConnId: Value(conn.id),
              updatedAt: Value(now),
            ),
          );
          await (db.update(db.studyMediaItems)
                ..where(
                  (t) =>
                      t.containerId.equals(containerId) &
                      t.sourceScheme.equals(MediaSourceScheme.rss.dbValue),
                ))
              .write(
            StudyMediaItemsCompanion(
              sourceConnId: Value(conn.id),
              updatedAt: Value(now),
            ),
          );
        }),
      );
      eventBus?.emit(
        MediaLibraryChangedEvent(
          containerId: containerId,
          reason: 'relink_podcast_connection',
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '重新关联 RSS 连接失败'),
      );
    }
  }

  @override
  Future<Result<bool, EchoError>> isContainerNameTaken(
    String title, {
    String kind = 'series',
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return const Ok<bool, EchoError>(false);
    try {
      final existing = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyMediaContainers)
              ..where((t) => t.kind.equals(kind) & t.title.equals(trimmed)))
            .getSingleOrNull(),
      );
      return Ok<bool, EchoError>(existing != null);
    } catch (e) {
      return Err<bool, EchoError>(
        mapStorageError(e, fallbackMessage: '检查剧集名称重复失败'),
      );
    }
  }

  @override
  Future<Result<List<ExistingSeriesSummary>, EchoError>>
      listExistingSeries() async {
    try {
      final list = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final containers = await (db.select(db.studyMediaContainers)
                ..where(
                  (t) => t.kind.equals(MediaContainerKind.series.dbValue),
                )
                ..orderBy([(t) => OrderingTerm(expression: t.title)]))
              .get();
          if (containers.isEmpty) {
            return const <ExistingSeriesSummary>[];
          }
          final activeItems = await db.select(db.studyMediaItems).get();
          final keysByContainer = <String, Set<String>>{};
          final countByContainer = <String, int>{};
          for (final item in activeItems) {
            final cid = item.containerId;
            if (cid == null || cid.isEmpty) continue;
            countByContainer[cid] = (countByContainer[cid] ?? 0) + 1;
            (keysByContainer[cid] ??= <String>{})
                .add('${item.sourceScheme}|${item.sourceUri}');
          }
          return containers
              .map(
                (c) => ExistingSeriesSummary(
                  id: c.id,
                  title: c.title,
                  episodeCount: countByContainer[c.id] ?? 0,
                  sourceKeys: keysByContainer[c.id] ?? const <String>{},
                ),
              )
              .toList(growable: false);
        },
      );
      return Ok<List<ExistingSeriesSummary>, EchoError>(list);
    } catch (e) {
      return Err<List<ExistingSeriesSummary>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取已有剧集列表失败'),
      );
    }
  }

  Future<String> _resolveEpisodeUri(SeriesEpisodeDraft ep) async {
    if (ep.sourceScheme == 'local') {
      final res = await _bookmarkService.createBookmark(ep.filePath);
      return res.fold(onOk: (uri) => uri, onErr: (err) => throw err);
    }
    return ep.filePath;
  }

  @override
  Future<Result<String, EchoError>> createVirtualSeries({
    required String title,
    required List<SeriesEpisodeDraft> episodes,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '剧集名称不能为空'),
      );
    }
    if (episodes.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '请至少保留一集媒体文件',
        ),
      );
    }
    try {
      final taken = await isContainerNameTaken(trimmed, kind: 'series');
      if (taken.valueOrNull ?? false) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.duplicateSeriesName,
            message: '已存在同名剧集，请修改名称',
          ),
        );
      }

      // Resolve bookmarks and probe local metadata outside the DB write
      // transaction so we never hold a SQLite lock across slow filesystem I/O.
      final prepared = <({
        SeriesEpisodeDraft draft,
        String epId,
        String uri,
        int order,
        _ResolvedLocalMetadata metadata,
      })>[];
      final seenKeys = <String>{};
      for (var i = 0; i < episodes.length; i++) {
        final ep = episodes[i];
        final uri = await _resolveEpisodeUri(ep);
        final key = '${ep.sourceScheme}|$uri';
        if (!seenKeys.add(key)) continue;
        final dup = await pool.withLibraryDb(
          libraryId,
          (StudyLibraryDatabase db) => (db.select(db.studyMediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals(ep.sourceScheme) &
                      t.sourceUri.equals(uri),
                ))
              .getSingleOrNull(),
        );
        if (dup != null) continue;
        final metadata = (!deferMetadataProbe && ep.sourceScheme == 'local')
            ? await _resolveLocalMetadata(
                filePath: ep.filePath,
                mediaType: ep.mediaType,
                fallbackDurationMs: ep.durationMs,
              )
            : _ResolvedLocalMetadata(durationMs: ep.durationMs);
        prepared.add((
          draft: ep,
          epId: UuidV4.generate(),
          uri: uri,
          order: i + 1,
          metadata: metadata,
        ));
      }
      if (prepared.isEmpty) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.duplicatePath,
            message: '所选分集已存在于资料库中',
          ),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final containerId = UuidV4.generate();
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          await db.into(db.studyMediaContainers).insert(
                StudyMediaContainersCompanion.insert(
                  id: containerId,
                  kind: MediaContainerKind.series.dbValue,
                  title: trimmed,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          for (final entry in prepared) {
            await db.into(db.studyMediaItems).insert(
                  StudyMediaItemsCompanion.insert(
                    id: entry.epId,
                    mediaType: entry.draft.mediaType,
                    title: entry.draft.title,
                    containerId: Value(containerId),
                    episodeOrder: Value(entry.order),
                    sourceScheme: entry.draft.sourceScheme,
                    sourceUri: entry.uri,
                    sourceConnId: Value(entry.draft.sourceConnId),
                    durationMs: Value(entry.metadata.durationMs),
                    createdAt: now,
                    updatedAt: now,
                  ),
                );
          }
        }),
      );

      String? seriesCoverHash;
      for (final entry in prepared) {
        final coverHash = await _attachFirstFrame(
          mediaId: entry.epId,
          firstFrameJpeg: entry.metadata.firstFrameJpeg,
        );
        if (seriesCoverHash == null && coverHash != null) {
          seriesCoverHash = coverHash;
        }
        await _bindSidecarOrBytes(
          mediaId: entry.epId,
          sidecarPath: entry.draft.sidecarSubtitlePath,
          bytes: entry.draft.preloadedSubtitleBytes,
          fileName: entry.draft.preloadedSubtitleFileName,
        );
      }

      if (seriesCoverHash != null) {
        await _attachContainerCoverRef(containerId, seriesCoverHash, now);
      }
      if (lastBrowseDir != null && lastBrowseDir.trim().isNotEmpty) {
        await globalStorage.setSetting(
          lastBrowseDirSettingKey,
          lastBrowseDir,
          updatedAtMs: now,
        );
      }
      eventBus?.emit(
        MediaLibraryChangedEvent(
          containerId: containerId,
          reason: 'create_series',
        ),
      );
      return Ok<String, EchoError>(containerId);
    } catch (e) {
      return Err<String, EchoError>(
        mapStorageError(
          e,
          fallbackMessage: '创建虚拟剧集失败',
          duplicateContainerMessage: '已存在同名剧集，请修改名称',
        ),
      );
    }
  }

  @override
  Future<Result<AppendEpisodesResult, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraft> candidates,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) async {
    try {
      final snapshot = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final existingItems = await (db.select(db.studyMediaItems)
                ..where((t) => t.containerId.equals(containerId)))
              .get();
          final container = await (db.select(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .getSingleOrNull();
          return (existingItems: existingItems, container: container);
        },
      );
      if (snapshot.container == null) {
        return const Err<AppendEpisodesResult, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '未找到目标剧集'),
        );
      }

      final existingKeys = snapshot.existingItems
          .map((e) => '${e.sourceScheme}|${e.sourceUri}')
          .toSet();
      var nextOrder = snapshot.existingItems.fold<int>(
        0,
        (prev, e) => e.episodeOrder > prev ? e.episodeOrder : prev,
      );
      String? seriesCoverHash = snapshot.container!.coverBlobHash;
      final hadContainerCover =
          seriesCoverHash != null && seriesCoverHash.isNotEmpty;

      final sorted = List<SeriesEpisodeDraft>.from(candidates)
        ..sort((a, b) => NaturalSort.compare(a.title, b.title));
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final prepared = <({
        SeriesEpisodeDraft draft,
        String epId,
        String uri,
        int order,
        _ResolvedLocalMetadata metadata,
      })>[];
      var skipped = 0;

      for (final ep in sorted) {
        final uri = await _resolveEpisodeUri(ep);
        final key = '${ep.sourceScheme}|$uri';
        if (existingKeys.contains(key)) {
          skipped++;
          continue;
        }
        final globalDup = await pool.withLibraryDb(
          libraryId,
          (StudyLibraryDatabase db) => (db.select(db.studyMediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals(ep.sourceScheme) &
                      t.sourceUri.equals(uri),
                ))
              .getSingleOrNull(),
        );
        if (globalDup != null) {
          skipped++;
          continue;
        }
        nextOrder++;
        final metadata = (!deferMetadataProbe && ep.sourceScheme == 'local')
            ? await _resolveLocalMetadata(
                filePath: ep.filePath,
                mediaType: ep.mediaType,
                fallbackDurationMs: ep.durationMs,
              )
            : _ResolvedLocalMetadata(durationMs: ep.durationMs);
        prepared.add((
          draft: ep,
          epId: UuidV4.generate(),
          uri: uri,
          order: nextOrder,
          metadata: metadata,
        ));
        existingKeys.add(key);
      }

      if (prepared.isNotEmpty) {
        await pool.withLibraryDb(
          libraryId,
          (StudyLibraryDatabase db) => db.transaction(() async {
            for (final entry in prepared) {
              await db.into(db.studyMediaItems).insert(
                    StudyMediaItemsCompanion.insert(
                      id: entry.epId,
                      mediaType: entry.draft.mediaType,
                      title: entry.draft.title,
                      containerId: Value(containerId),
                      episodeOrder: Value(entry.order),
                      sourceScheme: entry.draft.sourceScheme,
                      sourceUri: entry.uri,
                      sourceConnId: Value(entry.draft.sourceConnId),
                      durationMs: Value(entry.metadata.durationMs),
                      createdAt: now,
                      updatedAt: now,
                    ),
                  );
            }
            await (db.update(db.studyMediaContainers)
                  ..where((t) => t.id.equals(containerId)))
                .write(StudyMediaContainersCompanion(updatedAt: Value(now)));
          }),
        );
      }

      for (final entry in prepared) {
        final coverHash = await _attachFirstFrame(
          mediaId: entry.epId,
          firstFrameJpeg: entry.metadata.firstFrameJpeg,
        );
        if (seriesCoverHash == null && coverHash != null) {
          seriesCoverHash = coverHash;
        }
        await _bindSidecarOrBytes(
          mediaId: entry.epId,
          sidecarPath: entry.draft.sidecarSubtitlePath,
          bytes: entry.draft.preloadedSubtitleBytes,
          fileName: entry.draft.preloadedSubtitleFileName,
        );
      }

      if (!hadContainerCover && seriesCoverHash != null) {
        await _attachContainerCoverRef(containerId, seriesCoverHash, now);
      }
      if (lastBrowseDir != null && lastBrowseDir.trim().isNotEmpty) {
        await globalStorage.setSetting(
          lastBrowseDirSettingKey,
          lastBrowseDir,
          updatedAtMs: now,
        );
      }
      eventBus?.emit(
        MediaLibraryChangedEvent(
          containerId: containerId,
          reason: 'append_episodes',
        ),
      );
      return Ok<AppendEpisodesResult, EchoError>(
        AppendEpisodesResult(
          addedCount: prepared.length,
          skippedDuplicateCount: skipped,
        ),
      );
    } catch (e) {
      return Err<AppendEpisodesResult, EchoError>(
        mapStorageError(e, fallbackMessage: '添加分集失败'),
      );
    }
  }

  Future<void> _attachContainerCoverRef(
    String containerId,
    String coverHash,
    int now,
  ) async {
    await pool.withLibraryDb(
      libraryId,
      (StudyLibraryDatabase db) => db.transaction(() async {
        await AssetLedgerTx.attachRef(
          db,
          blobSha256: coverHash,
          ownerKind: AssetOwnerKind.container,
          ownerId: containerId,
        );
        await (db.update(db.studyMediaContainers)
              ..where((t) => t.id.equals(containerId)))
            .write(
          StudyMediaContainersCompanion(
            coverBlobHash: Value(coverHash),
            updatedAt: Value(now),
          ),
        );
      }),
    );
  }

  Future<_ResolvedLocalMetadata> _resolveLocalMetadata({
    required String filePath,
    required String mediaType,
    required int fallbackDurationMs,
  }) async {
    var resolvedDuration = fallbackDurationMs < 0 ? 0 : fallbackDurationMs;
    Uint8List? firstFrame;
    final probe = _metadataProbe;
    if (probe == null) {
      return _ResolvedLocalMetadata(durationMs: resolvedDuration);
    }
    // Opaque managed references (phasset:// / local-bookmark://) cannot be
    // opened directly by libmpv/MediaMetadataProbe; probing them stalls import
    // for the full probe timeout (8s+) and always fails. Defer probing and
    // cover capture to the bookmark-aware library metadata backfiller.
    if (MediaSourceHandle.isManagedLocalReference(filePath)) {
      return _ResolvedLocalMetadata(durationMs: resolvedDuration);
    }
    try {
      final result = await probe.probe(filePath, mediaType: mediaType);
      final metadata = result.valueOrNull;
      if (metadata == null) {
        return _ResolvedLocalMetadata(durationMs: resolvedDuration);
      }
      if (resolvedDuration <= 0 && metadata.durationMs > 0) {
        resolvedDuration = metadata.durationMs;
      }
      if (mediaType == 'video' &&
          metadata.firstFrameJpeg != null &&
          metadata.firstFrameJpeg!.isNotEmpty) {
        firstFrame = metadata.firstFrameJpeg;
      }
    } catch (_) {
      // Broken codec/metadata probe must not block media import.
    }
    return _ResolvedLocalMetadata(
      durationMs: resolvedDuration,
      firstFrameJpeg: firstFrame,
    );
  }

  Future<String?> _attachFirstFrame({
    required String mediaId,
    required Uint8List? firstFrameJpeg,
  }) async {
    if (firstFrameJpeg == null || firstFrameJpeg.isEmpty) return null;
    try {
      final putRes = await assetLedger.putAssetBytes(
        libraryId,
        bytes: firstFrameJpeg,
        mimeType: 'image/jpeg',
        extension: 'jpg',
        ownerKind: AssetOwnerKind.media,
        ownerId: mediaId,
      );
      final blob = putRes.valueOrNull;
      if (blob == null) return null;
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.update(db.studyMediaItems)
              ..where((t) => t.id.equals(mediaId)))
            .write(
          StudyMediaItemsCompanion(coverBlobHash: Value(blob.sha256)),
        ),
      );
      return blob.sha256;
    } catch (_) {
      return null;
    }
  }

  Future<void> _bindSidecarOrBytes({
    required String mediaId,
    String? sidecarPath,
    Uint8List? bytes,
    String? fileName,
    bool splitBilingual = false,
  }) async {
    Uint8List? resolvedBytes = bytes;
    String? resolvedName = fileName;
    if (resolvedBytes == null && sidecarPath != null) {
      final subFile = File(sidecarPath);
      if (!subFile.existsSync()) return;
      resolvedBytes = await subFile.readAsBytes();
      resolvedName = p.basename(sidecarPath);
    }
    if (resolvedBytes == null ||
        resolvedName == null ||
        resolvedBytes.isEmpty) {
      return;
    }
    final inferredLang = _languagePackRegistry
            ?.inferKnownLanguageTagFromFileName(resolvedName) ??
        BaseLanguagePacks.inferKnownLanguageTagFromFileName(resolvedName);
    await subtitleRepo.bindLocalSubtitle(
      mediaId: mediaId,
      slot: SubtitleSlot.primaryTarget,
      languageCode: inferredLang,
      bytes: resolvedBytes,
      fileName: resolvedName,
      splitBilingual: splitBilingual,
    );
  }
}
