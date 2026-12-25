import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

/// Filter selecting read-only study evidence scoped to one explicit library.
@immutable
final class LearningEvidenceQuery {
  const LearningEvidenceQuery({
    required this.libraryId,
    this.sinceMs,
    this.untilMs,
    this.limit = 200,
  });

  /// Explicit study library scope; never inferred from global active state.
  final StudyLibraryId libraryId;
  final int? sinceMs;
  final int? untilMs;
  final int limit;
}

/// Immutable, read-only learning evidence snapshot item exposed to future AI
/// tutor / progress analysis consumers.
@immutable
final class LearningEvidenceEntry {
  const LearningEvidenceEntry({
    required this.evidenceId,
    required this.libraryId,
    required this.kind,
    required this.occurredAtMs,
    required this.summaryAttributes,
  });

  final String evidenceId;
  final StudyLibraryId libraryId;

  /// Domain event category (e.g. `'flashcard_review'`, `'dictation_attempt'`,
  /// `'familiarity_update'`).
  final String kind;
  final int occurredAtMs;

  /// Non-mutable summary values without raw database rows or table names.
  final Map<String, Object?> summaryAttributes;
}

/// Frozen read-only snapshot bundle handed to future Stage 3 AI learning help
/// and progress analysis.
@immutable
final class LearningEvidenceSnapshot {
  const LearningEvidenceSnapshot({
    required this.libraryId,
    required this.generatedAtMs,
    required this.entries,
  });

  final StudyLibraryId libraryId;
  final int generatedAtMs;
  final List<LearningEvidenceEntry> entries;
}

/// Frozen Stage 3 read-only evidence seam for AI learning help and progress
/// analysis (#123 §4, ADR-0007).
///
/// Architectural invariants:
/// - Strictly **read-only**: MUST NOT expose any method that mutates grades,
///   review logs, flashcards, or study schedules.
/// - Strictly **separate** from subtitle translation providers.
/// - Every query explicitly carries [StudyLibraryId].
/// - No concrete Stage 3 AI tutor implementation is provided in Stage 2.95.
abstract interface class LearningEvidenceReadPort {
  Future<Result<LearningEvidenceSnapshot, EchoError>> readEvidenceSnapshot(
    LearningEvidenceQuery query, {
    required CancelToken cancelToken,
  });
}
