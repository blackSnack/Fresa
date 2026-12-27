import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:engine_language/context_gloss_ports.dart';
import 'package:engine_language/engine_language.dart'
    show BlindGlossPipeline, EnglishLemmatizer;
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

// ---------------------------------------------------------------------------
// Top-level sendable synthetic worker for real Isolate + real SQLite WAL tests
// ---------------------------------------------------------------------------

final class _StorageWorkerConfig {
  const _StorageWorkerConfig({
    required this.studyLanguage,
    required this.glossLanguage,
    required this.packVersion,
    this.delayMs = 0,
    this.cueStartedPort,
    this.blockCueId,
    this.blockSentinelPath,
  });

  final StudyLibraryId studyLanguage;
  final LanguageTag glossLanguage;
  final String packVersion;
  final int delayMs;
  final SendPort? cueStartedPort;
  final String? blockCueId;
  final String? blockSentinelPath;
}

final class _MutableStoragePackPort implements LanguageResourcePackPort {
  _MutableStoragePackPort(this.config);

  _StorageWorkerConfig config;

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async =>
      _StoragePackPort(config).inspectPack(studyLanguage);

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async =>
      _StoragePackPort(config).loadFilterData(studyLanguage);

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async =>
      _StoragePackPort(config).uninstallPack(studyLanguage);
}

final class _DirectSnapshotExecutor implements CueGlossBatchExecutor {
  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) {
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
        computedAtMs: 5000,
      ),
    );
  }

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}

final class _StoragePackPort implements LanguageResourcePackPort {
  const _StoragePackPort(this.config);

  final _StorageWorkerConfig config;

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async {
    final manifest = LanguageResourcePackManifest.create(
      studyLanguage: config.studyLanguage,
      packId: '${config.studyLanguage.value}-storage-fixture',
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
  ) async =>
      Ok<LanguageFilterPackData, EchoError>(
        LanguageFilterPackData.create(
          studyLanguage: studyLanguage,
          filterWords: const <String>['hmm', 'the'],
          uppercaseTechnicalAcronyms: const <String>['HMM'],
        ),
      );

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async =>
      const Ok<void, EchoError>(null);
}

final class _StorageDifficultyPort
    implements LemmaDifficultyPort, LemmaBaselineDifficultyPort {
  const _StorageDifficultyPort();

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
        sourceId: 'storage-fixture-layer0',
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
        sourceId: 'storage-fixture-layer0',
      ).map((e) => e);
}

final class _StorageSenseResolver implements ContextSenseResolverPort {
  const _StorageSenseResolver(this.config);

  final _StorageWorkerConfig config;

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async {
    final sentinelPath = config.blockSentinelPath;
    if (config.blockCueId == query.cueId &&
        sentinelPath != null &&
        File(sentinelPath).existsSync()) {
      config.cueStartedPort?.send(query.cueId);
      // Wait indefinitely until Isolate.kill(immediate) preempts this worker.
      await Completer<void>().future;
    }
    config.cueStartedPort?.send(query.cueId);
    if (config.delayMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: config.delayMs));
    }
    return CoarseSense.create(
      senseId: 'cs:${query.lemma}:1',
      lemma: query.lemma,
      pos: query.pos ?? 'n',
      shortGloss: '${config.studyLanguage.value}:${query.lemma}',
      glossLanguage: query.subtitleRevision.glossLanguage,
      sourceSynsetIds: <String>[Isolate.current.debugName ?? 'unnamed'],
    ).map((s) => s);
  }
}

String _lemmatizeEnSurface(String surface, {String? pos}) =>
    EnglishLemmatizer().lemmatize(surface);

String _lemmatizePreAnalysis(
  String surface, {
  StudyLibraryId? studyLanguage,
  String? pos,
}) =>
    studyLanguage == StudyLibraryId.en
        ? EnglishLemmatizer().lemmatize(surface)
        : surface.trim().toLowerCase();

ContextGlossPort _buildStorageWorker(_StorageWorkerConfig config) =>
    BlindGlossPipeline(
      packPort: _StoragePackPort(config),
      difficultyPort: const _StorageDifficultyPort(),
      senseResolver: _StorageSenseResolver(config),
      lemmatizer: _lemmatizeEnSurface,
    );

String _sha256(String raw) => sha256.convert(utf8.encode(raw)).toString();

Future<({MediaItemRecord media, String bindingId, MediaTaskExpectation expectation})>
    _seedMediaWithSubtitles(
  SqliteStorageBundle bundle,
  Directory rootDir, {
  required StudyLibraryId libraryId,
  required String mediaId,
  required String bindingId,
  required String languageCode,
  required List<ParsedSubtitleCue> cues,
  String? contentFingerprint = 'fp-v1',
}) async {
  final fakeVideo = File('${rootDir.path}/src_${libraryId.value}_$mediaId.mp4');
  await fakeVideo.writeAsBytes(const <int>[0, 1, 2, 3]);
  final importRes = await bundle.mediaLibrary.importMediaItem(
    libraryId,
    NewMediaItemRequest(
      mediaType: 'video',
      title: 'Demo $mediaId',
      sourceScheme: MediaSourceScheme.local,
      sourceUri: fakeVideo.path,
      contentFingerprint: contentFingerprint,
      durationMs: 600000,
    ),
  );
  expect(importRes.isOk, isTrue, reason: '${importRes.errorOrNull}');
  final media = importRes.valueOrNull!;

  final payloadJson = jsonEncode(
    cues.map((c) => c.toJson()).toList(growable: false),
  );
  final sha = _sha256(payloadJson);
  final bindingRes = await bundle.mediaLibrary.saveSubtitleBinding(
    libraryId,
    SubtitleBindingRecord(
      id: bindingId,
      mediaId: media.id,
      slot: SubtitleSlot.primaryTarget,
      originType: 'local_sidecar',
      languageCode: languageCode,
      fileBlobHash: sha,
      updatedAt: 1000,
    ),
    payload: SubtitlePayloadRecord(
      sha256: sha,
      payloadJson: payloadJson,
      byteSize: utf8.encode(payloadJson).length,
      createdAt: 1000,
      updatedAt: 1000,
    ),
  );
  expect(bindingRes.isOk, isTrue);

  return (
    media: media,
    bindingId: bindingId,
    expectation: BackgroundTaskBinding.fromMediaItem(libraryId, media)
        .toExpectation(),
  );
}

List<ParsedSubtitleCue> _makeCues(int count, {String prefix = 'problems'}) =>
    List<ParsedSubtitleCue>.generate(
      count,
      (i) => ParsedSubtitleCue(
        index: i,
        startMs: i * 10000,
        endMs: i * 10000 + 2000,
        text: '$prefix $i.',
      ),
    );

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_f2_02_storage_');
    bundle = SqliteStorageBundle.open(rootDir: tempDir);
  });

  tearDown(() async {
    await bundle.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<PreAnalysisTrackInput> buildTrack({
    required StudyLibraryId libraryId,
    required String mediaId,
    required String packVersion,
    required MediaTaskExpectation expectation,
    String glossLang = 'zh-CN',
    String cefrLevel = 'B1',
  }) async {
    final snapRes = await bundle.subtitleSnapshot.loadEffectiveSnapshot(
      libraryId,
      mediaId,
      cefrLevel: cefrLevel,
    );
    expect(snapRes.isOk, isTrue);
    final snap = snapRes.valueOrNull!;
    final digest = computeEffectiveSubtitleDigest(snap);
    expect(digest, isNotNull);
    final rev = SubtitleRevision.create(
      studyLanguage: libraryId,
      mediaId: mediaId,
      primaryTrackBindingId: snap.primaryBindingId!,
      effectiveSubtitleDigest: digest!,
      glossLanguage: LanguageTag(glossLang),
      activeResourcePackVersion: packVersion,
    ).valueOrNull!;
    return PreAnalysisTrackInput(
      subtitleRevision: rev,
      userLevel: ObjectiveCefrLevel.a2,
      cues: snap.cues
          .map(
            (c) => PreAnalysisCueInput(
              cueId: 'cue-${c.index}',
              cueIndex: c.index,
              text: c.text,
            ),
          )
          .toList(growable: false),
      expectation: expectation,
      verifyLiveSubtitle: true,
      subtitleCefrLevel: cefrLevel,
    );
  }

  BlindGlossPreAnalyzer buildAnalyzer({
    required StudyLibraryId libraryId,
    required String packVersion,
    String glossLang = 'zh-CN',
    int delayMs = 0,
  }) {
    final config = _StorageWorkerConfig(
      studyLanguage: libraryId,
      glossLanguage: LanguageTag(glossLang),
      packVersion: packVersion,
      delayMs: delayMs,
    );
    return BlindGlossPreAnalyzer(
      packPort: _StoragePackPort(config),
      executor: IsolateCueGlossExecutor<_StorageWorkerConfig>(
        factory: _buildStorageWorker,
        config: config,
      ),
      lemmatizer: _lemmatizePreAnalysis,
      familiarityLookup: bundle.personalFamiliarity.getFamiliarityMap,
      writeSnapshot: bundle.cueGlossCache.putSnapshot,
      readSnapshot: bundle.cueGlossCache.getSnapshot,
      listCachedCueIds: bundle.cueGlossCache.listCachedCueIds,
      deleteByRevision: bundle.cueGlossCache.deleteByRevision,
    );
  }

  test('persists Isolate snapshots to real WAL cue_gloss_cache, applies personal_familiarity via lemma, and resumes on Seek', () async {
    final seeded = await _seedMediaWithSubtitles(
      bundle,
      tempDir,
      libraryId: StudyLibraryId.en,
      mediaId: 'm-1',
      bindingId: 'b-1',
      languageCode: 'en',
      cues: _makeCues(26, prefix: 'problems'),
    );
    // Mark canonical lemma 'problem' as mastered so inflected 'problems' masks.
    await bundle.personalFamiliarity.upsertFamiliarity(
      StudyLibraryId.en,
      PersonalFamiliarityRecord.create(
        libraryId: StudyLibraryId.en,
        lemma: 'problem',
        state: PersonalFamiliarityState.mastered,
        source: FamiliaritySource.userExplicit,
        updatedAt: 2000,
      ).valueOrNull!,
    );

    final track = await buildTrack(
      libraryId: StudyLibraryId.en,
      mediaId: seeded.media.id,
      packVersion: 'en-1.0',
      expectation: seeded.expectation,
    );
    final analyzer = buildAnalyzer(
      libraryId: StudyLibraryId.en,
      packVersion: 'en-1.0',
    );
    addTearDown(analyzer.dispose);

    final firstRes = await analyzer.startFullTrack(track).result;
    expect(firstRes.isOk, isTrue);
    expect(track.cues, hasLength(26));
    expect(firstRes.valueOrNull!.computedCues, track.cues.length);

    final cachedIds = await bundle.cueGlossCache.listCachedCueIds(
      StudyLibraryId.en,
      track.subtitleRevision,
    );
    expect(cachedIds.isOk, isTrue);
    expect(cachedIds.valueOrNull, hasLength(track.cues.length));

    final storedCue0 = await bundle.cueGlossCache.getSnapshot(
      StudyLibraryId.en,
      track.subtitleRevision,
      'cue-0',
    );
    expect(storedCue0.isOk, isTrue);
    expect(storedCue0.valueOrNull, isNotNull);
    expect(
      storedCue0.valueOrNull!.entries.first.decision,
      BlindRevealDecision.maskedMastered,
    );

    // Seeking on the same already-cached revision skips all cues cleanly.
    final resumeRes = await analyzer
        .prioritizeSeek(track, currentCueIndex: 5)
        .result;
    expect(resumeRes.isOk, isTrue);
    expect(resumeRes.valueOrNull!.skippedCachedCues, track.cues.length);
    expect(resumeRes.valueOrNull!.computedCues, 0);
  });

  test('Seek cancels prior real SQLite pre-analysis window and commits priority cues first', () async {
    final seeded = await _seedMediaWithSubtitles(
      bundle,
      tempDir,
      libraryId: StudyLibraryId.en,
      mediaId: 'm-seek',
      bindingId: 'b-seek',
      languageCode: 'en',
      cues: _makeCues(28, prefix: 'quantum'),
    );
    final track = await buildTrack(
      libraryId: StudyLibraryId.en,
      mediaId: seeded.media.id,
      packVersion: 'en-1.0',
      expectation: seeded.expectation,
    );
    expect(track.cues, hasLength(28));

    final workerEvents = ReceivePort();
    addTearDown(workerEvents.close);
    final cue0Committed = Completer<void>();
    final cue1InWorker = Completer<void>();
    final workerSub = workerEvents.listen((Object? event) {
      if (event == 'cue-1' && !cue1InWorker.isCompleted) {
        cue1InWorker.complete();
      }
    });
    addTearDown(workerSub.cancel);

    final blockSentinel = File('${tempDir.path}/block_cue1.lock');
    await blockSentinel.writeAsString('1');
    final config = _StorageWorkerConfig(
      studyLanguage: StudyLibraryId.en,
      glossLanguage: LanguageTag('zh-CN'),
      packVersion: 'en-1.0',
      cueStartedPort: workerEvents.sendPort,
      blockCueId: 'cue-1',
      blockSentinelPath: blockSentinel.path,
    );
    final enteredOrder = <String>[];
    final writtenOrder = <String>[];
    final analyzer = BlindGlossPreAnalyzer(
      packPort: _StoragePackPort(config),
      executor: IsolateCueGlossExecutor<_StorageWorkerConfig>(
        factory: _buildStorageWorker,
        config: config,
      ),
      lemmatizer: _lemmatizePreAnalysis,
      familiarityLookup: bundle.personalFamiliarity.getFamiliarityMap,
      writeSnapshot: (
        lib,
        snap, {
        expectation,
        verifyLiveSubtitle = false,
        subtitleCefrLevel = 'B1',
      }) async {
        enteredOrder.add(snap.cueId);
        final res = await bundle.cueGlossCache.putSnapshot(
          lib,
          snap,
          expectation: expectation,
          verifyLiveSubtitle: verifyLiveSubtitle,
          subtitleCefrLevel: subtitleCefrLevel,
        );
        if (res.isOk) {
          writtenOrder.add(snap.cueId);
          if (snap.cueId == 'cue-0' && !cue0Committed.isCompleted) {
            cue0Committed.complete();
          }
        }
        return res;
      },
      readSnapshot: bundle.cueGlossCache.getSnapshot,
      listCachedCueIds: bundle.cueGlossCache.listCachedCueIds,
      deleteByRevision: bundle.cueGlossCache.deleteByRevision,
    );
    addTearDown(analyzer.dispose);

    final fullHandle = analyzer.startFullTrack(track);
    await cue0Committed.future;
    await cue1InWorker.future;

    // cue1InWorker only fires after fullHandle finished cue-0's writeSnapshot,
    // published cue-0 (computedCues == 1), and dispatched cue-1 to the worker.
    final startEnteredIdx = enteredOrder.length;
    final startWrittenIdx = writtenOrder.length;
    expect(enteredOrder.take(startEnteredIdx), equals(<String>['cue-0']));
    expect(writtenOrder.take(startWrittenIdx), equals(<String>['cue-0']));

    final seekHandle = analyzer.prioritizeSeek(track, currentCueIndex: 6);
    expect(fullHandle.cancelToken.isCancelled, isTrue);
    // Worker already verified blockSentinel existed before signaling
    // cue1InWorker and entering the wait, so deleting it now lets the
    // replacement Isolate complete cue-1 after Seek wraps back around.
    if (await blockSentinel.exists()) {
      await blockSentinel.delete();
    }

    final fullRes = await fullHandle.result;
    final seekRes = await seekHandle.result;
    expect(fullRes.isOk, isTrue);
    expect(fullRes.valueOrNull!.cancelled, isTrue);
    expect(fullRes.valueOrNull!.computedCues, 1);
    expect(fullRes.valueOrNull!.discardedLateCues, greaterThanOrEqualTo(1));
    expect(seekRes.isOk, isTrue);
    expect(seekRes.valueOrNull!.cancelled, isFalse);

    final expectedWindow = List<String>.generate(21, (i) => 'cue-${6 + i}');
    expect(
      enteredOrder.sublist(startEnteredIdx).take(expectedWindow.length).toList(),
      equals(expectedWindow),
    );
    expect(
      writtenOrder.sublist(startWrittenIdx).take(expectedWindow.length).toList(),
      equals(expectedWindow),
    );
    final cached = (await bundle.cueGlossCache.listCachedCueIds(
      StudyLibraryId.en,
      track.subtitleRevision,
    ))
        .valueOrNull!;
    expect(cached, hasLength(28));
  });

  test('pre-Seek in-flight real SQLite write settles cleanly without polluting post-Seek dispatch order or stale run state', () async {
    final seeded = await _seedMediaWithSubtitles(
      bundle,
      tempDir,
      libraryId: StudyLibraryId.en,
      mediaId: 'm-inflight-seek',
      bindingId: 'b-inflight-seek',
      languageCode: 'en',
      cues: _makeCues(28, prefix: 'quantum'),
    );
    final track = await buildTrack(
      libraryId: StudyLibraryId.en,
      mediaId: seeded.media.id,
      packVersion: 'en-1.0',
      expectation: seeded.expectation,
    );

    final config = _StorageWorkerConfig(
      studyLanguage: StudyLibraryId.en,
      glossLanguage: LanguageTag('zh-CN'),
      packVersion: 'en-1.0',
    );
    final cue0WriteEntered = Completer<void>();
    final releaseCue0Write = Completer<void>();
    final cue0CompletionRecorded = Completer<void>();
    final completionOrder = <String>[];
    final preSeekDispatched = <String>[];
    final postSeekDispatched = <String>[];
    var seekIssued = false;

    final analyzer = BlindGlossPreAnalyzer(
      packPort: _StoragePackPort(config),
      executor: IsolateCueGlossExecutor<_StorageWorkerConfig>(
        factory: _buildStorageWorker,
        config: config,
      ),
      lemmatizer: _lemmatizePreAnalysis,
      familiarityLookup: bundle.personalFamiliarity.getFamiliarityMap,
      writeSnapshot: (
        lib,
        snap, {
        expectation,
        verifyLiveSubtitle = false,
        subtitleCefrLevel = 'B1',
      }) async {
        if (seekIssued) {
          postSeekDispatched.add(snap.cueId);
        } else {
          preSeekDispatched.add(snap.cueId);
        }
        final txFuture = bundle.cueGlossCache.putSnapshot(
          lib,
          snap,
          expectation: expectation,
          verifyLiveSubtitle: verifyLiveSubtitle,
          subtitleCefrLevel: subtitleCefrLevel,
        );
        if (snap.cueId == 'cue-0' && !cue0WriteEntered.isCompleted) {
          cue0WriteEntered.complete();
          await releaseCue0Write.future;
        }
        final res = await txFuture;
        if (seekIssued &&
            snap.cueId == 'cue-6' &&
            !cue0CompletionRecorded.isCompleted) {
          // Guarantee deterministic reproduction of cue-0 completing before
          // cue-6 in naive completion-order tracking without altering dispatch.
          await cue0CompletionRecorded.future;
        }
        if (res.isOk) {
          completionOrder.add(snap.cueId);
          if (snap.cueId == 'cue-0' && !cue0CompletionRecorded.isCompleted) {
            cue0CompletionRecorded.complete();
          }
        }
        return res;
      },
      readSnapshot: bundle.cueGlossCache.getSnapshot,
      listCachedCueIds: bundle.cueGlossCache.listCachedCueIds,
      deleteByRevision: bundle.cueGlossCache.deleteByRevision,
    );
    addTearDown(analyzer.dispose);

    final fullHandle = analyzer.startFullTrack(track);
    await cue0WriteEntered.future;

    // Reproduce CI #51771484999 deterministically: Seek fires while cue-0's
    // real SQLite write is already in flight and not yet appended on completion.
    final completionStartIdx = completionOrder.length;
    expect(completionStartIdx, 0);
    expect(preSeekDispatched, equals(<String>['cue-0']));

    seekIssued = true;
    final seekHandle = analyzer.prioritizeSeek(track, currentCueIndex: 6);
    expect(fullHandle.cancelToken.isCancelled, isTrue);

    // Release cue-0 after Seek already started.
    releaseCue0Write.complete();

    final fullRes = await fullHandle.result;
    final seekRes = await seekHandle.result;
    expect(fullRes.isOk, isTrue);
    expect(fullRes.valueOrNull!.cancelled, isTrue);
    expect(fullRes.valueOrNull!.computedCues, 0);
    expect(fullRes.valueOrNull!.discardedLateCues, 1);
    expect(seekRes.isOk, isTrue);
    expect(seekRes.valueOrNull!.cancelled, isFalse);

    final expectedWindow = List<String>.generate(21, (i) => 'cue-${6 + i}');
    // Post-Seek dispatches strictly obey the forward-20 priority window.
    expect(
      postSeekDispatched.take(expectedWindow.length).toList(),
      equals(expectedWindow),
    );
    // Naive completion-order slicing captures the pre-Seek in-flight cue-0 at
    // index 0, shifting cue-26 out of take(21) — matching CI #51771484999.
    final naiveCompletionSlice =
        completionOrder.sublist(completionStartIdx).take(21).toList();
    expect(naiveCompletionSlice.first, 'cue-0');
    expect(
      naiveCompletionSlice.skip(1).toList(),
      equals(List<String>.generate(20, (i) => 'cue-${6 + i}')),
    );
    // Same-revision Seek preserves valid persisted cue-0 and completes all 28.
    final cached = (await bundle.cueGlossCache.listCachedCueIds(
      StudyLibraryId.en,
      track.subtitleRevision,
    ))
        .valueOrNull!;
    expect(cached, hasLength(28));
  });

  test('different-revision invalidation leaves zero residual old row in real SQLite after oldHandle completes even when write was in flight', () async {
    final seeded = await _seedMediaWithSubtitles(
      bundle,
      tempDir,
      libraryId: StudyLibraryId.en,
      mediaId: 'm-rev-purge',
      bindingId: 'b-rev-purge',
      languageCode: 'en',
      cues: _makeCues(1, prefix: 'quantum'),
    );
    final trackV1 = await buildTrack(
      libraryId: StudyLibraryId.en,
      mediaId: seeded.media.id,
      packVersion: 'en-1.0',
      expectation: seeded.expectation,
    );
    final trackV2 = await buildTrack(
      libraryId: StudyLibraryId.en,
      mediaId: seeded.media.id,
      packVersion: 'en-2.0',
      expectation: seeded.expectation,
    );
    final rev1 = trackV1.subtitleRevision;
    final rev2 = trackV2.subtitleRevision;
    expect(rev2, isNot(equals(rev1)));

    final rev1WriteEntered = Completer<void>();
    final releaseRev1Write = Completer<void>();
    final packPort = _MutableStoragePackPort(_StorageWorkerConfig(
      studyLanguage: StudyLibraryId.en,
      glossLanguage: LanguageTag('zh-CN'),
      packVersion: 'en-1.0',
    ));
    final configV2 = _StorageWorkerConfig(
      studyLanguage: StudyLibraryId.en,
      glossLanguage: LanguageTag('zh-CN'),
      packVersion: 'en-2.0',
    );
    var rev1PurgesCompleted = 0;
    final analyzer = BlindGlossPreAnalyzer(
      packPort: packPort,
      executor: _DirectSnapshotExecutor(),
      lemmatizer: _lemmatizePreAnalysis,
      familiarityLookup: bundle.personalFamiliarity.getFamiliarityMap,
      writeSnapshot: (
        lib,
        snap, {
        expectation,
        verifyLiveSubtitle = false,
        subtitleCefrLevel = 'B1',
      }) async {
        if (snap.subtitleRevision == rev1 && !rev1WriteEntered.isCompleted) {
          rev1WriteEntered.complete();
          await releaseRev1Write.future;
        }
        return bundle.cueGlossCache.putSnapshot(
          lib,
          snap,
          expectation: expectation,
          verifyLiveSubtitle: verifyLiveSubtitle,
          subtitleCefrLevel: subtitleCefrLevel,
        );
      },
      readSnapshot: bundle.cueGlossCache.getSnapshot,
      listCachedCueIds: bundle.cueGlossCache.listCachedCueIds,
      deleteByRevision: (lib, r) async {
        final res = await bundle.cueGlossCache.deleteByRevision(lib, r);
        if (r == rev1) {
          rev1PurgesCompleted++;
        }
        return res;
      },
    );
    addTearDown(analyzer.dispose);

    final oldHandle = analyzer.startFullTrack(trackV1);
    await rev1WriteEntered.future;

    // Switch active resource pack version (verifyLiveSubtitle cannot reject
    // pack-version drift inside SQLite, so post-write purge is essential).
    packPort.config = configV2;
    final newHandle = analyzer.startFullTrack(trackV2);
    expect(oldHandle.cancelToken.isCancelled, isTrue);
    expect(analyzer.getReadySnapshot(rev1, 'cue-0'), isNull);

    // Wait for newHandle to finish its initial stale purge and commit rev2
    // BEFORE releasing rev1's in-flight write, so rev1 strictly lands last.
    final newRes = await newHandle.result;
    expect(newRes.isOk, isTrue);
    expect(newRes.valueOrNull!.cancelled, isFalse);

    releaseRev1Write.complete();
    final oldRes = await oldHandle.result;
    expect(oldRes.isOk, isTrue);
    expect(oldRes.valueOrNull!.cancelled, isTrue);
    expect(oldRes.valueOrNull!.computedCues, 0);
    expect(oldRes.valueOrNull!.discardedLateCues, 1);
    // Post-write purge must have finished BEFORE oldHandle.result resolves.
    expect(rev1PurgesCompleted, 2);

    // Immediately after oldHandle.result resolves (zero sleep), rev1 must have
    // zero residual rows in real SQLite and must never be displayed.
    final staleDbSnap = await bundle.cueGlossCache.getSnapshot(
      StudyLibraryId.en,
      rev1,
      'cue-0',
    );
    expect(staleDbSnap.isOk, isTrue);
    expect(staleDbSnap.valueOrNull, isNull);
    final staleIds = await bundle.cueGlossCache.listCachedCueIds(
      StudyLibraryId.en,
      rev1,
    );
    expect(staleIds.valueOrNull, isEmpty);
    expect(analyzer.getReadySnapshot(rev1, 'cue-0'), isNull);
    final readStale = await analyzer.readCachedOrBlank(rev1, 'cue-0');
    expect(readStale.isOk, isTrue);
    expect(readStale.valueOrNull, isNull);

    // New revision row remains intact and readable.
    final liveDbSnap = await bundle.cueGlossCache.getSnapshot(
      StudyLibraryId.en,
      rev2,
      'cue-0',
    );
    expect(liveDbSnap.valueOrNull, isNotNull);
    expect(analyzer.getReadySnapshot(rev2, 'cue-0'), isNotNull);
  });

  group('D24 & live subtitle writeback negative cases', () {
    CueGlossSnapshot makeSnap(SubtitleRevision rev, String cueId) =>
        CueGlossSnapshot.create(
          subtitleRevision: rev,
          cueId: cueId,
          entries: const <CueGlossTokenSnapshot>[],
          computedAtMs: 5000,
        ).valueOrNull!;

    test('rejects write when media was deleted', () async {
      final seeded = await _seedMediaWithSubtitles(
        bundle,
        tempDir,
        libraryId: StudyLibraryId.en,
        mediaId: 'm-del',
        bindingId: 'b-del',
        languageCode: 'en',
        cues: _makeCues(2),
      );
      final track = await buildTrack(
        libraryId: StudyLibraryId.en,
        mediaId: seeded.media.id,
        packVersion: 'en-1.0',
        expectation: seeded.expectation,
      );
      final delRes = await bundle.smartDelete.deleteMedia(
        StudyLibraryId.en,
        seeded.media.id,
        SmartDeleteMode.deleteWithRecords,
      );
      expect(delRes.isOk, isTrue);
      // Original user source file on disk must never be deleted by Smart Delete.
      expect(await File(seeded.media.sourceUri).exists(), isTrue);

      final writeRes = await bundle.cueGlossCache.putSnapshot(
        StudyLibraryId.en,
        makeSnap(track.subtitleRevision, 'cue-0'),
        expectation: seeded.expectation,
        verifyLiveSubtitle: true,
        subtitleCefrLevel: 'B1',
      );
      expect(writeRes.isErr, isTrue);
      expect(writeRes.errorOrNull!.code, EchoErrorCode.notFound);
      expect(
        (await bundle.cueGlossCache.getSnapshot(
          StudyLibraryId.en,
          track.subtitleRevision,
          'cue-0',
        ))
            .valueOrNull,
        isNull,
      );
    });

    test('rejects write when media fingerprint or source identity changed', () async {
      final seeded = await _seedMediaWithSubtitles(
        bundle,
        tempDir,
        libraryId: StudyLibraryId.en,
        mediaId: 'm-fp',
        bindingId: 'b-fp',
        languageCode: 'en',
        cues: _makeCues(2),
        contentFingerprint: 'fp-old',
      );
      final track = await buildTrack(
        libraryId: StudyLibraryId.en,
        mediaId: seeded.media.id,
        packVersion: 'en-1.0',
        expectation: seeded.expectation,
      );

      final updated = seeded.media.copyWith(contentFingerprint: 'fp-new');
      expect(
        (await bundle.mediaLibrary.updateMediaItem(StudyLibraryId.en, updated))
            .isOk,
        isTrue,
      );

      final writeRes = await bundle.cueGlossCache.putSnapshot(
        StudyLibraryId.en,
        makeSnap(track.subtitleRevision, 'cue-0'),
        expectation: seeded.expectation,
        verifyLiveSubtitle: true,
        subtitleCefrLevel: 'B1',
      );
      expect(writeRes.isErr, isTrue);
      expect(writeRes.errorOrNull!.code, EchoErrorCode.staleTarget);
    });

    test('rejects write when primary track binding was replaced', () async {
      final seeded = await _seedMediaWithSubtitles(
        bundle,
        tempDir,
        libraryId: StudyLibraryId.en,
        mediaId: 'm-track',
        bindingId: 'b-old',
        languageCode: 'en',
        cues: _makeCues(2),
      );
      final track = await buildTrack(
        libraryId: StudyLibraryId.en,
        mediaId: seeded.media.id,
        packVersion: 'en-1.0',
        expectation: seeded.expectation,
      );

      // Replace primary track with a different binding ID.
      final newPayloadJson = jsonEncode(
        _makeCues(2).map((c) => c.toJson()).toList(growable: false),
      );
      final newSha = _sha256(newPayloadJson);
      expect(
        (await bundle.mediaLibrary.saveSubtitleBinding(
          StudyLibraryId.en,
          SubtitleBindingRecord(
            id: 'b-new',
            mediaId: seeded.media.id,
            slot: SubtitleSlot.primaryTarget,
            originType: 'local_sidecar',
            languageCode: 'en',
            fileBlobHash: newSha,
            updatedAt: 2000,
          ),
          payload: SubtitlePayloadRecord(
            sha256: newSha,
            payloadJson: newPayloadJson,
            byteSize: utf8.encode(newPayloadJson).length,
            createdAt: 2000,
            updatedAt: 2000,
          ),
        ))
            .isOk,
        isTrue,
      );

      final writeRes = await bundle.cueGlossCache.putSnapshot(
        StudyLibraryId.en,
        makeSnap(track.subtitleRevision, 'cue-0'),
        expectation: seeded.expectation,
        verifyLiveSubtitle: true,
        subtitleCefrLevel: 'B1',
      );
      expect(writeRes.isErr, isTrue);
      expect(writeRes.errorOrNull!.code, EchoErrorCode.staleTarget);
    });

    test('rejects write when non-destructive subtitle patch edited effective cue', () async {
      final seeded = await _seedMediaWithSubtitles(
        bundle,
        tempDir,
        libraryId: StudyLibraryId.en,
        mediaId: 'm-patch',
        bindingId: 'b-patch',
        languageCode: 'en',
        cues: _makeCues(2),
      );
      final track = await buildTrack(
        libraryId: StudyLibraryId.en,
        mediaId: seeded.media.id,
        packVersion: 'en-1.0',
        expectation: seeded.expectation,
      );

      final patchRes = await bundle.subtitleSnapshot.saveCuePatch(
        StudyLibraryId.en,
        bindingId: seeded.bindingId,
        cueIndex: 0,
        editedText: 'Edited line zero.',
      );
      expect(patchRes.isOk, isTrue);

      final writeRes = await bundle.cueGlossCache.putSnapshot(
        StudyLibraryId.en,
        makeSnap(track.subtitleRevision, 'cue-0'),
        expectation: seeded.expectation,
        verifyLiveSubtitle: true,
        subtitleCefrLevel: 'B1',
      );
      expect(writeRes.isErr, isTrue);
      expect(writeRes.errorOrNull!.code, EchoErrorCode.staleTarget);
    });

    test('rejects write when primary track language mismatches study library', () async {
      final seeded = await _seedMediaWithSubtitles(
        bundle,
        tempDir,
        libraryId: StudyLibraryId.en,
        mediaId: 'm-mismatch',
        bindingId: 'b-mismatch',
        languageCode: 'es',
        cues: _makeCues(2, prefix: 'hola'),
      );
      final track = await buildTrack(
        libraryId: StudyLibraryId.en,
        mediaId: seeded.media.id,
        packVersion: 'en-1.0',
        expectation: seeded.expectation,
      );

      final writeRes = await bundle.cueGlossCache.putSnapshot(
        StudyLibraryId.en,
        makeSnap(track.subtitleRevision, 'cue-0'),
        expectation: seeded.expectation,
        verifyLiveSubtitle: true,
        subtitleCefrLevel: 'B1',
      );
      expect(writeRes.isErr, isTrue);
      expect(writeRes.errorOrNull!.code, EchoErrorCode.staleTarget);
    });

    test('rejects cross-library snapshot and expectation writes', () async {
      final seeded = await _seedMediaWithSubtitles(
        bundle,
        tempDir,
        libraryId: StudyLibraryId.en,
        mediaId: 'm-xlib',
        bindingId: 'b-xlib',
        languageCode: 'en',
        cues: _makeCues(1),
      );
      final track = await buildTrack(
        libraryId: StudyLibraryId.en,
        mediaId: seeded.media.id,
        packVersion: 'en-1.0',
        expectation: seeded.expectation,
      );
      final res = await bundle.cueGlossCache.putSnapshot(
        StudyLibraryId.es,
        makeSnap(track.subtitleRevision, 'cue-0'),
        expectation: seeded.expectation,
        verifyLiveSubtitle: true,
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.invalidInput);
    });
  });

  test('concurrent multi-library pre-analysis writes stay strictly isolated with zero cross-contamination', () async {
    final enSeed = await _seedMediaWithSubtitles(
      bundle,
      tempDir,
      libraryId: StudyLibraryId.en,
      mediaId: 'shared-id',
      bindingId: 'shared-binding',
      languageCode: 'en',
      cues: _makeCues(12, prefix: 'alpha'),
    );
    final esSeed = await _seedMediaWithSubtitles(
      bundle,
      tempDir,
      libraryId: StudyLibraryId.es,
      mediaId: 'shared-id',
      bindingId: 'shared-binding',
      languageCode: 'es',
      cues: _makeCues(12, prefix: 'beta'),
    );

    final enTrack = await buildTrack(
      libraryId: StudyLibraryId.en,
      mediaId: enSeed.media.id,
      packVersion: 'en-1.0',
      expectation: enSeed.expectation,
    );
    final esTrack = await buildTrack(
      libraryId: StudyLibraryId.es,
      mediaId: esSeed.media.id,
      packVersion: 'es-1.0',
      expectation: esSeed.expectation,
    );

    final enAnalyzer = buildAnalyzer(
      libraryId: StudyLibraryId.en,
      packVersion: 'en-1.0',
      delayMs: 3,
    );
    final esAnalyzer = buildAnalyzer(
      libraryId: StudyLibraryId.es,
      packVersion: 'es-1.0',
      delayMs: 3,
    );
    addTearDown(enAnalyzer.dispose);
    addTearDown(esAnalyzer.dispose);

    final results = await Future.wait<Result<PreAnalysisRunSummary, EchoError>>(<
        Future<Result<PreAnalysisRunSummary, EchoError>>>[
      enAnalyzer.startFullTrack(enTrack).result,
      esAnalyzer.startFullTrack(esTrack).result,
    ]);
    expect(results[0].isOk, isTrue);
    expect(results[1].isOk, isTrue);
    expect(enTrack.cues, hasLength(12));
    expect(esTrack.cues, hasLength(12));
    expect(results[0].valueOrNull!.computedCues, enTrack.cues.length);
    expect(results[1].valueOrNull!.computedCues, esTrack.cues.length);

    for (var i = 0; i < 12; i++) {
      final enSnap = (await bundle.cueGlossCache.getSnapshot(
        StudyLibraryId.en,
        enTrack.subtitleRevision,
        'cue-$i',
      ))
          .valueOrNull;
      final esSnap = (await bundle.cueGlossCache.getSnapshot(
        StudyLibraryId.es,
        esTrack.subtitleRevision,
        'cue-$i',
      ))
          .valueOrNull;
      expect(enSnap, isNotNull);
      expect(esSnap, isNotNull);
      expect(enSnap!.entries.first.shortGloss, 'en:alpha');
      expect(esSnap!.entries.first.shortGloss, 'es:beta');
      // Cross-library lookup returns null cleanly (rejected as invalidInput).
      expect(
        (await bundle.cueGlossCache.getSnapshot(
          StudyLibraryId.en,
          esTrack.subtitleRevision,
          'cue-$i',
        ))
            .isErr,
        isTrue,
      );
    }

    // Deleting en revision leaves es cache completely intact.
    expect(
      (await bundle.cueGlossCache
              .deleteByRevision(StudyLibraryId.en, enTrack.subtitleRevision))
          .valueOrNull,
      12,
    );
    expect(
      (await bundle.cueGlossCache
              .listCachedCueIds(StudyLibraryId.es, esTrack.subtitleRevision))
          .valueOrNull,
      hasLength(12),
    );
  });
}
