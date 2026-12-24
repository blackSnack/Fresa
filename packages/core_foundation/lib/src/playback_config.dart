import 'package:meta/meta.dart';

import 'result.dart';
import 'subtitle_vocabulary.dart';

/// Per-audio-track delay and target gain configuration (D33, D35–D37).
///
/// Stores and bounds the user's requested [gainDb]; anti-clipping limiting is
/// enforced by concrete playback and audio extraction adapters.
@immutable
final class AudioTrackConfig {
  const AudioTrackConfig._({
    required this.trackId,
    required this.delayMs,
    required this.gainDb,
    this.language,
    this.title,
    required this.isDefault,
  });

  factory AudioTrackConfig({
    required String trackId,
    int delayMs = 0,
    int gainDb = 0,
    LanguageTag? language,
    String? title,
    bool isDefault = false,
  }) {
    final created = create(
      trackId: trackId,
      delayMs: delayMs,
      gainDb: gainDb,
      language: language,
      title: title,
      isDefault: isDefault,
    );
    return created.fold(
      onOk: (cfg) => cfg,
      onErr: (error) {
        if (trackId.trim().isEmpty) {
          throw ArgumentError.value(trackId, 'trackId', error.message);
        }
        throw RangeError(error.message);
      },
    );
  }

  /// Delay bounds (`±10s`, positive delays audio, negative advances audio).
  static const int minDelayMs = -10000;
  static const int maxDelayMs = 10000;
  static const int delayStepMs = 50;

  /// Gain bounds (`±20dB`, `1dB` step).
  static const int minGainDb = -20;
  static const int maxGainDb = 20;
  static const int gainStepDb = 1;

  final String trackId;
  final int delayMs;
  final int gainDb;
  final LanguageTag? language;
  final String? title;
  final bool isDefault;

  bool get isDefaultAdjustments => delayMs == 0 && gainDb == 0;

  /// Validates and constructs an [AudioTrackConfig] without throwing.
  static Result<AudioTrackConfig, EchoError> create({
    required String trackId,
    int delayMs = 0,
    int gainDb = 0,
    LanguageTag? language,
    String? title,
    bool isDefault = false,
  }) {
    final trimmedId = trackId.trim();
    if (trimmedId.isEmpty) {
      return const Err<AudioTrackConfig, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Audio trackId must not be empty',
        ),
      );
    }
    if (delayMs < minDelayMs || delayMs > maxDelayMs) {
      return Err<AudioTrackConfig, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'delayMs must be within [$minDelayMs, $maxDelayMs]: $delayMs',
        ),
      );
    }
    if (gainDb < minGainDb || gainDb > maxGainDb) {
      return Err<AudioTrackConfig, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'gainDb must be within [$minGainDb, $maxGainDb]: $gainDb',
        ),
      );
    }
    return Ok<AudioTrackConfig, EchoError>(
      AudioTrackConfig._(
        trackId: trimmedId,
        delayMs: delayMs,
        gainDb: gainDb,
        language: language,
        title: title,
        isDefault: isDefault,
      ),
    );
  }

  /// Clamps [ms] into `[minDelayMs, maxDelayMs]`.
  static int clampDelayMs(int ms) => ms.clamp(minDelayMs, maxDelayMs).toInt();

  /// Snaps [ms] to the nearest [delayStepMs] increment within bounds.
  static int snapDelayMs(int ms) {
    final snapped = (ms / delayStepMs).round() * delayStepMs;
    return clampDelayMs(snapped);
  }

  /// Clamps [db] into `[minGainDb, maxGainDb]`.
  static int clampGainDb(int db) => db.clamp(minGainDb, maxGainDb).toInt();

  AudioTrackConfig resetDelay() => copyWith(delayMs: 0);

  AudioTrackConfig resetGain() => copyWith(gainDb: 0);

  AudioTrackConfig copyWith({
    String? trackId,
    int? delayMs,
    int? gainDb,
    LanguageTag? language,
    bool clearLanguage = false,
    String? title,
    bool clearTitle = false,
    bool? isDefault,
  }) {
    return AudioTrackConfig(
      trackId: trackId ?? this.trackId,
      delayMs: delayMs ?? this.delayMs,
      gainDb: gainDb ?? this.gainDb,
      language: clearLanguage ? null : (language ?? this.language),
      title: clearTitle ? null : (title ?? this.title),
      isDefault: isDefault ?? this.isDefault,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioTrackConfig &&
          runtimeType == other.runtimeType &&
          trackId == other.trackId &&
          delayMs == other.delayMs &&
          gainDb == other.gainDb &&
          language == other.language &&
          title == other.title &&
          isDefault == other.isDefault;

  @override
  int get hashCode =>
      Object.hash(trackId, delayMs, gainDb, language, title, isDefault);

  @override
  String toString() =>
      'AudioTrackConfig(trackId: $trackId, delayMs: $delayMs, gainDb: $gainDb, '
      'language: $language, title: $title, isDefault: $isDefault)';
}

/// Per-episode intro/outro duration configuration (D41, D42).
///
/// A duration of `0` disables automatic skipping for that boundary.
@immutable
final class SkipIntroOutroConfig {
  const SkipIntroOutroConfig._({
    this.introDurationMs = 0,
    this.outroDurationMs = 0,
  });

  factory SkipIntroOutroConfig({
    int introDurationMs = 0,
    int outroDurationMs = 0,
  }) {
    final created = create(
      introDurationMs: introDurationMs,
      outroDurationMs: outroDurationMs,
    );
    return created.fold(
      onOk: (cfg) => cfg,
      onErr: (error) => throw RangeError(error.message),
    );
  }

  static const SkipIntroOutroConfig disabled = SkipIntroOutroConfig._();

  final int introDurationMs;
  final int outroDurationMs;

  bool get hasIntroSkip => introDurationMs > 0;
  bool get hasOutroSkip => outroDurationMs > 0;
  bool get isEnabled => hasIntroSkip || hasOutroSkip;

  /// Validates and constructs a [SkipIntroOutroConfig] without throwing.
  static Result<SkipIntroOutroConfig, EchoError> create({
    int introDurationMs = 0,
    int outroDurationMs = 0,
  }) {
    if (introDurationMs < 0) {
      return Err<SkipIntroOutroConfig, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'introDurationMs must be non-negative: $introDurationMs',
        ),
      );
    }
    if (outroDurationMs < 0) {
      return Err<SkipIntroOutroConfig, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'outroDurationMs must be non-negative: $outroDurationMs',
        ),
      );
    }
    return Ok<SkipIntroOutroConfig, EchoError>(
      SkipIntroOutroConfig._(
        introDurationMs: introDurationMs,
        outroDurationMs: outroDurationMs,
      ),
    );
  }

  /// Returns the playback position (ms) where outro skipping starts for an
  /// episode of [totalDurationMs], or `null` if disabled or longer than the episode.
  int? outroStartMsFor(int totalDurationMs) {
    if (!hasOutroSkip || totalDurationMs <= outroDurationMs) return null;
    return totalDurationMs - outroDurationMs;
  }

  SkipIntroOutroConfig copyWith({
    int? introDurationMs,
    int? outroDurationMs,
  }) {
    return SkipIntroOutroConfig(
      introDurationMs: introDurationMs ?? this.introDurationMs,
      outroDurationMs: outroDurationMs ?? this.outroDurationMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SkipIntroOutroConfig &&
          runtimeType == other.runtimeType &&
          introDurationMs == other.introDurationMs &&
          outroDurationMs == other.outroDurationMs;

  @override
  int get hashCode => Object.hash(introDurationMs, outroDurationMs);

  @override
  String toString() =>
      'SkipIntroOutroConfig(introDurationMs: $introDurationMs, outroDurationMs: $outroDurationMs)';
}
