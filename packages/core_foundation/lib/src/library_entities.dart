import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'media_source_handle.dart';
import 'result.dart';
import 'study_library.dart';
import 'subtitle_vocabulary.dart';

bool _bytesEqual(Uint8List? a, Uint8List? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

int _bytesHash(Uint8List? bytes) {
  if (bytes == null) return 0;
  return Object.hashAll(bytes);
}

Uint8List? _freezeBytes(Uint8List? bytes) =>
    bytes == null ? null : Uint8List.fromList(bytes);

/// Supported protocols for global `remote_connections` (ADR-0005).
enum RemoteProtocol {
  smb('smb'),
  webdav('webdav'),
  rss('rss');

  const RemoteProtocol(this.dbValue);
  final String dbValue;

  static RemoteProtocol? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Logical container kind inside `study_<lang>.sqlite` (`media_containers`).
enum MediaContainerKind {
  series('series'),
  podcast('podcast');

  const MediaContainerKind(this.dbValue);
  final String dbValue;

  static MediaContainerKind? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Polymorphic target type inside `custom_group_members`.
///
/// Named [GroupMemberKind] to avoid collision with legacy UI-layer models
/// during staged Stage 2.95 migration.
enum GroupMemberKind {
  mediaItem('media_item'),
  container('container');

  const GroupMemberKind(this.dbValue);
  final String dbValue;

  static GroupMemberKind? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Decoupled review target kind replacing fake `dictation-anchor-<lang>` rows.
enum ReviewTargetKind {
  flashcard('flashcard'),
  dictation('dictation');

  const ReviewTargetKind(this.dbValue);
  final String dbValue;

  static ReviewTargetKind? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final value in values) {
      if (value.dbValue == normalized) return value;
    }
    return null;
  }
}

/// Read-time availability status of a media item's underlying source.
enum MediaSourceAvailability {
  available,
  missing,
  offline,
  sourceUnavailable,
}

/// Global remote connection record (`global.sqlite`: `remote_connections`).
@immutable
final class RemoteConnectionRecord {
  RemoteConnectionRecord({
    required this.id,
    required this.protocol,
    required this.name,
    required this.endpointUrl,
    Uint8List? authEncrypted,
    this.lastBrowseDir,
    required this.updatedAt,
  }) : authEncrypted = _freezeBytes(authEncrypted);

  final String id;
  final RemoteProtocol protocol;
  final String name;
  final String endpointUrl;
  final Uint8List? authEncrypted;
  final String? lastBrowseDir;
  final int updatedAt;

  RemoteConnectionRecord copyWith({
    String? id,
    RemoteProtocol? protocol,
    String? name,
    String? endpointUrl,
    Uint8List? authEncrypted,
    bool clearAuthEncrypted = false,
    String? lastBrowseDir,
    bool clearLastBrowseDir = false,
    int? updatedAt,
  }) {
    return RemoteConnectionRecord(
      id: id ?? this.id,
      protocol: protocol ?? this.protocol,
      name: name ?? this.name,
      endpointUrl: endpointUrl ?? this.endpointUrl,
      authEncrypted:
          clearAuthEncrypted ? null : (authEncrypted ?? this.authEncrypted),
      lastBrowseDir:
          clearLastBrowseDir ? null : (lastBrowseDir ?? this.lastBrowseDir),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RemoteConnectionRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          protocol == other.protocol &&
          name == other.name &&
          endpointUrl == other.endpointUrl &&
          _bytesEqual(authEncrypted, other.authEncrypted) &&
          lastBrowseDir == other.lastBrowseDir &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        protocol,
        name,
        endpointUrl,
        _bytesHash(authEncrypted),
        lastBrowseDir,
        updatedAt,
      );
}

/// Five-language display mirror record (`global.sqlite`: `language_level_mirrors`).
///
/// Authoritative profiles stay inside each `study_<lang>.sqlite`.
@immutable
final class LanguageLevelMirrorRecord {
  const LanguageLevelMirrorRecord({
    required this.languageCode,
    required this.levelLabel,
    required this.updatedAt,
  });

  final String languageCode;
  final String levelLabel;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LanguageLevelMirrorRecord &&
          runtimeType == other.runtimeType &&
          languageCode == other.languageCode &&
          levelLabel == other.levelLabel &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(languageCode, levelLabel, updatedAt);
}

/// Global shared complete remote download (`global.sqlite`: `shared_downloads`).
@immutable
final class SharedDownloadRecord {
  const SharedDownloadRecord({
    required this.id,
    required this.downloadKey,
    required this.localRelPath,
    required this.byteSize,
    required this.mimeType,
    this.sourceConnId,
    required this.sourceUri,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String downloadKey;
  final String localRelPath;
  final int byteSize;
  final String mimeType;
  final String? sourceConnId;
  final String sourceUri;
  final int createdAt;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharedDownloadRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          downloadKey == other.downloadKey &&
          localRelPath == other.localRelPath &&
          byteSize == other.byteSize &&
          mimeType == other.mimeType &&
          sourceConnId == other.sourceConnId &&
          sourceUri == other.sourceUri &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        downloadKey,
        localRelPath,
        byteSize,
        mimeType,
        sourceConnId,
        sourceUri,
        createdAt,
        updatedAt,
      );
}

/// Explicit per-library reference to a global shared download (`shared_download_refs`).
@immutable
final class SharedDownloadRefRecord {
  const SharedDownloadRefRecord({
    required this.downloadId,
    required this.libraryId,
    required this.ownerId,
    required this.createdAt,
  });

  final String downloadId;
  final StudyLibraryId libraryId;
  final String ownerId;
  final int createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharedDownloadRefRecord &&
          runtimeType == other.runtimeType &&
          downloadId == other.downloadId &&
          libraryId == other.libraryId &&
          ownerId == other.ownerId &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(downloadId, libraryId, ownerId, createdAt);
}

/// Virtual series or podcast container (`study_<lang>.sqlite`: `media_containers`).
@immutable
final class MediaContainerRecord {
  const MediaContainerRecord({
    required this.id,
    required this.kind,
    required this.title,
    this.coverBlobHash,
    this.rssConnId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final MediaContainerKind kind;
  final String title;
  final String? coverBlobHash;
  final String? rssConnId;
  final int createdAt;
  final int updatedAt;

  MediaContainerRecord copyWith({
    String? id,
    MediaContainerKind? kind,
    String? title,
    String? coverBlobHash,
    bool clearCoverBlobHash = false,
    String? rssConnId,
    bool clearRssConnId = false,
    int? createdAt,
    int? updatedAt,
  }) {
    return MediaContainerRecord(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      coverBlobHash:
          clearCoverBlobHash ? null : (coverBlobHash ?? this.coverBlobHash),
      rssConnId: clearRssConnId ? null : (rssConnId ?? this.rssConnId),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaContainerRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          kind == other.kind &&
          title == other.title &&
          coverBlobHash == other.coverBlobHash &&
          rssConnId == other.rssConnId &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        kind,
        title,
        coverBlobHash,
        rssConnId,
        createdAt,
        updatedAt,
      );
}

/// Imported video or audio entry (`study_<lang>.sqlite`: `media_items`).
///
/// Hard-deleted on Smart Delete (no `is_deleted` flag). Every import assigns a
/// fresh UUIDv4 [id] (ADR-0008, D24).
@immutable
final class MediaItemRecord {
  const MediaItemRecord({
    required this.id,
    required this.mediaType,
    required this.title,
    this.containerId,
    this.episodeOrder = 0,
    required this.sourceScheme,
    required this.sourceUri,
    this.sourceConnId,
    this.bookmarkRef,
    this.hostDeviceId,
    this.contentFingerprint,
    this.durationMs = 0,
    this.lastPositionMs = 0,
    this.coverBlobHash,
    this.selectedAudioTrackId,
    this.skipIntroMs = 0,
    this.skipOutroMs = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String mediaType; // 'video' | 'audio'
  final String title;
  final String? containerId;
  final int episodeOrder;
  final MediaSourceScheme sourceScheme;
  final String sourceUri;
  final String? sourceConnId;
  final String? bookmarkRef;
  final String? hostDeviceId;
  final String? contentFingerprint;
  final int durationMs;
  final int lastPositionMs;
  final String? coverBlobHash;
  final String? selectedAudioTrackId;
  final int skipIntroMs;
  final int skipOutroMs;
  final int createdAt;
  final int updatedAt;

  MediaItemRecord copyWith({
    String? id,
    String? mediaType,
    String? title,
    String? containerId,
    bool clearContainerId = false,
    int? episodeOrder,
    MediaSourceScheme? sourceScheme,
    String? sourceUri,
    String? sourceConnId,
    bool clearSourceConnId = false,
    String? bookmarkRef,
    bool clearBookmarkRef = false,
    String? hostDeviceId,
    bool clearHostDeviceId = false,
    String? contentFingerprint,
    bool clearContentFingerprint = false,
    int? durationMs,
    int? lastPositionMs,
    String? coverBlobHash,
    bool clearCoverBlobHash = false,
    String? selectedAudioTrackId,
    bool clearSelectedAudioTrackId = false,
    int? skipIntroMs,
    int? skipOutroMs,
    int? createdAt,
    int? updatedAt,
  }) {
    return MediaItemRecord(
      id: id ?? this.id,
      mediaType: mediaType ?? this.mediaType,
      title: title ?? this.title,
      containerId: clearContainerId ? null : (containerId ?? this.containerId),
      episodeOrder: episodeOrder ?? this.episodeOrder,
      sourceScheme: sourceScheme ?? this.sourceScheme,
      sourceUri: sourceUri ?? this.sourceUri,
      sourceConnId:
          clearSourceConnId ? null : (sourceConnId ?? this.sourceConnId),
      bookmarkRef: clearBookmarkRef ? null : (bookmarkRef ?? this.bookmarkRef),
      hostDeviceId:
          clearHostDeviceId ? null : (hostDeviceId ?? this.hostDeviceId),
      contentFingerprint: clearContentFingerprint
          ? null
          : (contentFingerprint ?? this.contentFingerprint),
      durationMs: durationMs ?? this.durationMs,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      coverBlobHash:
          clearCoverBlobHash ? null : (coverBlobHash ?? this.coverBlobHash),
      selectedAudioTrackId: clearSelectedAudioTrackId
          ? null
          : (selectedAudioTrackId ?? this.selectedAudioTrackId),
      skipIntroMs: skipIntroMs ?? this.skipIntroMs,
      skipOutroMs: skipOutroMs ?? this.skipOutroMs,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaItemRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          mediaType == other.mediaType &&
          title == other.title &&
          containerId == other.containerId &&
          episodeOrder == other.episodeOrder &&
          sourceScheme == other.sourceScheme &&
          sourceUri == other.sourceUri &&
          sourceConnId == other.sourceConnId &&
          bookmarkRef == other.bookmarkRef &&
          hostDeviceId == other.hostDeviceId &&
          contentFingerprint == other.contentFingerprint &&
          durationMs == other.durationMs &&
          lastPositionMs == other.lastPositionMs &&
          coverBlobHash == other.coverBlobHash &&
          selectedAudioTrackId == other.selectedAudioTrackId &&
          skipIntroMs == other.skipIntroMs &&
          skipOutroMs == other.skipOutroMs &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hashAll(<Object?>[
        id,
        mediaType,
        title,
        containerId,
        episodeOrder,
        sourceScheme,
        sourceUri,
        sourceConnId,
        bookmarkRef,
        hostDeviceId,
        contentFingerprint,
        durationMs,
        lastPositionMs,
        coverBlobHash,
        selectedAudioTrackId,
        skipIntroMs,
        skipOutroMs,
        createdAt,
        updatedAt,
      ]);
}

/// Per-media per-audio-track delay and gain record (`media_audio_track_settings`).
@immutable
final class MediaAudioTrackSettingRecord {
  const MediaAudioTrackSettingRecord({
    required this.mediaId,
    required this.trackId,
    this.delayMs = 0,
    this.gainDb = 0,
    this.languageCode,
    this.title,
    this.isDefault = false,
    required this.updatedAt,
  });

  final String mediaId;
  final String trackId;
  final int delayMs;
  final int gainDb;
  final String? languageCode;
  final String? title;
  final bool isDefault;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaAudioTrackSettingRecord &&
          runtimeType == other.runtimeType &&
          mediaId == other.mediaId &&
          trackId == other.trackId &&
          delayMs == other.delayMs &&
          gainDb == other.gainDb &&
          languageCode == other.languageCode &&
          title == other.title &&
          isDefault == other.isDefault &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        mediaId,
        trackId,
        delayMs,
        gainDb,
        languageCode,
        title,
        isDefault,
        updatedAt,
      );
}

/// Custom collection bucket record (`custom_groups`).
@immutable
final class CustomGroupRecord {
  const CustomGroupRecord({
    required this.id,
    required this.title,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomGroupRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          sortOrder == other.sortOrder &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(id, title, sortOrder, createdAt, updatedAt);
}

/// Membership record linking media or container to a custom group (`custom_group_members`).
@immutable
final class CustomGroupMemberRecord {
  const CustomGroupMemberRecord({
    required this.id,
    required this.groupId,
    required this.memberKind,
    required this.memberId,
    this.sortOrder = 0,
    required this.createdAt,
  });

  final String id;
  final String groupId;
  final GroupMemberKind memberKind;
  final String memberId;
  final int sortOrder;
  final int createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomGroupMemberRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          groupId == other.groupId &&
          memberKind == other.memberKind &&
          memberId == other.memberId &&
          sortOrder == other.sortOrder &&
          createdAt == other.createdAt;

  @override
  int get hashCode =>
      Object.hash(id, groupId, memberKind, memberId, sortOrder, createdAt);
}

/// Dual-track subtitle binding record (`subtitle_bindings`).
@immutable
final class SubtitleBindingRecord {
  const SubtitleBindingRecord({
    required this.id,
    required this.mediaId,
    required this.slot,
    required this.originType,
    required this.languageCode,
    this.fileBlobHash,
    this.offsetMs = 0,
    this.timelineMapJson,
    required this.updatedAt,
  });

  final String id;
  final String mediaId;
  final SubtitleSlot slot;
  final String originType;
  final String languageCode;
  final String? fileBlobHash;
  final int offsetMs;
  final String? timelineMapJson;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubtitleBindingRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          mediaId == other.mediaId &&
          slot == other.slot &&
          originType == other.originType &&
          languageCode == other.languageCode &&
          fileBlobHash == other.fileBlobHash &&
          offsetMs == other.offsetMs &&
          timelineMapJson == other.timelineMapJson &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        mediaId,
        slot,
        originType,
        languageCode,
        fileBlobHash,
        offsetMs,
        timelineMapJson,
        updatedAt,
      );
}

/// Dedicated per-library subtitle payload moved out of `app_settings` (`subtitle_payloads`).
@immutable
final class SubtitlePayloadRecord {
  const SubtitlePayloadRecord({
    required this.sha256,
    this.format = 'json',
    required this.payloadJson,
    required this.byteSize,
    required this.createdAt,
    required this.updatedAt,
  });

  final String sha256;
  final String format;
  final String payloadJson;
  final int byteSize;
  final int createdAt;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubtitlePayloadRecord &&
          runtimeType == other.runtimeType &&
          sha256 == other.sha256 &&
          format == other.format &&
          payloadJson == other.payloadJson &&
          byteSize == other.byteSize &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode =>
      Object.hash(sha256, format, payloadJson, byteSize, createdAt, updatedAt);
}

/// Non-destructive subtitle cue edit patch (`subtitle_patches`).
@immutable
final class SubtitlePatchRecord {
  const SubtitlePatchRecord({
    required this.id,
    required this.bindingId,
    required this.cueIndex,
    this.startMs,
    this.endMs,
    this.editedText,
    this.editedTrans,
    required this.updatedAt,
  });

  final String id;
  final String bindingId;
  final int cueIndex;
  final int? startMs;
  final int? endMs;
  final String? editedText;
  final String? editedTrans;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubtitlePatchRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          bindingId == other.bindingId &&
          cueIndex == other.cueIndex &&
          startMs == other.startMs &&
          endMs == other.endMs &&
          editedText == other.editedText &&
          editedTrans == other.editedTrans &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        bindingId,
        cueIndex,
        startMs,
        endMs,
        editedText,
        editedTrans,
        updatedAt,
      );
}

/// Per-library CAS asset metadata without integer `ref_count` (`asset_blobs`).
@immutable
final class AssetBlobRecord {
  const AssetBlobRecord({
    required this.sha256,
    required this.mimeType,
    required this.byteSize,
    required this.localRelPath,
    this.syncedRemote = false,
    required this.createdAt,
  });

  final String sha256;
  final String mimeType;
  final int byteSize;
  final String localRelPath;
  final bool syncedRemote;
  final int createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AssetBlobRecord &&
          runtimeType == other.runtimeType &&
          sha256 == other.sha256 &&
          mimeType == other.mimeType &&
          byteSize == other.byteSize &&
          localRelPath == other.localRelPath &&
          syncedRemote == other.syncedRemote &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
        sha256,
        mimeType,
        byteSize,
        localRelPath,
        syncedRemote,
        createdAt,
      );
}

/// Magnetic audio/subtitle clip record (`clips`).
@immutable
final class ClipRecord {
  const ClipRecord({
    required this.id,
    this.mediaId,
    required this.languageCode,
    required this.title,
    required this.startMs,
    required this.endMs,
    required this.transcriptJson,
    required this.audioBlobHash,
    this.thumbBlobHash,
    this.isSourceDetached = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? mediaId;
  final String languageCode;
  final String title;
  final int startMs;
  final int endMs;
  final String transcriptJson;
  final String audioBlobHash;
  final String? thumbBlobHash;
  final bool isSourceDetached;
  final int createdAt;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClipRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          mediaId == other.mediaId &&
          languageCode == other.languageCode &&
          title == other.title &&
          startMs == other.startMs &&
          endMs == other.endMs &&
          transcriptJson == other.transcriptJson &&
          audioBlobHash == other.audioBlobHash &&
          thumbBlobHash == other.thumbBlobHash &&
          isSourceDetached == other.isSourceDetached &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        mediaId,
        languageCode,
        title,
        startMs,
        endMs,
        transcriptJson,
        audioBlobHash,
        thumbBlobHash,
        isSourceDetached,
        createdAt,
        updatedAt,
      );
}

/// FSRS flashcard record (`flashcards`).
@immutable
final class FlashcardRecord {
  const FlashcardRecord({
    required this.id,
    required this.languageCode,
    required this.cardType,
    required this.frontText,
    this.backMeaning,
    this.contextSentence,
    this.contextTrans,
    this.mediaId,
    this.clipId,
    this.timestampMs,
    this.audioBlobHash,
    this.thumbBlobHash,
    this.cefrLevel,
    this.status = 'active',
    this.fsrsStability = 0.0,
    this.fsrsDifficulty = 0.0,
    required this.dueAt,
    this.reps = 0,
    this.lapses = 0,
    required this.updatedAt,
  });

  final String id;
  final String languageCode;
  final String cardType;
  final String frontText;
  final String? backMeaning;
  final String? contextSentence;
  final String? contextTrans;
  final String? mediaId;
  final String? clipId;
  final int? timestampMs;
  final String? audioBlobHash;
  final String? thumbBlobHash;
  final String? cefrLevel;
  final String status;
  final double fsrsStability;
  final double fsrsDifficulty;
  final int dueAt;
  final int reps;
  final int lapses;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlashcardRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          languageCode == other.languageCode &&
          cardType == other.cardType &&
          frontText == other.frontText &&
          backMeaning == other.backMeaning &&
          contextSentence == other.contextSentence &&
          contextTrans == other.contextTrans &&
          mediaId == other.mediaId &&
          clipId == other.clipId &&
          timestampMs == other.timestampMs &&
          audioBlobHash == other.audioBlobHash &&
          thumbBlobHash == other.thumbBlobHash &&
          cefrLevel == other.cefrLevel &&
          status == other.status &&
          fsrsStability == other.fsrsStability &&
          fsrsDifficulty == other.fsrsDifficulty &&
          dueAt == other.dueAt &&
          reps == other.reps &&
          lapses == other.lapses &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hashAll(<Object?>[
        id,
        languageCode,
        cardType,
        frontText,
        backMeaning,
        contextSentence,
        contextTrans,
        mediaId,
        clipId,
        timestampMs,
        audioBlobHash,
        thumbBlobHash,
        cefrLevel,
        status,
        fsrsStability,
        fsrsDifficulty,
        dueAt,
        reps,
        lapses,
        updatedAt,
      ]);
}

/// Dictation sentence record (`dictation_items`).
@immutable
final class DictationItemRecord {
  const DictationItemRecord({
    required this.id,
    required this.languageCode,
    required this.sourceKind,
    this.mediaId,
    this.clipId,
    this.cueIndex,
    required this.sentenceText,
    this.translationText,
    this.audioBlobHash,
    this.mistakeCount = 0,
    this.lastPracticedAt,
    required this.updatedAt,
  });

  final String id;
  final String languageCode;
  final String sourceKind;
  final String? mediaId;
  final String? clipId;
  final int? cueIndex;
  final String sentenceText;
  final String? translationText;
  final String? audioBlobHash;
  final int mistakeCount;
  final int? lastPracticedAt;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DictationItemRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          languageCode == other.languageCode &&
          sourceKind == other.sourceKind &&
          mediaId == other.mediaId &&
          clipId == other.clipId &&
          cueIndex == other.cueIndex &&
          sentenceText == other.sentenceText &&
          translationText == other.translationText &&
          audioBlobHash == other.audioBlobHash &&
          mistakeCount == other.mistakeCount &&
          lastPracticedAt == other.lastPracticedAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        languageCode,
        sourceKind,
        mediaId,
        clipId,
        cueIndex,
        sentenceText,
        translationText,
        audioBlobHash,
        mistakeCount,
        lastPracticedAt,
        updatedAt,
      );
}

/// Decoupled review log record (`review_logs`) supporting both flashcards and
/// dictation items without fake `dictation-anchor-<lang>` flashcard rows.
@immutable
final class ReviewLogRecord {
  const ReviewLogRecord._({
    required this.id,
    required this.targetKind,
    this.cardId,
    this.dictationItemId,
    required this.sourceModule,
    required this.rating,
    this.elapsedMs,
    required this.reviewedAt,
  });

  factory ReviewLogRecord({
    required String id,
    required ReviewTargetKind targetKind,
    String? cardId,
    String? dictationItemId,
    required String sourceModule,
    required int rating,
    int? elapsedMs,
    required int reviewedAt,
  }) {
    final created = create(
      id: id,
      targetKind: targetKind,
      cardId: cardId,
      dictationItemId: dictationItemId,
      sourceModule: sourceModule,
      rating: rating,
      elapsedMs: elapsedMs,
      reviewedAt: reviewedAt,
    );
    return created.fold(
      onOk: (record) => record,
      onErr: (error) => throw ArgumentError(error.message),
    );
  }

  final String id;
  final ReviewTargetKind targetKind;
  final String? cardId;
  final String? dictationItemId;
  final String sourceModule;
  final int rating;
  final int? elapsedMs;
  final int reviewedAt;

  static Result<ReviewLogRecord, EchoError> create({
    required String id,
    required ReviewTargetKind targetKind,
    String? cardId,
    String? dictationItemId,
    required String sourceModule,
    required int rating,
    int? elapsedMs,
    required int reviewedAt,
  }) {
    final validCard = cardId != null && cardId.trim().isNotEmpty;
    final validDictation =
        dictationItemId != null && dictationItemId.trim().isNotEmpty;
    if (targetKind == ReviewTargetKind.flashcard &&
        (!validCard || validDictation)) {
      return const Err<ReviewLogRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'Flashcard review log requires cardId and must omit dictationItemId',
        ),
      );
    }
    if (targetKind == ReviewTargetKind.dictation &&
        (!validDictation || validCard)) {
      return const Err<ReviewLogRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              'Dictation review log requires dictationItemId and must omit cardId',
        ),
      );
    }
    if (elapsedMs != null && elapsedMs < 0) {
      return const Err<ReviewLogRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'elapsedMs must be non-negative',
        ),
      );
    }
    return Ok<ReviewLogRecord, EchoError>(
      ReviewLogRecord._(
        id: id,
        targetKind: targetKind,
        cardId: validCard ? cardId : null,
        dictationItemId: validDictation ? dictationItemId : null,
        sourceModule: sourceModule,
        rating: rating,
        elapsedMs: elapsedMs,
        reviewedAt: reviewedAt,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReviewLogRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          targetKind == other.targetKind &&
          cardId == other.cardId &&
          dictationItemId == other.dictationItemId &&
          sourceModule == other.sourceModule &&
          rating == other.rating &&
          elapsedMs == other.elapsedMs &&
          reviewedAt == other.reviewedAt;

  @override
  int get hashCode => Object.hash(
        id,
        targetKind,
        cardId,
        dictationItemId,
        sourceModule,
        rating,
        elapsedMs,
        reviewedAt,
      );
}

/// Authoritative per-library language profile (`study_<lang>.sqlite`: `language_profiles`).
@immutable
final class LanguageProfileRecord {
  const LanguageProfileRecord({
    required this.languageCode,
    required this.levelLabel,
    this.packInstalled = false,
    this.packVersion,
    required this.updatedAt,
  });

  final String languageCode;
  final String levelLabel;
  final bool packInstalled;
  final String? packVersion;
  final int updatedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LanguageProfileRecord &&
          runtimeType == other.runtimeType &&
          languageCode == other.languageCode &&
          levelLabel == other.levelLabel &&
          packInstalled == other.packInstalled &&
          packVersion == other.packVersion &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode =>
      Object.hash(languageCode, levelLabel, packInstalled, packVersion, updatedAt);
}

/// Input row indexed into a library's `subtitle_fts` FTS5 table.
@immutable
final class SubtitleFtsDocument {
  const SubtitleFtsDocument({
    required this.mediaId,
    required this.cueIndex,
    required this.languageCode,
    required this.cueText,
    this.cueTrans = '',
  });

  final String mediaId;
  final int cueIndex;
  final String languageCode;
  final String cueText;
  final String cueTrans;
}

/// Search match returned from a library's `subtitle_fts` FTS5 table.
@immutable
final class SubtitleFtsHit {
  const SubtitleFtsHit({
    required this.mediaId,
    required this.cueIndex,
    required this.languageCode,
    required this.cueText,
    required this.cueTrans,
  });

  final String mediaId;
  final int cueIndex;
  final String languageCode;
  final String cueText;
  final String cueTrans;
}

/// Pre-write target assertion protecting against stale background writes (D24).
@immutable
final class MediaTaskExpectation {
  const MediaTaskExpectation({
    required this.libraryId,
    required this.mediaId,
    required this.sourceScheme,
    required this.sourceUri,
    this.expectedContentFingerprint,
    this.enforceContentFingerprint = false,
    this.expectedSourceConnId,
    this.enforceSourceConnId = false,
  });

  final StudyLibraryId libraryId;
  final String mediaId;
  final MediaSourceScheme sourceScheme;
  final String sourceUri;
  final String? expectedContentFingerprint;

  /// When true, verifies exact equality of `content_fingerprint` (including
  /// detecting `null -> non-null` and `non-null -> null` changes).
  final bool enforceContentFingerprint;
  final String? expectedSourceConnId;

  /// When true, verifies exact equality of `source_conn_id`.
  final bool enforceSourceConnId;
}

/// Counts of learning records attached to a media item or container before Smart Delete.
@immutable
final class LibrarySmartDeleteImpact {
  const LibrarySmartDeleteImpact({
    required this.clipCount,
    required this.flashcardCount,
    required this.dictationCount,
    this.episodeCount = 1,
  });

  final int clipCount;
  final int flashcardCount;
  final int dictationCount;
  final int episodeCount;

  bool get hasLearningRecords =>
      clipCount > 0 || flashcardCount > 0 || dictationCount > 0;
}

/// Outcome summary of a single-transaction Smart Delete operation.
@immutable
final class LibrarySmartDeleteReport {
  const LibrarySmartDeleteReport({
    required this.removedMediaCount,
    required this.detachedClipCount,
    required this.deletedClipCount,
    required this.deletedFlashcardCount,
    required this.deletedDictationCount,
    required this.releasedBlobRefCount,
    required this.deletedBlobCount,
    required this.deletedFileCount,
    this.pendingCleanupErrors = const <String>[],
  });

  final int removedMediaCount;
  final int detachedClipCount;
  final int deletedClipCount;
  final int deletedFlashcardCount;
  final int deletedDictationCount;
  final int releasedBlobRefCount;
  final int deletedBlobCount;
  final int deletedFileCount;
  final List<String> pendingCleanupErrors;
}

/// Outcome summary of an asynchronous per-library orphan CAS asset sweep.
@immutable
final class OrphanAssetSweepReport {
  const OrphanAssetSweepReport({
    required this.scannedFileCount,
    required this.deletedOrphanFileCount,
    required this.deletedZeroRefBlobCount,
    required this.deletedOrphanPayloadCount,
    required this.preservedActiveBlobCount,
    required this.skippedRecentFileCount,
    required this.deletedBytes,
  });

  final int scannedFileCount;
  final int deletedOrphanFileCount;
  final int deletedZeroRefBlobCount;
  final int deletedOrphanPayloadCount;
  final int preservedActiveBlobCount;
  final int skippedRecentFileCount;
  final int deletedBytes;
}
