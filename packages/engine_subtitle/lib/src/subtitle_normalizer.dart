import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'subtitle_models.dart';

/// Stage 3: Strips ASS/VTT/HTML formatting tags, detects & splits mixed
/// bilingual files, and generates deterministic SHA-256 content fingerprints.
final class SubtitleNormalizer {
  SubtitleNormalizer._();

  static final RegExp _assTagPattern = RegExp(r'\{[^}]*\}');
  static final RegExp _htmlTagPattern = RegExp(r'<[^>]+>');
  // A common subtitle convention prefixes a speaker continuation with `>>`.
  // It is metadata, not dialogue, so it should not leak into the learning UI.
  static final RegExp _speakerMarkerPattern = RegExp(r'^(?:>>\s*)+');
  static final RegExp _cjkPattern =
      RegExp(r'[\u4E00-\u9FFF\u3040-\u30FF\uAC00-\uD7AF]');
  static final RegExp _latinWordPattern = RegExp(r'[A-Za-z]{2,}');

  /// Cleans ASS override codes, inline markup, and line breaks across [cues].
  static List<ParsedSubtitleCue> normalize(List<ParsedSubtitleCue> cues) {
    return List<ParsedSubtitleCue>.generate(cues.length, (i) {
      final cue = cues[i];
      final cleaned = cleanText(cue.text);
      final cleanedTrans =
          cue.translation.isEmpty ? '' : cleanText(cue.translation);
      return cue.copyWith(
        index: i,
        text: cleaned,
        translation: cleanedTrans,
      );
    }).where((c) => c.text.isNotEmpty).toList(growable: false);
  }

  /// Strips ASS `{...}` blocks, HTML tags, and normalizes `\N`/`\n`.
  static String cleanText(String raw) {
    var out = raw.replaceAll(_assTagPattern, '');
    out = out.replaceAll(_htmlTagPattern, '');
    out = out.replaceAll(r'\N', '\n').replaceAll(r'\n', '\n');
    final lines = out
        .split('\n')
        .map(
          (l) => l
              .trim()
              .replaceFirst(_speakerMarkerPattern, '')
              .trim()
              .replaceAll(RegExp(r'\s+'), ' '),
        )
        .where((l) => l.isNotEmpty)
        .toList(growable: false);
    return lines.join('\n');
  }

  /// Computes a deterministic SHA-256 content fingerprint over normalized cues.
  static String computeContentFingerprint(List<ParsedSubtitleCue> cues) {
    final canonical = cues
        .map((c) => '${c.startMs}-${c.endMs}:${c.text.trim().toLowerCase()}')
        .join('\n');
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  /// Detects mixed bilingual cues (e.g. English + Chinese lines in one cue)
  /// and splits them into separate primary target and secondary native lists.
  static BilingualSplitResult detectAndSplitBilingual(
    List<ParsedSubtitleCue> cues,
  ) {
    if (cues.isEmpty) {
      return const BilingualSplitResult(
        isBilingualDetected: false,
        primaryCues: <ParsedSubtitleCue>[],
        secondaryCues: <ParsedSubtitleCue>[],
      );
    }

    var bilingualEvidence = 0;
    final primaryOut = <ParsedSubtitleCue>[];
    final secondaryOut = <ParsedSubtitleCue>[];

    for (var i = 0; i < cues.length; i++) {
      final cue = cues[i];
      final lines = cue.text
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList(growable: false);
      if (lines.length < 2) {
        primaryOut.add(cue.copyWith(index: i));
        continue;
      }

      final latinLines = <String>[];
      final cjkLines = <String>[];
      for (final line in lines) {
        final hasCjk = _cjkPattern.hasMatch(line);
        final hasLatin = _latinWordPattern.hasMatch(line);
        if (hasCjk && !hasLatin) {
          cjkLines.add(line);
        } else if (hasLatin && !hasCjk) {
          latinLines.add(line);
        } else if (hasCjk) {
          cjkLines.add(line);
        } else {
          latinLines.add(line);
        }
      }

      if (latinLines.isNotEmpty && cjkLines.isNotEmpty) {
        bilingualEvidence++;
        primaryOut.add(
          cue.copyWith(index: i, text: latinLines.join(' ')),
        );
        secondaryOut.add(
          ParsedSubtitleCue(
            index: secondaryOut.length,
            startMs: cue.startMs,
            endMs: cue.endMs,
            text: cjkLines.join(' '),
          ),
        );
      } else {
        primaryOut.add(cue.copyWith(index: i));
      }
    }

    final isBilingual =
        bilingualEvidence > 0 && bilingualEvidence * 2 >= cues.length;
    if (!isBilingual) {
      return BilingualSplitResult(
        isBilingualDetected: false,
        primaryCues: cues,
        secondaryCues: const <ParsedSubtitleCue>[],
      );
    }

    return BilingualSplitResult(
      isBilingualDetected: true,
      primaryCues: primaryOut,
      secondaryCues: secondaryOut,
    );
  }
}
