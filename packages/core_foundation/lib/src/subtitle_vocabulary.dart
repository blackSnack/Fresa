import 'package:meta/meta.dart';

import 'result.dart';

/// Frozen 3-state playback subtitle display mode.
///
/// Independent subtitle visibility hiding is modeled separately from this mode.
enum SubtitleDisplayMode {
  bilingual('双语'),
  targetOnly('仅学习语'),
  blind('盲听');

  const SubtitleDisplayMode(this.label);

  final String label;

  /// Advances strictly through `双语 -> 仅学习语 -> 盲听 -> 双语`.
  SubtitleDisplayMode next() => switch (this) {
        SubtitleDisplayMode.bilingual => SubtitleDisplayMode.targetOnly,
        SubtitleDisplayMode.targetOnly => SubtitleDisplayMode.blind,
        SubtitleDisplayMode.blind => SubtitleDisplayMode.bilingual,
      };
}

/// Canonical slot identifiers for the dual-track subtitle model.
enum SubtitleSlot {
  primaryTarget('primary_target'),
  secondaryNative('secondary_native');

  const SubtitleSlot(this.dbValue);

  /// Serialized slot value shared across storage and subtitle ports.
  final String dbValue;

  static SubtitleSlot? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final slot in values) {
      if (slot.dbValue == normalized) return slot;
    }
    return null;
  }
}

/// Normalized pure-Dart language tag covering a simplified BCP-47 subset
/// (2–3 letter primary subtag, optional 4-letter script, optional 2-letter /
/// 3-digit region, and 2–8 char alphanumeric trailing subtags; allows `und`).
///
/// Unlike [StudyLibraryId], an undetermined track language (`und`) is a valid
/// value here because imported media and subtitles may lack declared language
/// metadata.
@immutable
final class LanguageTag {
  const LanguageTag._({
    required this.canonical,
    required this.primarySubtag,
    this.scriptSubtag,
    this.regionSubtag,
  });

  factory LanguageTag(String raw) {
    final parsed = parse(raw);
    return parsed.fold(
      onOk: (tag) => tag,
      onErr: (error) => throw ArgumentError.value(raw, 'raw', error.message),
    );
  }

  /// Sentinel representing an explicitly undetermined language track (`und`).
  static const LanguageTag undetermined = LanguageTag._(
    canonical: 'und',
    primarySubtag: 'und',
  );

  static final RegExp _primaryPattern = RegExp(r'^[a-zA-Z]{2,3}$');
  static final RegExp _subtagPattern = RegExp(r'^[a-zA-Z0-9]{2,8}$');
  static final RegExp _scriptPattern = RegExp(r'^[a-zA-Z]{4}$');
  static final RegExp _regionPattern = RegExp(r'^(?:[a-zA-Z]{2}|[0-9]{3})$');

  final String canonical;
  final String primarySubtag;
  final String? scriptSubtag;
  final String? regionSubtag;

  bool get isUndetermined => primarySubtag == 'und';

  /// Returns true when both tags have known languages with the same primary subtag.
  bool matchesBaseLanguage(LanguageTag other) =>
      !isUndetermined &&
      !other.isUndetermined &&
      primarySubtag == other.primarySubtag;

  /// Parses and normalizes [raw] into a canonical BCP-47 [LanguageTag].
  static Result<LanguageTag, EchoError> parse(String raw) {
    final trimmed = raw.trim().replaceAll('_', '-');
    if (trimmed.isEmpty) {
      return const Err<LanguageTag, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Language tag must not be empty',
        ),
      );
    }

    final parts = trimmed.split('-');
    if (parts.any((part) => part.isEmpty)) {
      return Err<LanguageTag, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Malformed language tag: "$raw"',
        ),
      );
    }

    final primary = parts.first;
    if (!_primaryPattern.hasMatch(primary)) {
      return Err<LanguageTag, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Invalid primary language subtag: "$primary"',
        ),
      );
    }

    final normalizedPrimary = primary.toLowerCase();
    final normalizedParts = <String>[normalizedPrimary];
    String? script;
    String? region;

    for (var i = 1; i < parts.length; i++) {
      final part = parts[i];
      if (!_subtagPattern.hasMatch(part)) {
        return Err<LanguageTag, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'Invalid language subtag: "$part"',
          ),
        );
      }

      if (i == 1 && _scriptPattern.hasMatch(part)) {
        script = part[0].toUpperCase() + part.substring(1).toLowerCase();
        normalizedParts.add(script);
      } else if ((i == 1 || (i == 2 && script != null)) &&
          _regionPattern.hasMatch(part)) {
        region = part.toUpperCase();
        normalizedParts.add(region);
      } else {
        normalizedParts.add(part.toLowerCase());
      }
    }

    return Ok<LanguageTag, EchoError>(
      LanguageTag._(
        canonical: normalizedParts.join('-'),
        primarySubtag: normalizedPrimary,
        scriptSubtag: script,
        regionSubtag: region,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LanguageTag &&
          runtimeType == other.runtimeType &&
          canonical == other.canonical;

  @override
  int get hashCode => canonical.hashCode;

  @override
  String toString() => canonical;
}
