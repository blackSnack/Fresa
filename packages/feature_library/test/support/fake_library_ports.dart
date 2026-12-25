import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

/// Builds a synthetic 6th language pack (`fr`) to verify no 5-language
/// hardcoding remains in `feature_library`.
BaseLanguagePack buildSyntheticFrenchPack() {
  return const BaseLanguagePack(
    code: 'fr',
    displayNameZh: '法语',
    nativeName: 'Français',
    levels: <LanguageLevelEntry>[
      LanguageLevelEntry(
        cefrLevel: CefrLevel.a1,
        displayLabel: 'A1',
        descriptorZh: '入门',
      ),
      LanguageLevelEntry(
        cefrLevel: CefrLevel.b1,
        displayLabel: 'B1',
        descriptorZh: '中级',
      ),
    ],
    audioTagAliases: <String>{'fr', 'fra', 'fre', 'french', 'français'},
    subtitleTagAliases: <String>{'fr', 'fra', 'fre', 'french', '法语'},
    hasSemanticSupport: false,
  );
}

final class FakeCasAssetStore implements CasAssetStorePort {
  final Map<String, Uint8List> blobs = <String, Uint8List>{};
  final Map<String, int> refCounts = <String, int>{};

  void seed(String hash, Uint8List bytes, {int refCount = 1}) {
    blobs[hash] = Uint8List.fromList(bytes);
    refCounts[hash] = refCount;
  }

  @override
  Future<Result<AssetBlobRecord, EchoError>> putBytes({
    required Uint8List bytes,
    required String mimeType,
    required String extension,
  }) async {
    final hash = 'fake_${bytes.length}_${blobs.length}';
    blobs[hash] = Uint8List.fromList(bytes);
    refCounts[hash] = (refCounts[hash] ?? 0) + 1;
    return Ok<AssetBlobRecord, EchoError>(
      AssetBlobRecord(
        sha256: hash,
        mimeType: mimeType,
        byteSize: bytes.length,
        localRelPath: 'PersistentAssets/$hash.$extension',
        createdAt: 0,
      ),
    );
  }

  @override
  Future<Result<int, EchoError>> releaseRef(String sha256Hash) async {
    final next = (refCounts[sha256Hash] ?? 1) - 1;
    if (next <= 0) {
      refCounts.remove(sha256Hash);
      blobs.remove(sha256Hash);
      return const Ok<int, EchoError>(0);
    }
    refCounts[sha256Hash] = next;
    return Ok<int, EchoError>(next);
  }

  @override
  Future<Result<Uint8List?, EchoError>> readBytes(String sha256Hash) async =>
      Ok<Uint8List?, EchoError>(blobs[sha256Hash]);
}

final class FakeLibraryDataPort implements LibraryDataPort {
  FakeLibraryDataPort({
    List<LibraryEntry>? entries,
    List<LibraryCustomGroup>? groups,
    Map<String, MediaDetailSnapshot>? mediaDetails,
    Map<String, SeriesDetailSnapshot>? seriesDetails,
    Map<String, Set<String>>? groupMembers,
    Map<String, List<String>>? searchTokensByEntryId,
  })  : entries = List<LibraryEntry>.from(entries ?? const <LibraryEntry>[]),
        groups =
            List<LibraryCustomGroup>.from(groups ?? const <LibraryCustomGroup>[]),
        mediaDetails =
            Map<String, MediaDetailSnapshot>.from(mediaDetails ?? const {}),
        seriesDetails =
            Map<String, SeriesDetailSnapshot>.from(seriesDetails ?? const {}),
        groupMembers =
            Map<String, Set<String>>.from(groupMembers ?? const {}),
        searchTokensByEntryId = Map<String, List<String>>.from(
          searchTokensByEntryId ?? const {},
        );

  final List<LibraryEntry> entries;
  final List<LibraryCustomGroup> groups;
  final Map<String, MediaDetailSnapshot> mediaDetails;
  final Map<String, SeriesDetailSnapshot> seriesDetails;
  final Map<String, Set<String>> groupMembers;
  final Map<String, List<String>> searchTokensByEntryId;

  String? lastRenamedId;
  String? lastRenamedTitle;

  @override
  Future<Result<List<LibraryEntry>, EchoError>> loadLibraryEntries({
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  }) async {
    final trimmed = searchQuery.trim().toLowerCase();
    final allowedIds =
        customGroupId == null ? null : (groupMembers[customGroupId] ?? const {});

    final filtered = entries.where((entry) {
      if (allowedIds != null && !allowedIds.contains(entry.id)) {
        return false;
      }
      if (filter == MediaFilter.series && !entry.isContainer) return false;
      if (filter == MediaFilter.video && entry.mediaType != 'video') {
        return false;
      }
      if (filter == MediaFilter.audio && entry.mediaType != 'audio') {
        return false;
      }
      if (trimmed.isNotEmpty) {
        final titleMatch = entry.title.toLowerCase().contains(trimmed);
        final tokenMatch = (searchTokensByEntryId[entry.id] ?? const <String>[])
            .any((t) => t.toLowerCase().contains(trimmed));
        if (!titleMatch && !tokenMatch) return false;
      }
      return true;
    }).toList();

    filtered.sort(
      (a, b) => sort == LibrarySort.title
          ? a.title.toLowerCase().compareTo(b.title.toLowerCase())
          : b.updatedAt.compareTo(a.updatedAt),
    );
    return Ok<List<LibraryEntry>, EchoError>(List.unmodifiable(filtered));
  }

  @override
  Future<Result<void, EchoError>> renameLibraryEntry({
    required String entryId,
    required bool isContainer,
    required String title,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '名称不能为空'),
      );
    }
    lastRenamedId = entryId;
    lastRenamedTitle = trimmed;
    final idx = entries.indexWhere(
      (e) => e.id == entryId && e.isContainer == isContainer,
    );
    if (idx < 0) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '条目不存在'),
      );
    }
    final old = entries[idx];
    entries[idx] = LibraryEntry(
      id: old.id,
      isContainer: old.isContainer,
      mediaType: old.mediaType,
      title: trimmed,
      sourceScheme: old.sourceScheme,
      sourceLabel: old.sourceLabel,
      durationMs: old.durationMs,
      lastPositionMs: old.lastPositionMs,
      updatedAt: old.updatedAt,
      sourceStatus: old.sourceStatus,
      episodeCount: old.episodeCount,
      primaryLanguageCode: old.primaryLanguageCode,
      coverBlobHash: old.coverBlobHash,
      sourceUri: old.sourceUri,
      hostDeviceId: old.hostDeviceId,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<LibraryCustomGroup>, EchoError>> loadCustomGroups() async =>
      Ok<List<LibraryCustomGroup>, EchoError>(List.unmodifiable(groups));

  @override
  Future<Result<LibraryCustomGroup, EchoError>> createCustomGroup(
    String title,
  ) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return const Err<LibraryCustomGroup, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '分组名称不能为空'),
      );
    }
    if (groups.any((g) => g.title == trimmed)) {
      return const Err<LibraryCustomGroup, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '已存在同名自定义分组'),
      );
    }
    final created = LibraryCustomGroup(
      id: 'grp_${groups.length + 1}',
      title: trimmed,
      sortOrder: groups.length,
    );
    groups.add(created);
    groupMembers[created.id] = <String>{};
    return Ok<LibraryCustomGroup, EchoError>(created);
  }

  @override
  Future<Result<void, EchoError>> deleteCustomGroup(String groupId) async {
    groups.removeWhere((g) => g.id == groupId);
    groupMembers.remove(groupId);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> assignToCustomGroup({
    required String groupId,
    required CustomGroupMemberKind memberKind,
    required String memberId,
  }) async {
    groupMembers.putIfAbsent(groupId, () => <String>{}).add(memberId);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<MediaDetailSnapshot, EchoError>> loadMediaDetail(
    String mediaId,
  ) async {
    final detail = mediaDetails[mediaId];
    if (detail == null) {
      return const Err<MediaDetailSnapshot, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '未找到媒体详情'),
      );
    }
    return Ok<MediaDetailSnapshot, EchoError>(detail);
  }

  @override
  Future<Result<SeriesDetailSnapshot, EchoError>> loadSeriesDetail(
    String containerId,
  ) async {
    final detail = seriesDetails[containerId];
    if (detail == null) {
      return const Err<SeriesDetailSnapshot, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '未找到剧集详情'),
      );
    }
    return Ok<SeriesDetailSnapshot, EchoError>(detail);
  }
}

final class FakeDemoSeederPort implements DemoSeederPort {
  FakeDemoSeederPort({
    required this.libraryPort,
    this.demoEntry,
    this.searchTokens = const <String>[],
  });

  final FakeLibraryDataPort libraryPort;
  final LibraryEntry? demoEntry;
  final List<String> searchTokens;
  bool seeded = false;

  @override
  Future<Result<bool, EchoError>> seedIfNeeded() async {
    if (seeded) return const Ok<bool, EchoError>(false);
    seeded = true;
    final entry = demoEntry;
    if (entry != null && !libraryPort.entries.any((e) => e.id == entry.id)) {
      libraryPort.entries.add(entry);
      if (searchTokens.isNotEmpty) {
        libraryPort.searchTokensByEntryId[entry.id] = searchTokens;
      }
    }
    return const Ok<bool, EchoError>(true);
  }
}

final class FakeSmartDeletePort implements SmartDeleteDataPort {
  FakeSmartDeletePort({
    this.impacts = const <String, SmartDeleteImpact>{},
    this.eventBus,
    this.casStore,
    this.blobHashesByTarget = const <String, List<String>>{},
  });

  final Map<String, SmartDeleteImpact> impacts;
  final DomainEventBus? eventBus;
  final FakeCasAssetStore? casStore;
  final Map<String, List<String>> blobHashesByTarget;
  final List<({String id, bool isSeries, SmartDeleteMode mode})> deletedCalls =
      <({String id, bool isSeries, SmartDeleteMode mode})>[];

  @override
  Future<Result<SmartDeleteImpact, EchoError>> inspectMediaReferences(
    String mediaId,
  ) async {
    final impact = impacts[mediaId];
    if (impact == null) {
      return const Err<SmartDeleteImpact, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '媒体不存在或已移除'),
      );
    }
    return Ok<SmartDeleteImpact, EchoError>(impact);
  }

  @override
  Future<Result<SmartDeleteImpact, EchoError>> inspectSeriesReferences(
    String containerId,
  ) async {
    final impact = impacts[containerId];
    if (impact == null) {
      return const Err<SmartDeleteImpact, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '剧集不存在或已被删除'),
      );
    }
    return Ok<SmartDeleteImpact, EchoError>(impact);
  }

  @override
  Future<Result<SmartDeleteReport, EchoError>> deleteMedia({
    required String mediaId,
    required SmartDeleteMode mode,
  }) async {
    final impact = impacts[mediaId];
    if (impact == null) {
      return const Err<SmartDeleteReport, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '媒体不存在或已移除'),
      );
    }
    deletedCalls.add((id: mediaId, isSeries: false, mode: mode));
    var released = 0;
    if (mode == SmartDeleteMode.deleteWithRecords) {
      for (final hash in blobHashesByTarget[mediaId] ?? const <String>[]) {
        final res = await casStore?.releaseRef(hash);
        if (res?.valueOrNull == 0) released++;
      }
    }
    eventBus?.emit(
      MediaDetachedEvent(
        mediaId: mediaId,
        keptLearningRecords: mode == SmartDeleteMode.keepLearningRecords,
      ),
    );
    return Ok<SmartDeleteReport, EchoError>(
      SmartDeleteReport(
        removedMediaCount: 1,
        detachedClipCount:
            mode == SmartDeleteMode.keepLearningRecords ? impact.clipCount : 0,
        deletedClipCount:
            mode == SmartDeleteMode.deleteWithRecords ? impact.clipCount : 0,
        deletedFlashcardCount: mode == SmartDeleteMode.deleteWithRecords
            ? impact.flashcardCount
            : 0,
        releasedBlobCount: released,
      ),
    );
  }

  @override
  Future<Result<SmartDeleteReport, EchoError>> deleteSeries({
    required String containerId,
    required SmartDeleteMode mode,
  }) async {
    final impact = impacts[containerId];
    if (impact == null) {
      return const Err<SmartDeleteReport, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '剧集不存在或已被删除'),
      );
    }
    deletedCalls.add((id: containerId, isSeries: true, mode: mode));
    var released = 0;
    if (mode == SmartDeleteMode.deleteWithRecords) {
      for (final hash in blobHashesByTarget[containerId] ?? const <String>[]) {
        final res = await casStore?.releaseRef(hash);
        if (res?.valueOrNull == 0) released++;
      }
    }
    return Ok<SmartDeleteReport, EchoError>(
      SmartDeleteReport(
        removedMediaCount: impact.episodeCount,
        detachedClipCount:
            mode == SmartDeleteMode.keepLearningRecords ? impact.clipCount : 0,
        deletedClipCount:
            mode == SmartDeleteMode.deleteWithRecords ? impact.clipCount : 0,
        deletedFlashcardCount: mode == SmartDeleteMode.deleteWithRecords
            ? impact.flashcardCount
            : 0,
        releasedBlobCount: released,
      ),
    );
  }
}

final class FakeSubtitleSnapshotPort implements SubtitleSnapshotPort {
  FakeSubtitleSnapshotPort(this._builder);

  final EffectiveSubtitleSnapshot Function(
    StudyLibraryId libraryId,
    String mediaId,
    String cefrLevel,
  ) _builder;

  StudyLibraryId? lastLibraryId;
  String? lastMediaId;
  String? lastCefrLevel;
  int loadCount = 0;

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    loadCount++;
    lastLibraryId = libraryId;
    lastMediaId = mediaId;
    lastCefrLevel = cefrLevel;
    return Ok<EffectiveSubtitleSnapshot, EchoError>(
      _builder(libraryId, mediaId, cefrLevel),
    );
  }

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) async =>
      const Ok<void, EchoError>(null);
}
