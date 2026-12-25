import 'dart:convert';
import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'application/library_port.dart';
import 'library_models.dart';

typedef SourceExistsCheck = Future<bool> Function(String scheme, String uri);

/// Unified Media Library repository querying standalone items, virtual series,
/// custom groups, FTS5 subtitle matches, and Single Media Detail assets.
final class LibraryRepository implements LibraryDataPort {
  LibraryRepository({
    required this.db,
    SubtitlePayloadStore? payloadStore,
    SourceExistsCheck? sourceExistsCheck,
    DomainEventBus? eventBus,
  })  : _payloadStore = payloadStore,
        _sourceExistsCheck = sourceExistsCheck ?? _defaultSourceExists,
        _eventBus = eventBus;

  final EchoDatabase db;
  final SubtitlePayloadStore? _payloadStore;
  final SourceExistsCheck _sourceExistsCheck;
  final DomainEventBus? _eventBus;

  static Future<bool> _defaultSourceExists(String scheme, String uri) async {
    if (scheme == 'asset') return true;
    if (scheme == 'local') return File(uri).existsSync();
    return true;
  }

  Future<Set<String>> _loadLiveConnectionIds() async {
    final rows = await db.select(db.remoteConnections).get();
    return rows.map((r) => r.id).toSet();
  }

  Future<MediaSourceStatus> _resolveStatus(
    MediaItem item,
    Set<String> liveConnIds,
  ) async {
    final connId = item.sourceConnId;
    final requiresConn =
        item.sourceScheme == 'smb' || item.sourceScheme == 'webdav';
    if (requiresConn && (connId == null || connId.isEmpty)) {
      return MediaSourceStatus.sourceUnavailable;
    }
    if (connId != null && connId.isNotEmpty && !liveConnIds.contains(connId)) {
      return MediaSourceStatus.sourceUnavailable;
    }
    final exists = await _sourceExistsCheck(item.sourceScheme, item.sourceUri);
    if (exists) return MediaSourceStatus.available;
    return item.sourceScheme == 'local'
        ? MediaSourceStatus.missing
        : MediaSourceStatus.offline;
  }

  /// Loads Unified Media Library entries without ever hiding items by language.
  @override
  Future<Result<List<LibraryEntry>, EchoError>> loadLibraryEntries({
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  }) async {
    try {
      final liveConnIds = await _loadLiveConnectionIds();
      final items = await (db.select(db.mediaItems)
            ..where((t) => t.isDeleted.equals(false)))
          .get();
      final containers = await db.select(db.mediaContainers).get();
      final bindings = await (db.select(db.subtitleBindings)
            ..where((t) => t.slot.equals('primary_target')))
          .get();

      final langByMedia = <String, String>{
        for (final b in bindings) b.mediaId: b.languageCode,
      };

      Set<String>? groupItemIds;
      Set<String>? groupContainerIds;
      if (customGroupId != null && customGroupId.isNotEmpty) {
        final members = await (db.select(db.customGroupMembers)
              ..where((t) => t.groupId.equals(customGroupId)))
            .get();
        groupItemIds = {
          for (final m in members)
            if (m.memberKind == CustomGroupMemberKind.mediaItem.dbValue)
              m.memberId,
        };
        groupContainerIds = {
          for (final m in members)
            if (m.memberKind == CustomGroupMemberKind.container.dbValue)
              m.memberId,
        };
      }

      Set<String>? ftsMatchedMediaIds;
      final trimmedQuery = searchQuery.trim();
      final lowerQuery = trimmedQuery.toLowerCase();
      if (trimmedQuery.isNotEmpty) {
        final ftsRows = await db.searchSubtitleFts(trimmedQuery);
        ftsMatchedMediaIds = {for (final r in ftsRows) r.mediaId};
      }

      final episodesByContainer = <String, List<MediaItem>>{};
      for (final item in items) {
        if (item.containerId != null) {
          episodesByContainer
              .putIfAbsent(item.containerId!, () => <MediaItem>[])
              .add(item);
        }
      }

      final entries = <LibraryEntry>[];

      // 1. Virtual containers (series / podcasts)
      if (filter == MediaFilter.all || filter == MediaFilter.series) {
        for (final c in containers) {
          if (groupContainerIds != null && !groupContainerIds.contains(c.id)) {
            continue;
          }
          final eps = episodesByContainer[c.id] ?? const <MediaItem>[];
          final titleMatches = trimmedQuery.isEmpty ||
              c.title.toLowerCase().contains(lowerQuery);
          final cueMatches = ftsMatchedMediaIds != null &&
              eps.any((ep) => ftsMatchedMediaIds!.contains(ep.id));
          if (!titleMatches && !cueMatches) continue;

          final totalDur = eps.fold<int>(0, (sum, e) => sum + e.durationMs);
          final totalPos = eps.fold<int>(0, (sum, e) => sum + e.lastPositionMs);
          final latestUpdate = eps.fold<int>(
            c.updatedAt,
            (maxTs, e) => e.updatedAt > maxTs ? e.updatedAt : maxTs,
          );
          final schemes = eps.map((e) => e.sourceScheme).toSet();
          final sourceLabel =
              schemes.isEmpty ? '剧集' : schemes.map(_humanScheme).join(' + ');

          entries.add(
            LibraryEntry(
              id: c.id,
              isContainer: true,
              mediaType: c.kind,
              title: c.title,
              sourceScheme: schemes.isEmpty ? 'local' : schemes.first,
              sourceLabel: sourceLabel,
              durationMs: totalDur,
              lastPositionMs: totalPos,
              updatedAt: latestUpdate,
              sourceStatus: MediaSourceStatus.available,
              episodeCount: eps.length,
              coverBlobHash: c.coverBlobHash,
              sourceUri: eps.isNotEmpty ? eps.first.sourceUri : null,
            ),
          );
        }
      }

      // 2. Standalone media items (not belonging to any series container)
      for (final item in items) {
        if (item.containerId != null) continue;
        if (filter == MediaFilter.series) continue;
        if (filter == MediaFilter.video && item.mediaType != 'video') continue;
        if (filter == MediaFilter.audio && item.mediaType != 'audio') continue;
        if (groupItemIds != null && !groupItemIds.contains(item.id)) continue;

        final titleMatches = trimmedQuery.isEmpty ||
            item.title.toLowerCase().contains(lowerQuery);
        final cueMatches =
            ftsMatchedMediaIds != null && ftsMatchedMediaIds.contains(item.id);
        if (!titleMatches && !cueMatches) continue;

        final status = await _resolveStatus(item, liveConnIds);

        entries.add(
          LibraryEntry(
            id: item.id,
            isContainer: false,
            mediaType: item.mediaType,
            title: item.title,
            sourceScheme: item.sourceScheme,
            sourceLabel: _humanScheme(item.sourceScheme),
            durationMs: item.durationMs,
            lastPositionMs: item.lastPositionMs,
            updatedAt: item.updatedAt,
            sourceStatus: status,
            primaryLanguageCode: langByMedia[item.id],
            coverBlobHash: item.coverBlobHash,
            sourceUri: item.sourceUri,
            hostDeviceId: item.hostDeviceId,
          ),
        );
      }

      switch (sort) {
        case LibrarySort.recent:
          entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        case LibrarySort.added:
          entries.sort((a, b) => b.id.compareTo(a.id));
        case LibrarySort.title:
          entries.sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
      }

      return Ok<List<LibraryEntry>, EchoError>(entries);
    } catch (e) {
      return Err<List<LibraryEntry>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load library entries',
          cause: e,
        ),
      );
    }
  }

  /// Renames the Library title for a media item or virtual container.
  ///
  /// This deliberately updates only the database title and timestamp. The
  /// source URI is never changed, so a local disk filename remains untouched.
  @override
  Future<Result<void, EchoError>> renameLibraryEntry({
    required String entryId,
    required bool isContainer,
    required String title,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '名称不能为空',
        ),
      );
    }

    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      if (isContainer) {
        final container = await (db.select(db.mediaContainers)
              ..where((t) => t.id.equals(entryId)))
            .getSingleOrNull();
        if (container == null) {
          return const Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.notFound,
              message: '剧集不存在或已被删除',
            ),
          );
        }
        if (container.title == trimmed) {
          return const Ok<void, EchoError>(null);
        }
        final conflict = await (db.select(db.mediaContainers)
              ..where(
                (t) =>
                    t.kind.equals(container.kind) &
                    t.title.equals(trimmed) &
                    t.id.isNotIn(<String>[entryId]),
              ))
            .getSingleOrNull();
        if (conflict != null) {
          return Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.duplicateSeriesName,
              message: container.kind == 'podcast'
                  ? '已存在同名播客，请修改名称'
                  : '已存在同名剧集，请修改名称',
            ),
          );
        }
        await (db.update(db.mediaContainers)
              ..where((t) => t.id.equals(entryId)))
            .write(
          MediaContainersCompanion(
            title: Value(trimmed),
            updatedAt: Value(now),
          ),
        );
        _eventBus?.emit(
          MediaLibraryChangedEvent(
            containerId: entryId,
            reason: 'rename',
          ),
        );
        return const Ok<void, EchoError>(null);
      }

      final item = await (db.select(db.mediaItems)
            ..where((t) => t.id.equals(entryId) & t.isDeleted.equals(false)))
          .getSingleOrNull();
      if (item == null) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '媒体不存在或已被移除',
          ),
        );
      }
      if (item.title == trimmed) {
        return const Ok<void, EchoError>(null);
      }
      await (db.update(db.mediaItems)..where((t) => t.id.equals(entryId)))
          .write(
        MediaItemsCompanion(
          title: Value(trimmed),
          updatedAt: Value(now),
        ),
      );
      _eventBus?.emit(
        MediaLibraryChangedEvent(
          mediaId: entryId,
          reason: 'rename',
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '重命名媒体失败',
          cause: e,
        ),
      );
    }
  }

  Future<Result<void, EchoError>> renameMedia({
    required String mediaId,
    required String title,
  }) {
    return renameLibraryEntry(
      entryId: mediaId,
      isContainer: false,
      title: title,
    );
  }

  Future<Result<void, EchoError>> renameSeries({
    required String containerId,
    required String title,
  }) {
    return renameLibraryEntry(
      entryId: containerId,
      isContainer: true,
      title: title,
    );
  }

  /// Lists all user-created custom groups ordered by `sortOrder` then `createdAt`.
  @override
  Future<Result<List<LibraryCustomGroup>, EchoError>> loadCustomGroups() async {
    try {
      final groups = await (db.select(db.customGroups)
            ..orderBy([
              (t) => OrderingTerm(expression: t.sortOrder),
              (t) => OrderingTerm(expression: t.createdAt),
            ]))
          .get();
      return Ok<List<LibraryCustomGroup>, EchoError>(
        groups
            .map(
              (g) => LibraryCustomGroup(
                id: g.id,
                title: g.title,
                sortOrder: g.sortOrder,
              ),
            )
            .toList(growable: false),
      );
    } catch (e) {
      return Err<List<LibraryCustomGroup>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load custom groups',
          cause: e,
        ),
      );
    }
  }

  /// Creates a uniquely named custom group.
  @override
  Future<Result<LibraryCustomGroup, EchoError>> createCustomGroup(
    String title,
  ) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<LibraryCustomGroup, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '分组名称不能为空',
        ),
      );
    }
    try {
      final existing = await (db.select(db.customGroups)
            ..where((t) => t.title.equals(trimmed)))
          .getSingleOrNull();
      if (existing != null) {
        return const Err<LibraryCustomGroup, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '已存在同名自定义分组',
          ),
        );
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final id = UuidV7.generate();
      await db.into(db.customGroups).insert(
            CustomGroupsCompanion.insert(
              id: id,
              title: trimmed,
              createdAt: now,
              updatedAt: now,
            ),
          );
      final created = await (db.select(db.customGroups)
            ..where((t) => t.id.equals(id)))
          .getSingle();
      return Ok<LibraryCustomGroup, EchoError>(
        LibraryCustomGroup(
          id: created.id,
          title: created.title,
          sortOrder: created.sortOrder,
        ),
      );
    } catch (e) {
      return Err<LibraryCustomGroup, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to create custom group',
          cause: e,
        ),
      );
    }
  }

  /// Deletes a custom group without deleting its member media or series.
  @override
  Future<Result<void, EchoError>> deleteCustomGroup(String groupId) async {
    try {
      await (db.delete(db.customGroups)..where((t) => t.id.equals(groupId)))
          .go();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to delete custom group',
          cause: e,
        ),
      );
    }
  }

  /// Assigns either a standalone media item or virtual container to a custom group.
  @override
  Future<Result<void, EchoError>> assignToCustomGroup({
    required String groupId,
    required CustomGroupMemberKind memberKind,
    required String memberId,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.customGroupMembers).insertOnConflictUpdate(
            CustomGroupMembersCompanion.insert(
              id: UuidV7.generate(),
              groupId: groupId,
              memberKind: memberKind.dbValue,
              memberId: memberId,
              createdAt: now,
            ),
          );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to assign custom group member',
          cause: e,
        ),
      );
    }
  }

  /// Loads Single Media Detail including subtitle stream, saved words, and clips.
  @override
  Future<Result<MediaDetailSnapshot, EchoError>> loadMediaDetail(
    String mediaId,
  ) async {
    try {
      final item = await (db.select(db.mediaItems)
            ..where((t) => t.id.equals(mediaId) & t.isDeleted.equals(false)))
          .getSingleOrNull();
      if (item == null) {
        return const Err<MediaDetailSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '媒体不存在或已移除',
          ),
        );
      }

      final liveConnIds = await _loadLiveConnectionIds();
      final status = await _resolveStatus(item, liveConnIds);

      final bindings = await (db.select(db.subtitleBindings)
            ..where((t) => t.mediaId.equals(mediaId)))
          .get();

      SubtitleBinding? primaryBinding;
      SubtitleBinding? secondaryBinding;
      for (final b in bindings) {
        if (b.slot == SubtitleSlot.primaryTarget.dbValue) primaryBinding = b;
        if (b.slot == SubtitleSlot.secondaryNative.dbValue) {
          secondaryBinding = b;
        }
      }

      final cues = await _loadOrderedCues(
        primaryBinding,
        secondaryBinding,
      );

      final wordRows = await (db.select(db.flashcards)
            ..where(
              (t) => t.mediaId.equals(mediaId) & t.cardType.equals('word'),
            )
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .get();

      final clipRows = await (db.select(db.clips)
            ..where((t) => t.mediaId.equals(mediaId))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .get();

      var effectiveCoverHash = item.coverBlobHash;
      if ((effectiveCoverHash == null || effectiveCoverHash.isEmpty) &&
          item.containerId != null) {
        final parent = await (db.select(db.mediaContainers)
              ..where((t) => t.id.equals(item.containerId!)))
            .getSingleOrNull();
        effectiveCoverHash = parent?.coverBlobHash;
      }

      return Ok<MediaDetailSnapshot, EchoError>(
        MediaDetailSnapshot(
          id: item.id,
          mediaType: item.mediaType,
          title: item.title,
          sourceScheme: item.sourceScheme,
          sourceUri: item.sourceUri,
          sourceLabel: _humanScheme(item.sourceScheme),
          durationMs: item.durationMs,
          lastPositionMs: item.lastPositionMs,
          sourceStatus: status,
          primaryLanguageCode: primaryBinding?.languageCode,
          sourceConnId: item.sourceConnId,
          coverBlobHash: effectiveCoverHash,
          hostDeviceId: item.hostDeviceId,
          cues: cues,
          words: wordRows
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
          clips: clipRows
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
    } catch (e) {
      return Err<MediaDetailSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load media detail',
          cause: e,
        ),
      );
    }
  }

  Future<List<LibrarySubtitleCue>> _loadOrderedCues(
    SubtitleBinding? primaryBinding,
    SubtitleBinding? secondaryBinding,
  ) async {
    final rawPrimaryCues = await _readCueList(primaryBinding?.fileBlobHash);
    if (primaryBinding == null || rawPrimaryCues.isEmpty) {
      return const <LibrarySubtitleCue>[];
    }

    final rawSecondaryCues = await _readCueList(secondaryBinding?.fileBlobHash);
    final primaryMap = await _readTimelineMap(primaryBinding.id);
    final secondaryMap = await _readTimelineMap(secondaryBinding?.id);
    final primaryCues = primaryMap != null
        ? primaryMap.apply(rawPrimaryCues)
        : rawPrimaryCues;
    final secondaryCues = secondaryMap != null
        ? secondaryMap.apply(rawSecondaryCues)
        : rawSecondaryCues;

    final aligned = DualTrackAligner.align(
      primary: primaryCues,
      secondary: secondaryCues,
      primaryOffsetMs: primaryBinding.offsetMs,
      secondaryOffsetMs: secondaryBinding?.offsetMs ?? 0,
    );

    final patches = await (db.select(db.subtitlePatches)
          ..where((t) => t.bindingId.equals(primaryBinding.id)))
        .get();
    final patchByIndex = <int, SubtitlePatche>{
      for (final p in patches) p.cueIndex: p,
    };

    return aligned.map((c) {
      final p = patchByIndex[c.index];
      return LibrarySubtitleCue(
        index: c.index,
        startMs: p?.startMs ?? c.startMs,
        endMs: p?.endMs ?? c.endMs,
        text: p?.editedText ?? c.text,
        translation: p?.editedTrans ?? c.translation,
      );
    }).toList(growable: false);
  }

  Future<SubtitleTimelineMap?> _readTimelineMap(String? bindingId) async {
    if (bindingId == null || bindingId.isEmpty) return null;
    final raw = await db.getSetting('subtitle.timeline_map.$bindingId');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final map = SubtitleTimelineMap.fromJson(decoded);
      return map.segments.isEmpty ? null : map;
    } catch (_) {
      return null;
    }
  }

  Future<List<ParsedSubtitleCue>> _readCueList(String? hash) async {
    if (hash == null || hash.isEmpty) return const <ParsedSubtitleCue>[];
    var rawJson = await _payloadStore?.readPayload(hash);
    rawJson ??= await db.getSetting('subtitle.blob.$hash');
    if (rawJson == null || rawJson.isEmpty) return const <ParsedSubtitleCue>[];

    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final list = (decoded['cues'] as List<dynamic>? ?? const <dynamic>[])
        .cast<Map<String, dynamic>>();
    // Re-clean persisted payloads as a defensive display guard. Older
    // bindings may have been stored before speaker markers such as `>>` were
    // stripped by SubtitleNormalizer. Preserve cue indices for saved patches.
    return list
        .map(ParsedSubtitleCue.fromJson)
        .map(
          (cue) => cue.copyWith(
            text: SubtitleNormalizer.cleanText(cue.text),
            translation: cue.translation.isEmpty
                ? ''
                : SubtitleNormalizer.cleanText(cue.translation),
          ),
        )
        .toList(growable: false);
  }

  /// Loads virtual series overview, ordered episodes, and aggregated words/clips.
  @override
  Future<Result<SeriesDetailSnapshot, EchoError>> loadSeriesDetail(
    String containerId,
  ) async {
    try {
      final container = await (db.select(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .getSingleOrNull();
      if (container == null) {
        return const Err<SeriesDetailSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '剧集不存在或已被删除',
          ),
        );
      }

      final episodeRows = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.containerId.equals(containerId) & t.isDeleted.equals(false),
            )
            ..orderBy([
              (t) => OrderingTerm(expression: t.episodeOrder),
              (t) => OrderingTerm(expression: t.title),
            ]))
          .get();

      final liveConnIds = await _loadLiveConnectionIds();
      final isRssConnMissing = container.kind == 'podcast' &&
          (container.rssConnId == null ||
              container.rssConnId!.isEmpty ||
              !liveConnIds.contains(container.rssConnId));
      final episodes = <SeriesEpisodeSummary>[];
      var resumeIdx = 0;
      var latestUpdate = -1;

      for (var i = 0; i < episodeRows.length; i++) {
        final row = episodeRows[i];
        final status = await _resolveStatus(row, liveConnIds);
        final primaryBinding = await (db.select(db.subtitleBindings)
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
          SeriesEpisodeSummary(
            id: row.id,
            title: row.title,
            episodeOrder: row.episodeOrder,
            durationMs: row.durationMs,
            lastPositionMs: row.lastPositionMs,
            sourceStatus: status,
            primaryLanguageCode: primaryBinding?.languageCode,
          ),
        );
      }

      final epIds = episodeRows.map((e) => e.id).toList(growable: false);
      final wordRows = epIds.isEmpty
          ? const <Flashcard>[]
          : await (db.select(db.flashcards)
                ..where(
                  (t) => t.mediaId.isIn(epIds) & t.cardType.equals('word'),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
              .get();
      final clipRows = epIds.isEmpty
          ? const <Clip>[]
          : await (db.select(db.clips)
                ..where((t) => t.mediaId.isIn(epIds))
                ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
              .get();

      return Ok<SeriesDetailSnapshot, EchoError>(
        SeriesDetailSnapshot(
          id: container.id,
          title: container.title,
          kind: container.kind,
          rssConnId: container.rssConnId,
          coverBlobHash: container.coverBlobHash,
          isRssConnectionMissing: isRssConnMissing,
          episodes: episodes,
          resumeEpisodeIndex: resumeIdx,
          words: wordRows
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
          clips: clipRows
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
    } catch (e) {
      return Err<SeriesDetailSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load series detail',
          cause: e,
        ),
      );
    }
  }

  static String _humanScheme(String scheme) => switch (scheme) {
        'asset' => '内置演示',
        'local' => '本地',
        'smb' => 'SMB',
        'webdav' => 'WebDAV',
        'rss' => 'RSS 播客',
        'stream' => '流式',
        _ => scheme,
      };
}
