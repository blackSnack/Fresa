import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('ObjectiveCefrLevel & familiarity enums', () {
    test('parses valid CEFR levels strictly and returns null on unknown input',
        () {
      expect(ObjectiveCefrLevel.tryParse('a1'), ObjectiveCefrLevel.a1);
      expect(ObjectiveCefrLevel.tryParse(' B2 '), ObjectiveCefrLevel.b2);
      expect(ObjectiveCefrLevel.tryParse('C2'), ObjectiveCefrLevel.c2);
      expect(ObjectiveCefrLevel.tryParse('Z9'), isNull);
      expect(ObjectiveCefrLevel.tryParse(''), isNull);
      expect(ObjectiveCefrLevel.tryParse(null), isNull);
    });

    test(
        'PersonalFamiliarityState and FamiliaritySource forbid non-learning sources',
        () {
      expect(
        PersonalFamiliarityState.values.map((v) => v.dbValue).toList(),
        <String>['unknown', 'learning', 'mastered'],
      );
      expect(
        FamiliaritySource.values.map((v) => v.dbValue).toList(),
        <String>['user_explicit', 'card_created', 'fsrs_review', 'dictation'],
      );
      expect(FamiliaritySource.tryParse('cefr_auto'), isNull);
      expect(FamiliaritySource.tryParse('layer0'), isNull);
      expect(PersonalFamiliarityState.tryParse('mastered'),
          PersonalFamiliarityState.mastered);
      expect(PersonalFamiliarityState.tryParse('known'), isNull);
    });
  });

  group('CoarseSense', () {
    test(
        'keeps objectiveLevel null by default and preserves headwordDisplay casing',
        () {
      final res = CoarseSense.create(
        senseId: 'cs-v1:hmm:n:0123456789abcdef',
        lemma: 'HMM',
        pos: 'N',
        shortGloss: '隐马尔可夫模型',
        glossLanguage: LanguageTag('zh-CN'),
        headwordDisplay: 'HMM',
        sourceSynsetIds: <String>['00000001-n'],
      );

      expect(res.isOk, isTrue);
      final sense = res.valueOrNull!;
      expect(sense.lemma, 'hmm');
      expect(sense.pos, 'n');
      expect(sense.headwordDisplay, 'HMM');
      expect(sense.objectiveLevel, isNull);
      expect(sense.sourceSynsetIds, <String>['00000001-n']);
      expect(() => sense.sourceSynsetIds.add('x'), throwsUnsupportedError);

      final roundtrip = CoarseSense.fromJson(sense.toJson());
      expect(roundtrip.isOk, isTrue);
      expect(roundtrip.valueOrNull, equals(sense));
    });

    test('rejects empty senseId, lemma, pos, or shortGloss', () {
      final res = CoarseSense.create(
        senseId: ' ',
        lemma: 'book',
        pos: 'n',
        shortGloss: '书',
        glossLanguage: LanguageTag('zh-CN'),
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
    });
  });

  group('SubtitleRevision (6-tuple)', () {
    test('changes canonicalKey whenever any of the 6 tuple fields changes', () {
      final base = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'media-1',
        primaryTrackBindingId: 'bind-1',
        effectiveSubtitleDigest: 'digest-a',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: 'en-1.0.0',
      ).valueOrNull!;

      final variants = <SubtitleRevision>[
        SubtitleRevision.create(
          studyLanguage: StudyLibraryId.es,
          mediaId: 'media-1',
          primaryTrackBindingId: 'bind-1',
          effectiveSubtitleDigest: 'digest-a',
          glossLanguage: LanguageTag('zh-CN'),
          activeResourcePackVersion: 'en-1.0.0',
        ).valueOrNull!,
        SubtitleRevision.create(
          studyLanguage: StudyLibraryId.en,
          mediaId: 'media-2',
          primaryTrackBindingId: 'bind-1',
          effectiveSubtitleDigest: 'digest-a',
          glossLanguage: LanguageTag('zh-CN'),
          activeResourcePackVersion: 'en-1.0.0',
        ).valueOrNull!,
        SubtitleRevision.create(
          studyLanguage: StudyLibraryId.en,
          mediaId: 'media-1',
          primaryTrackBindingId: 'bind-2',
          effectiveSubtitleDigest: 'digest-a',
          glossLanguage: LanguageTag('zh-CN'),
          activeResourcePackVersion: 'en-1.0.0',
        ).valueOrNull!,
        SubtitleRevision.create(
          studyLanguage: StudyLibraryId.en,
          mediaId: 'media-1',
          primaryTrackBindingId: 'bind-1',
          effectiveSubtitleDigest: 'digest-b',
          glossLanguage: LanguageTag('zh-CN'),
          activeResourcePackVersion: 'en-1.0.0',
        ).valueOrNull!,
        SubtitleRevision.create(
          studyLanguage: StudyLibraryId.en,
          mediaId: 'media-1',
          primaryTrackBindingId: 'bind-1',
          effectiveSubtitleDigest: 'digest-a',
          glossLanguage: LanguageTag('en-US'),
          activeResourcePackVersion: 'en-1.0.0',
        ).valueOrNull!,
        SubtitleRevision.create(
          studyLanguage: StudyLibraryId.en,
          mediaId: 'media-1',
          primaryTrackBindingId: 'bind-1',
          effectiveSubtitleDigest: 'digest-a',
          glossLanguage: LanguageTag('zh-CN'),
          activeResourcePackVersion: null,
        ).valueOrNull!,
      ];

      for (final variant in variants) {
        expect(variant, isNot(equals(base)));
        expect(variant.canonicalKey, isNot(equals(base.canonicalKey)));
      }

      // Delimiter collision safety: 'a|b' + 'c' vs 'a' + 'b|c'
      final r1 = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'a|b',
        primaryTrackBindingId: 'c',
        effectiveSubtitleDigest: 'd',
        glossLanguage: LanguageTag('zh'),
        activeResourcePackVersion: '1',
      ).valueOrNull!;
      final r2 = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'a',
        primaryTrackBindingId: 'b|c',
        effectiveSubtitleDigest: 'd',
        glossLanguage: LanguageTag('zh'),
        activeResourcePackVersion: '1',
      ).valueOrNull!;
      expect(r1.canonicalKey, isNot(equals(r2.canonicalKey)));

      final decoded = SubtitleRevision.fromJson(base.toJson());
      expect(decoded.valueOrNull, equals(base));
    });
  });

  group('CueGlossSnapshot indexing, multi-token span, and deduplication', () {
    test(
        'indexes same-spelling homographs by occurrenceIndex & utf16Span and deduplicates by (lemma, coarseSenseId)',
        () {
      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-1',
        primaryTrackBindingId: 'b-1',
        effectiveSubtitleDigest: 'sha-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: 'pack-1',
      ).valueOrNull!;

      final bookNounSense = CoarseSense.create(
        senseId: 'cs:book:n:1',
        lemma: 'book',
        pos: 'n',
        shortGloss: '书',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;
      final bookVerbSense = CoarseSense.create(
        senseId: 'cs:book:v:2',
        lemma: 'book',
        pos: 'v',
        shortGloss: '预订',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;
      final phraseSense = CoarseSense.create(
        senseId: 'cs:look-up:v:1',
        lemma: 'look up',
        pos: 'v',
        shortGloss: '查阅',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;

      final e1 = CueGlossTokenSnapshot.create(
        key: CueGlossEntryKey.create(
          subtitleRevision: rev,
          cueId: 'cue-1',
          occurrenceIndex: 0,
          utf16Span: Utf16Span.create(start: 2, end: 6).valueOrNull!,
        ).valueOrNull!,
        surface: 'book',
        lemma: 'book',
        pos: 'n',
        tokenIndices: const <int>[1],
        decision: BlindRevealDecision.revealedByLayer0,
        familiarity: PersonalFamiliarityState.unknown,
        layer0Difficulty: ObjectiveCefrLevel.b2,
        coarseSense: bookNounSense,
      ).valueOrNull!;

      final e2 = CueGlossTokenSnapshot.create(
        key: CueGlossEntryKey.create(
          subtitleRevision: rev,
          cueId: 'cue-1',
          occurrenceIndex: 1,
          utf16Span: Utf16Span.create(start: 15, end: 19).valueOrNull!,
        ).valueOrNull!,
        surface: 'book',
        lemma: 'book',
        pos: 'v',
        tokenIndices: const <int>[4],
        decision: BlindRevealDecision.revealedByLayer0,
        familiarity: PersonalFamiliarityState.unknown,
        layer0Difficulty: ObjectiveCefrLevel.b2,
        coarseSense: bookVerbSense,
      ).valueOrNull!;

      // Repeated noun sense should merge in deduplicatedStudyEntries()
      final e3 = CueGlossTokenSnapshot.create(
        key: CueGlossEntryKey.create(
          subtitleRevision: rev,
          cueId: 'cue-1',
          occurrenceIndex: 2,
          utf16Span: Utf16Span.create(start: 25, end: 29).valueOrNull!,
        ).valueOrNull!,
        surface: 'book',
        lemma: 'book',
        pos: 'n',
        tokenIndices: const <int>[6],
        decision: BlindRevealDecision.revealedLearning,
        familiarity: PersonalFamiliarityState.learning,
        coarseSense: bookNounSense,
      ).valueOrNull!;

      // Reserved multi-token span
      final e4 = CueGlossTokenSnapshot.create(
        key: CueGlossEntryKey.create(
          subtitleRevision: rev,
          cueId: 'cue-1',
          occurrenceIndex: 0,
          utf16Span: Utf16Span.create(start: 35, end: 42).valueOrNull!,
        ).valueOrNull!,
        surface: 'look up',
        lemma: 'look up',
        pos: 'v',
        tokenIndices: const <int>[8, 9],
        decision: BlindRevealDecision.revealedByLayer0,
        familiarity: PersonalFamiliarityState.unknown,
        coarseSense: phraseSense,
      ).valueOrNull!;

      // Masked entry must carry null coarseSense
      final maskedRes = CueGlossTokenSnapshot.create(
        key: CueGlossEntryKey.create(
          subtitleRevision: rev,
          cueId: 'cue-1',
          occurrenceIndex: 0,
          utf16Span: Utf16Span.create(start: 0, end: 1).valueOrNull!,
        ).valueOrNull!,
        surface: 'a',
        lemma: 'a',
        tokenIndices: const <int>[0],
        decision: BlindRevealDecision.maskedByLayer0,
        familiarity: PersonalFamiliarityState.unknown,
        layer0Difficulty: ObjectiveCefrLevel.a1,
        coarseSense: bookNounSense,
      );
      expect(maskedRes.isErr, isTrue);

      final snapshot = CueGlossSnapshot.create(
        subtitleRevision: rev,
        cueId: 'cue-1',
        entries: <CueGlossTokenSnapshot>[e1, e2, e3, e4],
        computedAtMs: 1234567890,
      ).valueOrNull!;

      expect(
        snapshot
            .entryAt(
              occurrenceIndex: 0,
              utf16Span: Utf16Span.create(start: 2, end: 6).valueOrNull!,
            )
            ?.shortGloss,
        '书',
      );
      expect(
        snapshot
            .entryAt(
              occurrenceIndex: 1,
              utf16Span: Utf16Span.create(start: 15, end: 19).valueOrNull!,
            )
            ?.shortGloss,
        '预订',
      );
      expect(e4.isMultiTokenSpan, isTrue);

      final dedup = snapshot.deduplicatedStudyEntries();
      expect(dedup, hasLength(3));
      expect(dedup[0].coarseSense?.senseId, 'cs:book:n:1');
      expect(dedup[1].coarseSense?.senseId, 'cs:book:v:2');
      expect(dedup[2].coarseSense?.senseId, 'cs:look-up:v:1');

      // Layer 0 difficulty never leaks into coarseSense.objectiveLevel
      expect(e1.layer0Difficulty, ObjectiveCefrLevel.b2);
      expect(e1.coarseSense?.objectiveLevel, isNull);

      final decoded = CueGlossSnapshot.fromJson(snapshot.toJson());
      expect(decoded.isOk, isTrue);
      expect(decoded.valueOrNull, equals(snapshot));
    });

    test(
        'deduplicates revealed null-sense entries by lemma without swallowing distinct sense',
        () {
      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-1',
        primaryTrackBindingId: 'b-1',
        effectiveSubtitleDigest: 'sha-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: 'pack-1',
      ).valueOrNull!;
      final sense = CoarseSense.create(
        senseId: 'cs:run:v:1',
        lemma: 'run',
        pos: 'v',
        shortGloss: '跑',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;

      CueGlossTokenSnapshot makeEntry(int occ, int start, CoarseSense? s) =>
          CueGlossTokenSnapshot.create(
            key: CueGlossEntryKey.create(
              subtitleRevision: rev,
              cueId: 'cue-2',
              occurrenceIndex: occ,
              utf16Span:
                  Utf16Span.create(start: start, end: start + 3).valueOrNull!,
            ).valueOrNull!,
            surface: 'run',
            lemma: 'run',
            tokenIndices: <int>[occ],
            decision: BlindRevealDecision.revealedByLayer0,
            familiarity: PersonalFamiliarityState.unknown,
            coarseSense: s,
          ).valueOrNull!;

      final snapshot = CueGlossSnapshot.create(
        subtitleRevision: rev,
        cueId: 'cue-2',
        entries: <CueGlossTokenSnapshot>[
          makeEntry(0, 0, null),
          makeEntry(1, 5, null),
          makeEntry(2, 10, sense),
        ],
        computedAtMs: 1,
      ).valueOrNull!;

      final dedup = snapshot.deduplicatedStudyEntries();
      expect(dedup, hasLength(2));
      expect(dedup[0].coarseSense, isNull);
      expect(dedup[1].coarseSense?.senseId, 'cs:run:v:1');
    });

    test(
        'rejects duplicate (occurrenceIndex, utf16Span) keys or mismatched cueId',
        () {
      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-1',
        primaryTrackBindingId: 'b-1',
        effectiveSubtitleDigest: 'sha-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: 'pack-1',
      ).valueOrNull!;
      final span = Utf16Span.create(start: 0, end: 4).valueOrNull!;
      final entry = CueGlossTokenSnapshot.create(
        key: CueGlossEntryKey.create(
          subtitleRevision: rev,
          cueId: 'cue-1',
          occurrenceIndex: 0,
          utf16Span: span,
        ).valueOrNull!,
        surface: 'test',
        lemma: 'test',
        tokenIndices: const <int>[0],
        decision: BlindRevealDecision.revealedByLayer0,
        familiarity: PersonalFamiliarityState.unknown,
      ).valueOrNull!;

      expect(
        CueGlossSnapshot.create(
          subtitleRevision: rev,
          cueId: 'cue-1',
          entries: <CueGlossTokenSnapshot>[entry, entry],
          computedAtMs: 1,
        ).isErr,
        isTrue,
      );
      expect(
        CueGlossSnapshot.create(
          subtitleRevision: rev,
          cueId: 'cue-other',
          entries: <CueGlossTokenSnapshot>[entry],
          computedAtMs: 1,
        ).isErr,
        isTrue,
      );
    });

    test(
        'rejects invalid (decision, familiarity, layer0Difficulty) pairings and out-of-bounds cue spans',
        () {
      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-1',
        primaryTrackBindingId: 'b-1',
        effectiveSubtitleDigest: 'sha-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: 'pack-1',
      ).valueOrNull!;
      final key = CueGlossEntryKey.create(
        subtitleRevision: rev,
        cueId: 'cue-inv',
        occurrenceIndex: 0,
        utf16Span: Utf16Span.create(start: 0, end: 4).valueOrNull!,
      ).valueOrNull!;

      expect(
        CueGlossTokenSnapshot.create(
          key: key,
          surface: 'word',
          lemma: 'word',
          tokenIndices: const <int>[0],
          decision: BlindRevealDecision.maskedMastered,
          familiarity: PersonalFamiliarityState.unknown,
        ).isErr,
        isTrue,
      );
      expect(
        CueGlossTokenSnapshot.create(
          key: key,
          surface: 'word',
          lemma: 'word',
          tokenIndices: const <int>[0],
          decision: BlindRevealDecision.revealedLearning,
          familiarity: PersonalFamiliarityState.unknown,
        ).isErr,
        isTrue,
      );
      expect(
        CueGlossTokenSnapshot.create(
          key: key,
          surface: 'word',
          lemma: 'word',
          tokenIndices: const <int>[0],
          decision: BlindRevealDecision.maskedByLayer0,
          familiarity: PersonalFamiliarityState.unknown,
        ).isErr,
        isTrue,
      );
      expect(
        CueGlossTokenSnapshot.create(
          key: key,
          surface: 'word',
          lemma: 'word',
          tokenIndices: const <int>[0],
          decision: BlindRevealDecision.revealedByLayer0,
          familiarity: PersonalFamiliarityState.learning,
        ).isErr,
        isTrue,
      );

      final outOfBoundsTok = CueTokenInput.create(
        tokenIndex: 0,
        occurrenceIndex: 0,
        surface: 'hello',
        utf16Span: Utf16Span.create(start: 0, end: 5).valueOrNull!,
      ).valueOrNull!;
      expect(
        CueGlossRequest.create(
          subtitleRevision: rev,
          cueId: 'cue-oob',
          cueText: 'hi',
          userLevel: ObjectiveCefrLevel.b1,
          tokens: <CueTokenInput>[outOfBoundsTok],
        ).isErr,
        isTrue,
      );
    });
  });

  group('LanguageResourcePackManifest & LanguageFilterPackData contracts', () {
    const validShaA =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const validShaB =
        'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

    test(
        'round-trips LanguageResourcePackManifest through JSON with schemaVersion 1',
        () {
      final manifestRes = LanguageResourcePackManifest.create(
        studyLanguage: StudyLibraryId.en,
        packId: 'en-tier1-base',
        version: '1.0.0',
        glossLanguage: LanguageTag('zh-CN'),
        noticeSha256: validShaA,
        fileSha256s: const <String, String>{
          'filter_data.json': validShaB,
          'data/tier1.bin': validShaA,
        },
        expandedBytes: 2048,
      );
      expect(manifestRes.isOk, isTrue);
      final manifest = manifestRes.valueOrNull!;

      final json = manifest.toJson();
      expect(json['schemaVersion'], 1);
      final restored = LanguageResourcePackManifest.fromJson(json);
      expect(restored.isOk, isTrue);
      expect(restored.valueOrNull, equals(manifest));

      final badSchema = Map<String, dynamic>.from(json)..['schemaVersion'] = 99;
      expect(LanguageResourcePackManifest.fromJson(badSchema).isErr, isTrue);

      final missingSchema = Map<String, dynamic>.from(json)
        ..remove('schemaVersion');
      expect(
          LanguageResourcePackManifest.fromJson(missingSchema).isErr, isTrue);

      final missingFields = Map<String, dynamic>.from(json)
        ..remove('noticeSha256');
      expect(
          LanguageResourcePackManifest.fromJson(missingFields).isErr, isTrue);
    });

    test(
        'rejects unsafe, traversal, backslash, reserved, and colliding manifest paths',
        () {
      final badPaths = <String>[
        '',
        '   ',
        '/etc/passwd',
        '../outside.bin',
        'sub/../../outside.bin',
        './filter_data.json',
        'sub//file.bin',
        r'sub\file.bin',
        'C:/Windows/file.bin',
        'bad\x00name.bin',
        'manifest.json',
        'Manifest.JSON',
        'NOTICE',
        'notice',
        'trailing/',
        'sub/.',
        'sub/..',
        'CON',
        'sub/nul.txt',
        'com1.bin',
        'lpt9',
        'foo.',
        'sub/bar ',
        'bad*name.bin',
        'bad?name.bin',
        'bad<name>.bin',
        'bad|name.bin',
        'bad"name.bin',
      ];
      for (final badPath in badPaths) {
        final res = LanguageResourcePackManifest.create(
          studyLanguage: StudyLibraryId.en,
          packId: 'en-test',
          version: '1.0.0',
          glossLanguage: LanguageTag('zh-CN'),
          noticeSha256: validShaA,
          fileSha256s: <String, String>{badPath: validShaB},
          expandedBytes: 100,
        );
        expect(res.isErr, isTrue, reason: 'Should reject path "$badPath"');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      }

      // Case-insensitive collision between two entries in fileSha256s.
      final dup = LanguageResourcePackManifest.create(
        studyLanguage: StudyLibraryId.en,
        packId: 'en-test',
        version: '1.0.0',
        glossLanguage: LanguageTag('zh-CN'),
        noticeSha256: validShaA,
        fileSha256s: const <String, String>{
          'data/File.bin': validShaA,
          'data/file.bin': validShaB,
        },
        expandedBytes: 100,
      );
      expect(dup.isErr, isTrue);
    });

    test(
        'round-trips LanguageFilterPackData through JSON and rejects bad payloads',
        () {
      final filterData = LanguageFilterPackData.create(
        studyLanguage: StudyLibraryId.en,
        filterWords: const <String>['Hmm', 'uh'],
        abbreviationExclusions: const <String>['e.g.', 'Mr.'],
        uppercaseTechnicalAcronyms: const <String>['HMM', 'CPU'],
        functionPosTags: const <String>['DET', 'ADP'],
      );
      final json = filterData.toJson();
      final restored = LanguageFilterPackData.fromJson(json);
      expect(restored.isOk, isTrue);
      expect(restored.valueOrNull, equals(filterData));

      final mismatch = LanguageFilterPackData.fromJson(
        json,
        expectedStudyLanguage: StudyLibraryId.es,
      );
      expect(mismatch.isErr, isTrue);

      final badList = Map<String, dynamic>.from(json)
        ..['filterWords'] = <dynamic>['ok', 123];
      expect(LanguageFilterPackData.fromJson(badList).isErr, isTrue);
    });
  });

  group('BlindGlossDiagnosticSummary (Ref #315)', () {
    test('formats idle summary with explicit zero counters', () {
      const summary = BlindGlossDiagnosticSummary.idle();
      expect(summary.glossRevision, isNull);
      expect(summary.status, BlindGlossRunStatus.idle);
      expect(summary.hydrated, 0);
      expect(summary.recomputed, 0);
      expect(summary.failed, 0);
      expect(summary.lastErrorCode, isNull);
      expect(
        summary.toDiagnosticLine(),
        equals(
          'blind_gloss glossRevision=none status=idle '
          'hydrated=0 recomputed=0 failed=0',
        ),
      );
    });

    test('formats hydration and error summaries with value equality', () {
      const completed = BlindGlossDiagnosticSummary(
        glossRevision:
            'v2|mode=enhanced|pack=en-pack-1.0|adapter=en-blind-v2|lvl=A1',
        status: BlindGlossRunStatus.completed,
        hydrated: 4,
        recomputed: 2,
        failed: 0,
      );
      expect(
        completed.toDiagnosticLine(),
        equals(
          'blind_gloss glossRevision=v2|mode=enhanced|pack=en-pack-1.0|adapter=en-blind-v2|lvl=A1 '
          'status=completed hydrated=4 recomputed=2 failed=0',
        ),
      );
      expect(
        completed,
        equals(
          const BlindGlossDiagnosticSummary(
            glossRevision:
                'v2|mode=enhanced|pack=en-pack-1.0|adapter=en-blind-v2|lvl=A1',
            status: BlindGlossRunStatus.completed,
            hydrated: 4,
            recomputed: 2,
            failed: 0,
          ),
        ),
      );

      const failed = BlindGlossDiagnosticSummary(
        glossRevision: 'v2|mode=basic|adapter=en-blind-v2|lvl=A1',
        status: BlindGlossRunStatus.failed,
        recomputed: 1,
        failed: 2,
        lastErrorCode: EchoErrorCode.storageError,
      );
      expect(failed.toDiagnosticLine(), contains('status=failed'));
      expect(failed.toDiagnosticLine(), contains('failed=2'));
      expect(failed.toDiagnosticLine(), contains('lastError=storageError'));
    });
  });
}
