import 'package:meta/meta.dart';

/// Read-only episode summary injected into `feature_player` for the in-player
/// episode selector (ADR-0012, #354).
///
/// Carries only the distilled fields approved by design spec E3:
/// episode order, title, duration, persisted position, source badge label
/// (`本地` / `SMB` / `WebDAV` / `RSS`), and offline availability flag.
@immutable
final class PlayerEpisodeSummary {
  const PlayerEpisodeSummary({
    required this.id,
    required this.episodeOrder,
    required this.title,
    required this.durationMs,
    required this.lastPositionMs,
    required this.sourceLabel,
    this.isOffline = false,
  });

  /// Completion threshold matching ADR-0012 (`>= 95%` restarts from `00:00`).
  static const double completedThreshold = 0.95;

  final String id;
  final int episodeOrder;
  final String title;
  final int durationMs;
  final int lastPositionMs;
  final String sourceLabel;
  final bool isOffline;

  /// Normalized progress in `[0.0, 1.0]`.
  double get progressFraction {
    if (durationMs <= 0 || lastPositionMs <= 0) return 0.0;
    return (lastPositionMs / durationMs).clamp(0.0, 1.0);
  }

  /// Rounded integer percentage in `[0, 100]`.
  int get progressPercent => (progressFraction * 100).round();

  /// Whether this episode is considered completed (`>= 95%` watched and online).
  bool get isCompleted =>
      !isOffline && durationMs > 0 && progressFraction >= completedThreshold;

  /// Target resume position when explicitly switching to this episode.
  int get resumePositionMs => isCompleted ? 0 : (lastPositionMs < 0 ? 0 : lastPositionMs);

  PlayerEpisodeSummary copyWith({
    String? id,
    int? episodeOrder,
    String? title,
    int? durationMs,
    int? lastPositionMs,
    String? sourceLabel,
    bool? isOffline,
  }) {
    return PlayerEpisodeSummary(
      id: id ?? this.id,
      episodeOrder: episodeOrder ?? this.episodeOrder,
      title: title ?? this.title,
      durationMs: durationMs ?? this.durationMs,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      isOffline: isOffline ?? this.isOffline,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerEpisodeSummary &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          episodeOrder == other.episodeOrder &&
          title == other.title &&
          durationMs == other.durationMs &&
          lastPositionMs == other.lastPositionMs &&
          sourceLabel == other.sourceLabel &&
          isOffline == other.isOffline;

  @override
  int get hashCode => Object.hash(
        id,
        episodeOrder,
        title,
        durationMs,
        lastPositionMs,
        sourceLabel,
        isOffline,
      );
}
