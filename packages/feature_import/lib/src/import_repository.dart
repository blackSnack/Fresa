import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:path/path.dart' as p;

import 'local_media_scanner.dart';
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

/// Handles zero-copy single-file media import, duplicate path protection,
/// auto same-stem subtitle binding, and missing-file relink recovery.
final class ImportRepository {
  ImportRepository({
    required this.db,
    this.eventBus,
    SecurityBookmarkService? bookmarkService,
  }) : _bookmarkService = bookmarkService ?? const LocalPathBookmarkService();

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
      if (sidecar != null) {
        final subFile = File(sidecar);
        if (subFile.existsSync()) {
          final bytes = subFile.readAsBytesSync();
          final subRepo = SubtitleRepository(db: db);
          await subRepo.bindLocalSubtitle(
            mediaId: mediaId,
            slot: SubtitleSlot.primaryTarget,
            languageCode: 'en',
            bytes: bytes,
            fileName: p.basename(sidecar),
            splitBilingual: true,
          );
        }
      }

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
}
