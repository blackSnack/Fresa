import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:path/path.dart' as p;

/// Filesystem path layout and safe async deletion utilities for split SQLite
/// databases and isolated per-library CAS asset pools (ADR-0005, ADR-0008).
///
/// Performs asynchronous file deletions only (zero synchronous disk deletes).
final class StoragePaths {
  StoragePaths(this.rootDir);

  final Directory rootDir;

  File get globalDbFile => File(p.join(rootDir.path, 'global.sqlite'));

  File studyDbFile(StudyLibraryId libraryId) =>
      File(p.join(rootDir.path, 'study_${libraryId.value}.sqlite'));

  Directory get persistentAssetsRootDir =>
      Directory(p.join(rootDir.path, 'PersistentAssets'));

  Directory libraryAssetsDir(StudyLibraryId libraryId) =>
      Directory(p.join(persistentAssetsRootDir.path, libraryId.value));

  Directory get sharedDownloadsDir =>
      Directory(p.join(rootDir.path, 'SharedDownloads'));

  /// Independent rebuildable root directory for on-demand per-language semantic
  /// resource packs, physically separated from `study_<lang>.sqlite` and CAS
  /// asset pools (ADR-0009 §5).
  Directory get semanticResourcePacksDir =>
      Directory(p.join(rootDir.path, 'SemanticResourcePacks'));

  /// Relative CAS path scoped strictly to [libraryId] (ADR-0005).
  static String buildLibraryAssetRelPath({
    required StudyLibraryId libraryId,
    required String sha256,
    required String extension,
  }) {
    final normalizedSha = sha256.trim().toLowerCase();
    final cleanExt = extension.startsWith('.')
        ? extension.substring(1).toLowerCase()
        : extension.toLowerCase();
    final prefix = normalizedSha.substring(0, 2);
    return 'PersistentAssets/${libraryId.value}/$prefix/$normalizedSha.$cleanExt';
  }

  /// Resolves a relative path inside [rootDir] into an absolute [File].
  File resolveRelativeFile(String relPath) {
    final segments = relPath.split(RegExp(r'[/\\]+')).where((s) => s.isNotEmpty);
    return File(p.joinAll(<String>[rootDir.path, ...segments]));
  }

  /// Returns true only when [candidate] normalizes strictly inside [parentDir].
  ///
  /// Uses `package:path`'s platform-aware context so Windows drive/case rules
  /// and POSIX case-sensitive paths are both respected without lowercasing.
  static bool isStrictlyInside(Directory parentDir, File candidate) {
    final normalizedParent = p.normalize(p.absolute(parentDir.path));
    final normalizedCandidate = p.normalize(p.absolute(candidate.path));
    return p.isWithin(normalizedParent, normalizedCandidate);
  }

  /// Normalizes a path for map/set comparison using platform-aware semantics.
  static String normalizePathForSet(File file) =>
      p.canonicalize(p.absolute(file.path));

  /// Asynchronously deletes [file] if it exists, ignoring [PathNotFoundException].
  ///
  /// Returns true if a file was deleted, false if it was already absent.
  static Future<bool> deleteFileAsync(File file) async {
    try {
      if (!await file.exists()) return false;
      await file.delete();
      return true;
    } on PathNotFoundException {
      return false;
    }
  }

  /// Asynchronously deletes zero-ref CAS files scoped strictly to [libraryId].
  ///
  /// Files outside `PersistentAssets/<libraryId>/` are skipped with an error
  /// message rather than deleted.
  Future<({int deletedCount, List<String> errors})> deleteLibraryAssetsAsync(
    StudyLibraryId libraryId,
    Iterable<String> relPaths,
  ) async {
    final allowedRoot = libraryAssetsDir(libraryId);
    var deletedCount = 0;
    final errors = <String>[];
    for (final relPath in relPaths) {
      if (relPath.trim().isEmpty) continue;
      final candidate = resolveRelativeFile(relPath);
      if (!isStrictlyInside(allowedRoot, candidate)) {
        errors.add(
          'Refused to delete path outside ${allowedRoot.path}: $relPath',
        );
        continue;
      }
      try {
        if (await deleteFileAsync(candidate)) {
          deletedCount++;
        }
      } catch (e) {
        errors.add('Failed to delete $relPath: $e');
      }
    }
    return (deletedCount: deletedCount, errors: errors);
  }

  /// Asynchronously deletes a zero-ref shared download strictly inside
  /// `SharedDownloads/`.
  Future<bool> deleteSharedDownloadAsync(String relPath) async {
    if (relPath.trim().isEmpty) return false;
    final candidate = resolveRelativeFile(relPath);
    if (!isStrictlyInside(sharedDownloadsDir, candidate)) {
      throw StateError(
        'Refused to delete shared download outside ${sharedDownloadsDir.path}: $relPath',
      );
    }
    return deleteFileAsync(candidate);
  }
}
