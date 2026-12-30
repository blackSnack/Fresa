import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:path/path.dart' as p;

import 'cas_asset_store.dart';
import 'drift_subtitle_repository.dart';
import 'echo_database_write_ops.dart';
import 'local_media_scanner.dart';
import 'natural_sort.dart';

final class _ResolvedLocalMetadata {
  const _ResolvedLocalMetadata({
    required this.durationMs,
    this.firstFrameJpeg,
  });

  final int durationMs;
  final Uint8List? firstFrameJpeg;
}

/// Handles zero-copy local & remote media import, duplicate protection,
/// auto same-stem subtitle binding, missing-file relink, and hybrid series.
final class ImportRepository implements ImportDataPort {
  ImportRepository({
    required this.db,
    this.eventBus,
    SecurityBookmarkService? bookmarkService,
    MediaMetadataProbe? metadataProbe,
    CasAssetStore? casStore,
    LanguagePackRegistry? languagePackRegistry,
  })  : _bookmarkService = bookmarkService ?? const LocalPathBookmarkService(),
        _metadataProbe = metadataProbe,
        _casStore = casStore ?? CasAssetStore(db: db),
        _languagePackRegistry = languagePackRegistry;

  static const String lastBrowseDirSettingKey = 'import.last_browse_dir';

  final EchoDatabase db;
  final DomainEventBus? eventBus;
  final SecurityBookmarkService _bookmarkService;
  final MediaMetadataProbe? _metadataProbe;
  final CasAssetStore _casStore;
  final LanguagePackRegistry? _languagePackRegistry;

  /// Imports one local video or audio file by path/bookmark reference without copying bytes.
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

      final metadata = await _resolveLocalMetadata(
        filePath: filePath,
        mediaType: mediaType,
        fallbackDurationMs: durationMs,
      );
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
              durationMs: Value(metadata.durationMs),
              updatedAt: now,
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

  /// Imports a remote WebDAV / RSS / direct stream media item with deduplication
  /// on `(sourceScheme, sourceUri)` and optional downloaded sidecar subtitle bytes.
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
      final dup = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.sourceScheme.equals(sourceScheme) &
                  t.sourceUri.equals(trimmedUri) &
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
      final cleanTitle = title.trim().isEmpty ? trimmedUri : title.trim();

      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: mediaId,
              mediaType: mediaType,
              title: cleanTitle,
              sourceScheme: sourceScheme,
              sourceUri: trimmedUri,
              sourceConnId: Value(sourceConnId),
              durationMs: Value(durationMs),
              updatedAt: now,
            ),
          );

      await _bindSidecarOrBytes(
        mediaId: mediaId,
        bytes: sidecarSubtitleBytes,
        fileName: sidecarSubtitleFileName,
      );

      eventBus?.emit(
        MediaLibraryChangedEvent(
          mediaId: mediaId,
          reason: 'import_remote',
        ),
      );
      return Ok<String, EchoError>(mediaId);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '导入远程媒体失败',
          cause: e,
        ),
      );
    }
  }

  /// Imports individually selected files, automatically pairing co-selected
  /// same-stem subtitle files with their corresponding media files.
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

    final targetPack = _languagePackRegistry?.requireByCode(targetLanguageCode) ??
        BaseLanguagePacks.requireByCode(targetLanguageCode);
    final importedIds = <String>[];
    final duplicatePaths = <String>[];
    final previews = <ImportTrackMatchPreview>[];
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
        final boundPrimary = await (db.select(db.subtitleBindings)
              ..where(
                (t) =>
                    t.mediaId.equals(id) &
                    t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
              ))
            .getSingleOrNull();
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
      } else {
        final err = res.errorOrNull!;
        if (err.code == EchoErrorCode.duplicatePath) {
          duplicatePaths.add(mediaPath);
        }
      }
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

  /// Rebinds a missing local media entry to [newFilePath] while keeping all
  /// linked subtitle bindings, clips, and flashcards intact.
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
      await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId)))
          .write(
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

  /// Persists a stale-refreshed iOS Security-Scoped Bookmark back into `media_items`
  /// without emitting an error if a background refresh finishes cleanly.
  @override
  Future<Result<void, EchoError>> updateResolvedBookmark({
    required String mediaId,
    required String refreshedBookmark,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId)))
          .write(
        MediaItemsCompanion(
          sourceUri: Value(refreshedBookmark),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新安全书签失败',
          cause: e,
        ),
      );
    }
  }

  /// Re-associates a remote media item whose global connection was removed to
  /// an existing live connection [connectionId] of matching protocol.
  @override
  Future<Result<void, EchoError>> relinkMediaConnection({
    required String mediaId,
    required String connectionId,
  }) async {
    try {
      final item = await (db.select(db.mediaItems)
            ..where((t) => t.id.equals(mediaId) & t.isDeleted.equals(false)))
          .getSingleOrNull();
      if (item == null) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '媒体条目不存在'),
        );
      }
      final conn = await (db.select(db.remoteConnections)
            ..where((t) => t.id.equals(connectionId)))
          .getSingleOrNull();
      if (conn == null) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '所选远程连接不存在'),
        );
      }
      if (conn.protocol != item.sourceScheme) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '所选连接协议与该媒体来源不匹配',
          ),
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
          return const Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: '所选 WebDAV 连接的协议、主机或端口与原媒体地址不一致',
            ),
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
          return const Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: '所选 SMB 连接的主机、端口或共享名与原媒体地址不一致',
            ),
          );
        }
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId)))
          .write(
        MediaItemsCompanion(
          sourceConnId: Value(conn.id),
          updatedAt: Value(now),
        ),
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
        EchoError(
          code: EchoErrorCode.storageError,
          message: '重新关联远程连接失败',
          cause: e,
        ),
      );
    }
  }

  /// Re-associates a podcast container (and its RSS episodes) to [connectionId].
  @override
  Future<Result<void, EchoError>> relinkPodcastConnection({
    required String containerId,
    required String connectionId,
  }) async {
    try {
      final container = await (db.select(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .getSingleOrNull();
      if (container == null || container.kind != 'podcast') {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.invalidInput, message: '目标不是有效的播客订阅'),
        );
      }
      final conn = await (db.select(db.remoteConnections)
            ..where((t) => t.id.equals(connectionId)))
          .getSingleOrNull();
      if (conn == null || conn.protocol != 'rss') {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.invalidInput, message: '请选择有效的 RSS 订阅连接'),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.transaction(() async {
        await (db.update(db.mediaContainers)
              ..where((t) => t.id.equals(containerId)))
            .write(
          MediaContainersCompanion(
            rssConnId: Value(conn.id),
            updatedAt: Value(now),
          ),
        );
        await (db.update(db.mediaItems)
              ..where(
                (t) =>
                    t.containerId.equals(containerId) &
                    t.sourceScheme.equals('rss'),
              ))
            .write(
          MediaItemsCompanion(
            sourceConnId: Value(conn.id),
            updatedAt: Value(now),
          ),
        );
      });
      eventBus?.emit(
        MediaLibraryChangedEvent(
          containerId: containerId,
          reason: 'relink_podcast_connection',
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '重新关联 RSS 连接失败',
          cause: e,
        ),
      );
    }
  }

  /// Checks whether [title] collides with an existing container of [kind]
  /// (`'series'` or `'podcast'`) within the current library (D27).
  @override
  Future<Result<bool, EchoError>> isContainerNameTaken(
    String title, {
    String kind = 'series',
  }) async {
    try {
      final trimmed = title.trim();
      if (trimmed.isEmpty) return const Ok<bool, EchoError>(false);
      final existing = await (db.select(db.mediaContainers)
            ..where((t) => t.kind.equals(kind) & t.title.equals(trimmed)))
          .getSingleOrNull();
      return Ok<bool, EchoError>(existing != null);
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '检查剧集名称重复失败',
          cause: e,
        ),
      );
    }
  }

  /// Checks whether [title] collides with an existing virtual series title.
  Future<bool> isSeriesNameTaken(String title) async {
    final res = await isContainerNameTaken(title, kind: 'series');
    return res.valueOrNull ?? false;
  }

  /// Lists existing virtual series containers with active episode count and
  /// `(scheme|uri)` keys for deduplication preview in the import wizard.
  @override
  Future<Result<List<ExistingSeriesSummary>, EchoError>>
      listExistingSeries() async {
    try {
      final containers = await (db.select(db.mediaContainers)
            ..where((t) => t.kind.equals('series'))
            ..orderBy([(t) => OrderingTerm(expression: t.title)]))
          .get();
      if (containers.isEmpty) {
        return const Ok<List<ExistingSeriesSummary>, EchoError>(
          <ExistingSeriesSummary>[],
        );
      }
      final activeItems = await (db.select(db.mediaItems)
            ..where((t) => t.isDeleted.equals(false)))
          .get();
      final keysByContainer = <String, Set<String>>{};
      final countByContainer = <String, int>{};
      for (final item in activeItems) {
        final cid = item.containerId;
        if (cid == null || cid.isEmpty) continue;
        countByContainer[cid] = (countByContainer[cid] ?? 0) + 1;
        (keysByContainer[cid] ??= <String>{})
            .add('${item.sourceScheme}|${item.sourceUri}');
      }
      return Ok<List<ExistingSeriesSummary>, EchoError>(
        containers
            .map(
              (c) => ExistingSeriesSummary(
                id: c.id,
                title: c.title,
                episodeCount: countByContainer[c.id] ?? 0,
                sourceKeys: keysByContainer[c.id] ?? const <String>{},
              ),
            )
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<ExistingSeriesSummary>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取已有剧集列表失败',
          cause: e,
        ),
      );
    }
  }

  Future<String> _resolveEpisodeUri(SeriesEpisodeDraft ep) async {
    if (ep.sourceScheme == 'local') {
      final res = await _bookmarkService.createBookmark(ep.filePath);
      return res.valueOrNull ?? ep.filePath;
    }
    return ep.filePath;
  }

  /// Creates a virtual series container + naturally ordered child episodes (local or remote).
  ///
  /// When [deferMetadataProbe] is true, duration and video-frame extraction are
  /// skipped during import so large series appear immediately in the Library
  /// while background backfill resolves metadata sequentially.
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
      String? seriesCoverHash;

      for (var i = 0; i < episodes.length; i++) {
        final ep = episodes[i];
        final uri = await _resolveEpisodeUri(ep);
        final dup = await (db.select(db.mediaItems)
              ..where(
                (t) =>
                    t.sourceScheme.equals(ep.sourceScheme) &
                    t.sourceUri.equals(uri) &
                    t.isDeleted.equals(false),
              ))
            .getSingleOrNull();
        if (dup != null) continue;

        final metadata = (!deferMetadataProbe && ep.sourceScheme == 'local')
            ? await _resolveLocalMetadata(
                filePath: ep.filePath,
                mediaType: ep.mediaType,
                fallbackDurationMs: ep.durationMs,
              )
            : _ResolvedLocalMetadata(durationMs: ep.durationMs);
        final epId = UuidV7.generate();
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: epId,
                mediaType: ep.mediaType,
                title: ep.title,
                containerId: Value(containerId),
                episodeOrder: Value(i + 1),
                sourceScheme: ep.sourceScheme,
                sourceUri: uri,
                sourceConnId: Value(ep.sourceConnId),
                durationMs: Value(metadata.durationMs),
                updatedAt: now,
              ),
            );
        final coverHash = await _attachFirstFrame(
          mediaId: epId,
          firstFrameJpeg: metadata.firstFrameJpeg,
        );
        if (seriesCoverHash == null && coverHash != null) {
          seriesCoverHash = coverHash;
        }
        await _bindSidecarOrBytes(
          mediaId: epId,
          sidecarPath: ep.sidecarSubtitlePath,
          bytes: ep.preloadedSubtitleBytes,
          fileName: ep.preloadedSubtitleFileName,
        );
      }

      if (seriesCoverHash != null) {
        await (db.update(db.mediaContainers)
              ..where((t) => t.id.equals(containerId)))
            .write(
          MediaContainersCompanion(coverBlobHash: Value(seriesCoverHash)),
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

  /// Appends new episodes (local or remote) to [containerId], skipping existing `(scheme, uri)`.
  @override
  Future<Result<AppendEpisodesResult, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraft> candidates,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) async {
    try {
      final existingItems = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.containerId.equals(containerId) & t.isDeleted.equals(false),
            ))
          .get();
      final container = await (db.select(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .getSingleOrNull();
      String? seriesCoverHash = container?.coverBlobHash;

      final existingKeys =
          existingItems.map((e) => '${e.sourceScheme}|${e.sourceUri}').toSet();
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
        final uri = await _resolveEpisodeUri(ep);
        final key = '${ep.sourceScheme}|$uri';
        if (existingKeys.contains(key)) {
          skipped++;
          continue;
        }
        final globalDup = await (db.select(db.mediaItems)
              ..where(
                (t) =>
                    t.sourceScheme.equals(ep.sourceScheme) &
                    t.sourceUri.equals(uri) &
                    t.isDeleted.equals(false),
              ))
            .getSingleOrNull();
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
        final epId = UuidV7.generate();
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: epId,
                mediaType: ep.mediaType,
                title: ep.title,
                containerId: Value(containerId),
                episodeOrder: Value(nextOrder),
                sourceScheme: ep.sourceScheme,
                sourceUri: uri,
                sourceConnId: Value(ep.sourceConnId),
                durationMs: Value(metadata.durationMs),
                updatedAt: now,
              ),
            );
        final coverHash = await _attachFirstFrame(
          mediaId: epId,
          firstFrameJpeg: metadata.firstFrameJpeg,
        );
        if (seriesCoverHash == null && coverHash != null) {
          seriesCoverHash = coverHash;
        }
        await _bindSidecarOrBytes(
          mediaId: epId,
          sidecarPath: ep.sidecarSubtitlePath,
          bytes: ep.preloadedSubtitleBytes,
          fileName: ep.preloadedSubtitleFileName,
        );
        existingKeys.add(key);
        added++;
      }

      if (added > 0) {
        await (db.update(db.mediaContainers)
              ..where((t) => t.id.equals(containerId)))
            .write(
          MediaContainersCompanion(
            updatedAt: Value(now),
            coverBlobHash: Value(seriesCoverHash),
          ),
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
      final result = await probe.probe(
        filePath,
        mediaType: mediaType,
      );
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
      // A broken codec, stale bookmark, or missing file must not block import.
    }

    return _ResolvedLocalMetadata(
      durationMs: resolvedDuration,
      firstFrameJpeg: firstFrame,
    );
  }

  /// Persists a video first frame as a normal CAS JPEG and links it to the
  /// media row. Errors are intentionally swallowed so media remains usable.
  Future<String?> _attachFirstFrame({
    required String mediaId,
    required Uint8List? firstFrameJpeg,
  }) async {
    if (firstFrameJpeg == null || firstFrameJpeg.isEmpty) return null;
    try {
      final stored = await _casStore.putBytes(
        bytes: firstFrameJpeg,
        mimeType: 'image/jpeg',
        extension: 'jpg',
      );
      final blob = stored.valueOrNull;
      if (blob == null) return null;
      await (db.update(db.mediaItems)..where((t) => t.id.equals(mediaId)))
          .write(
        MediaItemsCompanion(coverBlobHash: Value(blob.sha256)),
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
      resolvedBytes = subFile.readAsBytesSync();
      resolvedName = p.basename(sidecarPath);
    }

    if (resolvedBytes == null ||
        resolvedName == null ||
        resolvedBytes.isEmpty) {
      return;
    }

    final subRepo = DriftSubtitleRepository(db: db);
    final inferredLang = _languagePackRegistry
            ?.inferKnownLanguageTagFromFileName(resolvedName) ??
        BaseLanguagePacks.inferKnownLanguageTagFromFileName(resolvedName);
    await subRepo.bindLocalSubtitle(
      mediaId: mediaId,
      slot: SubtitleSlot.primaryTarget,
      languageCode: inferredLang,
      bytes: resolvedBytes,
      fileName: resolvedName,
      splitBilingual: splitBilingual,
    );
  }
}
