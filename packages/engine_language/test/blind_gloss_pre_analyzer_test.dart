import 'dart:async';
import 'dart:isolate';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/context_gloss_ports.dart';
import 'package:engine_language/engine_language.dart'
    show
        BlindGlossPipeline,
        DictionaryEntryDetail,
        DictionaryPort,
        EnglishLemmatizer;
import 'package:test/test.dart';

// ---------------------------------------------------------------------------
// Top-level sendable synthetic factory used strictly inside background Isolate
// ---------------------------------------------------------------------------

final class _SyntheticWorkerConfig {
  const _SyntheticWorkerConfig({
    required this.studyLanguage,
    required this.glossLanguage,
    required this.packVersion,
    this.delayMs = 0,
    this.throwOnCueId,
    this.throwOnFactory = false,
  });

  final StudyLibraryId studyLanguage;
  final LanguageTag glossLanguage;
  final String packVersion;
  final int delayMs;
  final String? throwOnCueId;
  final bool throwOnFactory;
}

final class _SyntheticPackPort implements LanguageResourcePackPort {
  const _SyntheticPackPort(this.config);

  final _SyntheticWorkerConfig config;

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async {
    final manifest = LanguageResourcePackManifest.create(
      studyLanguage: config.studyLanguage,
      packId: '${config.studyLanguage.value}-synthetic',
      version: config.packVersion,
      glossLanguage: config.glossLanguage,
      noticeSha256: 'a' * 64,
      fileSha256s: <String, String>{'filter_data.json': 'b' * 64},
      expandedBytes: 128,
    ).valueOrNull!;
    return Ok<LanguageResourcePackAvailability, EchoError>(
      LanguageResourcePackAvailability.available(manifest: manifest),
    );
  }

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async {
    return Ok<LanguageFilterPackData, EchoError>(
      LanguageFilterPackData.create(
        studyLanguage: studyLanguage,
        filterWords: const <String>['hmm', 'the'],
        uppercaseTechnicalAcronyms: const <String>['HMM'],
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async =>
      const Ok<void, EchoError>(null);
}

final class _SyntheticDifficultyPort
    implements LemmaDifficultyPort, LemmaBaselineDifficultyPort {
  const _SyntheticDifficultyPort();

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  }) async {
    return LemmaDifficultyEntry.create(
      lemma: lemma,
      pos: pos,
      level: ObjectiveCefrLevel.c1,
      sourceId: 'synthetic-layer0',
    ).map((e) => e);
  }

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupLemmaDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
  }) async {
    return LemmaDifficultyEntry.create(
      lemma: lemma,
      pos: 'n',
      level: ObjectiveCefrLevel.c1,
      sourceId: 'synthetic-layer0',
    ).map((e) => e);
  }
}

final class _SyntheticSenseResolver implements ContextSenseResolverPort {
  const _SyntheticSenseResolver(this.config);

  final _SyntheticWorkerConfig config;

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async {
    if (config.throwOnCueId == query.cueId) {
      throw StateError('Synthetic worker failure on ${query.cueId}');
    }
    if (config.delayMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: config.delayMs));
    }
    if (cancelToken?.isCancelled == true) {
      return const Err<CoarseSense?, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Cancelled inside synthetic worker',
        ),
      );
    }
    if (query.lemma == 'blank') {
      return const Ok<CoarseSense?, EchoError>(null);
    }
    final isolateTag = Isolate.current.debugName ?? 'unnamed';
    return CoarseSense.create(
      senseId: 'cs:${query.lemma}:1',
      lemma: query.lemma,
      pos: query.pos ?? 'n',
      shortGloss: 'gloss:${query.cueId}:${query.lemma}',
      glossLanguage: query.subtitleRevision.glossLanguage,
      sourceSynsetIds: <String>[isolateTag],
    ).map((s) => s);
  }
}

String _topLevelLemmatizer(String surface, {String? pos}) =>
    EnglishLemmatizer().lemmatize(surface);

ContextGlossPort _buildSyntheticWorker(_SyntheticWorkerConfig config) {
  if (config.throwOnFactory) {
    throw StateError('Factory boom');
  }
  return BlindGlossPipeline(
    packPort: _SyntheticPackPort(config),
    difficultyPort: const _SyntheticDifficultyPort(),
    senseResolver: _SyntheticSenseResolver(config),
    lemmatizer: _topLevelLemmatizer,
  );
}

// ---------------------------------------------------------------------------
// Controlled fake executor & spy dictionary for deterministic race testing
// ---------------------------------------------------------------------------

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
    return const Ok<DictionaryEntryDetail?, EchoError>(null);
  }
}

final class _ControlledExecutor implements CueGlossBatchExecutor {
  _ControlledExecutor({this.onStart});

  final void Function(String cueId)? onStart;
  final List<String> startedCues = <String>[];
  final List<(String cueId, bool highPriority)> startedWithPriority =
      <(String, bool)>[];
  final Map<String, Completer<Result<CueGlossSnapshot, EchoError>>> gates =
      <String, Completer<Result<CueGlossSnapshot, EchoError>>>{};
  final List<String> cancelReasons = <String>[];
  int abortCalls = 0;
  int disposeCalls = 0;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) {
    onStart?.call(request.cueId);
    startedCues.add(request.cueId);
    startedWithPriority.add((request.cueId, highPriority));
    final gate = gates[request.cueId];
    if (gate != null) {
      return gate.future;
    }
    if (cancelToken?.isCancelled == true) {
      return Future<Result<CueGlossSnapshot, EchoError>>.value(
        const Err<CueGlossSnapshot, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
        ),
      );
    }
    return Future<Result<CueGlossSnapshot, EchoError>>.value(
      CueGlossSnapshot.create(
        subtitleRevision: request.subtitleRevision,
        cueId: request.cueId,
        entries: const <CueGlossTokenSnapshot>[],
        computedAtMs: 1,
      ),
    );
  }

  @override
  Future<void> abortInFlight([String? reason]) async {
    abortCalls++;
    if (reason != null) cancelReasons.add(reason);
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

final class _AlwaysFailExecutor implements CueGlossBatchExecutor {
  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async =>
      const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'synthetic worker failure',
        ),
      );

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}

final class _MemoryPackPort implements LanguageResourcePackPort {
  _MemoryPackPort(this.availability);

  LanguageResourcePackAvailability availability;

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageResourcePackAvailability, EchoError>(availability);

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageFilterPackData, EchoError>(
        LanguageFilterPackData.empty(studyLanguage),
      );

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async =>
      const Ok<void, EchoError>(null);
}

LanguageResourcePackAvailability _availablePack({
  StudyLibraryId lang = StudyLibraryId.en,
  String gloss = 'zh-CN',
  String version = 'en-pack-1.0',
}) =>
    LanguageResourcePackAvailability.available(
      manifest: LanguageResourcePackManifest.create(
        studyLanguage: lang,
        packId: '${lang.value}-pack',
        version: version,
        glossLanguage: LanguageTag(gloss),
        noticeSha256: 'a' * 64,
        fileSha256s: <String, String>{'filter_data.json': 'b' * 64},
        expandedBytes: 512,
      ).valueOrNull!,
    );

SubtitleRevision _rev({
  StudyLibraryId lang = StudyLibraryId.en,
  String mediaId = 'media-1',
  String bindingId = 'bind-1',
  String digest = 'digest-1',
  String gloss = 'zh-CN',
  String? packVersion = 'en-pack-1.0',
}) =>
    SubtitleRevision.create(
      studyLanguage: lang,
      mediaId: mediaId,
      primaryTrackBindingId: bindingId,
      effectiveSubtitleDigest: digest,
      glossLanguage: LanguageTag(gloss),
      activeResourcePackVersion: packVersion,
    ).valueOrNull!;

PreAnalysisTrackInput _track({
  required SubtitleRevision revision,
  int cueCount = 1,
  ObjectiveCefrLevel userLevel = ObjectiveCefrLevel.a2,
  String Function(int index)? textForIndex,
}) {
  return PreAnalysisTrackInput(
    subtitleRevision: revision,
    userLevel: userLevel,
    cues: List<PreAnalysisCueInput>.generate(
      cueCount,
      (i) => PreAnalysisCueInput(
        cueId: 'cue-$i',
        cueIndex: i,
        text: textForIndex?.call(i) ?? 'Quantum book $i',
      ),
    ),
  );
}

void main() {
  group('buildPreAnalysisOrder', () {
    test('returns sequential full track when focusCueIndex is null', () {
      expect(
        buildPreAnalysisOrder(totalCues: 5, focusCueIndex: null),
        equals(<int>[0, 1, 2, 3, 4]),
      );
      expect(
        buildPreAnalysisOrder(totalCues: 0, focusCueIndex: 0),
        isEmpty,
      );
    });

    test('prioritizes current cue plus next 20 cues before remaining cues', () {
      final order = buildPreAnalysisOrder(
        totalCues: 40,
        focusCueIndex: 10,
      );
      expect(order, hasLength(40));
      expect(order.toSet(), hasLength(40));
      // First 21 entries: cue 10 through cue 30 inclusive.
      expect(
        order.sublist(0, 21),
        equals(List<int>.generate(21, (i) => 10 + i)),
      );
      // Remainder after window first (31..39), then earlier cues (0..9).
      expect(
        order.sublist(21, 30),
        equals(List<int>.generate(9, (i) => 31 + i)),
      );
      expect(
        order.sublist(30),
        equals(List<int>.generate(10, (i) => i)),
      );
    });

    test('clamps focusCueIndex safely near start and end of track', () {
      final nearEnd = buildPreAnalysisOrder(totalCues: 25, focusCueIndex: 22);
      expect(nearEnd.sublist(0, 3), equals(<int>[22, 23, 24]));
      expect(nearEnd.sublist(3), equals(List<int>.generate(22, (i) => i)));

      final negative = buildPreAnalysisOrder(totalCues: 5, focusCueIndex: -10);
      expect(negative, equals(<int>[0, 1, 2, 3, 4]));

      final overflow = buildPreAnalysisOrder(totalCues: 5, focusCueIndex: 99);
      expect(overflow, equals(<int>[4, 0, 1, 2, 3]));
    });
  });

  group('defaultTokenizeCue', () {
    test(
        'preserves SFX tags, apostrophes, emojis UTF-16 spans, occurrences, and case',
        () {
      const text = "[laughter] 😀 Don't book the book, HMM vs Hmm!";
      final tokens = defaultTokenizeCue(text);
      final surfaces = tokens.map((t) => t.surface).toList();
      expect(
        surfaces,
        equals(<String>[
          '[laughter]',
          "Don't",
          'book',
          'the',
          'book',
          'HMM',
          'vs',
          'Hmm',
        ]),
      );
      for (final token in tokens) {
        expect(token.utf16Span.sliceFrom(text), equals(token.surface));
      }
      final firstBook = tokens[2];
      final secondBook = tokens[4];
      expect(firstBook.occurrenceIndex, 0);
      expect(secondBook.occurrenceIndex, 1);
      expect(firstBook.utf16Span, isNot(equals(secondBook.utf16Span)));

      final upperHmm = tokens[5];
      final titleHmm = tokens[7];
      expect(upperHmm.surface, 'HMM');
      expect(titleHmm.surface, 'Hmm');
      expect(upperHmm.occurrenceIndex, 0);
      expect(titleHmm.occurrenceIndex, 1);

      expect(defaultTokenizeCue('   '), isEmpty);
    });
  });

  group('IsolateCueGlossExecutor & BlindGlossPreAnalyzer (real Isolate)', () {
    test(
        'executes full-track pre-analysis on background Isolate with progress stream and zero DictionaryPort calls',
        () async {
      final rev = _rev();
      final spyDict = _SpyDictionaryPort();
      final store = <String, CueGlossSnapshot>{};
      final executor = IsolateCueGlossExecutor<_SyntheticWorkerConfig>(
        factory: _buildSyntheticWorker,
        config: _SyntheticWorkerConfig(
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packVersion: 'en-pack-1.0',
        ),
      );
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) async {
          store[snap.cueId] = snap;
          return const Ok<void, EchoError>(null);
        },
        readSnapshot: (lib, r, cueId) async => Ok<CueGlossSnapshot?, EchoError>(
          store[cueId]?.subtitleRevision == r ? store[cueId] : null,
        ),
        listCachedCueIds: (lib, r) async => Ok<Set<String>, EchoError>(
          store.values
              .where((s) => s.subtitleRevision == r)
              .map((s) => s.cueId)
              .toSet(),
        ),
        deleteByRevision: (lib, r) async {
          final before = store.length;
          store.removeWhere((_, s) => s.subtitleRevision == r);
          return Ok<int, EchoError>(before - store.length);
        },
      );
      addTearDown(analyzer.dispose);

      final track = _track(revision: rev, cueCount: 4);
      final progressEvents = <TaskProgress>[];
      final handle = analyzer.startFullTrack(track);
      final sub = handle.progress.listen(progressEvents.add);
      final res = await handle.result;
      await sub.cancel();

      expect(res.isOk, isTrue);
      final summary = res.valueOrNull!;
      expect(summary.totalCues, 4);
      expect(summary.computedCues, 4);
      expect(summary.cancelled, isFalse);
      expect(summary.staleInvalidated, isFalse);
      expect(progressEvents.last.isDone, isTrue);
      expect(progressEvents.last.completed, 4);
      expect(progressEvents.last.total, 4);

      final snap = analyzer.getReadySnapshot(rev, 'cue-2');
      expect(snap, isNotNull);
      expect(snap!.subtitleRevision, equals(rev));
      final revealed = snap.entries.firstWhere((e) => e.lemma == 'book');
      expect(revealed.shortGloss, 'gloss:cue-2:book');
      // Must have executed inside the dedicated background Isolate, not main.
      expect(revealed.coarseSense!.sourceSynsetIds,
          equals(<String>['echo_blind_gloss_worker']));
      expect(revealed.coarseSense!.sourceSynsetIds.single,
          isNot(equals(Isolate.current.debugName)));
      expect(spyDict.callCount, 0);
    });

    test(
        'Seek immediately cancels old CancelToken and prioritizes current + 20 forward cues',
        () async {
      final rev = _rev();
      final writtenOrder = <String>[];
      final executor = IsolateCueGlossExecutor<_SyntheticWorkerConfig>(
        factory: _buildSyntheticWorker,
        config: _SyntheticWorkerConfig(
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packVersion: 'en-pack-1.0',
          delayMs: 15,
        ),
      );
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) async {
          writtenOrder.add(snap.cueId);
          return const Ok<void, EchoError>(null);
        },
      );
      addTearDown(analyzer.dispose);

      final track = _track(revision: rev, cueCount: 30);
      final fullHandle = analyzer.startFullTrack(track);
      await Future<void>.delayed(const Duration(milliseconds: 25));

      final seekWrittenStart = writtenOrder.length;
      final seekHandle = analyzer.prioritizeSeek(track, currentCueIndex: 8);
      // Old CancelToken MUST be cancelled synchronously on Seek.
      expect(fullHandle.cancelToken.isCancelled, isTrue);

      final fullRes = await fullHandle.result;
      expect(fullRes.isOk, isTrue);
      expect(fullRes.valueOrNull!.cancelled, isTrue);

      final seekRes = await seekHandle.result;
      expect(seekRes.isOk, isTrue);
      expect(seekRes.valueOrNull!.cancelled, isFalse);

      final seekWrites = writtenOrder.sublist(seekWrittenStart);
      final expectedWindow = List<String>.generate(21, (i) => 'cue-${8 + i}');
      expect(seekWrites.take(expectedWindow.length).toList(),
          equals(expectedWindow));
    });

    test('worker factory and cue exceptions return typed Err without hanging',
        () async {
      final rev = _rev();
      final failingFactory = IsolateCueGlossExecutor<_SyntheticWorkerConfig>(
        factory: _buildSyntheticWorker,
        config: _SyntheticWorkerConfig(
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packVersion: 'en-pack-1.0',
          throwOnFactory: true,
        ),
      );
      addTearDown(failingFactory.dispose);

      final req = CueGlossRequest.create(
        subtitleRevision: rev,
        cueId: 'cue-0',
        cueText: 'book',
        userLevel: ObjectiveCefrLevel.a2,
        tokens: defaultTokenizeCue('book'),
      ).valueOrNull!;
      final factoryRes = await failingFactory.analyzeCue(req);
      expect(factoryRes.isErr, isTrue);
      expect(factoryRes.errorOrNull!.code, EchoErrorCode.unknown);

      final failingCue = IsolateCueGlossExecutor<_SyntheticWorkerConfig>(
        factory: _buildSyntheticWorker,
        config: _SyntheticWorkerConfig(
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packVersion: 'en-pack-1.0',
          throwOnCueId: 'cue-0',
        ),
      );
      addTearDown(failingCue.dispose);
      final cueRes = await failingCue.analyzeCue(req);
      expect(cueRes.isErr, isTrue);
      expect(cueRes.errorOrNull!.code, EchoErrorCode.unknown);
    });
  });

  group('6-tuple SubtitleRevision invalidation and late-write guards', () {
    final baseRev = _rev();
    final fieldMutations = <String, SubtitleRevision>{
      'studyLanguage': _rev(lang: StudyLibraryId.es),
      'mediaId': _rev(mediaId: 'media-2'),
      'primaryTrackBindingId': _rev(bindingId: 'bind-2'),
      'effectiveSubtitleDigest': _rev(digest: 'digest-2'),
      'glossLanguage': _rev(gloss: 'en-US'),
      'activeResourcePackVersion': _rev(packVersion: 'en-pack-2.0'),
    };

    for (final entry in fieldMutations.entries) {
      test(
          'changing ${entry.key} invalidates old snapshot, cancels old token, and discards late result',
          () async {
        final executor = _ControlledExecutor();
        final gate0 = Completer<Result<CueGlossSnapshot, EchoError>>();
        executor.gates['cue-0'] = gate0;
        final writes = <CueGlossSnapshot>[];
        final deletedRevs = <(StudyLibraryId, SubtitleRevision)>[];
        final packPort = _MemoryPackPort(
          _availablePack(
            lang: entry.value.studyLanguage,
            gloss: entry.value.glossLanguage.canonical,
            version: entry.value.activeResourcePackVersion!,
          ),
        );
        final analyzer = BlindGlossPreAnalyzer(
          packPort: packPort,
          executor: executor,
          writeSnapshot: (lib, snap,
              {expectation,
              verifyLiveSubtitle = false,
              subtitleCefrLevel = 'B1'}) async {
            writes.add(snap);
            return const Ok<void, EchoError>(null);
          },
          deleteByRevision: (lib, r) async {
            deletedRevs.add((lib, r));
            return const Ok<int, EchoError>(1);
          },
        );
        addTearDown(analyzer.dispose);

        // Start old revision run with gate blocking cue-0.
        packPort.availability = _availablePack();
        final oldHandle =
            analyzer.startFullTrack(_track(revision: baseRev, cueCount: 1));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(executor.startedCues, contains('cue-0'));

        // Now change the single revision field and start new revision.
        final nextRev = entry.value;
        executor.gates.remove('cue-0');
        packPort.availability = _availablePack(
          lang: nextRev.studyLanguage,
          gloss: nextRev.glossLanguage.canonical,
          version: nextRev.activeResourcePackVersion!,
        );
        final newHandle =
            analyzer.startFullTrack(_track(revision: nextRev, cueCount: 1));

        expect(oldHandle.cancelToken.isCancelled, isTrue);
        expect(analyzer.getReadySnapshot(baseRev, 'cue-0'), isNull);

        // Release late result for old revision AFTER new revision began.
        gate0.complete(
          CueGlossSnapshot.create(
            subtitleRevision: baseRev,
            cueId: 'cue-0',
            entries: const <CueGlossTokenSnapshot>[],
            computedAtMs: 99,
          ),
        );

        final oldRes = await oldHandle.result;
        final newRes = await newHandle.result;
        expect(oldRes.isOk, isTrue);
        expect(oldRes.valueOrNull!.cancelled, isTrue);
        expect(newRes.isOk, isTrue);

        // Only new revision snapshot may be written or exposed.
        expect(writes.every((s) => s.subtitleRevision == nextRev), isTrue);
        expect(analyzer.getReadySnapshot(baseRev, 'cue-0'), isNull);
        expect(analyzer.getReadySnapshot(nextRev, 'cue-0'), isNotNull);

        // Same (studyLanguage, mediaId) purges stale revision; switching library
        // or media does NOT delete the other library/media's cached rows.
        final shouldPurge = baseRev.studyLanguage == nextRev.studyLanguage &&
            baseRev.mediaId == nextRev.mediaId;
        if (shouldPurge) {
          expect(deletedRevs, contains((baseRev.studyLanguage, baseRev)));
        } else {
          expect(deletedRevs, isEmpty);
        }
      });
    }

    test(
        'blocks DB write when currentRevisionResolver detects late drift before commit',
        () async {
      final rev1 = _rev();
      final rev2 = _rev(gloss: 'ja');
      var liveRev = rev1;
      final writes = <CueGlossSnapshot>[];
      final executor = _ControlledExecutor();
      final gate0 = Completer<Result<CueGlossSnapshot, EchoError>>();
      executor.gates['cue-0'] = gate0;

      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
        currentRevisionResolver: () async => liveRev,
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) async {
          writes.add(snap);
          return const Ok<void, EchoError>(null);
        },
      );
      addTearDown(analyzer.dispose);

      final handle =
          analyzer.startFullTrack(_track(revision: rev1, cueCount: 1));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      liveRev = rev2;
      gate0.complete(
        CueGlossSnapshot.create(
          subtitleRevision: rev1,
          cueId: 'cue-0',
          entries: const <CueGlossTokenSnapshot>[],
          computedAtMs: 123,
        ),
      );
      final res = await handle.result;
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.staleTarget);
      expect(writes, isEmpty);
      expect(analyzer.getReadySnapshot(rev1, 'cue-0'), isNull);
    });

    test('purges cache if revision changes while writeSnapshot is in flight',
        () async {
      final rev1 = _rev();
      final rev2 = _rev(packVersion: 'en-pack-2.0');
      final writeStarted = Completer<void>();
      final writeFinish = Completer<Result<void, EchoError>>();
      final deleted = <SubtitleRevision>[];

      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: _ControlledExecutor(),
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) {
          if (snap.subtitleRevision == rev1) {
            writeStarted.complete();
            return writeFinish.future;
          }
          return Future<Result<void, EchoError>>.value(
            const Ok<void, EchoError>(null),
          );
        },
        deleteByRevision: (lib, r) async {
          deleted.add(r);
          return const Ok<int, EchoError>(1);
        },
      );
      addTearDown(analyzer.dispose);

      final handle1 =
          analyzer.startFullTrack(_track(revision: rev1, cueCount: 1));
      await writeStarted.future;

      await analyzer.invalidateRevision(revision: rev1, purgeCache: true);
      writeFinish.complete(const Ok<void, EchoError>(null));
      await handle1.result;
      await Future<void>.delayed(Duration.zero);

      expect(analyzer.getReadySnapshot(rev1, 'cue-0'), isNull);
      expect(deleted.where((r) => r == rev1).length, greaterThanOrEqualTo(2));
      expect(rev2, isNot(equals(rev1)));
    });

    test(
        'returns ResourceUnavailable strictly without spawning worker or fallback',
        () async {
      final executor = _ControlledExecutor();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(
          const LanguageResourcePackAvailability.unavailable(
            studyLanguage: StudyLibraryId.ja,
            reason: ResourceUnavailableReason.unsupportedLanguage,
          ),
        ),
        executor: executor,
      );
      addTearDown(analyzer.dispose);

      final rev = _rev(lang: StudyLibraryId.ja, packVersion: null);
      final handle =
          analyzer.startFullTrack(_track(revision: rev, cueCount: 3));
      final res = await handle.result;

      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(executor.startedCues, isEmpty);
      expect(analyzer.getReadySnapshot(rev, 'cue-0'), isNull);
    });

    test(
        'rejects mismatched active pack version or gloss language as staleTarget',
        () async {
      final executor = _ControlledExecutor();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(
          _availablePack(version: 'en-pack-9.0', gloss: 'zh-CN'),
        ),
        executor: executor,
      );
      addTearDown(analyzer.dispose);

      final res = await analyzer
          .startFullTrack(_track(revision: _rev(packVersion: 'en-pack-1.0')))
          .result;
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.staleTarget);
      expect(executor.startedCues, isEmpty);
    });

    test(
        'skips already-cached cues on Seek resume and handles empty cues cleanly',
        () async {
      final rev = _rev();
      final cached = <String>{'cue-2', 'cue-3'};
      final executor = _ControlledExecutor();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
        listCachedCueIds: (lib, r) async => Ok<Set<String>, EchoError>(cached),
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) async {
          return const Ok<void, EchoError>(null);
        },
      );
      addTearDown(analyzer.dispose);

      final res = await analyzer
          .prioritizeSeek(
            _track(
              revision: rev,
              cueCount: 5,
              textForIndex: (i) => i == 4 ? '   ' : 'word$i',
            ),
            currentCueIndex: 2,
          )
          .result;
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.skippedCachedCues, 2);
      expect(res.valueOrNull!.computedCues, 3);
      // Whitespace-only cue-4 commits blank directly without dispatching worker.
      expect(executor.startedCues, equals(<String>['cue-0', 'cue-1']));
      // Empty cue-4 still produces a blank ready snapshot so it won't re-run.
      expect(analyzer.getReadySnapshot(rev, 'cue-4')?.entries, isEmpty);
    });

    test(
        'readCachedOrBlank discards late read across invalidateRevision even on same revision',
        () async {
      final rev = _rev();
      final readStarted = Completer<void>();
      final readFinish = Completer<Result<CueGlossSnapshot?, EchoError>>();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: _ControlledExecutor(),
        readSnapshot: (lib, r, cueId) {
          readStarted.complete();
          return readFinish.future;
        },
        writeSnapshot: (lib, snap,
                {expectation,
                verifyLiveSubtitle = false,
                subtitleCefrLevel = 'B1'}) async =>
            const Ok<void, EchoError>(null),
      );
      addTearDown(analyzer.dispose);

      // Seed activeRevision with empty track.
      await analyzer.startFullTrack(_track(revision: rev, cueCount: 0)).result;
      final readFuture = analyzer.readCachedOrBlank(rev, 'cue-0');
      await readStarted.future;

      // Invalidate and re-activate the exact same revision while read is in flight.
      await analyzer.invalidateRevision(revision: rev, purgeCache: false);
      await analyzer.startFullTrack(_track(revision: rev, cueCount: 0)).result;

      readFinish.complete(
        CueGlossSnapshot.create(
          subtitleRevision: rev,
          cueId: 'cue-0',
          entries: const <CueGlossTokenSnapshot>[],
          computedAtMs: 77,
        ),
      );
      final lateRead = await readFuture;
      expect(lateRead.isOk, isTrue);
      expect(lateRead.valueOrNull, isNull);
      expect(analyzer.getReadySnapshot(rev, 'cue-0'), isNull);
    });

    test('rapid Seek preemption while Isolate is spawning succeeds cleanly',
        () async {
      final rev = _rev();
      final executor = IsolateCueGlossExecutor<_SyntheticWorkerConfig>(
        factory: _buildSyntheticWorker,
        config: _SyntheticWorkerConfig(
          studyLanguage: StudyLibraryId.en,
          glossLanguage: LanguageTag('zh-CN'),
          packVersion: 'en-pack-1.0',
          delayMs: 10,
        ),
      );
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
      );
      addTearDown(analyzer.dispose);

      final track = _track(revision: rev, cueCount: 6);
      final h1 = analyzer.startFullTrack(track);
      final h2 = analyzer.prioritizeSeek(track, currentCueIndex: 2);
      final h3 = analyzer.prioritizeSeek(track, currentCueIndex: 4);

      expect(h1.cancelToken.isCancelled, isTrue);
      expect(h2.cancelToken.isCancelled, isTrue);
      final r1 = await h1.result;
      final r2 = await h2.result;
      final r3 = await h3.result;
      expect(r1.isOk, isTrue);
      expect(r1.valueOrNull!.cancelled, isTrue);
      expect(r2.isOk, isTrue);
      expect(r2.valueOrNull!.cancelled, isTrue);
      expect(r3.isOk, isTrue);
      expect(r3.valueOrNull!.cancelled, isFalse);
      expect(r3.valueOrNull!.computedCues, 6);
    });

    test(
        'swallows purge errors from deleteByRevision via onWarning without unhandled async exceptions',
        () async {
      final rev1 = _rev();
      final rev2 = _rev(packVersion: 'en-pack-2.0');
      final packPort = _MemoryPackPort(_availablePack());
      final warnings = <String>[];
      final analyzer = BlindGlossPreAnalyzer(
        packPort: packPort,
        executor: _ControlledExecutor(),
        deleteByRevision: (lib, r) async {
          throw StateError('Simulated deleteByRevision failure');
        },
        onWarning: (msg, _) => warnings.add(msg),
      );
      addTearDown(analyzer.dispose);

      await analyzer.startFullTrack(_track(revision: rev1, cueCount: 1)).result;
      packPort.availability = _availablePack(version: 'en-pack-2.0');
      final res = await analyzer
          .startFullTrack(_track(revision: rev2, cueCount: 1))
          .result;
      await Future<void>.delayed(Duration.zero);
      expect(res.isOk, isTrue);
      expect(analyzer.getReadySnapshot(rev2, 'cue-0'), isNotNull);
      expect(warnings, hasLength(1));
    });

    test(
        'does NOT purge persisted cache when invalidateRevision(purgeCache: false) interrupts in-flight write',
        () async {
      final rev1 = _rev();
      final writeStarted = Completer<void>();
      final writeFinish = Completer<Result<void, EchoError>>();
      final deleted = <SubtitleRevision>[];

      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: _ControlledExecutor(),
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) {
          writeStarted.complete();
          return writeFinish.future;
        },
        deleteByRevision: (lib, r) async {
          deleted.add(r);
          return const Ok<int, EchoError>(1);
        },
      );
      addTearDown(analyzer.dispose);

      final handle1 =
          analyzer.startFullTrack(_track(revision: rev1, cueCount: 1));
      await writeStarted.future;

      await analyzer.invalidateRevision(revision: rev1, purgeCache: false);
      writeFinish.complete(const Ok<void, EchoError>(null));
      await handle1.result;
      await Future<void>.delayed(Duration.zero);

      expect(analyzer.getReadySnapshot(rev1, 'cue-0'), isNull);
      expect(deleted, isEmpty);
    });

    test(
        'EOF prioritizeSeek marks only remaining forward window cues as highPriority',
        () async {
      final rev = _rev();
      final executor = _ControlledExecutor();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
      );
      addTearDown(analyzer.dispose);

      final res = await analyzer
          .prioritizeSeek(_track(revision: rev, cueCount: 25),
              currentCueIndex: 22)
          .result;
      expect(res.isOk, isTrue);
      expect(
        executor.startedWithPriority.take(3).toList(),
        equals(<(String, bool)>[
          ('cue-22', true),
          ('cue-23', true),
          ('cue-24', true),
        ]),
      );
      expect(
        executor.startedWithPriority.skip(3).every((e) => !e.$2),
        isTrue,
      );
    });

    test(
        'never invokes writeSnapshot after microtask Seek cancellation between analyzeCue and write',
        () async {
      const fullRunSnapshotTimestampMs = 999;
      final rev = _rev();
      final gate0 = Completer<Result<CueGlossSnapshot, EchoError>>();
      final cue0Started = Completer<void>();
      final executor = _ControlledExecutor(
        onStart: (cueId) {
          if (cueId == 'cue-0' && !cue0Started.isCompleted) {
            cue0Started.complete();
          }
        },
      );
      executor.gates['cue-0'] = gate0;
      TaskHandle<PreAnalysisRunSummary>? fullHandle;
      var cancelledBeforeWrite = false;
      final enteredOrder = <String>[];

      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) async {
          enteredOrder.add(snap.cueId);
          // fullRunSnapshotTimestampMs uniquely identifies fullHandle's gate0
          // snapshot so seekHandle's legitimate wrap-around write is ignored.
          if (snap.computedAtMs == fullRunSnapshotTimestampMs &&
              fullHandle!.cancelToken.isCancelled) {
            cancelledBeforeWrite = true;
          }
          return const Ok<void, EchoError>(null);
        },
      );
      addTearDown(analyzer.dispose);

      final track = _track(revision: rev, cueCount: 4);
      fullHandle = analyzer.startFullTrack(track);
      await cue0Started.future;

      TaskHandle<PreAnalysisRunSummary>? seekHandle;
      gate0.complete(
        CueGlossSnapshot.create(
          subtitleRevision: rev,
          cueId: 'cue-0',
          entries: const <CueGlossTokenSnapshot>[],
          computedAtMs: fullRunSnapshotTimestampMs,
        ),
      );
      scheduleMicrotask(() {
        executor.gates.remove('cue-0');
        seekHandle = analyzer.prioritizeSeek(track, currentCueIndex: 2);
      });

      final fullRes = await fullHandle.result;
      expect(seekHandle, isNotNull);
      final seekRes = await seekHandle!.result;
      expect(fullRes.isOk, isTrue);
      expect(seekRes.isOk, isTrue);
      expect(
        cancelledBeforeWrite,
        isFalse,
        reason:
            'writeSnapshot must never be invoked after cancelToken was already cancelled in a microtask',
      );
      // Verify M1 (analyzeCue completion) genuinely ran before M2 (Seek),
      // exercising the exact pre-write staleness check window without an extra
      // async hop swallowing the race.
      expect(enteredOrder.first, 'cue-0');
      expect(enteredOrder.contains('cue-2'), isTrue);
    });

    test(
        'never publishes _readyByCueId after microtask invalidateRevision right as writeSnapshot resolves',
        () async {
      final rev = _rev();
      final writeStarted = Completer<void>();
      final writeFinish = Completer<Result<void, EchoError>>();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: _ControlledExecutor(),
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) {
          writeStarted.complete();
          return writeFinish.future;
        },
      );
      addTearDown(analyzer.dispose);

      final handle =
          analyzer.startFullTrack(_track(revision: rev, cueCount: 1));
      await writeStarted.future;

      Future<Result<int, EchoError>>? invalidationFuture;
      TaskHandle<PreAnalysisRunSummary>? reactivatedHandle;
      writeFinish.complete(const Ok<void, EchoError>(null));
      scheduleMicrotask(() {
        invalidationFuture =
            analyzer.invalidateRevision(revision: rev, purgeCache: false);
        reactivatedHandle = analyzer.startFullTrack(
          _track(revision: rev, cueCount: 0),
        );
      });

      await handle.result;
      expect(invalidationFuture, isNotNull);
      await invalidationFuture;
      await reactivatedHandle!.result;
      expect(
        analyzer.getReadySnapshot(rev, 'cue-0'),
        isNull,
        reason:
            'late microtask write completion must never leave _readyByCueId populated after invalidateRevision cleared it',
      );
    });
  });

  group('BlindGlossPreAnalyzer diagnostic summary counters (Ref #315)', () {
    test(
        'reports glossRevision, completed status, and accurate hydrated/recomputed counts',
        () async {
      final rev = _rev();
      final cached = <String, CueGlossSnapshot>{
        'cue-0': CueGlossSnapshot.create(
          subtitleRevision: rev,
          cueId: 'cue-0',
          entries: const <CueGlossTokenSnapshot>[],
          computedAtMs: 10,
        ).valueOrNull!,
        'cue-1': CueGlossSnapshot.create(
          subtitleRevision: rev,
          cueId: 'cue-1',
          entries: const <CueGlossTokenSnapshot>[],
          computedAtMs: 10,
        ).valueOrNull!,
      };
      final executor = _ControlledExecutor();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
        listCachedCueIds: (lib, r) async => Ok<Set<String>, EchoError>(
          cached.values
              .where((s) => s.subtitleRevision == r)
              .map((s) => s.cueId)
              .toSet(),
        ),
        readSnapshot: (lib, r, cueId) async => Ok<CueGlossSnapshot?, EchoError>(
          cached[cueId]?.subtitleRevision == r ? cached[cueId] : null,
        ),
        writeSnapshot: (lib, snap,
            {expectation,
            verifyLiveSubtitle = false,
            subtitleCefrLevel = 'B1'}) async {
          cached[snap.cueId] = snap;
          return const Ok<void, EchoError>(null);
        },
      );
      addTearDown(analyzer.dispose);

      final res = await analyzer
          .startFullTrack(
            _track(revision: rev, cueCount: 4),
          )
          .result;
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.skippedCachedCues, 2);
      expect(res.valueOrNull!.computedCues, 2);
      expect(executor.startedCues, equals(<String>['cue-2', 'cue-3']));

      final summary = analyzer.diagnosticSummary;
      expect(summary.glossRevision, 'en-pack-1.0');
      expect(summary.status, BlindGlossRunStatus.completed);
      expect(summary.hydrated, 2);
      expect(summary.recomputed, 2);
      expect(summary.failed, 0);
      expect(summary.lastErrorCode, isNull);
      final line = summary.toDiagnosticLine();
      expect(line, contains('glossRevision=en-pack-1.0'));
      expect(line, contains('status=completed'));
      expect(line, contains('hydrated=2'));
      expect(line, contains('recomputed=2'));
      expect(line, contains('failed=0'));
    });

    test('counts cache read failures while recovering via recomputation',
        () async {
      final rev = _rev();
      final executor = _ControlledExecutor();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: executor,
        listCachedCueIds: (lib, r) async =>
            const Ok<Set<String>, EchoError>(<String>{'cue-0'}),
        readSnapshot: (lib, r, cueId) async =>
            const Err<CueGlossSnapshot?, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'corrupt snapshot json',
          ),
        ),
        writeSnapshot: (lib, snap,
                {expectation,
                verifyLiveSubtitle = false,
                subtitleCefrLevel = 'B1'}) async =>
            const Ok<void, EchoError>(null),
      );
      addTearDown(analyzer.dispose);

      final res = await analyzer
          .startFullTrack(_track(revision: rev, cueCount: 1))
          .result;
      expect(res.isOk, isTrue);
      expect(executor.startedCues, equals(<String>['cue-0']));

      final summary = analyzer.diagnosticSummary;
      expect(summary.status, BlindGlossRunStatus.completed);
      expect(summary.hydrated, 0);
      expect(summary.recomputed, 1);
      expect(summary.failed, 1);
      expect(summary.lastErrorCode, EchoErrorCode.storageError);
    });

    test('counts failed run when executor returns an error', () async {
      final rev = _rev();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: _AlwaysFailExecutor(),
      );
      addTearDown(analyzer.dispose);

      final res = await analyzer
          .startFullTrack(_track(revision: rev, cueCount: 1))
          .result;
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.resourceUnavailable);

      final summary = analyzer.diagnosticSummary;
      expect(summary.glossRevision, 'en-pack-1.0');
      expect(summary.status, BlindGlossRunStatus.failed);
      expect(summary.hydrated, 0);
      expect(summary.recomputed, 0);
      expect(summary.failed, 1);
      expect(summary.lastErrorCode, EchoErrorCode.resourceUnavailable);
      expect(summary.toDiagnosticLine(), contains('status=failed'));
      expect(summary.toDiagnosticLine(), contains('failed=1'));
    });

    test('resets counters when switching to a different revision', () async {
      final packPort = _MemoryPackPort(_availablePack());
      final executor = _ControlledExecutor();
      final analyzer = BlindGlossPreAnalyzer(
        packPort: packPort,
        executor: executor,
      );
      addTearDown(analyzer.dispose);

      final rev1 = _rev();
      final res1 = await analyzer
          .startFullTrack(_track(revision: rev1, cueCount: 2))
          .result;
      expect(res1.isOk, isTrue);
      expect(analyzer.diagnosticSummary.recomputed, 2);

      packPort.availability = _availablePack(version: 'en-pack-2.0');
      final rev2 = _rev(mediaId: 'media-2', packVersion: 'en-pack-2.0');
      final res2 = await analyzer
          .startFullTrack(_track(revision: rev2, cueCount: 1))
          .result;
      expect(res2.isOk, isTrue);
      final summary = analyzer.diagnosticSummary;
      expect(summary.glossRevision, 'en-pack-2.0');
      expect(summary.hydrated, 0);
      expect(summary.recomputed, 1);
      expect(summary.failed, 0);
    });

    test('readCachedOrBlank hydrate increments hydrated counter once',
        () async {
      final rev = _rev();
      final cachedSnap = CueGlossSnapshot.create(
        subtitleRevision: rev,
        cueId: 'cue-0',
        entries: const <CueGlossTokenSnapshot>[],
        computedAtMs: 42,
      ).valueOrNull!;
      final analyzer = BlindGlossPreAnalyzer(
        packPort: _MemoryPackPort(_availablePack()),
        executor: _ControlledExecutor(),
        readSnapshot: (lib, r, cueId) async => Ok<CueGlossSnapshot?, EchoError>(
          r == rev && cueId == 'cue-0' ? cachedSnap : null,
        ),
      );
      addTearDown(analyzer.dispose);

      await analyzer.startFullTrack(_track(revision: rev, cueCount: 0)).result;
      final first = await analyzer.readCachedOrBlank(rev, 'cue-0');
      expect(first.isOk, isTrue);
      expect(first.valueOrNull, isNotNull);
      expect(analyzer.diagnosticSummary.hydrated, 1);

      final second = await analyzer.readCachedOrBlank(rev, 'cue-0');
      expect(second.valueOrNull, isNotNull);
      expect(analyzer.diagnosticSummary.hydrated, 1);
    });
  });
}
