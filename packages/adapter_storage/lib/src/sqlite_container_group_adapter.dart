import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';
import 'sqlite_media_library_adapter.dart';
import 'storage_mappers.dart';

/// Concrete [ContainerAndGroupPort] enforcing `(kind, title)` uniqueness per
/// library (D26/D27) and atomic cover `asset_blob_refs` updates.
final class SqliteContainerGroupAdapter implements ContainerAndGroupPort {
  SqliteContainerGroupAdapter({
    required this.pool,
    SourceAvailabilityCheck? sourceExistsCheck,
    this.eventBus,
    this.persistFiles = true,
  }) : _sourceExistsCheck = sourceExistsCheck ?? _defaultSourceExists;

  final StorageDatabasePool pool;
  final SourceAvailabilityCheck _sourceExistsCheck;
  final DomainEventBus? eventBus;
  final bool persistFiles;

  static Future<bool> _defaultSourceExists(
    MediaSourceScheme scheme,
    String uri,
  ) async {
    if (scheme == MediaSourceScheme.local) return File(uri).exists();
    return true;
  }

  @override
  Future<Result<MediaContainerRecord, EchoError>> createContainer(
    StudyLibraryId libraryId, {
    required MediaContainerKind kind,
    required String title,
    String? coverBlobHash,
    String? rssConnId,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<MediaContainerRecord, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '名称不能为空'),
      );
    }
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final id = UuidV4.generate();
      final record = MediaContainerRecord(
        id: id,
        kind: kind,
        title: trimmed,
        coverBlobHash: coverBlobHash,
        rssConnId: rssConnId,
        createdAt: now,
        updatedAt: now,
      );
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          await db
              .into(db.studyMediaContainers)
              .insert(StorageMappers.mediaContainerToCompanion(record));
          if (coverBlobHash != null && coverBlobHash.isNotEmpty) {
            await AssetLedgerTx.attachRef(
              db,
              blobSha256: coverBlobHash,
              ownerKind: AssetOwnerKind.container,
              ownerId: id,
            );
          }
          return (db.select(db.studyMediaContainers)
                ..where((t) => t.id.equals(id)))
              .getSingle();
        }),
      );
      eventBus?.emit(
        MediaLibraryChangedEvent(containerId: id, reason: 'create_container'),
      );
      return Ok<MediaContainerRecord, EchoError>(
        StorageMappers.mediaContainerFromRow(row),
      );
    } catch (e) {
      return Err<MediaContainerRecord, EchoError>(
        mapStorageError(e, fallbackMessage: '创建剧集/播客容器失败'),
      );
    }
  }

  @override
  Future<Result<MediaContainerRecord?, EchoError>> getContainer(
    StudyLibraryId libraryId,
    String containerId,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyMediaContainers)
              ..where((t) => t.id.equals(containerId)))
            .getSingleOrNull(),
      );
      return Ok<MediaContainerRecord?, EchoError>(
        row == null ? null : StorageMappers.mediaContainerFromRow(row),
      );
    } catch (e) {
      return Err<MediaContainerRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取剧集/播客失败'),
      );
    }
  }

  @override
  Future<Result<List<MediaContainerRecord>, EchoError>> listContainers(
    StudyLibraryId libraryId, {
    MediaContainerKind? kind,
  }) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) {
          final query = db.select(db.studyMediaContainers)
            ..orderBy([(t) => OrderingTerm.asc(t.title)]);
          if (kind != null) {
            query.where((t) => t.kind.equals(kind.dbValue));
          }
          return query.get();
        },
      );
      return Ok<List<MediaContainerRecord>, EchoError>(
        rows
            .map(StorageMappers.mediaContainerFromRow)
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<MediaContainerRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取剧集/播客列表失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> renameContainer(
    StudyLibraryId libraryId,
    String containerId,
    String title,
  ) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '名称不能为空'),
      );
    }
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final container = await (db.select(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .getSingleOrNull();
          if (container == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '剧集/播客不存在或已移除',
            );
          }
          if (container.title == trimmed) return;
          final conflict = await (db.select(db.studyMediaContainers)
                ..where(
                  (t) =>
                      t.kind.equals(container.kind) &
                      t.title.equals(trimmed) &
                      t.id.isNotIn(<String>[containerId]),
                ))
              .getSingleOrNull();
          if (conflict != null) {
            throw const EchoError(
              code: EchoErrorCode.duplicateSeriesName,
              message: '当前学习语库已存在同名同类型剧集/播客',
            );
          }
          await (db.update(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .write(
            StudyMediaContainersCompanion(
              title: Value(trimmed),
              updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
            ),
          );
        }),
      );
      eventBus?.emit(
        MediaLibraryChangedEvent(containerId: containerId, reason: 'rename'),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '重命名剧集/播客失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateContainerCover(
    StudyLibraryId libraryId,
    String containerId,
    String? coverBlobHash,
  ) async {
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final existing = await (db.select(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .getSingleOrNull();
          if (existing == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '剧集/播客不存在或已移除',
            );
          }
          final touched = <String>{};
          if (existing.coverBlobHash != null &&
              existing.coverBlobHash!.isNotEmpty &&
              existing.coverBlobHash != coverBlobHash) {
            await AssetLedgerTx.releaseSpecificRef(
              db,
              blobSha256: existing.coverBlobHash!,
              ownerKind: AssetOwnerKind.container,
              ownerId: containerId,
            );
            touched.add(existing.coverBlobHash!);
          }
          if (coverBlobHash != null && coverBlobHash.isNotEmpty) {
            await AssetLedgerTx.attachRef(
              db,
              blobSha256: coverBlobHash,
              ownerKind: AssetOwnerKind.container,
              ownerId: containerId,
            );
          }
          await (db.update(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .write(
            StudyMediaContainersCompanion(
              coverBlobHash: Value(coverBlobHash),
              updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
            ),
          );
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          return reclaimed.relPathsToDelete;
        }),
      );
      if (persistFiles && relPaths.isNotEmpty) {
        await pool.paths.deleteLibraryAssetsAsync(libraryId, relPaths);
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新剧集封面失败'),
      );
    }
  }

  @override
  Future<Result<LibrarySeriesDetail, EchoError>> loadSeriesDetail(
    StudyLibraryId libraryId,
    String containerId,
  ) async {
    try {
      final globalDb = await pool.acquireGlobalDb();
      final liveConnIds = (await globalDb
              .select(globalDb.globalRemoteConnections)
              .get())
          .map((r) => r.id)
          .toSet();

      final detail = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final container = await (db.select(db.studyMediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .getSingleOrNull();
          if (container == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '剧集/播客不存在或已移除',
            );
          }
          final epRows = await (db.select(db.studyMediaItems)
                ..where((t) => t.containerId.equals(containerId))
                ..orderBy([
                  (t) => OrderingTerm.asc(t.episodeOrder),
                  (t) => OrderingTerm.asc(t.title),
                ]))
              .get();

          final episodes = <LibrarySeriesEpisode>[];
          var resumeIdx = 0;
          var latestUpdate = -1;
          for (var i = 0; i < epRows.length; i++) {
            final row = epRows[i];
            final scheme = MediaSourceScheme.tryParse(row.sourceScheme);
            final connMissing = row.sourceConnId != null &&
                row.sourceConnId!.isNotEmpty &&
                !liveConnIds.contains(row.sourceConnId);
            final availability = (connMissing || scheme == null)
                ? MediaSourceAvailability.sourceUnavailable
                : (await _sourceExistsCheck(scheme, row.sourceUri)
                    ? MediaSourceAvailability.available
                    : (scheme == MediaSourceScheme.local
                        ? MediaSourceAvailability.missing
                        : MediaSourceAvailability.offline));
            final primary = await (db.select(db.studySubtitleBindings)
                  ..where(
                    (t) =>
                        t.mediaId.equals(row.id) &
                        t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
                  ))
                .getSingleOrNull();
            if (row.lastPositionMs > 0 && row.updatedAt > latestUpdate) {
              latestUpdate = row.updatedAt;
              resumeIdx = i;
            }
            episodes.add(
              LibrarySeriesEpisode(
                item: StorageMappers.mediaItemFromRow(row),
                sourceAvailability: availability,
                primaryLanguageCode: primary?.languageCode,
              ),
            );
          }

          final epIds = epRows.map((e) => e.id).toList(growable: false);
          final words = epIds.isEmpty
              ? const <StudyFlashcardRow>[]
              : await (db.select(db.studyFlashcards)
                    ..where(
                      (t) => t.mediaId.isIn(epIds) & t.cardType.equals('word'),
                    )
                    ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
                  .get();
          final clips = epIds.isEmpty
              ? const <StudyClipRow>[]
              : await (db.select(db.studyClips)
                    ..where((t) => t.mediaId.isIn(epIds))
                    ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
                  .get();

          return LibrarySeriesDetail(
            container: StorageMappers.mediaContainerFromRow(container),
            episodes: episodes,
            resumeEpisodeIndex: resumeIdx,
            words: words
                .map(StorageMappers.flashcardFromRow)
                .toList(growable: false),
            clips: clips.map(StorageMappers.clipFromRow).toList(growable: false),
          );
        },
      );
      return Ok<LibrarySeriesDetail, EchoError>(detail);
    } catch (e) {
      return Err<LibrarySeriesDetail, EchoError>(
        mapStorageError(e, fallbackMessage: '加载剧集详情失败'),
      );
    }
  }

  @override
  Future<Result<List<CustomGroupRecord>, EchoError>> listCustomGroups(
    StudyLibraryId libraryId,
  ) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyCustomGroups)
              ..orderBy([
                (t) => OrderingTerm.asc(t.sortOrder),
                (t) => OrderingTerm.asc(t.createdAt),
              ]))
            .get(),
      );
      return Ok<List<CustomGroupRecord>, EchoError>(
        rows.map(StorageMappers.customGroupFromRow).toList(growable: false),
      );
    } catch (e) {
      return Err<List<CustomGroupRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取自定义分组失败'),
      );
    }
  }

  @override
  Future<Result<CustomGroupRecord, EchoError>> createCustomGroup(
    StudyLibraryId libraryId,
    String title, {
    int sortOrder = 0,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<CustomGroupRecord, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '分组名称不能为空'),
      );
    }
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final id = UuidV4.generate();
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          await db.into(db.studyCustomGroups).insert(
                StudyCustomGroupsCompanion.insert(
                  id: id,
                  title: trimmed,
                  sortOrder: Value(sortOrder),
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          return (db.select(db.studyCustomGroups)
                ..where((t) => t.id.equals(id)))
              .getSingle();
        }),
      );
      return Ok<CustomGroupRecord, EchoError>(
        StorageMappers.customGroupFromRow(row),
      );
    } catch (e) {
      return Err<CustomGroupRecord, EchoError>(
        mapStorageError(e, fallbackMessage: '创建自定义分组失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteCustomGroup(
    StudyLibraryId libraryId,
    String groupId,
  ) async {
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.delete(db.studyCustomGroups)
              ..where((t) => t.id.equals(groupId)))
            .go(),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '删除自定义分组失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> assignToCustomGroup(
    StudyLibraryId libraryId, {
    required String groupId,
    required GroupMemberKind memberKind,
    required String memberId,
    int sortOrder = 0,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) =>
            db.into(db.studyCustomGroupMembers).insertOnConflictUpdate(
                  StudyCustomGroupMembersCompanion.insert(
                    id: UuidV4.generate(),
                    groupId: groupId,
                    memberKind: memberKind.dbValue,
                    memberId: memberId,
                    sortOrder: Value(sortOrder),
                    createdAt: now,
                  ),
                ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '加入自定义分组失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> removeFromCustomGroup(
    StudyLibraryId libraryId, {
    required String groupId,
    required GroupMemberKind memberKind,
    required String memberId,
  }) async {
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.delete(db.studyCustomGroupMembers)
              ..where(
                (t) =>
                    t.groupId.equals(groupId) &
                    t.memberKind.equals(memberKind.dbValue) &
                    t.memberId.equals(memberId),
              ))
            .go(),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '移出自定义分组失败'),
      );
    }
  }
}
