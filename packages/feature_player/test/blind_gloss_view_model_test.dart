import 'package:core_foundation/core_foundation.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

LanguageResourcePackAvailability _makeAvailablePack({
  StudyLibraryId studyLanguage = StudyLibraryId.en,
  String version = '1.0.0',
  String glossLanguage = 'zh-CN',
}) {
  final manifest = LanguageResourcePackManifest.create(
    studyLanguage: studyLanguage,
    packId: '${studyLanguage.value}-pack',
    version: version,
    glossLanguage: LanguageTag(glossLanguage),
    noticeSha256: 'a' * 64,
    fileSha256s: <String, String>{
      LanguageResourcePackManifest.filterDataFileName: 'b' * 64,
    },
    expandedBytes: 128,
  ).valueOrNull!;
  return LanguageResourcePackAvailability.available(manifest: manifest);
}

PlayerLaunchRequest _makeRequest({
  bool mismatch = false,
  String? primaryTrackBindingId = 'bind-1',
  String? effectiveSubtitleDigest = 'digest-1',
  List<PlayerCueItem> cues = const <PlayerCueItem>[
    PlayerCueItem(
      index: 0,
      startMs: 0,
      endMs: 3000,
      text: 'Read a book and book a room.',
    ),
  ],
}) {
  return PlayerLaunchRequest(
    mediaId: 'm-1',
    title: 'Test',
    sourceScheme: 'local',
    sourceUri: '/tmp/test.mp4',
    primaryLanguageCode: mismatch ? 'es' : 'en',
    primaryTrackBindingId: primaryTrackBindingId,
    effectiveSubtitleDigest: effectiveSubtitleDigest,
    primaryLanguageMatchStatus: mismatch
        ? SubtitleLanguageMatchStatus.mismatch
        : SubtitleLanguageMatchStatus.matched,
    cues: cues,
  );
}

CueGlossTokenSnapshot _makeToken({
  required SubtitleRevision rev,
  required String cueId,
  required int occurrenceIndex,
  required int start,
  required int end,
  required String surface,
  required String lemma,
  String? pos,
  required List<int> tokenIndices,
  required BlindRevealDecision decision,
  required PersonalFamiliarityState familiarity,
  ObjectiveCefrLevel? layer0Difficulty,
  CoarseSense? coarseSense,
}) {
  return CueGlossTokenSnapshot.create(
    key: CueGlossEntryKey.create(
      subtitleRevision: rev,
      cueId: cueId,
      occurrenceIndex: occurrenceIndex,
      utf16Span: Utf16Span.create(start: start, end: end).valueOrNull!,
    ).valueOrNull!,
    surface: surface,
    lemma: lemma,
    pos: pos,
    tokenIndices: tokenIndices,
    decision: decision,
    familiarity: familiarity,
    layer0Difficulty: layer0Difficulty,
    coarseSense: coarseSense,
  ).valueOrNull!;
}

void main() {
  group('formatBlindGlossCueId', () {
    test('formats deterministic cue ids matching pre-analyzer storage', () {
      expect(formatBlindGlossCueId(0), 'cue-0');
      expect(formatBlindGlossCueId(42), 'cue-42');
    });
  });

  group('resolvePlayerSubtitleRevision', () {
    test('returns 6-tuple revision only when all preconditions hold', () {
      final rev = resolvePlayerSubtitleRevision(
        request: _makeRequest(),
        studyLanguage: StudyLibraryId.en,
        glossLanguage: LanguageTag('zh-CN'),
        packAvailability: _makeAvailablePack(),
      );

      expect(rev, isNotNull);
      expect(rev!.studyLanguage, StudyLibraryId.en);
      expect(rev.mediaId, 'm-1');
      expect(rev.primaryTrackBindingId, 'bind-1');
      expect(rev.effectiveSubtitleDigest, 'digest-1');
      expect(rev.glossLanguage, LanguageTag('zh-CN'));
      expect(rev.activeResourcePackVersion, '1.0.0');
    });

    test('fails closed to null on mismatch, unavailable pack, gloss drift, or missing digest', () {
      expect(
        resolvePlayerSubtitleRevision(
          request: _makeRequest(mismatch: true),
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packAvailability: _makeAvailablePack(),
        ),
        isNull,
      );
      expect(
        resolvePlayerSubtitleRevision(
          request: _makeRequest(),
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packAvailability: const LanguageResourcePackAvailability.unavailable(
            studyLanguage: StudyLibraryId.en,
            reason: ResourceUnavailableReason.packMissing,
          ),
        ),
        isNull,
      );
      expect(
        resolvePlayerSubtitleRevision(
          request: _makeRequest(),
          studyLanguage: StudyLibraryId.es,
          glossLanguage: LanguageTag('zh-CN'),
          packAvailability: _makeAvailablePack(studyLanguage: StudyLibraryId.en),
        ),
        isNull,
      );
      expect(
        resolvePlayerSubtitleRevision(
          request: _makeRequest(),
          studyLanguage: StudyLibraryId.en,
          glossLanguage: null,
          packAvailability: _makeAvailablePack(),
        ),
        isNull,
      );
      expect(
        resolvePlayerSubtitleRevision(
          request: _makeRequest(),
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('ja'),
          packAvailability: _makeAvailablePack(glossLanguage: 'zh-CN'),
        ),
        isNull,
      );
      expect(
        resolvePlayerSubtitleRevision(
          request: _makeRequest(primaryTrackBindingId: '   '),
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packAvailability: _makeAvailablePack(),
        ),
        isNull,
      );
      expect(
        resolvePlayerSubtitleRevision(
          request: _makeRequest(effectiveSubtitleDigest: null),
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packAvailability: _makeAvailablePack(),
        ),
        isNull,
      );
    });
  });

  group('matchCueGlossEntriesForChunks', () {
    test('aligns homographs and phrase spans strictly by UTF-16 offset without duplicating phrases', () {
      const cueText = 'Read a "book!" and book, then look up.';
      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-1',
        primaryTrackBindingId: 'bind-1',
        effectiveSubtitleDigest: 'digest-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: '1.0.0',
      ).valueOrNull!;
      final nounBook = CoarseSense.create(
        senseId: 'cs:book:n:1',
        lemma: 'book',
        pos: 'n',
        shortGloss: '书',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;
      final verbBook = CoarseSense.create(
        senseId: 'cs:book:v:2',
        lemma: 'book',
        pos: 'v',
        shortGloss: '预订',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;
      final lookUp = CoarseSense.create(
        senseId: 'cs:look-up:v:1',
        lemma: 'look up',
        pos: 'v',
        shortGloss: '查阅',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;

      final book0Start = cueText.indexOf('book');
      final book1Start = cueText.indexOf('book', book0Start + 4);
      final lookUpStart = cueText.indexOf('look up');

      final snapshot = CueGlossSnapshot.create(
        subtitleRevision: rev,
        cueId: 'cue-0',
        computedAtMs: 1,
        entries: <CueGlossTokenSnapshot>[
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 0,
            start: 0,
            end: 4,
            surface: 'Read',
            lemma: 'read',
            pos: 'v',
            tokenIndices: const <int>[0],
            decision: BlindRevealDecision.maskedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
            layer0Difficulty: ObjectiveCefrLevel.a1,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 0,
            start: book0Start,
            end: book0Start + 4,
            surface: 'book',
            lemma: 'book',
            pos: 'n',
            tokenIndices: const <int>[2],
            decision: BlindRevealDecision.revealedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
            layer0Difficulty: ObjectiveCefrLevel.b2,
            coarseSense: nounBook,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 1,
            start: book1Start,
            end: book1Start + 4,
            surface: 'book',
            lemma: 'book',
            pos: 'v',
            tokenIndices: const <int>[4],
            decision: BlindRevealDecision.revealedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
            layer0Difficulty: ObjectiveCefrLevel.b2,
            coarseSense: verbBook,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 0,
            start: lookUpStart,
            end: lookUpStart + 7,
            surface: 'look up',
            lemma: 'look up',
            pos: 'v',
            tokenIndices: const <int>[6, 7],
            decision: BlindRevealDecision.revealedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
            coarseSense: lookUp,
          ),
        ],
      ).valueOrNull!;

      // Chunks: 0=Read, 1=a, 2="book!", 3=and, 4=book,, 5=then, 6=look, 7=up.
      final matched = matchCueGlossEntriesForChunks(
        text: cueText,
        snapshot: snapshot,
      );
      expect(matched, hasLength(8));
      expect(matched[0]?.decision, BlindRevealDecision.maskedByLayer0);
      expect(matched[1], isNull);
      expect(matched[2]?.shortGloss, '书');
      expect(matched[2]?.key.occurrenceIndex, 0);
      expect(matched[3], isNull);
      expect(matched[4]?.shortGloss, '预订');
      expect(matched[4]?.key.occurrenceIndex, 1);
      expect(matched[5], isNull);
      expect(matched[6]?.shortGloss, '查阅');
      expect(matched[7], isNull);
    });

    test('returns empty list when snapshot is null', () {
      expect(
        matchCueGlossEntriesForChunks(text: 'Hello world', snapshot: null),
        isEmpty,
      );
    });
  });

  group('buildSentenceStudyWordRows', () {
    test('splits homographs by (lemma, senseId), merges same sense and null-sense, skips filtered, preserves masked manual rows', () {
      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-1',
        primaryTrackBindingId: 'bind-1',
        effectiveSubtitleDigest: 'digest-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: '1.0.0',
      ).valueOrNull!;
      final nounBook = CoarseSense.create(
        senseId: 'cs:book:n:1',
        lemma: 'book',
        pos: 'n',
        shortGloss: '书',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;
      final verbBook = CoarseSense.create(
        senseId: 'cs:book:v:2',
        lemma: 'book',
        pos: 'v',
        shortGloss: '预订',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;

      final snapshot = CueGlossSnapshot.create(
        subtitleRevision: rev,
        cueId: 'cue-0',
        computedAtMs: 1,
        entries: <CueGlossTokenSnapshot>[
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 0,
            start: 0,
            end: 3,
            surface: 'Hmm',
            lemma: 'hmm',
            tokenIndices: const <int>[0],
            decision: BlindRevealDecision.skippedFiltered,
            familiarity: PersonalFamiliarityState.unknown,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 0,
            start: 4,
            end: 8,
            surface: 'read',
            lemma: 'read',
            pos: 'v',
            tokenIndices: const <int>[1],
            decision: BlindRevealDecision.maskedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
            layer0Difficulty: ObjectiveCefrLevel.a1,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 0,
            start: 9,
            end: 13,
            surface: 'book',
            lemma: 'book',
            pos: 'n',
            tokenIndices: const <int>[2],
            decision: BlindRevealDecision.revealedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
            layer0Difficulty: ObjectiveCefrLevel.b2,
            coarseSense: nounBook,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 1,
            start: 14,
            end: 18,
            surface: 'book',
            lemma: 'book',
            pos: 'v',
            tokenIndices: const <int>[3],
            decision: BlindRevealDecision.revealedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
            coarseSense: verbBook,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 2,
            start: 19,
            end: 23,
            surface: 'book',
            lemma: 'book',
            pos: 'n',
            tokenIndices: const <int>[4],
            decision: BlindRevealDecision.revealedLearning,
            familiarity: PersonalFamiliarityState.learning,
            coarseSense: nounBook,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 0,
            start: 24,
            end: 31,
            surface: 'mystery',
            lemma: 'mystery',
            tokenIndices: const <int>[5],
            decision: BlindRevealDecision.revealedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
          ),
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 1,
            start: 32,
            end: 39,
            surface: 'mystery',
            lemma: 'mystery',
            tokenIndices: const <int>[6],
            decision: BlindRevealDecision.revealedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
          ),
          // Masked duplicate of already-revealed lemma should not duplicate.
          _makeToken(
            rev: rev,
            cueId: 'cue-0',
            occurrenceIndex: 3,
            start: 40,
            end: 44,
            surface: 'book',
            lemma: 'book',
            tokenIndices: const <int>[7],
            decision: BlindRevealDecision.maskedMastered,
            familiarity: PersonalFamiliarityState.mastered,
          ),
        ],
      ).valueOrNull!;

      final rows = buildSentenceStudyWordRows(snapshot);
      expect(rows.map((r) => (r.lemma, r.senseId, r.snapshotEntry?.shortGloss, r.cefrLabel)), [
        ('read', null, null, 'A1'),
        ('book', 'cs:book:n:1', '书', 'B2'),
        ('book', 'cs:book:v:2', '预订', null),
        ('mystery', null, null, null),
      ]);
      expect(rows[0].snapshotEntry, isNull); // manual-only row for masked word
      expect(rows[1].snapshotEntry, isNotNull);
      expect(rows[2].snapshotEntry, isNotNull);
      expect(rows[3].snapshotEntry, isNotNull); // revealed Tier-3 blank
      expect(rows[3].snapshotEntry!.shortGloss, isNull);
    });
  });
}
