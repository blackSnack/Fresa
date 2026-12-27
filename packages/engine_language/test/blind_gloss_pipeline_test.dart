import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

final class _SpyDictionaryPort implements DictionaryPort {
  int callCount = 0;

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) =>
      Ok<String, EchoError>(surfaceWord.trim().toLowerCase());

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    callCount++;
    return Ok<DictionaryEntryDetail?, EchoError>(
      DictionaryEntryDetail(
        lemma: surfaceWord.toLowerCase(),
        pos: 'n',
        ipaUk: '/test/',
        ipaUs: '/test/',
        meanings: const <String>['测试释义'],
        examples: const <String>[],
        sourceId: 'spy-legacy-dict',
      ),
    );
  }
}

final class _SpyLanguageResourcePackPort implements LanguageResourcePackPort {
  _SpyLanguageResourcePackPort({
    required this.availability,
    required this.filterData,
  });

  LanguageResourcePackAvailability availability;
  LanguageFilterPackData filterData;
  int inspectCalls = 0;
  int loadFilterCalls = 0;
  int uninstallCalls = 0;

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async {
    inspectCalls++;
    return Ok<LanguageResourcePackAvailability, EchoError>(availability);
  }

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async {
    loadFilterCalls++;
    return Ok<LanguageFilterPackData, EchoError>(filterData);
  }

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async {
    uninstallCalls++;
    return const Ok<void, EchoError>(null);
  }
}

final class _SpyLemmaDifficultyPort implements LemmaDifficultyPort {
  _SpyLemmaDifficultyPort(this.entries);

  final Map<(String, String), ObjectiveCefrLevel> entries;
  int callCount = 0;
  final List<(String lemma, String pos)> queries = <(String, String)>[];

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  }) async {
    callCount++;
    queries.add((lemma, pos));
    final level = entries[(lemma, pos)];
    if (level == null) return const Ok<LemmaDifficultyEntry?, EchoError>(null);
    return LemmaDifficultyEntry.create(
      lemma: lemma,
      pos: pos,
      level: level,
      sourceId: 'spy-layer0',
    ).map((e) => e);
  }
}

final class _SpySenseResolverPort implements ContextSenseResolverPort {
  _SpySenseResolverPort(this.resolver);

  final CoarseSense? Function(ContextSenseQuery query) resolver;
  int callCount = 0;
  final List<String> queriedLemmas = <String>[];

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async {
    callCount++;
    queriedLemmas.add(query.lemma);
    return Ok<CoarseSense?, EchoError>(resolver(query));
  }
}

SubtitleRevision _rev({
  StudyLibraryId lang = StudyLibraryId.en,
  String? packVersion = 'en-pack-1.0',
}) =>
    SubtitleRevision.create(
      studyLanguage: lang,
      mediaId: 'media-1',
      primaryTrackBindingId: 'bind-1',
      effectiveSubtitleDigest: 'digest-1',
      glossLanguage: LanguageTag('zh-CN'),
      activeResourcePackVersion: packVersion,
    ).valueOrNull!;

LanguageResourcePackManifest _manifest({
  StudyLibraryId lang = StudyLibraryId.en,
  String version = 'en-pack-1.0',
}) =>
    LanguageResourcePackManifest.create(
      studyLanguage: lang,
      packId: '${lang.value}-semantic-pack',
      version: version,
      glossLanguage: LanguageTag('zh-CN'),
      noticeSha256: 'a' * 64,
      fileSha256s: <String, String>{'filter.json': 'b' * 64},
      expandedBytes: 1024,
    ).valueOrNull!;

CueTokenInput _tok({
  required int index,
  int occurrence = 0,
  required String surface,
  required int start,
  String? pos,
  String? lemma,
  List<int>? spanIndices,
}) =>
    CueTokenInput.create(
      tokenIndex: index,
      occurrenceIndex: occurrence,
      surface: surface,
      utf16Span: Utf16Span.create(start: start, end: start + surface.length)
          .valueOrNull!,
      pos: pos,
      lemma: lemma,
      spanTokenIndices: spanIndices,
    ).valueOrNull!;

CoarseSense _sense({
  required String id,
  required String lemma,
  required String pos,
  required String gloss,
  String? headwordDisplay,
}) =>
    CoarseSense.create(
      senseId: id,
      lemma: lemma,
      pos: pos,
      shortGloss: gloss,
      glossLanguage: LanguageTag('zh-CN'),
      headwordDisplay: headwordDisplay,
    ).valueOrNull!;

void main() {
  final lemmatizer = EnglishLemmatizer();

  group('4-step blind reveal priority & Layer 0 non-contamination', () {
    test('enforces step1 skip -> step2 mastered -> step3 learning -> step4 lemmatized layer0',
        () async {
      final packPort = _SpyLanguageResourcePackPort(
        availability:
            LanguageResourcePackAvailability.available(manifest: _manifest()),
        filterData: LanguageFilterPackData.create(
          studyLanguage: StudyLibraryId.en,
          filterWords: const <String>['uh', 'hmm'],
          abbreviationExclusions: const <String>['etc'],
          functionPosTags: const <String>['det'],
        ),
      );
      final difficultyPort = _SpyLemmaDifficultyPort(<(String, String), ObjectiveCefrLevel>{
        ('hide', 'v'): ObjectiveCefrLevel.a2, // <= B1 -> masked
        ('problem', 'n'): ObjectiveCefrLevel.b1, // <= B1 -> masked
        ('obscure', 'a'): ObjectiveCefrLevel.c1, // > B1 -> revealed
        ('book', 'n'): ObjectiveCefrLevel.a1, // overridden by learning!
        ('esoteric', 'a'): ObjectiveCefrLevel.c2, // overridden by mastered!
      });
      final senseResolver = _SpySenseResolverPort((q) {
        return switch ((q.lemma, q.pos)) {
          ('obscure', 'a') => _sense(
              id: 'cs:obscure:a:1',
              lemma: 'obscure',
              pos: 'a',
              gloss: '晦涩的',
            ),
          ('book', 'n') => _sense(
              id: 'cs:book:n:1',
              lemma: 'book',
              pos: 'n',
              gloss: '书',
            ),
          ('neologism', 'n') => _sense(
              id: 'cs:neologism:n:1',
              lemma: 'neologism',
              pos: 'n',
              gloss: '新词',
            ),
          _ => null,
        };
      });
      final pipeline = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort: difficultyPort,
        senseResolver: senseResolver,
        lemmatizer: (surface, {pos}) => lemmatizer.lemmatize(surface),
        clockMs: () => 42,
      );

      final request = CueGlossRequest.create(
        subtitleRevision: _rev(),
        cueId: 'cue-1',
        cueText: 'uh hiding problems obscure book esoteric neologism etc. [laughter] the',
        userLevel: ObjectiveCefrLevel.b1,
        tokens: <CueTokenInput>[
          _tok(index: 0, surface: 'uh', start: 0, pos: 'int'),
          _tok(index: 1, surface: 'hiding', start: 3, pos: 'v'),
          _tok(index: 2, surface: 'problems', start: 10, pos: 'n'),
          _tok(index: 3, surface: 'obscure', start: 19, pos: 'a'),
          _tok(index: 4, surface: 'book', start: 27, pos: 'n'),
          _tok(index: 5, surface: 'esoteric', start: 32, pos: 'a'),
          _tok(index: 6, surface: 'neologism', start: 41, pos: 'n'),
          _tok(index: 7, surface: 'etc.', start: 51, pos: 'adv'),
          _tok(index: 8, surface: '[laughter]', start: 56),
          _tok(index: 9, surface: 'the', start: 67, pos: 'det'),
        ],
        familiarityByLemma: const <String, PersonalFamiliarityState>{
          'book': PersonalFamiliarityState.learning,
          'esoteric': PersonalFamiliarityState.mastered,
          'uh': PersonalFamiliarityState.learning, // Step 1 still wins!
        },
      ).valueOrNull!;

      final res = await pipeline.analyzeCue(request);
      expect(res.isOk, isTrue);
      final entries = res.valueOrNull!.entries;

      // Step 1 wins over learning familiarity
      expect(entries[0].decision, BlindRevealDecision.skippedFiltered);
      expect(entries[0].coarseSense, isNull);

      // Step 4 lemmatizes hiding -> hide (A2 <= B1 -> masked)
      expect(entries[1].lemma, 'hide');
      expect(entries[1].decision, BlindRevealDecision.maskedByLayer0);
      expect(entries[1].layer0Difficulty, ObjectiveCefrLevel.a2);
      expect(entries[1].coarseSense, isNull);

      // Step 4 lemmatizes problems -> problem (B1 <= B1 -> masked)
      expect(entries[2].lemma, 'problem');
      expect(entries[2].decision, BlindRevealDecision.maskedByLayer0);
      expect(entries[2].layer0Difficulty, ObjectiveCefrLevel.b1);
      expect(entries[2].coarseSense, isNull);

      // Step 4 reveals obscure (C1 > B1) without leaking layer0 into objectiveLevel!
      expect(entries[3].decision, BlindRevealDecision.revealedByLayer0);
      expect(entries[3].layer0Difficulty, ObjectiveCefrLevel.c1);
      expect(entries[3].coarseSense?.shortGloss, '晦涩的');
      expect(entries[3].coarseSense?.objectiveLevel, isNull);

      // Step 3 learning overrides A1 layer 0 while preserving explicit CEFR
      expect(entries[4].decision, BlindRevealDecision.revealedLearning);
      expect(entries[4].familiarity, PersonalFamiliarityState.learning);
      expect(entries[4].coarseSense?.shortGloss, '书');
      expect(entries[4].layer0Difficulty, ObjectiveCefrLevel.a1);

      // Step 2 mastered overrides C2 layer 0
      expect(entries[5].decision, BlindRevealDecision.maskedMastered);
      expect(entries[5].familiarity, PersonalFamiliarityState.mastered);
      expect(entries[5].coarseSense, isNull);
      expect(entries[5].layer0Difficulty, isNull);

      // Unlisted unknown word with no explicit CEFR level is never auto-displayed (ADR-0010 Q2)
      expect(entries[6].decision, BlindRevealDecision.maskedUnleveled);
      expect(entries[6].layer0Difficulty, isNull);
      expect(entries[6].coarseSense, isNull);

      // Abbreviation exclusion, SFX tag, and function POS tag skipped
      expect(entries[7].decision, BlindRevealDecision.skippedFiltered);
      expect(entries[8].decision, BlindRevealDecision.skippedFiltered);
      expect(entries[9].decision, BlindRevealDecision.skippedFiltered);
    });

    test('skips Layer 0 POS lookup when POS is absent and masks unleveled word without guessing (ADR-0010 Q2)', () async {
      final packPort = _SpyLanguageResourcePackPort(
        availability:
            LanguageResourcePackAvailability.available(manifest: _manifest()),
        filterData: const LanguageFilterPackData.empty(StudyLibraryId.en),
      );
      final difficultyPort = _SpyLemmaDifficultyPort(
        <(String, String), ObjectiveCefrLevel>{
          ('run', 'v'): ObjectiveCefrLevel.a1,
        },
      );
      final senseResolver = _SpySenseResolverPort((_) => null);
      final pipeline = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort: difficultyPort,
        senseResolver: senseResolver,
        lemmatizer: (surface, {pos}) => lemmatizer.lemmatize(surface),
      );

      final req = CueGlossRequest.create(
        subtitleRevision: _rev(),
        cueId: 'cue-nopos',
        cueText: 'run',
        userLevel: ObjectiveCefrLevel.c2,
        tokens: <CueTokenInput>[_tok(index: 0, surface: 'run', start: 0)],
      ).valueOrNull!;

      final res = await pipeline.analyzeCue(req);
      expect(res.isOk, isTrue);
      expect(difficultyPort.callCount, 0);
      expect(
        res.valueOrNull!.entries.single.decision,
        BlindRevealDecision.maskedUnleveled,
      );
      expect(res.valueOrNull!.entries.single.coarseSense, isNull);
    });
  });

  group('Two-layer data-driven filter & uppercase acronym guard', () {
    test('common layer filters only punctuation/numbers/emoji/SFX, not hardcoded English fillers',
        () {
      const emptyPack = LanguageFilterPackData.empty(StudyLibraryId.en);

      // Layer 1 always skips language-agnostic non-word tokens.
      expect(BlindTokenFilter.shouldSkip(surface: '...', packData: emptyPack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: '42', packData: emptyPack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: '3.14', packData: emptyPack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: '100%', packData: emptyPack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: '😀🔥', packData: emptyPack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: '[laughter]', packData: emptyPack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: '(sighs)', packData: emptyPack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: '♪music♪', packData: emptyPack), isTrue);

      // Zero hardcoded English interjections/abbreviations in common layer!
      expect(BlindTokenFilter.shouldSkip(surface: 'uh', packData: emptyPack), isFalse);
      expect(BlindTokenFilter.shouldSkip(surface: 'um', packData: emptyPack), isFalse);
      expect(BlindTokenFilter.shouldSkip(surface: 'Hmm', packData: emptyPack), isFalse);
      expect(BlindTokenFilter.shouldSkip(surface: 'etc.', packData: emptyPack), isFalse);

      // Once supplied by pack data, Layer 2 filters them cleanly.
      final packWithData = LanguageFilterPackData.create(
        studyLanguage: StudyLibraryId.en,
        filterWords: const <String>['uh', 'um', 'hmm'],
        abbreviationExclusions: const <String>['etc.'],
      );
      expect(BlindTokenFilter.shouldSkip(surface: 'uh', packData: packWithData), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: 'Hmm', packData: packWithData), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: 'etc.', packData: packWithData), isTrue);
    });

    test('prevents Hmm/hmm from matching ALL-CAPS acronym HMM while allowing HMM',
        () async {
      final packPort = _SpyLanguageResourcePackPort(
        availability:
            LanguageResourcePackAvailability.available(manifest: _manifest()),
        filterData: LanguageFilterPackData.create(
          studyLanguage: StudyLibraryId.en,
          // Intentionally omit 'hmm' from filterWords to prove the case guard alone blocks mis-matching.
          uppercaseTechnicalAcronyms: const <String>['HMM'],
        ),
      );
      final difficultyPort = _SpyLemmaDifficultyPort(
        const <(String, String), ObjectiveCefrLevel>{
          ('hmm', 'n'): ObjectiveCefrLevel.c2,
        },
      );
      final senseResolver = _SpySenseResolverPort(
        (q) => _sense(
          id: 'cs:hmm:n:tech',
          lemma: 'hmm',
          pos: 'n',
          gloss: '隐马尔可夫模型',
          headwordDisplay: 'HMM',
        ),
      );
      final pipeline = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort: difficultyPort,
        senseResolver: senseResolver,
        lemmatizer: (surface, {pos}) => surface.toLowerCase(),
      );

      final req = CueGlossRequest.create(
        subtitleRevision: _rev(),
        cueId: 'cue-hmm',
        cueText: 'Hmm hmm HMM',
        userLevel: ObjectiveCefrLevel.b1,
        tokens: <CueTokenInput>[
          _tok(index: 0, occurrence: 0, surface: 'Hmm', start: 0, pos: 'n'),
          _tok(index: 1, occurrence: 1, surface: 'hmm', start: 4, pos: 'n'),
          _tok(index: 2, occurrence: 2, surface: 'HMM', start: 8, pos: 'n'),
        ],
      ).valueOrNull!;

      final snap = (await pipeline.analyzeCue(req)).valueOrNull!;
      expect(snap.entries[0].coarseSense, isNull); // Hmm blocked!
      expect(snap.entries[1].coarseSense, isNull); // hmm blocked!
      expect(snap.entries[2].shortGloss, '隐马尔可夫模型'); // HMM allowed!

      expect(
        BlindTokenFilter.isUppercaseAcronymMismatch(
          surface: 'Hmm',
          candidateHeadword: 'HMM',
        ),
        isTrue,
      );
      expect(
        BlindTokenFilter.isUppercaseAcronymMismatch(
          surface: 'hmm',
          candidateHeadword: 'HMM',
        ),
        isTrue,
      );
      expect(
        BlindTokenFilter.isUppercaseAcronymMismatch(
          surface: 'HMM',
          candidateHeadword: 'HMM',
        ),
        isFalse,
      );
      expect(
        BlindTokenFilter.isUppercaseAcronymMismatch(
          surface: 'I',
          candidateHeadword: 'I',
        ),
        isFalse,
      );
    });

    test('protects ALL-CAPS technical acronym HMM even when lowercase hmm is in filterWords',
        () {
      final pack = LanguageFilterPackData.create(
        studyLanguage: StudyLibraryId.en,
        filterWords: const <String>['hmm'],
        uppercaseTechnicalAcronyms: const <String>['HMM'],
      );
      expect(BlindTokenFilter.shouldSkip(surface: 'Hmm', packData: pack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: 'hmm', packData: pack), isTrue);
      expect(BlindTokenFilter.shouldSkip(surface: 'HMM', packData: pack), isFalse);
      expect(BlindTokenFilter.shouldSkip(surface: 'HMM,', packData: pack), isFalse);
      expect(
        BlindTokenFilter.shouldSkip(surface: 'HMM\u2019s', packData: pack),
        isFalse,
      );
    });
  });

  group('Runtime dual-channel Spy isolation & explicit unavailable state', () {
    test('automatic blind path invokes DictionaryPort 0 times; manual lookup invokes ContextGlossPort 0 times',
        () async {
      final dictSpy = _SpyDictionaryPort();
      final packPort = _SpyLanguageResourcePackPort(
        availability:
            LanguageResourcePackAvailability.available(manifest: _manifest()),
        filterData: const LanguageFilterPackData.empty(StudyLibraryId.en),
      );
      final difficultyPort =
          _SpyLemmaDifficultyPort(const <(String, String), ObjectiveCefrLevel>{});
      final senseResolver = _SpySenseResolverPort((_) => null);

      final ContextGlossPort contextGlossPort = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort: difficultyPort,
        senseResolver: senseResolver,
        lemmatizer: (surface, {pos}) => surface.toLowerCase(),
      );

      // 1. Automatic blind path (including Tier-3 blank!) -> DictionaryPort 0 calls.
      final req = CueGlossRequest.create(
        subtitleRevision: _rev(),
        cueId: 'cue-spy',
        cueText: 'serendipity',
        userLevel: ObjectiveCefrLevel.b1,
        tokens: <CueTokenInput>[
          _tok(index: 0, surface: 'serendipity', start: 0, pos: 'n'),
        ],
      ).valueOrNull!;
      final autoRes = await contextGlossPort.analyzeCue(req);
      expect(autoRes.isOk, isTrue);
      expect(autoRes.valueOrNull!.entries.single.coarseSense, isNull);
      expect(dictSpy.callCount, 0);

      // 2. Pack unavailable (e.g. non-English ja) -> ResourceUnavailable, DictionaryPort 0 calls.
      packPort.availability = const LanguageResourcePackAvailability.unavailable(
        studyLanguage: StudyLibraryId.ja,
        reason: ResourceUnavailableReason.unsupportedLanguage,
      );
      final jaRes = await contextGlossPort.analyzeCue(
        CueGlossRequest.create(
          subtitleRevision: _rev(lang: StudyLibraryId.ja, packVersion: null),
          cueId: 'cue-ja',
          cueText: 'テスト',
          userLevel: ObjectiveCefrLevel.a1,
          tokens: <CueTokenInput>[
            _tok(index: 0, surface: 'テスト', start: 0, pos: 'n'),
          ],
        ).valueOrNull!,
      );
      expect(jaRes.isErr, isTrue);
      expect(jaRes.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
      expect(
        jaRes.errorOrNull?.cause,
        ResourceUnavailableReason.unsupportedLanguage,
      );
      expect(dictSpy.callCount, 0);

      // Reset counters before manual lookup verification.
      final packInspectBefore = packPort.inspectCalls;
      final filterBefore = packPort.loadFilterCalls;
      final difficultyBefore = difficultyPort.callCount;
      final resolverBefore = senseResolver.callCount;

      // 3. Manual lookup invokes DictionaryPort only -> blind channel 0 calls.
      final manualRes = await dictSpy.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'serendipity',
        glossLanguage: LanguageTag('zh-CN'),
      );
      expect(manualRes.isOk, isTrue);
      expect(dictSpy.callCount, 1);
      expect(packPort.inspectCalls, packInspectBefore);
      expect(packPort.loadFilterCalls, filterBefore);
      expect(difficultyPort.callCount, difficultyBefore);
      expect(senseResolver.callCount, resolverBefore);
    });

    test('rejects stale pack version and cancelled CancelToken cleanly',
        () async {
      final packPort = _SpyLanguageResourcePackPort(
        availability:
            LanguageResourcePackAvailability.available(manifest: _manifest()),
        filterData: const LanguageFilterPackData.empty(StudyLibraryId.en),
      );
      final pipeline = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort:
            _SpyLemmaDifficultyPort(const <(String, String), ObjectiveCefrLevel>{}),
        senseResolver: _SpySenseResolverPort((_) => null),
        lemmatizer: (surface, {pos}) => surface.toLowerCase(),
      );

      final staleRes = await pipeline.analyzeCue(
        CueGlossRequest.create(
          subtitleRevision: _rev(packVersion: 'en-pack-OLD'),
          cueId: 'cue-stale',
          cueText: 'alpha',
          userLevel: ObjectiveCefrLevel.b1,
          tokens: <CueTokenInput>[_tok(index: 0, surface: 'alpha', start: 0)],
        ).valueOrNull!,
      );
      expect(staleRes.isErr, isTrue);
      expect(staleRes.errorOrNull?.code, EchoErrorCode.staleTarget);

      // Mismatched glossLanguage on same pack version rejected.
      final wrongGlossRev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'media-1',
        primaryTrackBindingId: 'bind-1',
        effectiveSubtitleDigest: 'digest-1',
        glossLanguage: LanguageTag('ja'),
        activeResourcePackVersion: 'en-pack-1.0',
      ).valueOrNull!;
      final wrongGlossRes = await pipeline.analyzeCue(
        CueGlossRequest.create(
          subtitleRevision: wrongGlossRev,
          cueId: 'cue-wrong-gloss',
          cueText: 'alpha',
          userLevel: ObjectiveCefrLevel.b1,
          tokens: <CueTokenInput>[_tok(index: 0, surface: 'alpha', start: 0)],
        ).valueOrNull!,
      );
      expect(wrongGlossRes.isErr, isTrue);
      expect(wrongGlossRes.errorOrNull?.code, EchoErrorCode.staleTarget);

      // Mismatched studyLanguage rejected.
      final wrongStudyRev = _rev(lang: StudyLibraryId.es);
      final wrongStudyRes = await pipeline.analyzeCue(
        CueGlossRequest.create(
          subtitleRevision: wrongStudyRev,
          cueId: 'cue-wrong-study',
          cueText: 'alpha',
          userLevel: ObjectiveCefrLevel.b1,
          tokens: <CueTokenInput>[_tok(index: 0, surface: 'alpha', start: 0)],
        ).valueOrNull!,
      );
      expect(wrongStudyRes.isErr, isTrue);
      expect(wrongStudyRes.errorOrNull?.code, EchoErrorCode.staleTarget);

      final token = CancelToken()..cancel('seek');
      final cancelledRes = await pipeline.analyzeCue(
        CueGlossRequest.create(
          subtitleRevision: _rev(),
          cueId: 'cue-cancel',
          cueText: 'alpha',
          userLevel: ObjectiveCefrLevel.b1,
          tokens: <CueTokenInput>[_tok(index: 0, surface: 'alpha', start: 0)],
        ).valueOrNull!,
        cancelToken: token,
      );
      expect(cancelledRes.isErr, isTrue);
      expect(cancelledRes.errorOrNull?.code, EchoErrorCode.cancelled);
    });

    test('port placeholder providers throw UnboundPortError unless overridden', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(dictionaryPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(lemmaDifficultyPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(languageResourcePackPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(contextSenseResolverPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(contextGlossPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
    });

    test('ProviderContainer wiring isolates dictionaryPortProvider and contextGlossPortProvider',
        () async {
      final dictSpy = _SpyDictionaryPort();
      final packPort = _SpyLanguageResourcePackPort(
        availability:
            LanguageResourcePackAvailability.available(manifest: _manifest()),
        filterData: const LanguageFilterPackData.empty(StudyLibraryId.en),
      );
      final difficultyPort = _SpyLemmaDifficultyPort(
        const <(String, String), ObjectiveCefrLevel>{
          ('book', 'n'): ObjectiveCefrLevel.c1,
        },
      );
      final senseResolver = _SpySenseResolverPort((_) => null);

      final container = ProviderContainer(
        overrides: [
          dictionaryPortProvider.overrideWithValue(dictSpy),
          languageResourcePackPortProvider.overrideWithValue(packPort),
          lemmaDifficultyPortProvider.overrideWithValue(difficultyPort),
          contextSenseResolverPortProvider.overrideWithValue(senseResolver),
          contextGlossPortProvider.overrideWith(
            (ref) => BlindGlossPipeline(
              packPort: ref.read(languageResourcePackPortProvider),
              difficultyPort: ref.read(lemmaDifficultyPortProvider),
              senseResolver: ref.read(contextSenseResolverPortProvider),
              lemmatizer: (surface, {pos}) => surface.toLowerCase(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Manual channel via ProviderContainer never touches blind-channel ports.
      final manual = await container.read(dictionaryPortProvider).lookupWord(
            studyLanguage: StudyLibraryId.en,
            surfaceWord: 'book',
            glossLanguage: LanguageTag('zh-CN'),
          );
      expect(manual.isOk, isTrue);
      expect(dictSpy.callCount, 1);
      expect(packPort.inspectCalls, 0);
      expect(difficultyPort.callCount, 0);
      expect(senseResolver.callCount, 0);

      // Blind channel via ProviderContainer never calls dictionaryPortProvider.
      final blind = await container.read(contextGlossPortProvider).analyzeCue(
            CueGlossRequest.create(
              subtitleRevision: _rev(),
              cueId: 'cue-pc',
              cueText: 'book',
              userLevel: ObjectiveCefrLevel.b1,
              tokens: <CueTokenInput>[
                _tok(index: 0, surface: 'book', start: 0, pos: 'n'),
              ],
            ).valueOrNull!,
          );
      expect(blind.isOk, isTrue);
      expect(dictSpy.callCount, 1);
      expect(packPort.inspectCalls, 1);
      expect(senseResolver.callCount, 1);
    });

    test('basicLexiconGlossPortProvider throws UnboundPortError unless overridden',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(basicLexiconGlossPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
    });
  });

  group('ADR-0010 universal gloss, automatic fallback & strict CEFR gate', () {
    test('M1/M4/Q2: basic mode works without enhanced pack, enforces CEFR/interjection/acronym/missing-word blanking, and preserves unverified provenance',
        () async {
      final packPort = _SpyLanguageResourcePackPort(
        availability: const LanguageResourcePackAvailability.unavailable(
          studyLanguage: StudyLibraryId.en,
          reason: ResourceUnavailableReason.packMissing,
        ),
        filterData: const LanguageFilterPackData.empty(StudyLibraryId.en),
      );
      final basicPort = _FakeBasicLexiconGlossPort(
        statuses: <StudyLibraryId, BasicLexiconStatus>{
          StudyLibraryId.en: BasicLexiconStatus.available(
            studyLanguage: StudyLibraryId.en,
            lexiconId: 'en-base-a1c2',
            version: '1.0.0',
          ),
        },
        entriesByLang: <StudyLibraryId, Map<String, BasicLexiconGlossEntry>>{
          StudyLibraryId.en: <String, BasicLexiconGlossEntry>{
            'hide': BasicLexiconGlossEntry.create(
              lemma: 'hide',
              shortGloss: 'v. 隐藏；躲藏',
              glossLanguage: LanguageTag('zh-CN'),
              cefrLevel: ObjectiveCefrLevel.a2,
            ).valueOrNull!,
            'adorable': BasicLexiconGlossEntry.create(
              lemma: 'adorable',
              shortGloss: 'adj. 可爱的（口语）；讨人喜欢的',
              glossLanguage: LanguageTag('zh-CN'),
              cefrLevel: ObjectiveCefrLevel.c1,
            ).valueOrNull!,
            'hmm': BasicLexiconGlossEntry.create(
              lemma: 'hmm',
              headwordDisplay: 'HMM',
              shortGloss: '隐马尔可夫模型',
              glossLanguage: LanguageTag('zh-CN'),
              cefrLevel: ObjectiveCefrLevel.c2,
            ).valueOrNull!,
            'unleveled': BasicLexiconGlossEntry.create(
              lemma: 'unleveled',
              shortGloss: '无等级词',
              glossLanguage: LanguageTag('zh-CN'),
              cefrLevel: null,
            ).valueOrNull!,
            'emptygloss': BasicLexiconGlossEntry.create(
              lemma: 'emptygloss',
              shortGloss: '   ',
              glossLanguage: LanguageTag('zh-CN'),
              cefrLevel: ObjectiveCefrLevel.c2,
            ).valueOrNull!,
            'mustrej': BasicLexiconGlossEntry.create(
              lemma: 'mustrej',
              shortGloss: '必拒词义',
              glossLanguage: LanguageTag('zh-CN'),
              cefrLevel: ObjectiveCefrLevel.c2,
              isMustReject: true,
            ).valueOrNull!,
            'wronglang': BasicLexiconGlossEntry.create(
              lemma: 'wronglang',
              shortGloss: 'english only definition',
              glossLanguage: LanguageTag('en'),
              cefrLevel: ObjectiveCefrLevel.c2,
            ).valueOrNull!,
          },
        },
      );

      final resolver = GlossCapabilityResolver(
        packPort: packPort,
        basicLexiconPort: basicPort,
        isEnhancedRuntimeReady: false,
      );
      final cap = await resolver.resolve(
        studyLanguage: StudyLibraryId.en,
        glossLanguage: LanguageTag('zh-CN'),
      );
      expect(cap.mode, GlossExecutionMode.basic);
      final fp = cap.buildVersionFingerprint(
        userLevel: ObjectiveCefrLevel.b1,
        familiarityRevision: 3,
      );
      expect(fp, contains('mode=basic'));
      expect(fp, contains('lvl=B1'));
      expect(fp, contains('fam=3'));

      final pipeline = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort:
            _SpyLemmaDifficultyPort(const <(String, String), ObjectiveCefrLevel>{}),
        senseResolver: _SpySenseResolverPort((_) => null),
        lemmatizer: (surface, {pos}) => lemmatizer.lemmatize(surface),
        basicLexiconPort: basicPort,
        adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
      );

      final adapter = LanguageBlindAdapterRegistry.defaults()
          .forLanguage(StudyLibraryId.en)!;
      const cueText =
          'hiding adorable Hmm HMM unleveled missingword emptygloss mustrej wronglang';
      final req = CueGlossRequest.create(
        subtitleRevision: _rev(packVersion: fp),
        cueId: 'cue-basic',
        cueText: cueText,
        userLevel: ObjectiveCefrLevel.b1,
        tokens: adapter.tokenizeCue(cueText),
      ).valueOrNull!;

      final snap = (await pipeline.analyzeCue(req)).valueOrNull!;
      // hiding -> hide (A2 <= B1) masked
      expect(snap.entries[0].decision, BlindRevealDecision.maskedByLayer0);
      expect(snap.entries[0].coarseSense, isNull);
      // adorable (C1 > B1) revealed with cleaned basic first sense & unverified provenance
      expect(snap.entries[1].decision, BlindRevealDecision.revealedByLayer0);
      expect(snap.entries[1].shortGloss, '可爱的');
      expect(snap.entries[1].glossSource, GlossResolutionSource.basicFirstSense);
      expect(snap.entries[1].isContextVerified, isFalse);
      expect(snap.entries[1].coarseSense?.objectiveLevel, isNull);
      // Hmm skipped by English base safety filter; HMM allowed as ALL-CAPS acronym
      expect(snap.entries[2].decision, BlindRevealDecision.skippedFiltered);
      expect(snap.entries[2].coarseSense, isNull);
      expect(snap.entries[3].shortGloss, '隐马尔可夫模型');
      expect(snap.entries[3].isContextVerified, isFalse);
      // unleveled & missingword never auto-displayed (Q2)
      expect(snap.entries[4].decision, BlindRevealDecision.maskedUnleveled);
      expect(snap.entries[4].coarseSense, isNull);
      expect(snap.entries[5].decision, BlindRevealDecision.maskedUnleveled);
      expect(snap.entries[5].coarseSense, isNull);
      // emptygloss -> blank gloss
      expect(snap.entries[6].coarseSense, isNull);
      // mustrej -> skippedFiltered
      expect(snap.entries[7].decision, BlindRevealDecision.skippedFiltered);
      expect(snap.entries[7].coarseSense, isNull);
      // wronglang (en meaning when zh-CN requested) -> blank gloss
      expect(snap.entries[8].coarseSense, isNull);
    });

    test('Q1/M2: enhanced mode uses verified sense first and falls back per-token to basicFirstSense when enhanced cannot determine',
        () async {
      final packPort = _SpyLanguageResourcePackPort(
        availability:
            LanguageResourcePackAvailability.available(manifest: _manifest()),
        filterData: const LanguageFilterPackData.empty(StudyLibraryId.en),
      );
      final difficultyPort = _SpyLemmaDifficultyPort(
        const <(String, String), ObjectiveCefrLevel>{
          ('obscure', 'a'): ObjectiveCefrLevel.c1,
          ('bank', 'n'): ObjectiveCefrLevel.c1,
        },
      );
      final senseResolver = _SpySenseResolverPort((q) {
        if (q.lemma == 'obscure') {
          return _sense(
            id: 'cs:obscure:a:1',
            lemma: 'obscure',
            pos: 'a',
            gloss: '晦涩的',
          );
        }
        return null; // Cannot determine contextual sense for 'bank'
      });
      final basicPort = _FakeBasicLexiconGlossPort(
        statuses: <StudyLibraryId, BasicLexiconStatus>{
          StudyLibraryId.en: BasicLexiconStatus.available(
            studyLanguage: StudyLibraryId.en,
            lexiconId: 'en-base',
            version: '1.0',
          ),
        },
        entriesByLang: <StudyLibraryId, Map<String, BasicLexiconGlossEntry>>{
          StudyLibraryId.en: <String, BasicLexiconGlossEntry>{
            'bank': BasicLexiconGlossEntry.create(
              lemma: 'bank',
              shortGloss: 'n. 银行；河岸',
              glossLanguage: LanguageTag('zh-CN'),
              cefrLevel: ObjectiveCefrLevel.c1,
            ).valueOrNull!,
          },
        },
      );

      final resolver = GlossCapabilityResolver(
        packPort: packPort,
        basicLexiconPort: basicPort,
        isEnhancedRuntimeReady: true,
      );
      final cap = await resolver.resolve(
        studyLanguage: StudyLibraryId.en,
        glossLanguage: LanguageTag('zh-CN'),
      );
      expect(cap.mode, GlossExecutionMode.enhanced);
      final fp = cap.buildVersionFingerprint(userLevel: ObjectiveCefrLevel.b1);

      final pipeline = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort: difficultyPort,
        senseResolver: senseResolver,
        lemmatizer: (surface, {pos}) => surface.toLowerCase(),
        basicLexiconPort: basicPort,
        adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
      );

      final req = CueGlossRequest.create(
        subtitleRevision: _rev(packVersion: fp),
        cueId: 'cue-mixed',
        cueText: 'obscure bank',
        userLevel: ObjectiveCefrLevel.b1,
        tokens: <CueTokenInput>[
          _tok(index: 0, surface: 'obscure', start: 0, pos: 'a'),
          _tok(index: 1, surface: 'bank', start: 8, pos: 'n'),
        ],
      ).valueOrNull!;

      final snap = (await pipeline.analyzeCue(req)).valueOrNull!;
      // 'obscure' resolved by enhanced -> contextVerified == true, basicPort NOT called for it
      expect(snap.entries[0].shortGloss, '晦涩的');
      expect(snap.entries[0].glossSource, GlossResolutionSource.enhancedTier1);
      expect(snap.entries[0].isContextVerified, isTrue);
      // 'bank' undetermined by enhanced -> per-token fallback to basic first sense, verified == false
      expect(snap.entries[1].shortGloss, '银行');
      expect(snap.entries[1].glossSource, GlossResolutionSource.basicFirstSense);
      expect(snap.entries[1].isContextVerified, isFalse);
      expect(basicPort.queriedLemmas, const <String>['bank']);
    });

    test('M8: non-English without lexicon returns unavailable with zero English fallback; synthetic fr adapter plugs in with zero core changes',
        () async {
      final frId = StudyLibraryId.parse('fr').valueOrNull!;
      final packPort = _SpyLanguageResourcePackPort(
        availability: const LanguageResourcePackAvailability.unavailable(
          studyLanguage: StudyLibraryId.ja,
          reason: ResourceUnavailableReason.unsupportedLanguage,
        ),
        filterData: const LanguageFilterPackData.empty(StudyLibraryId.ja),
      );
      final basicPort = _FakeBasicLexiconGlossPort(
        statuses: <StudyLibraryId, BasicLexiconStatus>{
          frId: BasicLexiconStatus.available(
            studyLanguage: frId,
            lexiconId: 'fr-base',
            version: '1.0',
          ),
        },
        entriesByLang: <StudyLibraryId, Map<String, BasicLexiconGlossEntry>>{
          frId: <String, BasicLexiconGlossEntry>{
            'lumiere': BasicLexiconGlossEntry.create(
              lemma: 'lumiere',
              shortGloss: '光；光明',
              glossLanguage: LanguageTag('zh-CN'),
              cefrLevel: ObjectiveCefrLevel.b2,
            ).valueOrNull!,
          },
        },
      );

      final registry = LanguageBlindAdapterRegistry.defaults().withAdapter(
        GenericLanguageBlindAdapter(
          studyLanguage: frId,
          adapterVersion: 'fr-blind-v1',
          tokenizerMode: DictationTokenizerMode.whitespace,
          lemmatizer: (s, {pos}) =>
              s.trim().toLowerCase().replaceAll('è', 'e'),
        ),
      );

      final resolver = GlossCapabilityResolver(
        packPort: packPort,
        basicLexiconPort: basicPort,
        adapterRegistry: registry,
        isEnhancedRuntimeReady: false,
      );

      // Japanese has no basic lexicon -> unavailable (never falls back to English!)
      final jaCap = await resolver.resolve(
        studyLanguage: StudyLibraryId.ja,
        glossLanguage: LanguageTag('zh-CN'),
      );
      expect(jaCap.mode, GlossExecutionMode.unavailable);

      // Synthetic French plugs in with zero core algorithm changes!
      final frCap = await resolver.resolve(
        studyLanguage: frId,
        glossLanguage: LanguageTag('zh-CN'),
      );
      expect(frCap.mode, GlossExecutionMode.basic);
      final frFp = frCap.buildVersionFingerprint(userLevel: ObjectiveCefrLevel.a2);

      final pipeline = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort:
            _SpyLemmaDifficultyPort(const <(String, String), ObjectiveCefrLevel>{}),
        senseResolver: _SpySenseResolverPort((_) => null),
        lemmatizer: (surface, {pos}) => surface.toLowerCase(),
        basicLexiconPort: basicPort,
        adapterRegistry: registry,
      );

      final frAdapter = registry.forLanguage(frId)!;
      final snap = (await pipeline.analyzeCue(
        CueGlossRequest.create(
          subtitleRevision: _rev(lang: frId, packVersion: frFp),
          cueId: 'cue-fr',
          cueText: 'lumière',
          userLevel: ObjectiveCefrLevel.a2,
          tokens: frAdapter.tokenizeCue('lumière'),
        ).valueOrNull!,
      ))
          .valueOrNull!;
      expect(snap.entries.single.lemma, 'lumiere');
      expect(snap.entries.single.shortGloss, '光');
      expect(snap.entries.single.isContextVerified, isFalse);
    });
  });
}

final class _FakeBasicLexiconGlossPort implements BasicLexiconGlossPort {
  _FakeBasicLexiconGlossPort({
    required this.statuses,
    required this.entriesByLang,
  });

  final Map<StudyLibraryId, BasicLexiconStatus> statuses;
  final Map<StudyLibraryId, Map<String, BasicLexiconGlossEntry>> entriesByLang;
  final List<String> queriedLemmas = <String>[];

  @override
  Future<Result<BasicLexiconStatus, EchoError>> inspectBasicLexicon(
    StudyLibraryId studyLanguage,
  ) async {
    return Ok<BasicLexiconStatus, EchoError>(
      statuses[studyLanguage] ??
          BasicLexiconStatus.unavailable(
            studyLanguage: studyLanguage,
            reason: ResourceUnavailableReason.unsupportedLanguage,
          ),
    );
  }

  @override
  Future<Result<BasicLexiconGlossEntry?, EchoError>> lookupBasicGloss({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required String lemma,
    required LanguageTag glossLanguage,
    String? pos,
  }) async {
    queriedLemmas.add(lemma);
    final entries = entriesByLang[studyLanguage];
    if (entries == null) {
      return Err<BasicLexiconGlossEntry?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'No basic lexicon for ${studyLanguage.value}',
          cause: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    return Ok<BasicLexiconGlossEntry?, EchoError>(entries[lemma]);
  }
}
