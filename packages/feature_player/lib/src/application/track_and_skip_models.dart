import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

/// Pure-Dart immutable audio track descriptor shared across the track
/// adjustment, series matching, and UI layers without coupling to playback SDKs.
final class AudioTrackDescriptor {
  const AudioTrackDescriptor({
    required this.id,
    required this.title,
    this.languageCode,
    this.isDefault = false,
  });

  final String id;
  final String title;
  final String? languageCode;
  final bool isDefault;

  /// Converts this descriptor into a [MediaTrackCandidate] for base language
  /// pack matching.
  MediaTrackCandidate toCandidate() => MediaTrackCandidate(
        id: id,
        label: title,
        languageTag: languageCode,
        isDefault: isDefault,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioTrackDescriptor &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          languageCode == other.languageCode &&
          isDefault == other.isDefault;

  @override
  int get hashCode => Object.hash(id, title, languageCode, isDefault);

  @override
  String toString() =>
      'AudioTrackDescriptor(id: $id, title: $title, languageCode: $languageCode, '
      'isDefault: $isDefault)';
}

/// Video-time-to-media-audio-time mapping result honoring track delay (D9).
final class MappedMediaAudioRange {
  const MappedMediaAudioRange({
    required this.decodeStartMs,
    required this.decodeEndMs,
    required this.leadingSilenceMs,
    required this.clipDurationMs,
    required this.shouldDecode,
  });

  final int decodeStartMs;
  final int decodeEndMs;
  final int leadingSilenceMs;
  final int clipDurationMs;
  final bool shouldDecode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MappedMediaAudioRange &&
          runtimeType == other.runtimeType &&
          decodeStartMs == other.decodeStartMs &&
          decodeEndMs == other.decodeEndMs &&
          leadingSilenceMs == other.leadingSilenceMs &&
          clipDurationMs == other.clipDurationMs &&
          shouldDecode == other.shouldDecode;

  @override
  int get hashCode => Object.hash(
        decodeStartMs,
        decodeEndMs,
        leadingSilenceMs,
        clipDurationMs,
        shouldDecode,
      );

  @override
  String toString() =>
      'MappedMediaAudioRange(decodeStartMs: $decodeStartMs, '
      'decodeEndMs: $decodeEndMs, leadingSilenceMs: $leadingSilenceMs, '
      'clipDurationMs: $clipDurationMs, shouldDecode: $shouldDecode)';
}

/// Pure-Dart adjustment, formatting, and D9 range-mapping rules reusing
/// [AudioTrackConfig] bounds and increments.
abstract final class AudioTrackAdjustmentRules {
  static int stepDelayMs(int currentMs, int steps) =>
      AudioTrackConfig.snapDelayMs(
        currentMs + steps * AudioTrackConfig.delayStepMs,
      );

  static int snapAndClampDelayMs(int rawMs) => AudioTrackConfig.snapDelayMs(rawMs);

  static int stepGainDb(int currentDb, int steps) =>
      AudioTrackConfig.clampGainDb(
        currentDb + steps * AudioTrackConfig.gainStepDb,
      );

  static int clampGainDb(int rawDb) => AudioTrackConfig.clampGainDb(rawDb);

  static AudioTrackConfig resetDelay(AudioTrackConfig config) =>
      config.resetDelay();

  static AudioTrackConfig resetGain(AudioTrackConfig config) =>
      config.resetGain();

  static String formatDelayMs(int delayMs) {
    if (delayMs == 0) return '0 ms';
    return delayMs > 0 ? '+$delayMs ms' : '$delayMs ms';
  }

  static String formatGainDb(int gainDb) {
    if (gainDb == 0) return '0 dB';
    return gainDb > 0 ? '+$gainDb dB' : '$gainDb dB';
  }

  /// Maps a video timeline segment `[videoStartMs, videoEndMs]` into the
  /// corresponding source media audio range for a track delayed by [delayMs].
  ///
  /// Positive [delayMs] delays audio relative to video, so the audio heard at
  /// video time `t` sits at media time `t - delayMs`.
  static Result<MappedMediaAudioRange, EchoError> mapVideoRangeToMediaRange({
    required int videoStartMs,
    required int videoEndMs,
    required int delayMs,
  }) {
    if (videoEndMs <= videoStartMs) {
      return const Err<MappedMediaAudioRange, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '视频结束时间必须大于开始时间',
        ),
      );
    }

    final clipDurationMs = videoEndMs - videoStartMs;
    final clampedDelay = AudioTrackConfig.clampDelayMs(delayMs);
    final shiftedStart = videoStartMs - clampedDelay;
    final shiftedEnd = videoEndMs - clampedDelay;

    if (shiftedEnd <= 0) {
      return Ok<MappedMediaAudioRange, EchoError>(
        MappedMediaAudioRange(
          decodeStartMs: 0,
          decodeEndMs: 0,
          leadingSilenceMs: clipDurationMs,
          clipDurationMs: clipDurationMs,
          shouldDecode: false,
        ),
      );
    }

    if (shiftedStart < 0) {
      final leadingSilence = math.min(clipDurationMs, -shiftedStart);
      return Ok<MappedMediaAudioRange, EchoError>(
        MappedMediaAudioRange(
          decodeStartMs: 0,
          decodeEndMs: shiftedEnd,
          leadingSilenceMs: leadingSilence,
          clipDurationMs: clipDurationMs,
          shouldDecode: true,
        ),
      );
    }

    return Ok<MappedMediaAudioRange, EchoError>(
      MappedMediaAudioRange(
        decodeStartMs: shiftedStart,
        decodeEndMs: shiftedEnd,
        leadingSilenceMs: 0,
        clipDurationMs: clipDurationMs,
        shouldDecode: true,
      ),
    );
  }
}

/// Episode and its available audio tracks used when applying a track choice
/// across a series container.
final class SeriesAudioEpisodeCandidate {
  const SeriesAudioEpisodeCandidate({
    required this.episodeId,
    required this.tracks,
  });

  final String episodeId;
  final List<AudioTrackDescriptor> tracks;
}

/// Immutable result of matching a source track across series episodes.
final class SeriesAudioMatchResult {
  SeriesAudioMatchResult({
    required Map<String, String> resolvedTrackIdsByEpisode,
    required List<String> skippedEpisodeIds,
  })  : resolvedTrackIdsByEpisode =
            Map<String, String>.unmodifiable(resolvedTrackIdsByEpisode),
        skippedEpisodeIds = List<String>.unmodifiable(skippedEpisodeIds);

  final Map<String, String> resolvedTrackIdsByEpisode;
  final List<String> skippedEpisodeIds;
}

/// Matches a source episode's selected audio track to peer episodes (D38).
///
/// Unlike initial D10 auto-selection, batch matching NEVER falls back to an
/// episode's container default track when no track matches.
abstract final class SeriesAudioTrackMatcher {
  static String? matchEpisodeTrack({
    required AudioTrackDescriptor sourceTrack,
    required List<AudioTrackDescriptor> targetTracks,
  }) {
    if (targetTracks.isEmpty) return null;

    final sourceLang = _normalizeLanguageTag(sourceTrack.languageCode);
    if (sourceLang != null) {
      final pack =
          BaseLanguagePacks.byCode(sourceLang) ?? _findPackByAudioTag(sourceLang);
      final List<AudioTrackDescriptor> matches;
      if (pack != null) {
        matches = targetTracks
            .where((t) => pack.matchesAudioTag(t.toCandidate().languageTag))
            .toList(growable: false);
      } else {
        final sourcePrimary = sourceLang.split('-').first;
        matches = targetTracks.where((t) {
          final candidateLang = _normalizeLanguageTag(t.languageCode);
          return candidateLang != null &&
              candidateLang.split('-').first == sourcePrimary;
        }).toList(growable: false);
      }
      return _pickPreferred(matches)?.id;
    }

    final normalizedTitle = sourceTrack.title.trim().toLowerCase();
    if (normalizedTitle.isEmpty) return null;
    final matches = targetTracks
        .where((t) => t.title.trim().toLowerCase() == normalizedTitle)
        .toList(growable: false);
    return _pickPreferred(matches)?.id;
  }

  static SeriesAudioMatchResult matchSeriesEpisodes({
    required AudioTrackDescriptor sourceTrack,
    required List<SeriesAudioEpisodeCandidate> targetEpisodes,
  }) {
    final resolved = <String, String>{};
    final skipped = <String>[];
    for (final episode in targetEpisodes) {
      final matchedId = matchEpisodeTrack(
        sourceTrack: sourceTrack,
        targetTracks: episode.tracks,
      );
      if (matchedId != null) {
        resolved[episode.episodeId] = matchedId;
      } else {
        skipped.add(episode.episodeId);
      }
    }
    return SeriesAudioMatchResult(
      resolvedTrackIdsByEpisode: resolved,
      skippedEpisodeIds: skipped,
    );
  }

  static String? _normalizeLanguageTag(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase().replaceAll('_', '-');
    if (normalized.isEmpty || normalized == 'und' || normalized == 'unknown') {
      return null;
    }
    return normalized;
  }

  static BaseLanguagePack? _findPackByAudioTag(String normalizedTag) {
    for (final pack in BaseLanguagePacks.all) {
      if (pack.matchesAudioTag(normalizedTag)) return pack;
    }
    return null;
  }

  static AudioTrackDescriptor? _pickPreferred(
    List<AudioTrackDescriptor> matches,
  ) {
    if (matches.isEmpty) return null;
    for (final track in matches) {
      if (track.isDefault) return track;
    }
    return matches.first;
  }
}

/// Formatting, parsing, stepping, and summary helpers for intro/outro skipping.
abstract final class SkipIntroOutroRules {
  static final RegExp _mmSsPattern = RegExp(r'^(\d+):([0-5]\d)$');
  static const int _maxSafeMinutes = 100000000000;

  static String formatMmSs(int durationMs) {
    final clampedMs = durationMs < 0 ? 0 : durationMs;
    final totalSeconds = clampedMs ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  /// Parses strict `MM:SS` (`M >= 0`, `SS` strictly two digits in `00..59`)
  /// into milliseconds without accepting whitespace, signs, or non-digits.
  static Result<int, EchoError> parseMmSs(String raw) {
    final match = _mmSsPattern.firstMatch(raw);
    if (match == null) {
      return Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '请输入有效的时间格式 MM:SS：$raw',
        ),
      );
    }
    final minutes = int.tryParse(match.group(1)!);
    final seconds = int.tryParse(match.group(2)!);
    if (minutes == null || seconds == null || minutes > _maxSafeMinutes) {
      return Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '时间数值超出允许范围：$raw',
        ),
      );
    }
    return Ok<int, EchoError>((minutes * 60 + seconds) * 1000);
  }

  static int stepDurationMs(int currentMs, int deltaMs, {int? maxMs}) {
    final next = currentMs + deltaMs;
    if (next < 0) return 0;
    if (maxMs != null) {
      final cap = maxMs < 0 ? 0 : maxMs;
      return next > cap ? cap : next;
    }
    return next;
  }

  static int introFromCurrentPosition(int positionMs) =>
      positionMs < 0 ? 0 : positionMs;

  static int outroFromCurrentPosition({
    required int positionMs,
    required int totalDurationMs,
  }) {
    if (totalDurationMs <= 0) return 0;
    final clampedPos = positionMs.clamp(0, totalDurationMs).toInt();
    return (totalDurationMs - clampedPos).clamp(0, totalDurationMs).toInt();
  }

  static String formatSummary(SkipIntroOutroConfig config) {
    if (!config.isEnabled) return '';
    if (config.hasIntroSkip && config.hasOutroSkip) {
      return '片头 ${formatMmSs(config.introDurationMs)} · 片尾 ${formatMmSs(config.outroDurationMs)}';
    }
    if (config.hasIntroSkip) {
      return '片头 ${formatMmSs(config.introDurationMs)}';
    }
    return '片尾 ${formatMmSs(config.outroDurationMs)}';
  }

  static String formatCompactSummary(SkipIntroOutroConfig config) {
    if (!config.isEnabled) return '';
    return '${formatMmSs(config.introDurationMs)} · ${formatMmSs(config.outroDurationMs)}';
  }
}

/// Active playback mode checked before automatic intro/outro skipping (D43).
enum SkipPlaybackContext {
  normalContinuous,
  singleCueLoop,
  abLoop,
  shadowing,
  clipPreview,
  userSeeking,
}

/// Action emitted by [PlaybackSkipStateMachine].
enum SkipActionKind {
  none,
  skipIntro,
  advanceToNextEpisode,
  stopAtOutro,
}

/// Value object describing the skip transition requested by the state machine.
final class SkipAction {
  const SkipAction._({
    required this.kind,
  }) : targetPositionMs = null;

  const SkipAction.skipIntroTo(int ms)
      : kind = SkipActionKind.skipIntro,
        targetPositionMs = ms;

  const SkipAction.advanceToNextEpisode()
      : kind = SkipActionKind.advanceToNextEpisode,
        targetPositionMs = null;

  const SkipAction.stopAtOutro()
      : kind = SkipActionKind.stopAtOutro,
        targetPositionMs = null;

  static const SkipAction none = SkipAction._(kind: SkipActionKind.none);

  final SkipActionKind kind;
  final int? targetPositionMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SkipAction &&
          runtimeType == other.runtimeType &&
          kind == other.kind &&
          targetPositionMs == other.targetPositionMs;

  @override
  int get hashCode => Object.hash(kind, targetPositionMs);

  @override
  String toString() =>
      'SkipAction(kind: ${kind.name}, targetPositionMs: $targetPositionMs)';
}

/// Stateful per-episode intro/outro skip coordinator honoring D41–D43.
final class PlaybackSkipStateMachine {
  String? _activeEpisodeId;
  bool _introHandled = false;
  bool _outroTriggered = false;
  bool _userEnteredIntroManually = false;
  bool _userEnteredOutroManually = false;

  String? get activeEpisodeId => _activeEpisodeId;
  bool get introHandled => _introHandled;
  bool get outroTriggered => _outroTriggered;
  bool get userEnteredIntroManually => _userEnteredIntroManually;
  bool get userEnteredOutroManually => _userEnteredOutroManually;

  SkipAction onEpisodeOpened({
    required String episodeId,
    required SkipIntroOutroConfig config,
    required int totalDurationMs,
    int initialPositionMs = 0,
    bool autoAdvanceFromPreviousOutro = false,
    bool isResume = false,
  }) {
    _activeEpisodeId = episodeId;
    _introHandled = false;
    _outroTriggered = false;
    _userEnteredIntroManually = false;
    _userEnteredOutroManually = false;

    if (config.hasIntroSkip && totalDurationMs > config.introDurationMs) {
      if (autoAdvanceFromPreviousOutro || (!isResume && initialPositionMs == 0)) {
        _introHandled = true;
        return SkipAction.skipIntroTo(config.introDurationMs);
      }
      if (isResume && initialPositionMs > 0) {
        _introHandled = true;
        return SkipAction.none;
      }
    }
    return SkipAction.none;
  }

  void onUserSeek({
    required int targetPositionMs,
    required SkipIntroOutroConfig config,
    required int totalDurationMs,
  }) {
    if (config.hasIntroSkip && targetPositionMs < config.introDurationMs) {
      _userEnteredIntroManually = true;
      _introHandled = true;
    }

    final outroStart = config.outroStartMsFor(totalDurationMs);
    if (outroStart != null) {
      if (targetPositionMs >= outroStart) {
        _userEnteredOutroManually = true;
        _outroTriggered = true;
      } else {
        _userEnteredOutroManually = false;
        _outroTriggered = false;
      }
    }
  }

  SkipAction onPositionTick({
    required int positionMs,
    required int totalDurationMs,
    required SkipIntroOutroConfig config,
    required SkipPlaybackContext context,
    required bool hasNextEpisode,
  }) {
    if (context != SkipPlaybackContext.normalContinuous) {
      return SkipAction.none;
    }

    if (config.hasIntroSkip &&
        !_introHandled &&
        !_userEnteredIntroManually &&
        totalDurationMs > config.introDurationMs &&
        positionMs >= 0 &&
        positionMs < config.introDurationMs) {
      _introHandled = true;
      return SkipAction.skipIntroTo(config.introDurationMs);
    }

    final outroStart = config.outroStartMsFor(totalDurationMs);
    if (outroStart != null &&
        !_outroTriggered &&
        !_userEnteredOutroManually &&
        positionMs >= outroStart) {
      _outroTriggered = true;
      return hasNextEpisode
          ? const SkipAction.advanceToNextEpisode()
          : const SkipAction.stopAtOutro();
    }

    return SkipAction.none;
  }
}

/// Summary returned after applying an active audio track configuration across
/// episodes of a series container.
final class SeriesAudioBatchOutcome {
  const SeriesAudioBatchOutcome({
    required this.updatedEpisodeCount,
    required this.skippedEpisodeCount,
  });

  final int updatedEpisodeCount;
  final int skippedEpisodeCount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeriesAudioBatchOutcome &&
          runtimeType == other.runtimeType &&
          updatedEpisodeCount == other.updatedEpisodeCount &&
          skippedEpisodeCount == other.skippedEpisodeCount;

  @override
  int get hashCode => Object.hash(updatedEpisodeCount, skippedEpisodeCount);

  @override
  String toString() =>
      'SeriesAudioBatchOutcome(updatedEpisodeCount: $updatedEpisodeCount, '
      'skippedEpisodeCount: $skippedEpisodeCount)';
}

/// Launch-time series and skip metadata fetched through [TrackAndSkipPersistencePort]
/// so callers never downcast to concrete storage adapters (ADR-0007).
final class EpisodeLaunchSkipContext {
  const EpisodeLaunchSkipContext({
    this.containerId,
    this.skipConfig = SkipIntroOutroConfig.disabled,
    this.nextEpisodeId,
  });

  final String? containerId;
  final SkipIntroOutroConfig skipConfig;
  final String? nextEpisodeId;
}

/// Pure-Dart persistence boundary for per-track audio adjustments and
/// per-episode skip intro/outro settings.
abstract interface class TrackAndSkipPersistencePort {
  Future<Result<EpisodeLaunchSkipContext, EchoError>> loadEpisodeLaunchContext(
    String mediaId,
  );

  Future<Result<String?, EchoError>> loadSelectedAudioTrackId(String mediaId);

  Future<Result<List<MediaAudioTrackSettingRecord>, EchoError>>
      loadAudioTrackSettings(String mediaId);

  Future<Result<void, EchoError>> saveAudioTrackSetting(
    MediaAudioTrackSettingRecord setting, {
    bool selectAsActive = false,
  });

  Future<Result<List<SeriesAudioEpisodeCandidate>, EchoError>>
      loadSeriesAudioCandidates(String containerId);

  Future<Result<SeriesAudioBatchOutcome, EchoError>>
      applySeriesAudioTrackConfig({
    required String containerId,
    required AudioTrackConfig sourceConfig,
    required Map<String, String> resolvedTrackIdsByEpisode,
  });

  Future<Result<SkipIntroOutroConfig, EchoError>> loadSkipConfig(String mediaId);

  Future<Result<void, EchoError>> saveSkipConfig(
    String mediaId,
    SkipIntroOutroConfig config,
  );

  Future<Result<int, EchoError>> applySeriesSkipConfig({
    required String containerId,
    required SkipIntroOutroConfig config,
  });
}

/// Deterministic in-memory [TrackAndSkipPersistencePort] for unit and widget tests.
final class InMemoryTrackAndSkipPersistence
    implements TrackAndSkipPersistencePort {
  InMemoryTrackAndSkipPersistence({
    Map<String, List<SeriesAudioEpisodeCandidate>>? seriesCandidatesByContainer,
    Map<String, String>? selectedTrackIdByMedia,
    Map<String, List<MediaAudioTrackSettingRecord>>? trackSettingsByMedia,
    Map<String, SkipIntroOutroConfig>? skipConfigsByMedia,
    int Function()? nowMs,
  })  : _seriesCandidatesByContainer = <String, List<SeriesAudioEpisodeCandidate>>{
          if (seriesCandidatesByContainer != null)
            for (final entry in seriesCandidatesByContainer.entries)
              entry.key: List<SeriesAudioEpisodeCandidate>.unmodifiable(
                entry.value,
              ),
        },
        _selectedTrackIdByMedia = <String, String>{
          if (selectedTrackIdByMedia != null) ...selectedTrackIdByMedia,
        },
        _trackSettingsByMedia = <String, Map<String, MediaAudioTrackSettingRecord>>{
          if (trackSettingsByMedia != null)
            for (final entry in trackSettingsByMedia.entries)
              entry.key: <String, MediaAudioTrackSettingRecord>{
                for (final rec in entry.value) rec.trackId: rec,
              },
        },
        _skipConfigsByMedia = <String, SkipIntroOutroConfig>{
          if (skipConfigsByMedia != null) ...skipConfigsByMedia,
        },
        _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  final Map<String, List<SeriesAudioEpisodeCandidate>>
      _seriesCandidatesByContainer;
  final Map<String, String> _selectedTrackIdByMedia;
  final Map<String, Map<String, MediaAudioTrackSettingRecord>>
      _trackSettingsByMedia;
  final Map<String, SkipIntroOutroConfig> _skipConfigsByMedia;
  final int Function() _nowMs;

  @override
  Future<Result<String?, EchoError>> loadSelectedAudioTrackId(
    String mediaId,
  ) async =>
      Ok<String?, EchoError>(_selectedTrackIdByMedia[mediaId]);

  @override
  Future<Result<List<MediaAudioTrackSettingRecord>, EchoError>>
      loadAudioTrackSettings(String mediaId) async {
    final byTrack = _trackSettingsByMedia[mediaId];
    if (byTrack == null || byTrack.isEmpty) {
      return const Ok<List<MediaAudioTrackSettingRecord>, EchoError>(
        <MediaAudioTrackSettingRecord>[],
      );
    }
    return Ok<List<MediaAudioTrackSettingRecord>, EchoError>(
      List<MediaAudioTrackSettingRecord>.unmodifiable(byTrack.values),
    );
  }

  @override
  Future<Result<void, EchoError>> saveAudioTrackSetting(
    MediaAudioTrackSettingRecord setting, {
    bool selectAsActive = false,
  }) async {
    if (setting.mediaId.trim().isEmpty) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'mediaId must not be empty',
        ),
      );
    }
    final validation = AudioTrackConfig.create(
      trackId: setting.trackId,
      delayMs: setting.delayMs,
      gainDb: setting.gainDb,
      title: setting.title,
      isDefault: setting.isDefault,
    );
    if (validation.isErr) {
      return Err<void, EchoError>(validation.errorOrNull!);
    }

    final bucket = _trackSettingsByMedia.putIfAbsent(
      setting.mediaId,
      () => <String, MediaAudioTrackSettingRecord>{},
    );
    bucket[setting.trackId] = setting;
    if (selectAsActive) {
      _selectedTrackIdByMedia[setting.mediaId] = setting.trackId;
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<SeriesAudioEpisodeCandidate>, EchoError>>
      loadSeriesAudioCandidates(String containerId) async {
    final list = _seriesCandidatesByContainer[containerId];
    if (list == null) {
      return const Ok<List<SeriesAudioEpisodeCandidate>, EchoError>(
        <SeriesAudioEpisodeCandidate>[],
      );
    }
    return Ok<List<SeriesAudioEpisodeCandidate>, EchoError>(
      List<SeriesAudioEpisodeCandidate>.unmodifiable(list),
    );
  }

  @override
  Future<Result<SeriesAudioBatchOutcome, EchoError>>
      applySeriesAudioTrackConfig({
    required String containerId,
    required AudioTrackConfig sourceConfig,
    required Map<String, String> resolvedTrackIdsByEpisode,
  }) async {
    final validation = AudioTrackConfig.create(
      trackId: sourceConfig.trackId,
      delayMs: sourceConfig.delayMs,
      gainDb: sourceConfig.gainDb,
      language: sourceConfig.language,
      title: sourceConfig.title,
      isDefault: sourceConfig.isDefault,
    );
    if (validation.isErr) {
      return Err<SeriesAudioBatchOutcome, EchoError>(validation.errorOrNull!);
    }

    final episodes = _seriesCandidatesByContainer[containerId] ??
        const <SeriesAudioEpisodeCandidate>[];
    var updated = 0;
    var skipped = 0;
    final timestamp = _nowMs();

    for (final episode in episodes) {
      final targetTrackId = resolvedTrackIdsByEpisode[episode.episodeId];
      if (targetTrackId == null) {
        skipped++;
        continue;
      }
      AudioTrackDescriptor? targetTrack;
      for (final candidate in episode.tracks) {
        if (candidate.id == targetTrackId) {
          targetTrack = candidate;
          break;
        }
      }
      if (targetTrack == null) {
        skipped++;
        continue;
      }

      final bucket = _trackSettingsByMedia.putIfAbsent(
        episode.episodeId,
        () => <String, MediaAudioTrackSettingRecord>{},
      );
      bucket[targetTrack.id] = MediaAudioTrackSettingRecord(
        mediaId: episode.episodeId,
        trackId: targetTrack.id,
        delayMs: sourceConfig.delayMs,
        gainDb: sourceConfig.gainDb,
        languageCode: targetTrack.languageCode,
        title: targetTrack.title,
        isDefault: targetTrack.isDefault,
        updatedAt: timestamp,
      );
      _selectedTrackIdByMedia[episode.episodeId] = targetTrack.id;
      updated++;
    }

    return Ok<SeriesAudioBatchOutcome, EchoError>(
      SeriesAudioBatchOutcome(
        updatedEpisodeCount: updated,
        skippedEpisodeCount: skipped,
      ),
    );
  }

  @override
  Future<Result<SkipIntroOutroConfig, EchoError>> loadSkipConfig(
    String mediaId,
  ) async =>
      Ok<SkipIntroOutroConfig, EchoError>(
        _skipConfigsByMedia[mediaId] ?? SkipIntroOutroConfig.disabled,
      );

  @override
  Future<Result<void, EchoError>> saveSkipConfig(
    String mediaId,
    SkipIntroOutroConfig config,
  ) async {
    if (mediaId.trim().isEmpty) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'mediaId must not be empty',
        ),
      );
    }
    final validation = SkipIntroOutroConfig.create(
      introDurationMs: config.introDurationMs,
      outroDurationMs: config.outroDurationMs,
    );
    if (validation.isErr) {
      return Err<void, EchoError>(validation.errorOrNull!);
    }
    _skipConfigsByMedia[mediaId] = config;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<EpisodeLaunchSkipContext, EchoError>> loadEpisodeLaunchContext(
    String mediaId,
  ) async {
    String? containerId;
    String? nextEpisodeId;
    for (final entry in _seriesCandidatesByContainer.entries) {
      final idx = entry.value.indexWhere((e) => e.episodeId == mediaId);
      if (idx >= 0) {
        containerId = entry.key;
        if (idx + 1 < entry.value.length) {
          nextEpisodeId = entry.value[idx + 1].episodeId;
        }
        break;
      }
    }
    return Ok<EpisodeLaunchSkipContext, EchoError>(
      EpisodeLaunchSkipContext(
        containerId: containerId,
        skipConfig:
            _skipConfigsByMedia[mediaId] ?? SkipIntroOutroConfig.disabled,
        nextEpisodeId: nextEpisodeId,
      ),
    );
  }

  @override
  Future<Result<int, EchoError>> applySeriesSkipConfig({
    required String containerId,
    required SkipIntroOutroConfig config,
  }) async {
    final validation = SkipIntroOutroConfig.create(
      introDurationMs: config.introDurationMs,
      outroDurationMs: config.outroDurationMs,
    );
    if (validation.isErr) {
      return Err<int, EchoError>(validation.errorOrNull!);
    }
    final episodes = _seriesCandidatesByContainer[containerId] ??
        const <SeriesAudioEpisodeCandidate>[];
    for (final episode in episodes) {
      _skipConfigsByMedia[episode.episodeId] = config;
    }
    return Ok<int, EchoError>(episodes.length);
  }
}
