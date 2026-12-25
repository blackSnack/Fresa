import 'package:meta/meta.dart';

import 'library_entities.dart';
import 'media_source_handle.dart';
import 'result.dart';
import 'study_library.dart';

/// Immutable source identity captured when a background task is submitted (D24).
///
/// Compared strictly before committing background results inside the target
/// library's SQLite write transaction so deleted, replaced, or relinked media
/// entries reject stale outputs cleanly.
@immutable
final class MediaSourceIdentity {
  const MediaSourceIdentity({
    required this.scheme,
    required this.uri,
    this.contentFingerprint,
    this.sourceConnId,
  });

  factory MediaSourceIdentity.fromMediaItem(MediaItemRecord item) {
    return MediaSourceIdentity(
      scheme: item.sourceScheme,
      uri: item.sourceUri,
      contentFingerprint: item.contentFingerprint,
      sourceConnId: item.sourceConnId,
    );
  }

  final MediaSourceScheme scheme;
  final String uri;
  final String? contentFingerprint;
  final String? sourceConnId;

  bool matches(MediaSourceIdentity other) => this == other;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaSourceIdentity &&
          runtimeType == other.runtimeType &&
          scheme == other.scheme &&
          uri == other.uri &&
          contentFingerprint == other.contentFingerprint &&
          sourceConnId == other.sourceConnId;

  @override
  int get hashCode => Object.hash(scheme, uri, contentFingerprint, sourceConnId);

  @override
  String toString() =>
      'MediaSourceIdentity(scheme: ${scheme.dbValue}, uri: $uri, '
      'fp: $contentFingerprint, conn: $sourceConnId)';
}

/// Explicit `(libraryId, mediaId, sourceIdentity)` binding fixed at background
/// task submission time (D22–D24).
///
/// Never tracks or rebinds to the foreground active study library.
@immutable
final class BackgroundTaskBinding {
  const BackgroundTaskBinding({
    required this.libraryId,
    required this.mediaId,
    required this.sourceIdentity,
  });

  factory BackgroundTaskBinding.fromMediaItem(
    StudyLibraryId libraryId,
    MediaItemRecord item,
  ) {
    return BackgroundTaskBinding(
      libraryId: libraryId,
      mediaId: item.id,
      sourceIdentity: MediaSourceIdentity.fromMediaItem(item),
    );
  }

  final StudyLibraryId libraryId;
  final String mediaId;
  final MediaSourceIdentity sourceIdentity;

  /// Converts this immutable binding into a strict D24 transaction expectation.
  MediaTaskExpectation toExpectation() {
    return MediaTaskExpectation(
      libraryId: libraryId,
      mediaId: mediaId,
      sourceScheme: sourceIdentity.scheme,
      sourceUri: sourceIdentity.uri,
      expectedContentFingerprint: sourceIdentity.contentFingerprint,
      enforceContentFingerprint: true,
      expectedSourceConnId: sourceIdentity.sourceConnId,
      enforceSourceConnId: true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BackgroundTaskBinding &&
          runtimeType == other.runtimeType &&
          libraryId == other.libraryId &&
          mediaId == other.mediaId &&
          sourceIdentity == other.sourceIdentity;

  @override
  int get hashCode => Object.hash(libraryId, mediaId, sourceIdentity);
}

/// Canonical lifecycle states for cross-library background tasks (D22–D24).
enum BackgroundTaskStatus {
  queued('queued', '待开始'),
  running('running', '进行中'),
  paused('paused', '已暂停'),
  completed('completed', '已完成'),
  failed('failed', '失败'),
  cancelled('cancelled', '已取消'),
  stale('stale', '结果已过期');

  const BackgroundTaskStatus(this.wireValue, this.labelZh);

  final String wireValue;
  final String labelZh;

  bool get isActive =>
      this == BackgroundTaskStatus.queued ||
      this == BackgroundTaskStatus.running ||
      this == BackgroundTaskStatus.paused;

  bool get isFinished => !isActive;
}

/// Immutable projection of a background task rendered in the Task Center.
@immutable
final class BackgroundTaskSnapshot {
  const BackgroundTaskSnapshot({
    required this.id,
    required this.taskType,
    required this.title,
    required this.binding,
    required this.status,
    this.completed = 0,
    this.total = 0,
    this.stageMessage = '',
    this.errorCode,
    this.errorMessage,
    this.originDeviceId,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.completedAtMs,
  });

  final String id;
  final String taskType;
  final String title;
  final BackgroundTaskBinding binding;
  final BackgroundTaskStatus status;
  final int completed;
  final int total;
  final String stageMessage;
  final EchoErrorCode? errorCode;
  final String? errorMessage;

  /// Reserved origin device ID for future remote-delegated tasks (D25/D29).
  final String? originDeviceId;
  final int createdAtMs;
  final int updatedAtMs;
  final int? completedAtMs;

  double get fraction {
    if (total <= 0) {
      return status == BackgroundTaskStatus.completed ? 1.0 : 0.0;
    }
    final ratio = completed / total;
    if (ratio < 0) return 0.0;
    if (ratio > 1) return 1.0;
    return ratio;
  }

  bool get isActive => status.isActive;
  bool get isFinished => status.isFinished;
  bool get canStart => status == BackgroundTaskStatus.queued;
  bool get canPause => status == BackgroundTaskStatus.running;
  bool get canResume => status == BackgroundTaskStatus.paused;
  bool get canRetry =>
      status == BackgroundTaskStatus.failed ||
      status == BackgroundTaskStatus.cancelled;
  bool get canCancel => status.isActive;

  BackgroundTaskSnapshot copyWith({
    BackgroundTaskStatus? status,
    int? completed,
    int? total,
    String? stageMessage,
    EchoErrorCode? errorCode,
    bool clearErrorCode = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    int? updatedAtMs,
    int? completedAtMs,
    bool clearCompletedAtMs = false,
  }) {
    return BackgroundTaskSnapshot(
      id: id,
      taskType: taskType,
      title: title,
      binding: binding,
      status: status ?? this.status,
      completed: completed ?? this.completed,
      total: total ?? this.total,
      stageMessage: stageMessage ?? this.stageMessage,
      errorCode: clearErrorCode ? null : (errorCode ?? this.errorCode),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      originDeviceId: originDeviceId,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      completedAtMs:
          clearCompletedAtMs ? null : (completedAtMs ?? this.completedAtMs),
    );
  }
}
