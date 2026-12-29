import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/context_gloss_ports.dart';
import 'package:engine_language/engine_language.dart' show BlindGlossPipeline;
import 'package:test/test.dart';

const String _oldEnFingerprint =
    'v2|mode=enhanced|base=-:-|pack=en-pack-1.0|model=-|adapter=en-blind-v1|lvl=A1|fam=0';
const String _newEnFingerprint =
    'v2|mode=enhanced|base=-:-|pack=en-pack-1.0|model=-|adapter=en-blind-v2|lvl=A1|fam=0';
const String _newEnB1Fingerprint =
    'v2|mode=enhanced|base=-:-|pack=en-pack-1.0|model=-|adapter=en-blind-v2|lvl=B1|fam=0';

final class _ContractPackPort implements LanguageResourcePackPort {
  const _ContractPackPort();

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async {
    final manifest = LanguageResourcePackManifest.create(
      studyLanguage: studyLanguage,
      packId: '${studyLanguage.value}-contract',
      version: 'en-pack-1.0',
      glossLanguage: LanguageTag('zh-Hans'),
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

final class _SnapshotExecutor implements CueGlossBatchExecutor {
  _SnapshotExecutor({required this.glossMarker});

  final String glossMarker;
  final List<String> analyzedCueIds = <String>[];

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async {
    analyzedCueIds.add(request.cueId);
    return _snapshotFor(
      request.subtitleRevision,
      request.cueId,
      shortGloss: '$glossMarker:${request.cueId}',
    );
  }

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}

final class _ContractDifficultyPort
    implements LemmaDifficultyPort, LemmaBaselineDifficultyPort {
  const _ContractDifficultyPort();

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  }) async =>
      LemmaDifficultyEntry.create(
        lemma: lemma,
        pos: pos,
        level: ObjectiveCefrLevel.c1,
        sourceId: 'contract-layer0',
      ).map((e) => e);

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupLemmaDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
  }) async =>
      LemmaDifficultyEntry.create(
        lemma: lemma,
        pos: 'n',
        level: ObjectiveCefrLevel.c1,
        sourceId: 'contract-layer0',
      ).map((e) => e);
}

final class _MissingMeaningZhSenseResolver implements ContextSenseResolverPort {
  const _MissingMeaningZhSenseResolver();

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async =>
      const Ok<CoarseSense?, EchoError>(null);
}

final class _PipelineExecutor implements CueGlossBatchExecutor {
  _PipelineExecutor(this._pipeline);

  final ContextGlossPort _pipeline;
  int analyzeCalls = 0;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) {
    analyzeCalls++;
    return _pipeline.analyzeCue(request, cancelToken: cancelToken);
  }

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}

Result<CueGlossSnapshot, EchoError> _snapshotFor(
  SubtitleRevision rev,
  String cueId, {
  required String shortGloss,
  ObjectiveCefrLevel level = ObjectiveCefrLevel.c1,
  bool includeSense = true,
}) {
  const surface = 'quantum';
  final keyRes = CueGlossEntryKey.create(
    subtitleRevision: rev,
    cueId: cueId,
    occurrenceIndex: 0,
    utf16Span: Utf16Span.create(start: 0, end: surface.length).valueOrNull!,
  );
  if (keyRes.isErr) {
    return Err<CueGlossSnapshot, EchoError>(keyRes.errorOrNull!);
  }

  CoarseSense? sense;
  if (includeSense) {
    final senseRes = CoarseSense.create(
      senseId: 'cs:$cueId:quantum:1',
      lemma: 'quantum',
      pos: 'n',
      shortGloss: shortGloss,
      glossLanguage: rev.glossLanguage,
    );
    if (senseRes.isErr) {
      return Err<CueGlossSnapshot, EchoError>(senseRes.errorOrNull!);
    }
    sense = senseRes.valueOrNull;
  }

  final entryRes = CueGlossTokenSnapshot.create(
    key: keyRes.valueOrNull!,
    surface: surface,
    lemma: 'quantum',
    pos: 'n',
    tokenIndices: const <int>[0],
    decision: BlindRevealDecision.revealedByLayer0,
    familiarity: PersonalFamiliarityState.unknown,
    layer0Difficulty: level,
    coarseSense: sense,
  );
  if (entryRes.isErr) {
    return Err<CueGlossSnapshot, EchoError>(entryRes.errorOrNull!);
  }
  return CueGlossSnapshot.create(
    subtitleRevision: rev,
    cueId: cueId,
    entries: <CueGlossTokenSnapshot>[entryRes.valueOrNull!],
    computedAtMs: 5000,
  );
}

SubtitleRevision _rev({
  String mediaId = 'media-1',
  String bindingId = 'bind-1',
  String digest = 'digest-1',
  String gloss = 'zh-Hans',
  required String fingerprint,
}) =>
    SubtitleRevision.create(
      studyLanguage: StudyLibraryId.en,
      mediaId: mediaId,
      primaryTrackBindingId: bindingId,
      effectiveSubtitleDigest: digest,
      glossLanguage: LanguageTag(gloss),
      activeResourcePackVersion: fingerprint,
    ).valueOrNull!;

PreAnalysisTrackInput _track(
  SubtitleRevision revision, {
  int cueCount = 2,
  ObjectiveCefrLevel userLevel = ObjectiveCefrLevel.a2,
  String Function(int index)? textForIndex,
}) =>
    PreAnalysisTrackInput(
      subtitleRevision: revision,
      userLevel: userLevel,
      cues: List<PreAnalysisCueInput>.generate(
        cueCount,
        (i) => PreAnalysisCueInput(
          cueId: 'cue-$i',
          cueIndex: i,
          text: textForIndex?.call(i) ?? 'quantum line $i',
        ),
      ),
    );

BlindGlossPreAnalyzer _buildAnalyzer(
  SqliteStorageBundle bundle, {
  required CueGlossBatchExecutor executor,
}) =>
    BlindGlossPreAnalyzer(
      packPort: const _ContractPackPort(),
      executor: executor,
      writeSnapshot: bundle.cueGlossCache.putSnapshot,
      readSnapshot: bundle.cueGlossCache.getSnapshot,
      listCachedCueIds: bundle.cueGlossCache.listCachedCueIds,
      deleteByRevision: bundle.cueGlossCache.deleteByRevision,
      lemmatizer: (surface, {pos, studyLanguage}) =>
          surface.trim().toLowerCase(),
    );

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_315_cache_contract_');
    bundle = SqliteStorageBundle.open(rootDir: tempDir);
  });

  tearDown(() async {
    await bundle.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'fresh analyzer ignores pre-seeded stale adapterVersion SQLite row and recomputes current fingerprint cleanly (Ref #315)',
    () async {
      final oldRev = _rev(fingerprint: _oldEnFingerprint);
      final newRev = _rev(fingerprint: _newEnFingerprint);
      expect(oldRev, isNot(equals(newRev)));

      for (var i = 0; i < 2; i++) {
        final staleRes = await bundle.cueGlossCache.putSnapshot(
          StudyLibraryId.en,
          _snapshotFor(
            oldRev,
            'cue-$i',
            shortGloss: 'stale-v1:cue-$i',
          ).valueOrNull!,
        );
        expect(staleRes.isOk, isTrue);
      }

      // Storage itself must never match the stale row against the new
      // fingerprint (6-tuple includes activeResourcePackVersion).
      expect(
        (await bundle.cueGlossCache.listCachedCueIds(StudyLibraryId.en, newRev))
            .valueOrNull,
        isEmpty,
      );
      final preCheck = await bundle.cueGlossCache.getSnapshot(
        StudyLibraryId.en,
        newRev,
        'cue-0',
      );
      expect(preCheck.isOk, isTrue);
      expect(preCheck.valueOrNull, isNull);

      final executor = _SnapshotExecutor(glossMarker: 'fresh-v2');
      final analyzer = _buildAnalyzer(bundle, executor: executor);
      addTearDown(analyzer.dispose);

      final res = await analyzer.startFullTrack(_track(newRev)).result;
      expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
      final summaryRun = res.valueOrNull!;
      expect(summaryRun.computedCues, 2);
      expect(summaryRun.skippedCachedCues, 0);
      expect(executor.analyzedCueIds, equals(<String>['cue-0', 'cue-1']));

      final freshSnap = analyzer.getReadySnapshot(newRev, 'cue-0');
      expect(freshSnap, isNotNull);
      expect(freshSnap!.subtitleRevision, equals(newRev));
      expect(freshSnap.entries.single.shortGloss, 'fresh-v2:cue-0');
      expect(analyzer.getReadySnapshot(oldRev, 'cue-0'), isNull);

      // Old revision row stays isolated and untouched; new revision row is
      // persisted with freshly computed values.
      final stillStale = await bundle.cueGlossCache.getSnapshot(
        StudyLibraryId.en,
        oldRev,
        'cue-0',
      );
      expect(
          stillStale.valueOrNull?.entries.single.shortGloss, 'stale-v1:cue-0');
      final persistedNew = await bundle.cueGlossCache.getSnapshot(
        StudyLibraryId.en,
        newRev,
        'cue-0',
      );
      expect(persistedNew.valueOrNull?.entries.single.shortGloss,
          'fresh-v2:cue-0');
      expect(
        (await bundle.cueGlossCache.listCachedCueIds(StudyLibraryId.en, newRev))
            .valueOrNull,
        hasLength(2),
      );

      final diag = analyzer.diagnosticSummary;
      expect(diag.glossRevision, _newEnFingerprint);
      expect(diag.status, BlindGlossRunStatus.completed);
      expect(diag.hydrated, 0);
      expect(diag.recomputed, 2);
      expect(diag.failed, 0);
    },
  );

  test(
    'fresh analyzer hydrates matching-fingerprint SQLite rows after cold reopen without recomputation (Ref #315)',
    () async {
      final rev = _rev(fingerprint: _newEnFingerprint);
      for (var i = 0; i < 3; i++) {
        final seedRes = await bundle.cueGlossCache.putSnapshot(
          StudyLibraryId.en,
          _snapshotFor(
            rev,
            'cue-$i',
            shortGloss: 'cached:cue-$i',
            level: ObjectiveCefrLevel.b2,
          ).valueOrNull!,
        );
        expect(seedRes.isOk, isTrue);
      }

      // Simulate cold app restart: close the SQLite pool and reopen a new
      // storage bundle over the same persisted directory.
      await bundle.closeAll();
      bundle = SqliteStorageBundle.open(rootDir: tempDir);

      final executor = _SnapshotExecutor(glossMarker: 'must-not-recompute');
      final analyzer = _buildAnalyzer(bundle, executor: executor);
      addTearDown(analyzer.dispose);

      final res =
          await analyzer.startFullTrack(_track(rev, cueCount: 3)).result;
      expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
      final runSummary = res.valueOrNull!;
      expect(runSummary.computedCues, 0);
      expect(runSummary.skippedCachedCues, 3);
      expect(executor.analyzedCueIds, isEmpty);

      for (var i = 0; i < 3; i++) {
        final snap = analyzer.getReadySnapshot(rev, 'cue-$i');
        expect(
          snap,
          isNotNull,
          reason: 'Cold reopen must hydrate cue-$i into memory',
        );
        expect(snap!.subtitleRevision, equals(rev));
        final entry = snap.entries.single;
        expect(entry.shortGloss, 'cached:cue-$i');
        expect(entry.layer0Difficulty, ObjectiveCefrLevel.b2);
        expect(entry.decision, BlindRevealDecision.revealedByLayer0);
      }

      final diag = analyzer.diagnosticSummary;
      expect(diag.glossRevision, _newEnFingerprint);
      expect(diag.status, BlindGlossRunStatus.completed);
      expect(diag.hydrated, 3);
      expect(diag.recomputed, 0);
      expect(diag.failed, 0);
    },
  );

  test(
    'fresh analyzer hydrates matching-fingerprint SQLite rows across CEFR level switches without recomputation (Ref #315)',
    () async {
      final revA1 = _rev(fingerprint: _newEnFingerprint);
      final revB1 = _rev(fingerprint: _newEnB1Fingerprint);
      for (final entry in <(SubtitleRevision, String)>[
        (revA1, 'a1'),
        (revB1, 'b1'),
      ]) {
        final seedRes = await bundle.cueGlossCache.putSnapshot(
          StudyLibraryId.en,
          _snapshotFor(
            entry.$1,
            'cue-0',
            shortGloss: '${entry.$2}:cue-0',
          ).valueOrNull!,
        );
        expect(seedRes.isOk, isTrue);
      }

      final executor = _SnapshotExecutor(glossMarker: 'must-not-recompute');

      // Each fresh analyzer instance simulates a cold reopen after a level
      // switch, so persisted rows from the other level must hydrate directly.
      final a1Analyzer = _buildAnalyzer(bundle, executor: executor);
      final a1Res =
          await a1Analyzer.startFullTrack(_track(revA1, cueCount: 1)).result;
      expect(a1Res.isOk, isTrue);
      expect(a1Res.valueOrNull!.skippedCachedCues, 1);
      expect(
        a1Analyzer.getReadySnapshot(revA1, 'cue-0')?.entries.single.shortGloss,
        'a1:cue-0',
      );
      expect(a1Analyzer.diagnosticSummary.glossRevision, _newEnFingerprint);
      expect(a1Analyzer.diagnosticSummary.hydrated, 1);
      expect(a1Analyzer.diagnosticSummary.recomputed, 0);
      await a1Analyzer.dispose();

      final b1Analyzer = _buildAnalyzer(bundle, executor: executor);
      final b1Res =
          await b1Analyzer.startFullTrack(_track(revB1, cueCount: 1)).result;
      expect(b1Res.isOk, isTrue);
      expect(b1Res.valueOrNull!.skippedCachedCues, 1);
      expect(
        b1Analyzer.getReadySnapshot(revB1, 'cue-0')?.entries.single.shortGloss,
        'b1:cue-0',
      );
      expect(b1Analyzer.diagnosticSummary.glossRevision, _newEnB1Fingerprint);
      expect(b1Analyzer.diagnosticSummary.hydrated, 1);
      expect(b1Analyzer.diagnosticSummary.recomputed, 0);
      await b1Analyzer.dispose();

      final backA1Analyzer = _buildAnalyzer(bundle, executor: executor);
      final backA1Res =
          await backA1Analyzer.startFullTrack(_track(revA1, cueCount: 1)).result;
      expect(backA1Res.isOk, isTrue);
      expect(backA1Res.valueOrNull!.skippedCachedCues, 1);
      expect(backA1Analyzer.getReadySnapshot(revA1, 'cue-0'), isNotNull);
      expect(backA1Analyzer.diagnosticSummary.glossRevision, _newEnFingerprint);
      expect(backA1Analyzer.diagnosticSummary.hydrated, 1);
      expect(backA1Analyzer.diagnosticSummary.recomputed, 0);
      await backA1Analyzer.dispose();
      expect(executor.analyzedCueIds, isEmpty);
    },
  );

  test(
    'CEFR layer0 badges persist and hydrate independently of missing short Chinese gloss meaning_zh (Ref #315)',
    () async {
      final rev = _rev(
        mediaId: 'media-cefr',
        bindingId: 'bind-cefr',
        digest: 'digest-cefr',
        fingerprint: _newEnFingerprint,
      );
      final pipeline = BlindGlossPipeline(
        packPort: const _ContractPackPort(),
        difficultyPort: const _ContractDifficultyPort(),
        senseResolver: const _MissingMeaningZhSenseResolver(),
        lemmatizer: (surface, {pos}) => surface.trim().toLowerCase(),
      );
      final firstExecutor = _PipelineExecutor(pipeline);
      final firstAnalyzer = _buildAnalyzer(bundle, executor: firstExecutor);
      addTearDown(firstAnalyzer.dispose);

      final track = _track(
        rev,
        cueCount: 1,
        userLevel: ObjectiveCefrLevel.a2,
        textForIndex: (_) => 'pronunciation',
      );
      final firstRes = await firstAnalyzer.startFullTrack(track).result;
      expect(firstRes.isOk, isTrue, reason: '${firstRes.errorOrNull}');
      expect(firstExecutor.analyzeCalls, 1);

      final computedSnap = firstAnalyzer.getReadySnapshot(rev, 'cue-0')!;
      final computedEntry = computedSnap.entries.single;
      expect(computedEntry.lemma, 'pronunciation');
      expect(computedEntry.layer0Difficulty, ObjectiveCefrLevel.c1);
      expect(computedEntry.decision, BlindRevealDecision.revealedByLayer0);
      expect(computedEntry.shortGloss, isNull);
      expect(computedEntry.coarseSense, isNull);

      await firstAnalyzer.dispose();
      await bundle.closeAll();
      bundle = SqliteStorageBundle.open(rootDir: tempDir);

      final reopenedExecutor = _PipelineExecutor(pipeline);
      final reopenedAnalyzer =
          _buildAnalyzer(bundle, executor: reopenedExecutor);
      addTearDown(reopenedAnalyzer.dispose);

      final reopenedRes = await reopenedAnalyzer.startFullTrack(track).result;
      expect(reopenedRes.isOk, isTrue);
      expect(reopenedRes.valueOrNull!.skippedCachedCues, 1);
      expect(reopenedRes.valueOrNull!.computedCues, 0);
      expect(reopenedExecutor.analyzeCalls, 0);

      final hydratedSnap = reopenedAnalyzer.getReadySnapshot(rev, 'cue-0')!;
      final hydratedEntry = hydratedSnap.entries.single;
      expect(hydratedEntry.lemma, 'pronunciation');
      expect(hydratedEntry.layer0Difficulty, ObjectiveCefrLevel.c1);
      expect(hydratedEntry.decision, BlindRevealDecision.revealedByLayer0);
      expect(hydratedEntry.shortGloss, isNull);
      expect(hydratedEntry.coarseSense, isNull);

      final diag = reopenedAnalyzer.diagnosticSummary;
      expect(diag.status, BlindGlossRunStatus.completed);
      expect(diag.hydrated, 1);
      expect(diag.recomputed, 0);
      expect(diag.failed, 0);
    },
  );
}
