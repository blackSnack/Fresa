import 'dart:convert';

import 'package:meta/meta.dart';

/// Immutable subtitle segment belonging to an intensive-listening clip.
///
/// Stored inside `clips.transcript_json` / `study_clips.transcript_json` under
/// the `"segments"` array while keeping top-level `"text"` and `"translation"`
/// for 100% backward compatibility with legacy readers (#132 Part A).
@immutable
final class ClipTranscriptSegment {
  const ClipTranscriptSegment({
    required this.startMs,
    required this.endMs,
    required this.text,
    this.translation = '',
  });

  final int startMs;
  final int endMs;
  final String text;
  final String translation;

  bool get isEmpty => text.trim().isEmpty && translation.trim().isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'startMs': startMs,
        'endMs': endMs,
        'text': text,
        'translation': translation,
      };

  static ClipTranscriptSegment? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final rawText = raw['text'];
    final rawTrans = raw['translation'];
    final text = rawText is String ? rawText.trim() : '';
    final translation = rawTrans is String ? rawTrans.trim() : '';
    if (text.isEmpty && translation.isEmpty) return null;
    final rawStart = raw['startMs'];
    final rawEnd = raw['endMs'];
    final startMs = rawStart is num ? rawStart.toInt() : 0;
    final endMs = rawEnd is num ? rawEnd.toInt() : startMs;
    return ClipTranscriptSegment(
      startMs: startMs < 0 ? 0 : startMs,
      endMs: endMs < startMs ? startMs : endMs,
      text: text,
      translation: translation,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClipTranscriptSegment &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.text == text &&
      other.translation == translation;

  @override
  int get hashCode => Object.hash(startMs, endMs, text, translation);
}

/// Pure-Dart backward-compatible encoder/decoder for clip `transcriptJson`.
///
/// Supports:
/// - New multi-cue format: `{"text": "...", "translation": "...", "segments": [...]}`
/// - Legacy single-pair format: `{"text": "...", "translation": "..."}`
/// - Malformed/missing JSON fallback via `(fallbackText, fallbackTranslation)`.
final class ClipTranscriptCodec {
  const ClipTranscriptCodec._();

  /// Normalizes and deterministically (stably) sorts [segments] by
  /// `(startMs, endMs)` while dropping completely empty entries.
  static List<ClipTranscriptSegment> normalizeSegments(
    Iterable<ClipTranscriptSegment> segments,
  ) {
    final indexed = <({int order, ClipTranscriptSegment seg})>[];
    var order = 0;
    for (final seg in segments) {
      final text = seg.text.trim();
      final translation = seg.translation.trim();
      if (text.isEmpty && translation.isEmpty) continue;
      final start = seg.startMs < 0 ? 0 : seg.startMs;
      final end = seg.endMs < start ? start : seg.endMs;
      indexed.add((
        order: order++,
        seg: ClipTranscriptSegment(
          startMs: start,
          endMs: end,
          text: text,
          translation: translation,
        ),
      ));
    }
    indexed.sort((a, b) {
      final cmpStart = a.seg.startMs.compareTo(b.seg.startMs);
      if (cmpStart != 0) return cmpStart;
      final cmpEnd = a.seg.endMs.compareTo(b.seg.endMs);
      if (cmpEnd != 0) return cmpEnd;
      return a.order.compareTo(b.order);
    });
    return List<ClipTranscriptSegment>.unmodifiable(
      indexed.map((entry) => entry.seg),
    );
  }

  /// Joins non-empty original texts from [segments] with newlines.
  static String joinOriginalText(Iterable<ClipTranscriptSegment> segments) {
    final lines = <String>[];
    for (final seg in segments) {
      final t = seg.text.trim();
      if (t.isNotEmpty) lines.add(t);
    }
    return lines.join('\n');
  }

  /// Joins non-empty translations from [segments] with newlines.
  static String joinTranslationText(Iterable<ClipTranscriptSegment> segments) {
    final lines = <String>[];
    for (final seg in segments) {
      final tr = seg.translation.trim();
      if (tr.isNotEmpty) lines.add(tr);
    }
    return lines.join('\n');
  }

  /// Normalizes [segments], computes backward-compatible top-level `text` and
  /// `translation`, and encodes the `transcriptJson` payload in one pass.
  static ({
    List<ClipTranscriptSegment> segments,
    String text,
    String translation,
    String json,
  }) resolve({
    required List<ClipTranscriptSegment> segments,
    String fallbackText = '',
    String fallbackTranslation = '',
  }) {
    final normalized = normalizeSegments(segments);
    final topText = normalized.isNotEmpty
        ? joinOriginalText(normalized)
        : fallbackText.trim();
    final topTranslation = normalized.isNotEmpty
        ? joinTranslationText(normalized)
        : fallbackTranslation.trim();
    final encoded = jsonEncode(<String, dynamic>{
      'text': topText,
      'translation': topTranslation,
      if (normalized.isNotEmpty)
        'segments': normalized.map((s) => s.toJson()).toList(growable: false),
    });
    return (
      segments: normalized,
      text: topText,
      translation: topTranslation,
      json: encoded,
    );
  }

  /// Encodes multi-cue [segments] into a backward-compatible JSON payload that
  /// always preserves top-level `"text"` and `"translation"`.
  static String encode({
    required List<ClipTranscriptSegment> segments,
    String fallbackText = '',
    String fallbackTranslation = '',
  }) =>
      resolve(
        segments: segments,
        fallbackText: fallbackText,
        fallbackTranslation: fallbackTranslation,
      ).json;

  /// Decodes ordered [ClipTranscriptSegment]s from [transcriptJson], falling
  /// back cleanly to legacy top-level `{"text", "translation"}` rows and
  /// finally to `(fallbackText, fallbackTranslation)` without mutating stored
  /// rows.
  static List<ClipTranscriptSegment> decodeSegments(
    String? transcriptJson, {
    String? fallbackText,
    String? fallbackTranslation,
    int fallbackStartMs = 0,
    int fallbackEndMs = 0,
  }) {
    final safeStart = fallbackStartMs < 0 ? 0 : fallbackStartMs;
    final safeEnd = fallbackEndMs < safeStart ? safeStart : fallbackEndMs;

    if (transcriptJson != null && transcriptJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(transcriptJson);
        if (decoded is Map) {
          final rawSegments = decoded['segments'];
          if (rawSegments is List) {
            final parsed = <ClipTranscriptSegment>[];
            for (final item in rawSegments) {
              final seg = ClipTranscriptSegment.tryFromJson(item);
              if (seg != null) parsed.add(seg);
            }
            if (parsed.isNotEmpty) {
              return normalizeSegments(parsed);
            }
          }
          final rawLegacyText = decoded['text'];
          final rawLegacyTrans = decoded['translation'];
          final legacyText = rawLegacyText is String ? rawLegacyText.trim() : '';
          final legacyTrans =
              rawLegacyTrans is String ? rawLegacyTrans.trim() : '';
          if (legacyText.isNotEmpty || legacyTrans.isNotEmpty) {
            return List<ClipTranscriptSegment>.unmodifiable(
              <ClipTranscriptSegment>[
                ClipTranscriptSegment(
                  startMs: safeStart,
                  endMs: safeEnd,
                  text: legacyText,
                  translation: legacyTrans,
                ),
              ],
            );
          }
        }
      } catch (_) {
        // Malformed legacy JSON falls through safely to fallback fields.
      }
    }

    final fbText = (fallbackText ?? '').trim();
    final fbTrans = (fallbackTranslation ?? '').trim();
    if (fbText.isNotEmpty || fbTrans.isNotEmpty) {
      return List<ClipTranscriptSegment>.unmodifiable(<ClipTranscriptSegment>[
        ClipTranscriptSegment(
          startMs: safeStart,
          endMs: safeEnd,
          text: fbText,
          translation: fbTrans,
        ),
      ]);
    }
    return const <ClipTranscriptSegment>[];
  }
}
