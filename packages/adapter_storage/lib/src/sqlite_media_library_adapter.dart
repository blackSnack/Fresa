import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';
import 'storage_mappers.dart';

typedef SourceAvailabilityCheck = Future<bool> Function(
  MediaSourceScheme scheme,
  String uri,
);

/// Concrete [StudyLibraryLifecyclePort] managing connection leases,
/// authoritative language profiles, and per-library settings.
final class SqliteStudyLibraryLifecycleAdapter
    implements StudyLibraryLifecyclePort {
  SqliteStudyLibraryLifecycleAdapter({required this.pool});

  final StorageDatabasePool pool;

  @override
  Future<Result<void, EchoError>> openAndVerifyLibrary(
    StudyLibraryId libraryId,
  ) =>
      pool.openAndVerifyLibrary(libraryId);

  @override
  Future<Result<void, EchoError>> pinForegroundLibrary(
    StudyLibraryId libraryId,
  ) =>
      pool.pinForegroundLibrary(libraryId);

  @override
  Future<Result<void, EchoError>> unpinForegroundLibrary(
    StudyLibraryId libraryId,
  ) =>
      pool.unpinForegroundLibrary(libraryId);

  @override
  bool isLibraryOpen(StudyLibraryId libraryId) => pool.isLibraryOpen(libraryId);

  @override
  int activeLeaseCount(StudyLibraryId libraryId) =>
      pool.activeLeaseCount(libraryId);

  @override
  List<StudyLibraryId> openLibraryIds() => pool.openLibraryIds();

  @override
  Future<Result<void, EchoError>> closeAll() => pool.closeAll();

  @override
  Future<Result<LanguageProfileRecord?, EchoError>> getLanguageProfile(
    StudyLibraryId libraryId,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyLanguageProfiles)
              ..where((t) => t.languageCode.equals(libraryId.value)))
            .getSingleOrNull(),
      );
      return Ok<LanguageProfileRecord?, EchoError>(
        row == null ? null : StorageMappers.languageProfileFromRow(row),
      );
    } catch (e) {
      return Err<LanguageProfileRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取语言等级权威档案失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveLanguageProfile(
    StudyLibraryId libraryId,
    LanguageProfileRecord profile,
  ) async {
    if (profile.languageCode != libraryId.value) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '语言档案 languageCode 与目标学习语库不一致',
        ),
      );
    }
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db
            .into(db.studyLanguageProfiles)
            .insertOnConflictUpdate(
              StorageMappers.languageProfileToCompanion(profile),
            ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存语言等级权威档案失败'),
      );
    }
  }

  @override
  Future<Result<String?, EchoError>> getLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyLibrarySettings)
              ..where((t) => t.key.equals(key)))
            .getSingleOrNull(),
      );
      return Ok<String?, EchoError>(row?.valueJson);
    } catch (e) {
      return Err<String?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取学习语库设置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setLibrarySetting(
    StudyLibraryId libraryId,
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    try {
      final ts = updatedAtMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) =>
            db.into(db.studyLibrarySettings).insertOnConflictUpdate(
                  StudyLibrarySettingsCompanion.insert(
                    key: key,
                    valueJson: valueJson,
                    updatedAt: ts,
                  ),
                ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存学习语库设置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  ) async {
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.delete(db.studyLibrarySettings)
              ..where((t) => t.key.equals(key)))
            .go(),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '删除学习语库设置失败'),
      );
    }
  }
}

/// Concrete [MediaLibraryPort] scoped explicitly by [StudyLibraryId].
final class SqliteMediaLibraryAdapter implements MediaLibraryPort {
  SqliteMediaLibraryAdapter({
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
    if (scheme == MediaSourceScheme.local) {
      return File(uri).exists();
    }
    return true;
  }

  Future<Set<String>> _loadLiveConnectionIds() async {
    final globalDb = await pool.acquireGlobalDb();
    final rows = await globalDb.select(globalDb.globalRemoteConnections).get();
    return rows.map((r) => r.id).toSet();
  }

  Future<MediaSourceAvailability> _resolveMediaAvailability(
    StudyMediaItemRow row,
    Set<String> liveConnIds,
  ) async {
    final connId = row.sourceConnId;
    if (connId != null && connId.isNotEmpty && !liveConnIds.contains(connId)) {
      return MediaSourceAvailability.sourceUnavailable;
    }
    final scheme = MediaSourceScheme.tryParse(row.sourceScheme);
    if (scheme == null) return MediaSourceAvailability.sourceUnavailable;
    final exists = await _sourceExistsCheck(scheme, row.sourceUri);
    if (exists) return MediaSourceAvailability.available;
    return scheme == MediaSourceScheme.local
        ? MediaSourceAvailability.missing
        : MediaSourceAvailability.offline;
  }

  @override
  Future<Result<MediaItemRecord, EchoError>> importMediaItem(
    StudyLibraryId libraryId,
    NewMediaItemRequest request,
  ) async {
    final trimmedTitle = request.title.trim();
    final trimmedUri = request.sourceUri.trim();
    if (trimmedTitle.isEmpty || trimmedUri.isEmpty) {
      return const Err<MediaItemRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '标题与源路径不能为空',
        ),
      );
    }
    if (request.skipIntroMs < 0 || request.skipOutroMs < 0) {
      return const Err<MediaItemRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '跳过片头/片尾时长不能为负数',
        ),
      );
    }

    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      // Always allocate a non-reusable UUIDv4 on every import (ADR-0008, D24).
      final newId = UuidV4.generate();
      final record = MediaItemRecord(
        id: newId,
        mediaType: request.mediaType,
        title: trimmedTitle,
        containerId: request.containerId,
        episodeOrder: request.episodeOrder,
        sourceScheme: request.sourceScheme,
        sourceUri: trimmedUri,
        sourceConnId: request.sourceConnId,
        bookmarkRef: request.bookmarkRef,
        hostDeviceId: request.hostDeviceId,
        contentFingerprint: request.contentFingerprint,
        durationMs: request.durationMs,
        lastPositionMs: request.lastPositionMs,
        coverBlobHash: AssetLedgerTx.normalizeSha(request.coverBlobHash),
        selectedAudioTrackId: request.selectedAudioTrackId,
        skipIntroMs: request.skipIntroMs,
        skipOutroMs: request.skipOutroMs,
        createdAt: now,
        updatedAt: now,
      );

      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          await db
              .into(db.studyMediaItems)
              .insert(StorageMappers.mediaItemToCompanion(record));
          final cover = record.coverBlobHash;
          if (cover != null && cover.isNotEmpty) {
            await AssetLedgerTx.attachRef(
              db,
              blobSha256: cover,
              ownerKind: AssetOwnerKind.media,
              ownerId: newId,
            );
          }
          return (db.select(db.studyMediaItems)
                ..where((t) => t.id.equals(newId)))
              .getSingle();
        }),
      );

      eventBus?.emit(MediaLibraryChangedEvent(mediaId: newId, reason: 'import'));
      return Ok<MediaItemRecord, EchoError>(StorageMappers.mediaItemFromRow(row));
    } catch (e) {
      return Err<MediaItemRecord, EchoError>(
        mapStorageError(e, fallbackMessage: '导入媒体条目失败'),
      );
    }
  }

  @override
  Future<Result<MediaItemRecord?, EchoError>> getMediaItem(
    StudyLibraryId libraryId,
    String mediaId,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyMediaItems)
              ..where((t) => t.id.equals(mediaId)))
            .getSingleOrNull(),
      );
      return Ok<MediaItemRecord?, EchoError>(
        row == null ? null : StorageMappers.mediaItemFromRow(row),
      );
    } catch (e) {
      return Err<MediaItemRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取媒体条目失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateMediaItem(
    StudyLibraryId libraryId,
    MediaItemRecord item, {
    MediaTaskExpectation? expectation,
  }) async {
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final existing = expectation != null
              ? await AssetLedgerTx.verifyTaskTargetOrThrow(
                  db,
                  libraryId,
                  expectation,
                  targetMediaId: item.id,
                  checkTargetMediaId: true,
                )
              : await (db.select(db.studyMediaItems)
                    ..where((t) => t.id.equals(item.id)))
                  .getSingleOrNull();
          if (existing == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '媒体不存在或已移除',
            );
          }

          final normalizedCover = AssetLedgerTx.normalizeSha(item.coverBlobHash);
          final normalizedItem =
              item.coverBlobHash == normalizedCover
                  ? item
                  : item.copyWith(
                      coverBlobHash: normalizedCover,
                      clearCoverBlobHash: normalizedCover == null,
                    );
          await (db.update(db.studyMediaItems)
                ..where((t) => t.id.equals(item.id)))
              .write(StorageMappers.mediaItemToCompanion(normalizedItem));

          final touched = await AssetLedgerTx.swapSingleOwnerRef(
            db,
            ownerKind: AssetOwnerKind.media,
            ownerId: item.id,
            previousSha: existing.coverBlobHash,
            nextSha: normalizedCover,
          );
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          return reclaimed.relPathsToDelete;
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新媒体条目失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateMediaCover(
    StudyLibraryId libraryId,
    String mediaId,
    String? coverBlobHash,
  ) async {
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final existing = await (db.select(db.studyMediaItems)
                ..where((t) => t.id.equals(mediaId)))
              .getSingleOrNull();
          if (existing == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '媒体不存在或已移除',
            );
          }
          final normalizedCover = AssetLedgerTx.normalizeSha(coverBlobHash);
          final touched = await AssetLedgerTx.swapSingleOwnerRef(
            db,
            ownerKind: AssetOwnerKind.media,
            ownerId: mediaId,
            previousSha: existing.coverBlobHash,
            nextSha: normalizedCover,
          );
          await (db.update(db.studyMediaItems)
                ..where((t) => t.id.equals(mediaId)))
              .write(
            StudyMediaItemsCompanion(
              coverBlobHash: Value(normalizedCover),
              updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
            ),
          );
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          return reclaimed.relPathsToDelete;
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新媒体封面失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updatePlaybackPosition(
    StudyLibraryId libraryId,
    String mediaId,
    int positionMs, {
    int? durationMs,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final updated = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.update(db.studyMediaItems)
              ..where((t) => t.id.equals(mediaId)))
            .write(
          StudyMediaItemsCompanion(
            lastPositionMs: Value(positionMs < 0 ? 0 : positionMs),
            durationMs:
                durationMs == null ? const Value.absent() : Value(durationMs),
            updatedAt: Value(now),
          ),
        ),
      );
      if (updated == 0) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '媒体不存在或已移除'),
        );
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存播放进度失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> updateMediaSkipConfig(
    StudyLibraryId libraryId,
    String mediaId,
    SkipIntroOutroConfig config,
  ) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final updated = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.update(db.studyMediaItems)
              ..where((t) => t.id.equals(mediaId)))
            .write(
          StudyMediaItemsCompanion(
            skipIntroMs: Value(config.introDurationMs),
            skipOutroMs: Value(config.outroDurationMs),
            updatedAt: Value(now),
          ),
        ),
      );
      if (updated == 0) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '媒体不存在或已移除'),
        );
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新片头片尾跳过设置失败'),
      );
    }
  }

  @override
  Future<Result<SeriesSkipApplyReport, EchoError>> applySeriesSkipConfig(
    StudyLibraryId libraryId,
    String containerId,
    SkipIntroOutroConfig config,
  ) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final updated = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.update(db.studyMediaItems)
              ..where((t) => t.containerId.equals(containerId)))
            .write(
          StudyMediaItemsCompanion(
            skipIntroMs: Value(config.introDurationMs),
            skipOutroMs: Value(config.outroDurationMs),
            updatedAt: Value(now),
          ),
        ),
      );
      return Ok<SeriesSkipApplyReport, EchoError>(
        SeriesSkipApplyReport(updatedEpisodeCount: updated),
      );
    } catch (e) {
      return Err<SeriesSkipApplyReport, EchoError>(
        mapStorageError(e, fallbackMessage: '批量应用剧集跳过设置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveAudioTrackSetting(
    StudyLibraryId libraryId,
    MediaAudioTrackSettingRecord setting, {
    bool selectAsActive = false,
  }) async {
    final validated = AudioTrackConfig.create(
      trackId: setting.trackId,
      delayMs: setting.delayMs,
      gainDb: setting.gainDb,
    );
    if (validated.isErr) {
      return Err<void, EchoError>(validated.errorOrNull!);
    }
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          await db.into(db.studyMediaAudioTrackSettings).insertOnConflictUpdate(
                StorageMappers.audioTrackSettingToCompanion(setting),
              );
          if (selectAsActive) {
            await (db.update(db.studyMediaItems)
                  ..where((t) => t.id.equals(setting.mediaId)))
                .write(
              StudyMediaItemsCompanion(
                selectedAudioTrackId: Value(setting.trackId),
                updatedAt: Value(setting.updatedAt),
              ),
            );
          }
        }),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存音轨设置失败'),
      );
    }
  }

  @override
  Future<Result<List<MediaAudioTrackSettingRecord>, EchoError>>
      listAudioTrackSettings(
    StudyLibraryId libraryId,
    String mediaId,
  ) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studyMediaAudioTrackSettings)
              ..where((t) => t.mediaId.equals(mediaId))
              ..orderBy([(t) => OrderingTerm.asc(t.trackId)]))
            .get(),
      );
      return Ok<List<MediaAudioTrackSettingRecord>, EchoError>(
        rows
            .map(StorageMappers.audioTrackSettingFromRow)
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<MediaAudioTrackSettingRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取音轨设置失败'),
      );
    }
  }

  @override
  Future<Result<SeriesAudioApplyReport, EchoError>> applySeriesAudioTrackConfig(
    StudyLibraryId libraryId,
    String containerId, {
    required String trackId,
    required int delayMs,
    required int gainDb,
    Set<String>? matchingEpisodeIds,
    Map<String, String>? resolvedTrackIdsByEpisode,
  }) async {
    if (delayMs < AudioTrackConfig.minDelayMs ||
        delayMs > AudioTrackConfig.maxDelayMs) {
      return Err<SeriesAudioApplyReport, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'delayMs must be within [${AudioTrackConfig.minDelayMs}, ${AudioTrackConfig.maxDelayMs}]: $delayMs',
        ),
      );
    }
    if (gainDb < AudioTrackConfig.minGainDb ||
        gainDb > AudioTrackConfig.maxGainDb) {
      return Err<SeriesAudioApplyReport, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'gainDb must be within [${AudioTrackConfig.minGainDb}, ${AudioTrackConfig.maxGainDb}]: $gainDb',
        ),
      );
    }
    String defaultTrackId = '';
    if (resolvedTrackIdsByEpisode == null) {
      final validated = AudioTrackConfig.create(
        trackId: trackId,
        delayMs: delayMs,
        gainDb: gainDb,
      );
      if (validated.isErr) {
        return Err<SeriesAudioApplyReport, EchoError>(validated.errorOrNull!);
      }
      defaultTrackId = validated.valueOrNull!.trackId;
    }
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final report = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final episodes = await (db.select(db.studyMediaItems)
                ..where((t) => t.containerId.equals(containerId)))
              .get();
          var updated = 0;
          var skipped = 0;
          for (final ep in episodes) {
            final String targetTrackId;
            if (resolvedTrackIdsByEpisode != null) {
              final rawTarget = resolvedTrackIdsByEpisode[ep.id];
              if (rawTarget == null) {
                skipped++;
                continue;
              }
              final targetValidation = AudioTrackConfig.create(
                trackId: rawTarget,
                delayMs: delayMs,
                gainDb: gainDb,
              );
              if (targetValidation.isErr) {
                throw targetValidation.errorOrNull!;
              }
              targetTrackId = targetValidation.valueOrNull!.trackId;
            } else {
              if (matchingEpisodeIds != null &&
                  !matchingEpisodeIds.contains(ep.id)) {
                skipped++;
                continue;
              }
              targetTrackId = defaultTrackId;
            }
            final existingSetting = await (db.select(
              db.studyMediaAudioTrackSettings,
            )..where(
                (t) =>
                    t.mediaId.equals(ep.id) &
                    t.trackId.equals(targetTrackId),
              )).getSingleOrNull();
            await db
                .into(db.studyMediaAudioTrackSettings)
                .insertOnConflictUpdate(
                  StudyMediaAudioTrackSettingsCompanion.insert(
                    mediaId: ep.id,
                    trackId: targetTrackId,
                    delayMs: Value(delayMs),
                    gainDb: Value(gainDb),
                    languageCode: Value(existingSetting?.languageCode),
                    title: Value(existingSetting?.title),
                    isDefault: Value(existingSetting?.isDefault ?? false),
                    updatedAt: now,
                  ),
                );
            await (db.update(db.studyMediaItems)
                  ..where((t) => t.id.equals(ep.id)))
                .write(
              StudyMediaItemsCompanion(
                selectedAudioTrackId: Value(targetTrackId),
                updatedAt: Value(now),
              ),
            );
            updated++;
          }
          return SeriesAudioApplyReport(
            updatedEpisodeCount: updated,
            skippedEpisodeCount: skipped,
          );
        }),
      );
      return Ok<SeriesAudioApplyReport, EchoError>(report);
    } catch (e) {
      return Err<SeriesAudioApplyReport, EchoError>(
        mapStorageError(e, fallbackMessage: '批量应用剧集音轨配置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> renameMedia(
    StudyLibraryId libraryId,
    String mediaId,
    String title,
  ) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '名称不能为空'),
      );
    }
    try {
      final updated = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.update(db.studyMediaItems)
              ..where((t) => t.id.equals(mediaId)))
            .write(
          StudyMediaItemsCompanion(
            title: Value(trimmed),
            updatedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
          ),
        ),
      );
      if (updated == 0) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '媒体不存在或已移除'),
        );
      }
      eventBus?.emit(MediaLibraryChangedEvent(mediaId: mediaId, reason: 'rename'));
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '重命名媒体失败'),
      );
    }
  }

  @override
  Future<Result<List<LibraryEntrySummary>, EchoError>> listLibraryEntries(
    StudyLibraryId libraryId, {
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  }) async {
    try {
      final liveConnIds = await _loadLiveConnectionIds();
      final entries = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final items = await db.select(db.studyMediaItems).get();
          final containers = await db.select(db.studyMediaContainers).get();
          final bindings = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) => t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
                ))
              .get();

          final langByMedia = <String, String>{
            for (final b in bindings) b.mediaId: b.languageCode,
          };

          Set<String>? groupItemIds;
          Set<String>? groupContainerIds;
          if (customGroupId != null && customGroupId.isNotEmpty) {
            final members = await (db.select(db.studyCustomGroupMembers)
                  ..where((t) => t.groupId.equals(customGroupId)))
                .get();
            groupItemIds = {
              for (final m in members)
                if (m.memberKind == GroupMemberKind.mediaItem.dbValue)
                  m.memberId,
            };
            groupContainerIds = {
              for (final m in members)
                if (m.memberKind == GroupMemberKind.container.dbValue)
                  m.memberId,
            };
          }

          final trimmedQuery = searchQuery.trim();
          final lowerQuery = trimmedQuery.toLowerCase();
          final safeFtsQuery = AssetLedgerTx.sanitizeFts5Query(trimmedQuery);
          Set<String>? ftsMediaIds;
          if (safeFtsQuery.isNotEmpty) {
            final rows = await db.customSelect(
              'SELECT DISTINCT media_id FROM subtitle_fts '
              'WHERE subtitle_fts MATCH ?;',
              variables: [Variable.withString(safeFtsQuery)],
            ).get();
            ftsMediaIds = {for (final r in rows) r.read<String>('media_id')};
          }

          final episodesByContainer = <String, List<StudyMediaItemRow>>{};
          for (final item in items) {
            if (item.containerId != null) {
              episodesByContainer
                  .putIfAbsent(item.containerId!, () => <StudyMediaItemRow>[])
                  .add(item);
            }
          }
          for (final eps in episodesByContainer.values) {
            eps.sort((a, b) {
              final byOrder = a.episodeOrder.compareTo(b.episodeOrder);
              if (byOrder != 0) return byOrder;
              return a.title.toLowerCase().compareTo(b.title.toLowerCase());
            });
          }

          final out = <LibraryEntrySummary>[];
          if (filter == MediaFilter.all || filter == MediaFilter.series) {
            for (final c in containers) {
              if (groupContainerIds != null &&
                  !groupContainerIds.contains(c.id)) {
                continue;
              }
              final eps =
                  episodesByContainer[c.id] ?? const <StudyMediaItemRow>[];
              final titleMatch = trimmedQuery.isEmpty ||
                  c.title.toLowerCase().contains(lowerQuery);
              final cueMatch = ftsMediaIds != null &&
                  eps.any((ep) => ftsMediaIds!.contains(ep.id));
              if (!titleMatch && !cueMatch) continue;

              final totalDur = eps.fold<int>(0, (s, e) => s + e.durationMs);
              final totalPos = eps.fold<int>(0, (s, e) => s + e.lastPositionMs);
              final latest = eps.fold<int>(
                c.updatedAt,
                (maxTs, e) => e.updatedAt > maxTs ? e.updatedAt : maxTs,
              );
              final scheme = eps.isEmpty
                  ? MediaSourceScheme.local
                  : (MediaSourceScheme.tryParse(eps.first.sourceScheme) ??
                      MediaSourceScheme.local);
              final availability = (c.rssConnId != null &&
                      c.rssConnId!.isNotEmpty &&
                      !liveConnIds.contains(c.rssConnId))
                  ? MediaSourceAvailability.sourceUnavailable
                  : MediaSourceAvailability.available;

              out.add(
                LibraryEntrySummary(
                  id: c.id,
                  isContainer: true,
                  mediaType: c.kind,
                  title: c.title,
                  sourceScheme: scheme,
                  durationMs: totalDur,
                  lastPositionMs: totalPos,
                  createdAt: c.createdAt,
                  updatedAt: latest,
                  sourceAvailability: availability,
                  episodeCount: eps.length,
                  coverBlobHash: c.coverBlobHash,
                  sourceUri: eps.isNotEmpty ? eps.first.sourceUri : null,
                  sourceConnId: c.rssConnId,
                ),
              );
            }
          }

          for (final item in items) {
            if (item.containerId != null) continue;
            if (filter == MediaFilter.series) continue;
            if (filter == MediaFilter.video && item.mediaType != 'video') {
              continue;
            }
            if (filter == MediaFilter.audio && item.mediaType != 'audio') {
              continue;
            }
            if (groupItemIds != null && !groupItemIds.contains(item.id)) {
              continue;
            }
            final titleMatch = trimmedQuery.isEmpty ||
                item.title.toLowerCase().contains(lowerQuery);
            final cueMatch =
                ftsMediaIds != null && ftsMediaIds.contains(item.id);
            if (!titleMatch && !cueMatch) continue;

            final availability =
                await _resolveMediaAvailability(item, liveConnIds);
            final scheme = MediaSourceScheme.tryParse(item.sourceScheme) ??
                MediaSourceScheme.local;

            out.add(
              LibraryEntrySummary(
                id: item.id,
                isContainer: false,
                mediaType: item.mediaType,
                title: item.title,
                sourceScheme: scheme,
                durationMs: item.durationMs,
                lastPositionMs: item.lastPositionMs,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt,
                sourceAvailability: availability,
                primaryLanguageCode: langByMedia[item.id],
                coverBlobHash: item.coverBlobHash,
                sourceUri: item.sourceUri,
                sourceConnId: item.sourceConnId,
                hostDeviceId: item.hostDeviceId,
              ),
            );
          }

          switch (sort) {
            case LibrarySort.recent:
              out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
            case LibrarySort.added:
              out.sort((a, b) {
                final byCreated = b.createdAt.compareTo(a.createdAt);
                if (byCreated != 0) return byCreated;
                return b.id.compareTo(a.id);
              });
            case LibrarySort.title:
              out.sort(
                (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
              );
          }
          return out;
        },
      );
      return Ok<List<LibraryEntrySummary>, EchoError>(entries);
    } catch (e) {
      return Err<List<LibraryEntrySummary>, EchoError>(
        mapStorageError(e, fallbackMessage: '加载统一资料库失败'),
      );
    }
  }

  @override
  Future<Result<LibraryMediaDetail, EchoError>> loadMediaDetail(
    StudyLibraryId libraryId,
    String mediaId,
  ) async {
    try {
      final liveConnIds = await _loadLiveConnectionIds();
      final detail = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final itemRow = await (db.select(db.studyMediaItems)
                ..where((t) => t.id.equals(mediaId)))
              .getSingleOrNull();
          if (itemRow == null) {
            throw const EchoError(
              code: EchoErrorCode.notFound,
              message: '媒体不存在或已移除',
            );
          }
          final availability =
              await _resolveMediaAvailability(itemRow, liveConnIds);
          final bindingRows = await (db.select(db.studySubtitleBindings)
                ..where((t) => t.mediaId.equals(mediaId)))
              .get();
          final patchesByBinding = <String, List<SubtitlePatchRecord>>{};
          for (final b in bindingRows) {
            final pRows = await (db.select(db.studySubtitlePatches)
                  ..where((t) => t.bindingId.equals(b.id))
                  ..orderBy([(t) => OrderingTerm.asc(t.cueIndex)]))
                .get();
            patchesByBinding[b.id] = pRows
                .map(StorageMappers.subtitlePatchFromRow)
                .toList(growable: false);
          }
          final trackRows = await (db.select(db.studyMediaAudioTrackSettings)
                ..where((t) => t.mediaId.equals(mediaId))
                ..orderBy([(t) => OrderingTerm.asc(t.trackId)]))
              .get();
          final wordRows = await (db.select(db.studyFlashcards)
                ..where(
                  (t) => t.mediaId.equals(mediaId) & t.cardType.equals('word'),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
              .get();
          final clipRows = await (db.select(db.studyClips)
                ..where((t) => t.mediaId.equals(mediaId))
                ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
              .get();

          var effectiveCover = itemRow.coverBlobHash;
          if ((effectiveCover == null || effectiveCover.isEmpty) &&
              itemRow.containerId != null) {
            final parent = await (db.select(db.studyMediaContainers)
                  ..where((t) => t.id.equals(itemRow.containerId!)))
                .getSingleOrNull();
            effectiveCover = parent?.coverBlobHash;
          }

          return LibraryMediaDetail(
            item: StorageMappers.mediaItemFromRow(itemRow),
            sourceAvailability: availability,
            bindings: bindingRows
                .map(StorageMappers.subtitleBindingFromRow)
                .toList(growable: false),
            patchesByBindingId: patchesByBinding,
            audioTrackSettings: trackRows
                .map(StorageMappers.audioTrackSettingFromRow)
                .toList(growable: false),
            words: wordRows
                .map(StorageMappers.flashcardFromRow)
                .toList(growable: false),
            clips: clipRows
                .map(StorageMappers.clipFromRow)
                .toList(growable: false),
            effectiveCoverBlobHash: effectiveCover,
          );
        },
      );
      return Ok<LibraryMediaDetail, EchoError>(detail);
    } catch (e) {
      return Err<LibraryMediaDetail, EchoError>(
        mapStorageError(e, fallbackMessage: '加载媒体详情失败'),
      );
    }
  }

  @override
  Future<Result<MediaItemRecord, EchoError>> validateTaskTarget(
    StudyLibraryId libraryId,
    MediaTaskExpectation expectation,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) =>
            AssetLedgerTx.verifyTaskTargetOrThrow(db, libraryId, expectation),
      );
      return Ok<MediaItemRecord, EchoError>(StorageMappers.mediaItemFromRow(row));
    } catch (e) {
      return Err<MediaItemRecord, EchoError>(
        mapStorageError(e, fallbackMessage: '校验后台任务目标失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveSubtitleBinding(
    StudyLibraryId libraryId,
    SubtitleBindingRecord binding, {
    SubtitlePayloadRecord? payload,
    List<SubtitleFtsDocument>? ftsCues,
    MediaTaskExpectation? expectation,
  }) async {
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          if (expectation != null) {
            await AssetLedgerTx.verifyTaskTargetOrThrow(
              db,
              libraryId,
              expectation,
              targetMediaId: binding.mediaId,
              checkTargetMediaId: true,
            );
          }

          final normalizedBindingHash =
              AssetLedgerTx.normalizeSha(binding.fileBlobHash);
          final normalizedPayloadSha =
              AssetLedgerTx.normalizeSha(payload?.sha256);
          if (payload != null &&
              normalizedBindingHash != null &&
              normalizedBindingHash != normalizedPayloadSha) {
            throw const EchoError(
              code: EchoErrorCode.invalidInput,
              message: '字幕绑定 fileBlobHash 与 payload.sha256 不一致',
            );
          }

          final normalizedBinding = SubtitleBindingRecord(
            id: binding.id,
            mediaId: binding.mediaId,
            slot: binding.slot,
            originType: binding.originType,
            languageCode: binding.languageCode,
            fileBlobHash: normalizedBindingHash ?? normalizedPayloadSha,
            offsetMs: binding.offsetMs,
            timelineMapJson: binding.timelineMapJson,
            updatedAt: binding.updatedAt,
          );
          final normalizedPayload = payload == null
              ? null
              : SubtitlePayloadRecord(
                  sha256: normalizedPayloadSha!,
                  format: payload.format,
                  payloadJson: payload.payloadJson,
                  byteSize: payload.byteSize,
                  createdAt: payload.createdAt,
                  updatedAt: payload.updatedAt,
                );

          if (normalizedPayload != null) {
            await db.into(db.studySubtitlePayloads).insertOnConflictUpdate(
                  StorageMappers.subtitlePayloadToCompanion(normalizedPayload),
                );
            await db.into(db.studyAssetBlobs).insert(
                  StudyAssetBlobsCompanion.insert(
                    sha256: normalizedPayload.sha256,
                    mimeType: 'application/json',
                    byteSize: normalizedPayload.byteSize,
                    localRelPath: '',
                    createdAt: normalizedPayload.createdAt,
                  ),
                  mode: InsertMode.insertOrIgnore,
                );
          }

          final prev = await (db.select(db.studySubtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals(normalizedBinding.mediaId) &
                      t.slot.equals(normalizedBinding.slot.dbValue),
                ))
              .getSingleOrNull();
          if (prev != null && prev.id != normalizedBinding.id) {
            await (db.delete(db.studySubtitleBindings)
                  ..where((t) => t.id.equals(prev.id)))
                .go();
          }

          await db.into(db.studySubtitleBindings).insertOnConflictUpdate(
                StorageMappers.subtitleBindingToCompanion(normalizedBinding),
              );

          final touched = <String>{};
          final nextHash = normalizedBinding.fileBlobHash;
          // Attach the new binding ref before releasing previous refs.
          if (nextHash != null) {
            await AssetLedgerTx.attachRef(
              db,
              blobSha256: nextHash,
              ownerKind: AssetOwnerKind.subtitleBinding,
              ownerId: normalizedBinding.id,
            );
          }
          if (prev != null) {
            if (prev.id != normalizedBinding.id) {
              final released = await AssetLedgerTx.releaseOwnerRefs(
                db,
                ownerKind: AssetOwnerKind.subtitleBinding,
                ownerId: prev.id,
              );
              touched.addAll(released.touchedHashes);
            } else {
              final prevRows = await (db.select(db.studyAssetBlobRefs)
                    ..where(
                      (t) =>
                          t.ownerKind
                              .equals(AssetOwnerKind.subtitleBinding.dbValue) &
                          t.ownerId.equals(prev.id),
                    ))
                  .get();
              for (final row in prevRows) {
                if (row.blobSha256 != nextHash) {
                  await AssetLedgerTx.releaseSpecificRef(
                    db,
                    blobSha256: row.blobSha256,
                    ownerKind: AssetOwnerKind.subtitleBinding,
                    ownerId: prev.id,
                  );
                  touched.add(row.blobSha256);
                }
              }
            }
          }

          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(db, touched);
          if (ftsCues != null) {
            await _replaceSubtitleFtsCuesTx(
              db,
              normalizedBinding.mediaId,
              ftsCues,
            );
          }
          return reclaimed.relPathsToDelete;
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存字幕绑定失败'),
      );
    }
  }

  @override
  Future<Result<SubtitleBindingRecord?, EchoError>> getSubtitleBinding(
    StudyLibraryId libraryId,
    String mediaId,
    SubtitleSlot slot,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studySubtitleBindings)
              ..where(
                (t) =>
                    t.mediaId.equals(mediaId) & t.slot.equals(slot.dbValue),
              ))
            .getSingleOrNull(),
      );
      return Ok<SubtitleBindingRecord?, EchoError>(
        row == null ? null : StorageMappers.subtitleBindingFromRow(row),
      );
    } catch (e) {
      return Err<SubtitleBindingRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取字幕绑定失败'),
      );
    }
  }

  @override
  Future<Result<List<SubtitleBindingRecord>, EchoError>> listSubtitleBindings(
    StudyLibraryId libraryId,
    String mediaId,
  ) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studySubtitleBindings)
              ..where((t) => t.mediaId.equals(mediaId)))
            .get(),
      );
      return Ok<List<SubtitleBindingRecord>, EchoError>(
        rows
            .map(StorageMappers.subtitleBindingFromRow)
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<SubtitleBindingRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取字幕绑定列表失败'),
      );
    }
  }

  @override
  Future<Result<SubtitlePayloadRecord?, EchoError>> getSubtitlePayload(
    StudyLibraryId libraryId,
    String sha256,
  ) async {
    try {
      final row = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studySubtitlePayloads)
              ..where((t) => t.sha256.equals(sha256.trim().toLowerCase())))
            .getSingleOrNull(),
      );
      return Ok<SubtitlePayloadRecord?, EchoError>(
        row == null ? null : StorageMappers.subtitlePayloadFromRow(row),
      );
    } catch (e) {
      return Err<SubtitlePayloadRecord?, EchoError>(
        mapStorageError(e, fallbackMessage: '读取库内字幕载荷失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveSubtitlePatch(
    StudyLibraryId libraryId,
    SubtitlePatchRecord patch,
  ) async {
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db
            .into(db.studySubtitlePatches)
            .insertOnConflictUpdate(
              StorageMappers.subtitlePatchToCompanion(patch),
            ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存字幕补丁失败'),
      );
    }
  }

  @override
  Future<Result<List<SubtitlePatchRecord>, EchoError>> listSubtitlePatches(
    StudyLibraryId libraryId,
    String bindingId,
  ) async {
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.select(db.studySubtitlePatches)
              ..where((t) => t.bindingId.equals(bindingId))
              ..orderBy([(t) => OrderingTerm.asc(t.cueIndex)]))
            .get(),
      );
      return Ok<List<SubtitlePatchRecord>, EchoError>(
        rows
            .map(StorageMappers.subtitlePatchFromRow)
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<SubtitlePatchRecord>, EchoError>(
        mapStorageError(e, fallbackMessage: '读取字幕补丁失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> replaceSubtitleFtsCues(
    StudyLibraryId libraryId,
    String mediaId,
    List<SubtitleFtsDocument> cues, {
    MediaTaskExpectation? expectation,
  }) async {
    try {
      await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          if (expectation != null) {
            await AssetLedgerTx.verifyTaskTargetOrThrow(
              db,
              libraryId,
              expectation,
              targetMediaId: mediaId,
              checkTargetMediaId: true,
            );
          }
          await _replaceSubtitleFtsCuesTx(db, mediaId, cues);
        }),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新字幕 FTS5 索引失败'),
      );
    }
  }

  Future<void> _replaceSubtitleFtsCuesTx(
    StudyLibraryDatabase db,
    String mediaId,
    List<SubtitleFtsDocument> cues,
  ) async {
    for (final entry in cues) {
      if (entry.mediaId != mediaId) {
        throw const EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'FTS 索引条目的 mediaId 与目标媒体不一致',
        );
      }
    }
    await db.customStatement(
      'DELETE FROM subtitle_fts WHERE media_id = ?;',
      [mediaId],
    );
    for (final entry in cues) {
      await db.customInsert(
        'INSERT INTO subtitle_fts(media_id, cue_index, language_code, cue_text, cue_trans) '
        'VALUES (?, ?, ?, ?, ?);',
        variables: [
          Variable.withString(entry.mediaId),
          Variable.withInt(entry.cueIndex),
          Variable.withString(entry.languageCode),
          Variable.withString(entry.cueText),
          Variable.withString(entry.cueTrans),
        ],
      );
    }
  }

  @override
  Future<Result<List<SubtitleFtsHit>, EchoError>> searchSubtitleFts(
    StudyLibraryId libraryId,
    String query, {
    int limit = 100,
  }) async {
    final safeQuery = AssetLedgerTx.sanitizeFts5Query(query);
    if (safeQuery.isEmpty) return const Ok<List<SubtitleFtsHit>, EchoError>([]);
    try {
      final rows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.customSelect(
          'SELECT media_id, cue_index, language_code, cue_text, cue_trans '
          'FROM subtitle_fts WHERE subtitle_fts MATCH ? LIMIT ?;',
          variables: [
            Variable.withString(safeQuery),
            Variable.withInt(limit),
          ],
        ).get(),
      );
      return Ok<List<SubtitleFtsHit>, EchoError>(
        rows
            .map(
              (r) => SubtitleFtsHit(
                mediaId: r.read<String>('media_id'),
                cueIndex: r.read<int>('cue_index'),
                languageCode: r.read<String>('language_code'),
                cueText: r.read<String>('cue_text'),
                cueTrans: r.read<String>('cue_trans'),
              ),
            )
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<SubtitleFtsHit>, EchoError>(
        mapStorageError(e, fallbackMessage: '检索字幕 FTS5 失败'),
      );
    }
  }
}
