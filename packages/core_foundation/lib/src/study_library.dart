import 'package:meta/meta.dart';

import 'result.dart';
import 'subtitle_vocabulary.dart';

/// Canonical identifier for a physical Study Library (ADR-0005, ADR-0007).
///
/// Storage ports accept [StudyLibraryId] explicitly instead of reading a global
/// current library. Undetermined tags (`und`), empty strings, and path-like
/// values are rejected.
@immutable
final class StudyLibraryId {
  const StudyLibraryId._(this.value);

  factory StudyLibraryId(String raw) {
    final parsed = parse(raw);
    return parsed.fold(
      onOk: (id) => id,
      onErr: (error) => throw ArgumentError.value(raw, 'raw', error.message),
    );
  }

  static const StudyLibraryId en = StudyLibraryId._('en');
  static const StudyLibraryId es = StudyLibraryId._('es');
  static const StudyLibraryId ja = StudyLibraryId._('ja');
  static const StudyLibraryId zh = StudyLibraryId._('zh');
  static const StudyLibraryId ko = StudyLibraryId._('ko');

  final String value;

  /// Parses and normalizes [raw] into a lowercase, filesystem-safe
  /// [StudyLibraryId] backed by [LanguageTag] validation.
  static Result<StudyLibraryId, EchoError> parse(String raw) {
    final parsedTag = LanguageTag.parse(raw);
    return parsedTag.fold(
      onOk: (tag) {
        if (tag.isUndetermined) {
          return const Err<StudyLibraryId, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message:
                  'Undetermined language ("und") cannot own a StudyLibraryId',
            ),
          );
        }
        return Ok<StudyLibraryId, EchoError>(
          StudyLibraryId._(tag.canonical.toLowerCase()),
        );
      },
      onErr: (_) => Err<StudyLibraryId, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Invalid StudyLibraryId: "$raw"',
        ),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StudyLibraryId &&
          runtimeType == other.runtimeType &&
          value == other.value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'StudyLibraryId($value)';
}

/// Entity kinds that can own a reference inside a library's asset ledger
/// (`asset_blob_refs`, ADR-0008).
enum AssetOwnerKind {
  container('container'),
  media('media'),
  clip('clip'),
  flashcard('flashcard'),
  dictation('dictation'),
  subtitleBinding('subtitle_binding'),
  subtitleCandidate('subtitle_candidate');

  const AssetOwnerKind(this.dbValue);

  final String dbValue;

  static AssetOwnerKind? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final kind in values) {
      if (kind.dbValue == normalized) return kind;
    }
    return null;
  }
}

/// Explicit per-library CAS asset reference shared by library and storage ports.
@immutable
final class AssetBlobRef {
  const AssetBlobRef._({
    required this.libraryId,
    required this.blobSha256,
    required this.ownerKind,
    required this.ownerId,
  });

  static final RegExp _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

  final StudyLibraryId libraryId;
  final String blobSha256;
  final AssetOwnerKind ownerKind;
  final String ownerId;

  /// Validates and constructs an [AssetBlobRef] with lowercase SHA-256 hex.
  static Result<AssetBlobRef, EchoError> create({
    required StudyLibraryId libraryId,
    required String blobSha256,
    required AssetOwnerKind ownerKind,
    required String ownerId,
  }) {
    final normalizedSha = blobSha256.trim().toLowerCase();
    if (!_sha256Pattern.hasMatch(normalizedSha)) {
      return Err<AssetBlobRef, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'blobSha256 must be a 64-character hex SHA-256 digest: "$blobSha256"',
        ),
      );
    }
    final normalizedOwnerId = ownerId.trim();
    if (normalizedOwnerId.isEmpty) {
      return const Err<AssetBlobRef, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'ownerId must not be empty',
        ),
      );
    }
    return Ok<AssetBlobRef, EchoError>(
      AssetBlobRef._(
        libraryId: libraryId,
        blobSha256: normalizedSha,
        ownerKind: ownerKind,
        ownerId: normalizedOwnerId,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AssetBlobRef &&
          runtimeType == other.runtimeType &&
          libraryId == other.libraryId &&
          blobSha256 == other.blobSha256 &&
          ownerKind == other.ownerKind &&
          ownerId == other.ownerId;

  @override
  int get hashCode => Object.hash(libraryId, blobSha256, ownerKind, ownerId);

  @override
  String toString() =>
      'AssetBlobRef(library: ${libraryId.value}, sha256: $blobSha256, owner: ${ownerKind.dbValue}:$ownerId)';
}

/// User selection when removing a media item or series from a Study Library.
///
/// Neither mode ever deletes the user's original local files on disk.
enum SmartDeleteMode {
  /// Default safe option: detach source while keeping clips, flashcards,
  /// dictation records, and stripped CAS audio playable offline.
  keepLearningRecords,

  /// Purge learning records and release their library asset references.
  deleteWithRecords,
}
