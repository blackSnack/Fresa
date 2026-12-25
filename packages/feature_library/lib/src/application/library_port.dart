import 'package:core_foundation/core_foundation.dart';

import '../library_models.dart';

/// Pure-Dart custom collection group model decoupled from Drift rows.
final class LibraryCustomGroup {
  const LibraryCustomGroup({
    required this.id,
    required this.title,
    this.sortOrder = 0,
  });

  final String id;
  final String title;
  final int sortOrder;
}

/// Counts of learning records attached to a target media item or series.
final class SmartDeleteImpact {
  const SmartDeleteImpact({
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

/// Summary returned after Smart Delete completes.
final class SmartDeleteReport {
  const SmartDeleteReport({
    required this.removedMediaCount,
    required this.detachedClipCount,
    required this.deletedClipCount,
    required this.deletedFlashcardCount,
    required this.releasedBlobCount,
  });

  final int removedMediaCount;
  final int detachedClipCount;
  final int deletedClipCount;
  final int deletedFlashcardCount;
  final int releasedBlobCount;
}

/// Pure-Dart library query & mutation port isolating `feature_library` views
/// and widget tests from Drift and concrete database implementations.
abstract interface class LibraryDataPort {
  Future<Result<List<LibraryEntry>, EchoError>> loadLibraryEntries({
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  });

  Future<Result<void, EchoError>> renameLibraryEntry({
    required String entryId,
    required bool isContainer,
    required String title,
  });

  Future<Result<List<LibraryCustomGroup>, EchoError>> loadCustomGroups();

  Future<Result<LibraryCustomGroup, EchoError>> createCustomGroup(String title);

  Future<Result<void, EchoError>> deleteCustomGroup(String groupId);

  Future<Result<void, EchoError>> assignToCustomGroup({
    required String groupId,
    required CustomGroupMemberKind memberKind,
    required String memberId,
  });

  Future<Result<MediaDetailSnapshot, EchoError>> loadMediaDetail(
    String mediaId,
  );

  Future<Result<SeriesDetailSnapshot, EchoError>> loadSeriesDetail(
    String containerId,
  );
}

/// Pure-Dart Smart Delete port backing non-destructive removal UI.
abstract interface class SmartDeleteDataPort {
  Future<Result<SmartDeleteImpact, EchoError>> inspectMediaReferences(
    String mediaId,
  );

  Future<Result<SmartDeleteImpact, EchoError>> inspectSeriesReferences(
    String containerId,
  );

  Future<Result<SmartDeleteReport, EchoError>> deleteMedia({
    required String mediaId,
    required SmartDeleteMode mode,
  });

  Future<Result<SmartDeleteReport, EchoError>> deleteSeries({
    required String containerId,
    required SmartDeleteMode mode,
  });
}
