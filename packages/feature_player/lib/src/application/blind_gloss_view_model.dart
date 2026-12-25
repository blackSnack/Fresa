import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

import 'player_models.dart';

/// Deterministic cue identifier aligned with `BlindGlossPreAnalyzer` storage.
String formatBlindGlossCueId(int cueIndex) => 'cue-$cueIndex';

/// Resolves the active 6-tuple [SubtitleRevision] for [request], failing closed
/// to `null` whenever primary track metadata, digest, gloss language, or
/// certified semantic resource pack state is missing, mismatched, or unavailable.
SubtitleRevision? resolvePlayerSubtitleRevision({
  required PlayerLaunchRequest request,
  required StudyLibraryId studyLanguage,
  required LanguageTag? glossLanguage,
  required LanguageResourcePackAvailability packAvailability,
}) {
  if (request.isPrimaryLanguageMismatch) return null;
  if (!packAvailability.isAvailable) return null;
  if (packAvailability.studyLanguage != studyLanguage) return null;
  if (glossLanguage == null || glossLanguage.isUndetermined) return null;
  final manifest = packAvailability.manifest;
  if (manifest != null && manifest.glossLanguage != glossLanguage) {
    return null;
  }
  final packVersion = packAvailability.version?.trim();
  if (packVersion == null || packVersion.isEmpty) return null;
  final bindingId = request.primaryTrackBindingId?.trim();
  if (bindingId == null || bindingId.isEmpty) return null;
  final digest = request.effectiveSubtitleDigest?.trim();
  if (digest == null || digest.isEmpty) return null;

  return SubtitleRevision.create(
    studyLanguage: studyLanguage,
    mediaId: request.mediaId,
    primaryTrackBindingId: bindingId,
    effectiveSubtitleDigest: digest,
    glossLanguage: glossLanguage,
    activeResourcePackVersion: packVersion,
  ).valueOrNull;
}

final RegExp _nonWhitespaceChunk = RegExp(r'\S+');

/// Aligns whitespace-delimited subtitle chunks (matching `CefrAnalyzer.analyzeCue`)
/// to entries inside [snapshot] strictly by UTF-16 span start containment.
///
/// Multi-token phrase spans attach exclusively to their opening chunk so the
/// shared gloss renderer never duplicates a phrase gloss across tokens.
/// Returns an empty list when [snapshot] is `null`.
List<CueGlossTokenSnapshot?> matchCueGlossEntriesForChunks({
  required String text,
  required CueGlossSnapshot? snapshot,
}) {
  if (snapshot == null || text.isEmpty) {
    return const <CueGlossTokenSnapshot?>[];
  }
  final matches = _nonWhitespaceChunk.allMatches(text).toList(growable: false);
  if (matches.isEmpty) return const <CueGlossTokenSnapshot?>[];

  final orderedEntries = List<CueGlossTokenSnapshot>.from(snapshot.entries)
    ..sort((a, b) {
      final startCmp =
          a.key.utf16Span.start.compareTo(b.key.utf16Span.start);
      if (startCmp != 0) return startCmp;
      return a.key.occurrenceIndex.compareTo(b.key.occurrenceIndex);
    });

  final aligned = List<CueGlossTokenSnapshot?>.filled(matches.length, null);
  var entryIdx = 0;
  for (var chunkIdx = 0; chunkIdx < matches.length; chunkIdx++) {
    final chunk = matches[chunkIdx];
    final chunkStart = chunk.start;
    final chunkEnd = chunk.end;

    while (entryIdx < orderedEntries.length &&
        orderedEntries[entryIdx].key.utf16Span.start < chunkStart) {
      entryIdx++;
    }
    if (entryIdx < orderedEntries.length &&
        orderedEntries[entryIdx].key.utf16Span.start >= chunkStart &&
        orderedEntries[entryIdx].key.utf16Span.start < chunkEnd) {
      aligned[chunkIdx] = orderedEntries[entryIdx];
      entryIdx++;
    }
  }
  return List<CueGlossTokenSnapshot?>.unmodifiable(aligned);
}

/// Immutable word row rendered in Single-Sentence Study when backed by a
/// ready [CueGlossSnapshot].
@immutable
final class SentenceStudyWordRow {
  const SentenceStudyWordRow({
    required this.lemma,
    required this.cefrLabel,
    required this.snapshotEntry,
    required this.firstUtf16Start,
  });

  final String lemma;

  /// Layer 0 lemma+POS difficulty label (strictly separate from
  /// [CoarseSense.objectiveLevel]).
  final String? cefrLabel;

  /// Non-null for revealed snapshot entries (deduplicated by `(lemma, senseId)`),
  /// `null` for manual-only rows retained from masked words.
  final CueGlossTokenSnapshot? snapshotEntry;

  final int firstUtf16Start;

  String? get senseId => snapshotEntry?.coarseSense?.senseId;
}

/// Builds Single-Sentence Study word rows from a ready [snapshot]:
/// - Revealed entries come strictly from [CueGlossSnapshot.deduplicatedStudyEntries]
///   (splitting homographs by `(lemma, coarseSenseId)`, merging repeated senses
///   and repeated null-sense occurrences).
/// - Skipped entries (punctuation, numbers, SFX tags, pack interjections) are omitted.
/// - Masked non-skipped entries are retained as manual-only rows (deduped by
///   `lemma` and excluded when that lemma already has a revealed row) so the
///   manual word list remains accessible without leaking any blind gloss.
List<SentenceStudyWordRow> buildSentenceStudyWordRows(
  CueGlossSnapshot snapshot,
) {
  final revealed = snapshot.deduplicatedStudyEntries();
  final rows = <SentenceStudyWordRow>[];
  final revealedLemmas = <String>{};

  for (final entry in revealed) {
    if (entry.lemma.isEmpty) continue;
    revealedLemmas.add(entry.lemma);
    rows.add(
      SentenceStudyWordRow(
        lemma: entry.lemma,
        cefrLabel: entry.layer0Difficulty?.label,
        snapshotEntry: entry,
        firstUtf16Start: entry.key.utf16Span.start,
      ),
    );
  }

  final seenManualLemmas = <String>{};
  for (final entry in snapshot.entries) {
    if (entry.isSkipped || entry.isRevealed) continue;
    if (entry.lemma.isEmpty) continue;
    if (revealedLemmas.contains(entry.lemma)) continue;
    if (!seenManualLemmas.add(entry.lemma)) continue;
    rows.add(
      SentenceStudyWordRow(
        lemma: entry.lemma,
        cefrLabel: entry.layer0Difficulty?.label,
        snapshotEntry: null,
        firstUtf16Start: entry.key.utf16Span.start,
      ),
    );
  }

  rows.sort((a, b) => a.firstUtf16Start.compareTo(b.firstUtf16Start));
  return List<SentenceStudyWordRow>.unmodifiable(rows);
}

/// Builds a collision-free key suffix distinguishing repeated occurrences of
/// the same surface word inside one subtitle cue.
String blindGlossTokenKeySuffix(
  CueGlossTokenSnapshot entry,
  String normalizedFallback,
) {
  final label = entry.lemma.isNotEmpty ? entry.lemma : normalizedFallback;
  return '${label}_${entry.key.occurrenceIndex}';
}
