import 'dart:async';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/adapters/dictionary_basic_gloss_adapter.dart';
import 'package:echo_app/src/adapters/unavailable_blind_gloss_adapters.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Wraps [CueGlossCachePort] so tests can inject corrupted reads or capture
/// revision races without mocking SQLite writes.
final class _InterceptingCueGlossCachePort implements CueGlossCachePort {
  _InterceptingCueGlossCachePort({
    required this.delegate,
    this.onGetSnapshot,
  });

  final CueGlossCachePort delegate;
  Future<Result<CueGlossSnapshot?, EchoError>> Function(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
    String cueId,
  )? onGetSnapshot;

  @override
  Future<Result<void, EchoError>> putSnapshot(
    StudyLibraryId libraryId,
    CueGlossSnapshot snapshot, {
    MediaTaskExpectation? expectation,
    bool verifyLiveSubtitle = false,
    String subtitleCefrLevel = 'B1',
  }) =>
      delegate.putSnapshot(
        libraryId,
        snapshot,
        expectation: expectation,
        verifyLiveSubtitle: verifyLiveSubtitle,
        subtitleCefrLevel: subtitleCefrLevel,
      );

  @override
  Future<Result<CueGlossSnapshot?, EchoError>> getSnapshot(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
    String cueId,
  ) {
    final override = onGetSnapshot;
    if (override != null) {
      return override(libraryId, revision, cueId);
    }
    return delegate.getSnapshot(libraryId, revision, cueId);
  }

  @override
  Future<Result<Set<String>, EchoError>> listCachedCueIds(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  ) =>
      delegate.listCachedCueIds(libraryId, revision);

  @override
  Future<Result<int, EchoError>> deleteByRevision(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  ) =>
      delegate.deleteByRevision(libraryId, revision);

  @override
  Future<Result<int, EchoError>> deleteByResourcePackVersion(
    StudyLibraryId libraryId,
    String? activeResourcePackVersion,
  ) =>
      delegate.deleteByResourcePackVersion(libraryId, activeResourcePackVersion);

  @override
  Future<Result<int, EchoError>> deleteByMedia(
    StudyLibraryId libraryId,
    String mediaId,
  ) =>
      delegate.deleteByMedia(libraryId, mediaId);

  @override
  Future<Result<int, EchoError>> deleteAllForLibrary(
    StudyLibraryId libraryId,
  ) =>
      delegate.deleteAllForLibrary(libraryId);
}

final class _CountingExecutor implements CueGlossBatchExecutor {
  _CountingExecutor(this.delegate);

  final CueGlossBatchExecutor delegate;
  int callCount = 0;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) {
    callCount++;
    return delegate.analyzeCue(
      request,
      cancelToken: cancelToken,
      highPriority: highPriority,
    );
  }

  @override
  Future<void> abortInFlight([String? reason]) =>
      delegate.abortInFlight(reason);

  @override
  Future<void> dispose() => delegate.dispose();
}

final class _UnavailablePackPort implements LanguageResourcePackPort {
  const _UnavailablePackPort();

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageResourcePackAvailability, EchoError>(
        LanguageResourcePackAvailability.unavailable(
          studyLanguage: studyLanguage,
          reason: ResourceUnavailableReason.packMissing,
        ),
      );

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

void main() {
  late Directory tempDir;
  late String lexiconPath;
  late String octanovePath;
  late SqliteBaseEnLexiconBackend diskLexicon;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('echo_291_cefr_hydration_');
    final assetLexicon = File('assets/dict/en_base_lexicon.sqlite');
    final assetOctanove = File(
      'assets/dict/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv',
    );
    expect(assetLexicon.existsSync(), isTrue);
    expect(assetOctanove.existsSync(), isTrue);

    lexiconPath = p.join(tempDir.path, 'en_base_lexicon.sqlite');
    assetLexicon.copySync(lexiconPath);
    octanovePath = p.join(
      tempDir.path,
      'isolated_cc_by_sa',
      'octanove',
      'octanove-vocabulary-profile-c1c2-1.0.csv',
    );
    File(octanovePath).parent.createSync(recursive: true);
    assetOctanove.copySync(octanovePath);

    diskLexicon = openBaseEnLexiconFile(
      lexiconPath,
      isolatedOctanoveCsvPath: octanovePath,
    );
  });

  tearDownAll(() {
    diskLexicon.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test(
    'SQLite cue_gloss_cache reopen and A1->B1->A1 level switch hydrate in-memory snapshots so getReadySnapshot never stays null (#291)',
    () async {
      final subDir = Directory(p.join(tempDir.path, 'reopen_case'))
        ..createSync(recursive: true);
      final root1 = await bootstrapEchoCompositionRoot(
        storageRoot: subDir,
        baseEnLexicon: diskLexicon,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      var root1Disposed = false;
      addTearDown(() async {
        if (!root1Disposed) {
          root1Disposed = true;
          await root1.dispose();
        }
      });

      final availA1 =
          root1.container.read(playerBlindGlossPackAvailabilityProvider);
      root1.container.read(activeCefrLevelProvider.notifier).state =
          CefrLevel.a1;
      final a1Avail =
          root1.container.read(playerBlindGlossPackAvailabilityProvider);
      expect(a1Avail.isAvailable, isTrue);
      expect(availA1.isAvailable, isTrue);

      final revA1 = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'shameless-s01e01',
        primaryTrackBindingId: 'bind-en-1',
        effectiveSubtitleDigest: 'digest-en-1',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: a1Avail.version,
      ).valueOrNull!;

      final trackA1 = PreAnalysisTrackInput(
        subtitleRevision: revA1,
        userLevel: ObjectiveCefrLevel.a1,
        cues: const <PreAnalysisCueInput>[
          PreAnalysisCueInput(
            cueId: 'cue-0',
            cueIndex: 0,
            text: 'hospital patient understand environment adversary abhor housekeeping bedpans',
          ),
        ],
      );

      final analyzer1 = root1.container.read(blindGlossPreAnalyzerProvider);
      final firstRun = await analyzer1.startFullTrack(trackA1).result;
      expect(firstRun.isOk, isTrue, reason: '${firstRun.errorOrNull}');
      final firstSnap = analyzer1.getReadySnapshot(revA1, 'cue-0');
      expect(firstSnap, isNotNull);
      expect(
        firstSnap!.entries
            .firstWhere((e) => e.lemma == 'patient')
            .layer0Difficulty,
        ObjectiveCefrLevel.a2,
      );
      expect(
        firstSnap.entries
            .firstWhere((e) => e.lemma == 'patient')
            .decision,
        BlindRevealDecision.revealedByLayer0,
      );
      // Unleveled words stay unannotated (never fabricated).
      expect(
        firstSnap.entries
            .firstWhere((e) => e.surface == 'housekeeping')
            .layer0Difficulty,
        isNull,
      );

      // Switch to B1 and run, then switch back to A1 (which is cached on disk).
      root1.container.read(activeCefrLevelProvider.notifier).state =
          CefrLevel.b1;
      final b1Avail =
          root1.container.read(playerBlindGlossPackAvailabilityProvider);
      final revB1 = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'shameless-s01e01',
        primaryTrackBindingId: 'bind-en-1',
        effectiveSubtitleDigest: 'digest-en-1',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: b1Avail.version,
      ).valueOrNull!;
      final b1Run = await analyzer1
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: revB1,
              userLevel: ObjectiveCefrLevel.b1,
              cues: trackA1.cues,
            ),
          )
          .result;
      expect(b1Run.isOk, isTrue);
      // Under B1, A2 word `patient` is masked; C1 `adversary` is revealed.
      final b1Snap = analyzer1.getReadySnapshot(revB1, 'cue-0');
      expect(b1Snap, isNotNull);
      expect(
        b1Snap!.entries.firstWhere((e) => e.lemma == 'patient').decision,
        BlindRevealDecision.maskedByLayer0,
      );
      expect(
        b1Snap.entries.firstWhere((e) => e.lemma == 'adversary').decision,
        BlindRevealDecision.revealedByLayer0,
      );

      // Switch back to A1 on the SAME analyzer instance: disk cache hit MUST
      // hydrate memory `_readyByCueId`.
      final returnA1 = await analyzer1.startFullTrack(trackA1).result;
      expect(returnA1.isOk, isTrue);
      final returnA1Snap = analyzer1.getReadySnapshot(revA1, 'cue-0');
      expect(
        returnA1Snap,
        isNotNull,
        reason: 'Switching back to cached A1 revision must hydrate _readyByCueId',
      );
      expect(
        returnA1Snap!.entries.firstWhere((e) => e.lemma == 'patient').decision,
        BlindRevealDecision.revealedByLayer0,
      );

      root1Disposed = true;
      await root1.dispose();

      // Reopen a brand new composition root over the same SQLite directory
      // (simulates full app restart).
      final root2 = await bootstrapEchoCompositionRoot(
        storageRoot: subDir,
        baseEnLexicon: diskLexicon,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root2.dispose);
      root2.container.read(activeCefrLevelProvider.notifier).state =
          CefrLevel.a1;

      final analyzer2 = root2.container.read(blindGlossPreAnalyzerProvider);
      final reopenRun = await analyzer2.startFullTrack(trackA1).result;
      expect(reopenRun.isOk, isTrue);
      final reopenSnap = analyzer2.getReadySnapshot(revA1, 'cue-0');
      expect(
        reopenSnap,
        isNotNull,
        reason:
            'Reopening app over persisted SQLite cue_gloss_cache must hydrate getReadySnapshot',
      );
      expect(
        reopenSnap!.entries
            .firstWhere((e) => e.lemma == 'patient')
            .layer0Difficulty,
        ObjectiveCefrLevel.a2,
      );
      expect(
        reopenSnap.entries.firstWhere((e) => e.lemma == 'patient').decision,
        BlindRevealDecision.revealedByLayer0,
      );
    },
  );

  test(
    'corrupted or unreadable SQLite cache hit logs warning, recomputes cue, and hydrates memory; late readSnapshot during cancel is discarded (#291)',
    () async {
      final subDir = Directory(p.join(tempDir.path, 'corrupt_cache_case'))
        ..createSync(recursive: true);
      final bundle = SqliteStorageBundle.open(rootDir: subDir);
      addTearDown(bundle.closeAll);

      final basicAdapter = DictionaryBasicGlossAdapter(
        dictionaryPort: BaseEnLexiconPortAdapter(diskLexicon),
        registry: LanguagePackRegistry.defaults(),
        lexiconMetadataByLanguage: <StudyLibraryId, BasicLexiconMetadata>{
          StudyLibraryId.en: const BasicLexiconMetadata(
            lexiconId: 'echo-en-base-lexicon-v1',
            version: '1.0.0',
          ),
        },
      );
      final pipeline = BlindGlossPipeline(
        packPort: const _UnavailablePackPort(),
        difficultyPort: const UnavailableLemmaDifficultyPort(),
        senseResolver: const UnavailableContextSenseResolverPort(),
        basicLexiconPort: basicAdapter,
        adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
        lemmatizer: (s, {pos}) => EnglishLemmatizer().lemmatize(s),
      );
      final countingExecutor =
          _CountingExecutor(InProcessCueGlossExecutor(pipeline));
      final warnings = <String>[];

      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-corrupt',
        primaryTrackBindingId: 'b-corrupt',
        effectiveSubtitleDigest: 'd-corrupt',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion:
            'v2|mode=basic|base=echo-en-base-lexicon-v1:1.0.0|pack=-|model=-|adapter=v1|lvl=A1|fam=0',
      ).valueOrNull!;
      final track = PreAnalysisTrackInput(
        subtitleRevision: rev,
        userLevel: ObjectiveCefrLevel.a1,
        cues: const <PreAnalysisCueInput>[
          PreAnalysisCueInput(
            cueId: 'cue-0',
            cueIndex: 0,
            text: 'patient environment',
          ),
        ],
      );

      // Seed valid cache row first.
      final seedAnalyzer = BlindGlossPreAnalyzer(
        packPort: const _UnavailablePackPort(),
        executor: countingExecutor,
        basicLexiconPort: basicAdapter,
        adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
        writeSnapshot: bundle.cueGlossCache.putSnapshot,
        readSnapshot: bundle.cueGlossCache.getSnapshot,
        listCachedCueIds: bundle.cueGlossCache.listCachedCueIds,
        deleteByRevision: bundle.cueGlossCache.deleteByRevision,
      );
      final seedRes = await seedAnalyzer.startFullTrack(track).result;
      expect(seedRes.isOk, isTrue);
      expect(countingExecutor.callCount, 1);

      // Simulate corrupted read error on next fresh analyzer.
      var failOnce = true;
      final wrappedCache = _InterceptingCueGlossCachePort(
        delegate: bundle.cueGlossCache,
        onGetSnapshot: (lib, r, cueId) async {
          if (failOnce) {
            failOnce = false;
            return const Err<CueGlossSnapshot?, EchoError>(
              EchoError(
                code: EchoErrorCode.storageError,
                message: 'corrupted snapshot json',
              ),
            );
          }
          return bundle.cueGlossCache.getSnapshot(lib, r, cueId);
        },
      );

      final recoverAnalyzer = BlindGlossPreAnalyzer(
        packPort: const _UnavailablePackPort(),
        executor: countingExecutor,
        basicLexiconPort: basicAdapter,
        adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
        writeSnapshot: wrappedCache.putSnapshot,
        readSnapshot: wrappedCache.getSnapshot,
        listCachedCueIds: wrappedCache.listCachedCueIds,
        deleteByRevision: wrappedCache.deleteByRevision,
        onWarning: (msg, _) => warnings.add(msg),
      );
      final recoverRes = await recoverAnalyzer.startFullTrack(track).result;
      expect(recoverRes.isOk, isTrue);
      expect(
        countingExecutor.callCount,
        2,
        reason: 'Corrupt cache hit must fall back to recompute instead of skipping',
      );
      expect(warnings, isNotEmpty);
      expect(recoverAnalyzer.getReadySnapshot(rev, 'cue-0'), isNotNull);

      // Race check: cancel while readSnapshot is in-flight -> must NOT expose
      // stale hydrated snapshot in _readyByCueId.
      final gate = Completer<Result<CueGlossSnapshot?, EchoError>>();
      final racingCache = _InterceptingCueGlossCachePort(
        delegate: bundle.cueGlossCache,
        onGetSnapshot: (lib, r, cueId) => gate.future,
      );
      final racingAnalyzer = BlindGlossPreAnalyzer(
        packPort: const _UnavailablePackPort(),
        executor: countingExecutor,
        basicLexiconPort: basicAdapter,
        adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
        writeSnapshot: racingCache.putSnapshot,
        readSnapshot: racingCache.getSnapshot,
        listCachedCueIds: racingCache.listCachedCueIds,
        deleteByRevision: racingCache.deleteByRevision,
      );
      final racingHandle = racingAnalyzer.startFullTrack(track);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await racingAnalyzer.cancel('user_switched_episode');
      final staleSnap = (await bundle.cueGlossCache.getSnapshot(
        StudyLibraryId.en,
        rev,
        'cue-0',
      ))
          .valueOrNull!;
      gate.complete(Ok<CueGlossSnapshot?, EchoError>(staleSnap));
      final racingOut = await racingHandle.result;
      expect(racingOut.isOk, isTrue);
      expect(racingOut.valueOrNull!.cancelled, isTrue);
      expect(racingAnalyzer.getReadySnapshot(rev, 'cue-0'), isNull);
    },
  );

  test(
    'authoritative CEFR words missing meaning_zh preserve real CEFR level and reveal while keeping shortGloss blank (#291)',
    () async {
      final basicAdapter = DictionaryBasicGlossAdapter(
        dictionaryPort: BaseEnLexiconPortAdapter(diskLexicon),
        registry: LanguagePackRegistry.defaults(),
        lexiconMetadataByLanguage: <StudyLibraryId, BasicLexiconMetadata>{
          StudyLibraryId.en: const BasicLexiconMetadata(
            lexiconId: 'echo-en-base-lexicon-v1',
            version: '1.0.0',
          ),
        },
      );
      final pipeline = BlindGlossPipeline(
        packPort: const _UnavailablePackPort(),
        difficultyPort: const UnavailableLemmaDifficultyPort(),
        senseResolver: const UnavailableContextSenseResolverPort(),
        basicLexiconPort: basicAdapter,
        adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
        lemmatizer: (s, {pos}) => EnglishLemmatizer().lemmatize(s),
      );

      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-missing-zh',
        primaryTrackBindingId: 'b-missing-zh',
        effectiveSubtitleDigest: 'd-missing-zh',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion:
            'v2|mode=basic|base=echo-en-base-lexicon-v1:1.0.0|pack=-|model=-|adapter=v1|lvl=A1|fam=0',
      ).valueOrNull!;

      final analyzer = BlindGlossPreAnalyzer(
        packPort: const _UnavailablePackPort(),
        executor: InProcessCueGlossExecutor(pipeline),
        basicLexiconPort: basicAdapter,
        adapterRegistry: LanguageBlindAdapterRegistry.defaults(),
      );
      final res = await analyzer
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: rev,
              userLevel: ObjectiveCefrLevel.a1,
              cues: const <PreAnalysisCueInput>[
                PreAnalysisCueInput(
                  cueId: 'cue-0',
                  cueIndex: 0,
                  // Real en_base_lexicon.sqlite words with empty meaning_zh:
                  // grandparent=A1, pronunciation=A2, environmentalist=B1, enthusiastically=B2
                  text:
                      'grandparent pronunciation environmentalist enthusiastically housekeeping bedpans',
                ),
              ],
            ),
          )
          .result;
      expect(res.isOk, isTrue);
      final snap = analyzer.getReadySnapshot(rev, 'cue-0')!;

      final grandparent =
          snap.entries.firstWhere((e) => e.lemma == 'grandparent');
      expect(grandparent.layer0Difficulty, ObjectiveCefrLevel.a1);
      expect(grandparent.decision, BlindRevealDecision.maskedByLayer0);
      expect(grandparent.shortGloss, isNull);

      final pronunciation =
          snap.entries.firstWhere((e) => e.lemma == 'pronunciation');
      expect(pronunciation.layer0Difficulty, ObjectiveCefrLevel.a2);
      expect(pronunciation.decision, BlindRevealDecision.revealedByLayer0);
      expect(pronunciation.shortGloss, isNull);

      final environmentalist =
          snap.entries.firstWhere((e) => e.lemma == 'environmentalist');
      expect(environmentalist.layer0Difficulty, ObjectiveCefrLevel.b1);
      expect(environmentalist.decision, BlindRevealDecision.revealedByLayer0);
      expect(environmentalist.shortGloss, isNull);

      final enthusiastically =
          snap.entries.firstWhere((e) => e.lemma == 'enthusiastically');
      expect(enthusiastically.layer0Difficulty, ObjectiveCefrLevel.b2);
      expect(enthusiastically.decision, BlindRevealDecision.revealedByLayer0);
      expect(enthusiastically.shortGloss, isNull);

      // Unleveled words stay maskedUnleveled with null level & null gloss.
      final housekeeping =
          snap.entries.firstWhere((e) => e.surface == 'housekeeping');
      expect(housekeeping.layer0Difficulty, isNull);
      expect(housekeeping.decision, BlindRevealDecision.maskedUnleveled);
      expect(housekeeping.shortGloss, isNull);

      // Unmatched gloss language (ja) must still return null (ADR-0010 P1-1).
      final jaRes = await basicAdapter.lookupBasicGloss(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'pronunciation',
        lemma: 'pronunciation',
        glossLanguage: LanguageTag('ja'),
      );
      expect(jaRes.isOk, isTrue);
      expect(jaRes.valueOrNull, isNull);
    },
  );

  test(
    'upgrading from old en-blind-v1 cache invalidates stale maskedUnleveled EN rows without touching non-EN cache or user data (#291)',
    () async {
      final subDir = Directory(p.join(tempDir.path, 'upgrade_v1_to_v2'))
        ..createSync(recursive: true);
      final bundle = SqliteStorageBundle.open(rootDir: subDir);
      addTearDown(bundle.closeAll);

      // Seed an old-version EN A1 cache row (adapter=en-blind-v1) containing
      // the pre-#291 buggy output for `pronunciation` (A2, empty meaning_zh ->
      // mistakenly cached as maskedUnleveled with null layer0Difficulty).
      const oldEnA1Version =
          'v2|mode=basic|base=echo-en-base-lexicon-v1:1.0.0|pack=-|model=-|adapter=en-blind-v1|lvl=A1|fam=0';
      final oldEnA1Rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'upgrade-ep1',
        primaryTrackBindingId: 'bind-en-1',
        effectiveSubtitleDigest: 'digest-en-1',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: oldEnA1Version,
      ).valueOrNull!;
      final buggyPronunciation = CueGlossTokenSnapshot.create(
        key: CueGlossEntryKey.create(
          subtitleRevision: oldEnA1Rev,
          cueId: 'cue-0',
          occurrenceIndex: 0,
          utf16Span: Utf16Span.create(start: 0, end: 13).valueOrNull!,
        ).valueOrNull!,
        surface: 'pronunciation',
        lemma: 'pronunciation',
        tokenIndices: const <int>[0],
        decision: BlindRevealDecision.maskedUnleveled,
        familiarity: PersonalFamiliarityState.unknown,
        layer0Difficulty: null,
        coarseSense: null,
      ).valueOrNull!;
      final oldEnSnap = CueGlossSnapshot.create(
        subtitleRevision: oldEnA1Rev,
        cueId: 'cue-0',
        entries: <CueGlossTokenSnapshot>[buggyPronunciation],
        computedAtMs: 1000,
      ).valueOrNull!;
      expect(
        (await bundle.cueGlossCache.putSnapshot(StudyLibraryId.en, oldEnSnap))
            .isOk,
        isTrue,
      );

      // Also seed a non-EN (es) cache row under es-blind-v1 to prove it is untouched.
      const esV1Version =
          'v2|mode=basic|base=es-basic-lexicon:1.0.0|pack=-|model=-|adapter=es-blind-v1|lvl=A1|fam=0';
      final esV1Rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.es,
        mediaId: 'es-ep1',
        primaryTrackBindingId: 'bind-es-1',
        effectiveSubtitleDigest: 'digest-es-1',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: esV1Version,
      ).valueOrNull!;
      final esSnap = CueGlossSnapshot.create(
        subtitleRevision: esV1Rev,
        cueId: 'cue-0',
        entries: const <CueGlossTokenSnapshot>[],
        computedAtMs: 1000,
      ).valueOrNull!;
      expect(
        (await bundle.cueGlossCache.putSnapshot(StudyLibraryId.es, esSnap))
            .isOk,
        isTrue,
      );

      // New install opens over the same SQLite directory.
      final root = await bootstrapEchoCompositionRoot(
        storageRoot: subDir,
        baseEnLexicon: diskLexicon,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      // English adapter version must have bumped past en-blind-v1; non-EN unchanged.
      final registry = LanguageBlindAdapterRegistry.defaults();
      expect(
        registry.forLanguage(StudyLibraryId.en)?.adapterVersion,
        isNot('en-blind-v1'),
      );
      expect(
        registry.forLanguage(StudyLibraryId.es)?.adapterVersion,
        'es-blind-v1',
      );

      root.container.read(activeCefrLevelProvider.notifier).state =
          CefrLevel.a1;
      final a1Avail =
          root.container.read(playerBlindGlossPackAvailabilityProvider);
      expect(a1Avail.version, isNot(oldEnA1Version));

      final newA1Rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'upgrade-ep1',
        primaryTrackBindingId: 'bind-en-1',
        effectiveSubtitleDigest: 'digest-en-1',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: a1Avail.version,
      ).valueOrNull!;
      final track = PreAnalysisTrackInput(
        subtitleRevision: newA1Rev,
        userLevel: ObjectiveCefrLevel.a1,
        cues: const <PreAnalysisCueInput>[
          PreAnalysisCueInput(
            cueId: 'cue-0',
            cueIndex: 0,
            text: 'pronunciation environmentalist enthusiastically',
          ),
        ],
      );

      final analyzer = root.container.read(blindGlossPreAnalyzerProvider);
      final a1Run = await analyzer.startFullTrack(track).result;
      expect(a1Run.isOk, isTrue);
      final a1Snap = analyzer.getReadySnapshot(newA1Rev, 'cue-0')!;
      final a1Pron =
          a1Snap.entries.firstWhere((e) => e.lemma == 'pronunciation');
      expect(a1Pron.layer0Difficulty, ObjectiveCefrLevel.a2);
      expect(a1Pron.decision, BlindRevealDecision.revealedByLayer0);
      expect(a1Pron.shortGloss, isNull);

      // Switch to B1: A2 `pronunciation` and B1 `environmentalist` masked,
      // B2 `enthusiastically` revealed with blank shortGloss.
      root.container.read(activeCefrLevelProvider.notifier).state =
          CefrLevel.b1;
      final b1Avail =
          root.container.read(playerBlindGlossPackAvailabilityProvider);
      final newB1Rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'upgrade-ep1',
        primaryTrackBindingId: 'bind-en-1',
        effectiveSubtitleDigest: 'digest-en-1',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: b1Avail.version,
      ).valueOrNull!;
      final b1Run = await analyzer
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: newB1Rev,
              userLevel: ObjectiveCefrLevel.b1,
              cues: track.cues,
            ),
          )
          .result;
      expect(b1Run.isOk, isTrue);
      final b1Snap = analyzer.getReadySnapshot(newB1Rev, 'cue-0')!;
      expect(
        b1Snap.entries.firstWhere((e) => e.lemma == 'pronunciation').decision,
        BlindRevealDecision.maskedByLayer0,
      );
      expect(
        b1Snap.entries
            .firstWhere((e) => e.lemma == 'environmentalist')
            .decision,
        BlindRevealDecision.maskedByLayer0,
      );
      expect(
        b1Snap.entries
            .firstWhere((e) => e.lemma == 'enthusiastically')
            .decision,
        BlindRevealDecision.revealedByLayer0,
      );

      // Switch back to A1: hydrates the new v2 cache row (never old v1).
      final returnA1 = await analyzer.startFullTrack(track).result;
      expect(returnA1.isOk, isTrue);
      final returnA1Snap = analyzer.getReadySnapshot(newA1Rev, 'cue-0')!;
      expect(
        returnA1Snap.entries
            .firstWhere((e) => e.lemma == 'pronunciation')
            .layer0Difficulty,
        ObjectiveCefrLevel.a2,
      );

      // Non-EN (es) cache row remains completely untouched.
      final esCheck =
          await bundle.cueGlossCache.getSnapshot(StudyLibraryId.es, esV1Rev, 'cue-0');
      expect(esCheck.isOk, isTrue);
      expect(esCheck.valueOrNull, isNotNull);
    },
  );
}
