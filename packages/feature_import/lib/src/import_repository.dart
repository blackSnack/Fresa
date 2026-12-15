import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:path/path.dart' as p;

import 'local_media_scanner.dart';
import 'natural_sort.dart';
import 'security_bookmark_service.dart';

/// File selection payload returned by desktop/mobile pickers or drag-and-drop.
final class PickedLocalFiles {
  const PickedLocalFiles({required this.filePaths});

  final List<String> filePaths;
}

/// Summary returned after importing a batch of individually selected media files.
final class SingleBatchImportResult {
  const SingleBatchImportResult({
    required this.importedMediaIds,
    required this.duplicatePaths,
    this.autoBoundSubtitleCount = 0,
  });

  final List<String> importedMediaIds;
  final List<String> duplicatePaths;
  final int autoBoundSubtitleCount;
}

/// Editable episode item queued for virtual series creation or append.
final class SeriesEpisodeDraft {
  const SeriesEpisodeDraft({
    required this.filePath,
    required this.title,
    required this.mediaType,
    this.sidecarSubtitlePath,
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

/// Handles zero-copy single-file media import, duplicate path protection,
/// auto same-stem subtitle binding, missing-file relink, and virtual series.
final class ImportRepository {
  ImportRepository({
    required this.db,
    this.eventBus,
    SecurityBookmarkService? bookmarkService,
  }) : _bookmarkService = bookmarkService ?? const LocalPathBookmarkService();

  static const String lastBrowseDirSettingKey = 'import.last_browse_dir';

  final EchoDatabase db;
  final DomainEventBus? eventBus;
  final SecurityBookmarkService _bookmarkService;

  /// Imports one local video or audio file by path/bookmark reference without copying bytes.
  Future<Result<String, EchoError>> importSingleMedia({
    required String filePath,
    required String mediaType,
    String? sidecarSubtitlePath,
    List<String> companionSubtitlePaths = const <String>[],
    int durationMs = 0,
  }) async {
    try {
      final storedUri = await _bookmarkService.createBookmark(filePath);
      final dup = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.sourceScheme.equals('local') &
                  t.sourceUri.equals(storedUri) &
                  t.isDeleted.equals(false),
            ))
          .getSingleOrNull();
      if (dup != null) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.duplicatePath,
            message: '资料库中已存在',
          ),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final mediaId = UuidV7.generate();
      final title = p.basenameWithoutExtension(filePath);

      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: mediaId,
              mediaType: mediaType,
              title: title.isEmpty ? p.basename(filePath) : title,
              sourceScheme: 'local',
              sourceUri: storedUri,
              durationMs: Value(durationMs),
              updatedAt: now,
            ),
          );

      final sidecar = sidecarSubtitlePath ??
          LocalMediaScanner.findMatchingSidecarSubtitle(
            filePath,
            companionSubtitlePaths: companionSubtitlePaths,
          );
      await _bindSidecarIfPresent(mediaId: mediaId, sidecarPath: sidecar);

      eventBus?.emit(
        MediaLibraryChangedEvent(
          mediaId: mediaId,
          reason: 'import_single',
        ),
      );
      return Ok<String, EchoError>(mediaId);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '导入本地媒体失败',
          cause: e,
        ),
      );
    }
  }

  /// Imports individually selected files, automatically pairing co-selected
  /// same-stem subtitle files with their corresponding media files.
  Future<Result<SingleBatchImportResult, EchoError>> importPickedFiles(
    PickedLocalFiles picked, {
    String? fallbackMediaType,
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

    final importedIds = <String>[];
    final duplicatePaths = <String>[];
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
      );
      res.fold(
        onOk: (id) {
          importedIds.add(id);
          if (sidecar != null) boundSubs++;
        },
        onErr: (err) {
          if (err.code == EchoErrorCode.duplicatePath) {
            duplicatePaths.add(mediaPath);
          }
        },
      );
    }

    return Ok<SingleBatchImportResult, EchoError>(
      SingleBatchImportResult(
        importedMediaIds: importedIds,
        duplicatePaths: duplicatePaths,
        autoBoundSubtitleCount: boundSubs,
      ),
    );
  }

  /// Rebinds a missing local media entry to [newFilePath] while keeping all
  /// linked subtitle bindings, clips, and flashcards intact.
  Future<Result<void, EchoError>> relinkMissingMedia({
    required String mediaId,
    required String newFilePath,
  }) async {
    try {
      final newUri = await _bookmarkService.createBookmark(newFilePath);
      final conflict = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.sourceScheme.equals('local') &
                  t.sourceUri.equals(newUri) &
                  t.isDeleted.equals(false) &
                  t.id.isNotIn(<String>[mediaId]),
            ))
          .getSingleOrNull();
      if (conflict != null) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.duplicatePath,
            message: '目标路径已被其他媒体条目占用',
          ),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId))).write(
        MediaItemsCompanion(
          sourceUri: Value(newUri),
          updatedAt: Value(now),
        ),
      );
      eventBus?.emit(
        MediaLibraryChangedEvent(
          mediaId: mediaId,
          reason: 'relink',
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '重新定位原文件失败',
          cause: e,
        ),
      );
    }
  }

  /// Checks whether [title] collides with an existing virtual container title.
  Future<bool> isSeriesNameTaken(String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return false;
    final existing = await (db.select(db.mediaContainers)
          ..where((t) => t.title.equals(trimmed)))
        .getSingleOrNull();
    return existing != null;
  }

  /// Creates a virtual series container + naturally ordered child episodes.
  Future<Result<String, EchoError>> createVirtualSeries({
    required String title,
    required List<SeriesEpisodeDraft> episodes,
    String? lastBrowseDir,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '剧集名称不能为空',
        ),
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
      if (await isSeriesNameTaken(trimmed)) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.duplicateSeriesName,
            message: '已存在同名剧集，请修改名称',
          ),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final containerId = UuidV7.generate();
      await db.into(db.mediaContainers).insert(
            MediaContainersCompanion.insert(
              id: containerId,
              kind: 'series',
              title: trimmed,
              createdAt: now,
              updatedAt: now,
            ),
          );

      for (var i = 0; i < episodes.length; i++) {
        final ep = episodes[i];
        final uri = await _bookmarkService.createBookmark(ep.filePath);
        final dup = await (db.select(db.mediaItems)
              ..where(
                (t) =>
                    t.sourceScheme.equals('local') &
                    t.sourceUri.equals(uri) &
                    t.isDeleted.equals(false),
              ))
            .getSingleOrNull();
        if (dup != null) continue;

        final epId = UuidV7.generate();
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: epId,
                mediaType: ep.mediaType,
                title: ep.title,
                containerId: Value(containerId),
                episodeOrder: Value(i + 1),
                sourceScheme: 'local',
                sourceUri: uri,
                updatedAt: now,
              ),
            );
        await _bindSidecarIfPresent(
          mediaId: epId,
          sidecarPath: ep.sidecarSubtitlePath,
        );
      }

      if (lastBrowseDir != null && lastBrowseDir.trim().isNotEmpty) {
        await db.setSetting(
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
        EchoError(
          code: EchoErrorCode.storageError,
          message: '创建虚拟剧集失败',
          cause: e,
        ),
      );
    }
  }

  /// Appends new episodes to [containerId], skipping paths already present.
  Future<Result<AppendEpisodesResult, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraft> candidates,
    String? lastBrowseDir,
  }) async {
    try {
      final existingItems = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.containerId.equals(containerId) & t.isDeleted.equals(false),
            ))
          .get();

      final existingUris = existingItems.map((e) => e.sourceUri).toSet();
      var nextOrder = existingItems.fold<int>(
        0,
        (prev, e) => e.episodeOrder > prev ? e.episodeOrder : prev,
      );

      final sorted = List<SeriesEpisodeDraft>.from(candidates)
        ..sort((a, b) => NaturalSort.compare(a.title, b.title));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      var added = 0;
      var skipped = 0;

      for (final ep in sorted) {
        final uri = await _bookmarkService.createBookmark(ep.filePath);
        if (existingUris.contains(uri)) {
          skipped++;
          continue;
        }
        final globalDup = await (db.select(db.mediaItems)
              ..where(
                (t) =>
                    t.sourceScheme.equals('local') &
                    t.sourceUri.equals(uri) &
                    t.isDeleted.equals(false),
              ))
            .getSingleOrNull();
        if (globalDup != null) {
          skipped++;
          continue;
        }

        nextOrder++;
        final epId = UuidV7.generate();
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: epId,
                mediaType: ep.mediaType,
                title: ep.title,
                containerId: Value(containerId),
                episodeOrder: Value(nextOrder),
                sourceScheme: 'local',
                sourceUri: uri,
                updatedAt: now,
              ),
            );
        await _bindSidecarIfPresent(
          mediaId: epId,
          sidecarPath: ep.sidecarSubtitlePath,
        );
        existingUris.add(uri);
        added++;
      }

      if (added > 0) {
        await (db.update(db.mediaContainers)
              ..where((t) => t.id.equals(containerId)))
            .write(MediaContainersCompanion(updatedAt: Value(now)));
      }
      if (lastBrowseDir != null && lastBrowseDir.trim().isNotEmpty) {
        await db.setSetting(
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
          addedCount: added,
          skippedDuplicateCount: skipped,
        ),
      );
    } catch (e) {
      return Err<AppendEpisodesResult, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '添加分集失败',
          cause: e,
        ),
      );
    }
  }

  Future<void> _bindSidecarIfPresent({
    required String mediaId,
    required String? sidecarPath,
  }) async {
    if (sidecarPath == null) return;
    final subFile = File(sidecarPath);
    if (!subFile.existsSync()) return;
    final bytes = subFile.readAsBytesSync();
    final subRepo = SubtitleRepository(db: db);
    await subRepo.bindLocalSubtitle(
      mediaId: mediaId,
      slot: SubtitleSlot.primaryTarget,
      languageCode: 'en',
      bytes: bytes,
      fileName: p.basename(sidecarPath),
      splitBilingual: true,
    );
  }
}
