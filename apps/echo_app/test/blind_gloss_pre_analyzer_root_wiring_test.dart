import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_f2_02_root_wiring_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('cueGlossBatchExecutorProvider fails fast when not overridden', () {
    final bare = ProviderContainer();
    addTearDown(bare.dispose);
    expect(
      () => bare.read(cueGlossBatchExecutorProvider),
      throwsA(
        isA<UnboundPortError>().having(
          (e) => e.portName,
          'portName',
          'cueGlossBatchExecutor',
        ),
      ),
    );
  });

  test(
    'composition root wires universal blindGlossPreAnalyzerProvider for basic mode (en), fails closed for unsupported non-en, and invalidates on library/gloss/level/familiarity/pack switches',
    () async {
      final root = await bootstrapEchoCompositionRoot(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      expect(
        root.container.read(cueGlossBatchExecutorProvider),
        isA<InProcessCueGlossExecutor>(),
      );

      final analyzer = root.container.read(blindGlossPreAnalyzerProvider);
      final enAvail =
          root.container.read(playerBlindGlossPackAvailabilityProvider);
      expect(enAvail.isAvailable, isTrue);

      final revEn = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-1',
        primaryTrackBindingId: 'b-1',
        effectiveSubtitleDigest: 'd-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: enAvail.version,
      ).valueOrNull!;
      final trackEn = PreAnalysisTrackInput(
        subtitleRevision: revEn,
        userLevel: ObjectiveCefrLevel.a2,
        cues: const <PreAnalysisCueInput>[
          PreAnalysisCueInput(
            cueId: 'cue-0',
            cueIndex: 0,
            text: 'Hello adorable cartographers!',
          ),
        ],
      );

      // Without enhanced pack, en automatically runs Basic Mode via universal pipeline.
      final basicRes = await analyzer.startFullTrack(trackEn).result;
      expect(basicRes.isOk, isTrue, reason: '${basicRes.errorOrNull}');
      final snap = analyzer.getReadySnapshot(revEn, 'cue-0');
      expect(snap, isNotNull);
      final carto = snap!.entries.firstWhere((e) => e.lemma == 'cartographer');
      expect(carto.shortGloss, '地图制图师');
      expect(carto.glossSource, GlossResolutionSource.basicFirstSense);
      expect(carto.isContextVerified, isFalse);

      // Non-English without basic lexicon or enhanced pack fails closed cleanly.
      final revEs = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.es,
        mediaId: 'm-es',
        primaryTrackBindingId: 'b-es',
        effectiveSubtitleDigest: 'd-es',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: null,
      ).valueOrNull!;
      final unavailableRes = await analyzer
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: revEs,
              userLevel: ObjectiveCefrLevel.a1,
              cues: const <PreAnalysisCueInput>[
                PreAnalysisCueInput(cueId: 'cue-0', cueIndex: 0, text: 'hola'),
              ],
            ),
          )
          .result;
      expect(unavailableRes.isErr, isTrue);
      expect(
        unavailableRes.errorOrNull?.code,
        EchoErrorCode.resourceUnavailable,
      );

      // Changing active study library cancels active handle immediately.
      final h1 = analyzer.startFullTrack(trackEn);
      root.container.read(activeStudyLibraryIdProvider.notifier).state =
          StudyLibraryId.es;
      expect(h1.cancelToken.isCancelled, isTrue);
      await h1.result;

      // Changing gloss (native) language cancels active handle immediately.
      final h2 = analyzer.startFullTrack(trackEn);
      root.container.read(settingsNativeLanguageProvider.notifier).state = 'ja';
      expect(h2.cancelToken.isCancelled, isTrue);
      await h2.result;

      // Changing CEFR level cancels active handle immediately (ADR-0010 Q4).
      final h3 = analyzer.startFullTrack(trackEn);
      root.container.read(activeCefrLevelProvider.notifier).state = CefrLevel.c2;
      expect(h3.cancelToken.isCancelled, isTrue);
      await h3.result;

      // Changing personal familiarity revision cancels active handle immediately (ADR-0010 Q4).
      final h4 = analyzer.startFullTrack(trackEn);
      root.container.read(personalFamiliarityRevisionProvider.notifier).state++;
      expect(h4.cancelToken.isCancelled, isTrue);
      await h4.result;

      // Refreshing semantic resource pack cancels active handle immediately.
      final h5 = analyzer.startFullTrack(trackEn);
      root.container
          .read(semanticResourcePackRefreshTickProvider.notifier)
          .state++;
      expect(h5.cancelToken.isCancelled, isTrue);
      await h5.result;
    },
  );

  test(
    'disk-backed base lexicon spawns real read-only IsolateCueGlossExecutor in Basic Mode without enhanced pack (ADR-0010 + #174)',
    () async {
      final assetLexicon = File('assets/dict/en_base_lexicon.sqlite');
      expect(
        assetLexicon.existsSync(),
        isTrue,
        reason: 'Standalone #174 Base English lexicon asset must exist',
      );
      final assetOctanove = File(
        'assets/dict/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv',
      );
      expect(
        assetOctanove.existsSync(),
        isTrue,
        reason: 'Physically isolated #174 Octanove C1/C2 CSV must exist',
      );
      final lexiconPath = p.join(tempDir.path, 'en_base_lexicon_copy.sqlite');
      assetLexicon.copySync(lexiconPath);
      final octanovePath = p.join(
        tempDir.path,
        'isolated_cc_by_sa',
        'octanove',
        'octanove-vocabulary-profile-c1c2-1.0.csv',
      );
      File(octanovePath).parent.createSync(recursive: true);
      assetOctanove.copySync(octanovePath);
      final diskLexicon = openBaseEnLexiconFile(
        lexiconPath,
        isolatedOctanoveCsvPath: octanovePath,
      );
      addTearDown(diskLexicon.close);

      final root = await bootstrapEchoCompositionRoot(
        storageRoot: tempDir,
        baseEnLexicon: diskLexicon,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      expect(
        root.container.read(cueGlossBatchExecutorProvider),
        isA<IsolateCueGlossExecutor<dynamic>>(),
      );
      final cap = root.container.read(activeGlossCapabilityProvider);
      expect(cap.mode, GlossExecutionMode.basic);
      final avail =
          root.container.read(playerBlindGlossPackAvailabilityProvider);
      expect(avail.isAvailable, isTrue);

      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-disk-iso',
        primaryTrackBindingId: 'b-disk-iso',
        effectiveSubtitleDigest: 'd-disk-iso',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: avail.version,
      ).valueOrNull!;

      final analyzer = root.container.read(blindGlossPreAnalyzerProvider);
      final res = await analyzer
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: rev,
              userLevel: ObjectiveCefrLevel.a2,
              cues: const <PreAnalysisCueInput>[
                PreAnalysisCueInput(
                  cueId: 'cue-0',
                  cueIndex: 0,
                  text: 'Hmm abandon environment adversary abhor compass unknownxyz',
                ),
              ],
            ),
          )
          .result;
      expect(res.isOk, isTrue, reason: '${res.errorOrNull}');

      final snap = analyzer.getReadySnapshot(rev, 'cue-0');
      expect(snap, isNotNull);
      expect(
        snap!.entries.firstWhere((e) => e.surface == 'Hmm').decision,
        BlindRevealDecision.skippedFiltered,
      );
      final abandon = snap.entries.firstWhere((e) => e.lemma == 'abandon');
      expect(abandon.decision, BlindRevealDecision.revealedByLayer0);
      expect(abandon.shortGloss, '放弃');
      expect(abandon.glossSource, GlossResolutionSource.basicFirstSense);
      expect(abandon.isContextVerified, isFalse);
      final environment =
          snap.entries.firstWhere((e) => e.lemma == 'environment');
      expect(environment.decision, BlindRevealDecision.revealedByLayer0);
      expect(environment.shortGloss, '环境');
      // C1/C2 words from physically isolated Octanove CSV overlay must resolve
      // real levels and reveal in Basic Mode above A2 (Q2, #174).
      final adversary = snap.entries.firstWhere((e) => e.lemma == 'adversary');
      expect(adversary.layer0Difficulty, ObjectiveCefrLevel.c1);
      expect(adversary.decision, BlindRevealDecision.revealedByLayer0);
      expect(adversary.glossSource, GlossResolutionSource.basicFirstSense);
      expect(adversary.isContextVerified, isFalse);
      final abhor = snap.entries.firstWhere((e) => e.lemma == 'abhor');
      expect(abhor.layer0Difficulty, ObjectiveCefrLevel.c2);
      expect(abhor.decision, BlindRevealDecision.revealedByLayer0);
      expect(abhor.glossSource, GlossResolutionSource.basicFirstSense);
      expect(abhor.isContextVerified, isFalse);
      // Q2 strict CEFR gate against real #174 unrated headword (`compass` has
      // Chinese gloss in en_base_lexicon.sqlite but null CEFR even with overlay).
      final compass = snap.entries.firstWhere((e) => e.lemma == 'compass');
      expect(compass.decision, BlindRevealDecision.maskedUnleveled);
      expect(compass.coarseSense, isNull);
      final unknown = snap.entries.firstWhere((e) => e.lemma == 'unknownxyz');
      expect(unknown.decision, BlindRevealDecision.maskedUnleveled);
      expect(unknown.coarseSense, isNull);

      // P0-1 regression: worker must hold zero open SQLite handles after read-only
      // snapshot load, so abortInFlight() + closing main lexicon lets Windows delete
      // the SQLite file immediately without OS file-lock errors.
      await root.container
          .read(cueGlossBatchExecutorProvider)
          .abortInFlight('test_file_unlock');
      diskLexicon.close();
      final dbFile = File(lexiconPath);
      expect(dbFile.existsSync(), isTrue);
      dbFile.deleteSync();
      expect(dbFile.existsSync(), isFalse);
    },
  );

  test(
    'real personalFamiliarityStorePortProvider writes bump revision, isolate fingerprint, cancel in-flight run, and recompute maskedMastered (ADR-0010 Q4)',
    () async {
      final root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      final analyzer = root.container.read(blindGlossPreAnalyzerProvider);
      final beforeRevNum = root.container.read(personalFamiliarityRevisionProvider);
      final availBefore =
          root.container.read(playerBlindGlossPackAvailabilityProvider);

      final revBefore = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-fam',
        primaryTrackBindingId: 'b-fam',
        effectiveSubtitleDigest: 'd-fam',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: availBefore.version,
      ).valueOrNull!;
      final trackBefore = PreAnalysisTrackInput(
        subtitleRevision: revBefore,
        userLevel: ObjectiveCefrLevel.b1,
        cues: const <PreAnalysisCueInput>[
          PreAnalysisCueInput(
            cueId: 'cue-0',
            cueIndex: 0,
            text: 'adorable',
          ),
        ],
      );

      final firstRes = await analyzer.startFullTrack(trackBefore).result;
      expect(firstRes.isOk, isTrue);
      expect(
        analyzer.getReadySnapshot(revBefore, 'cue-0')!.entries.single.decision,
        BlindRevealDecision.revealedByLayer0,
      );

      // Mutate familiarity through the real production port (without manually
      // touching personalFamiliarityRevisionProvider).
      final inFlight = analyzer.startFullTrack(trackBefore);
      final famRecord = PersonalFamiliarityRecord.create(
        libraryId: StudyLibraryId.en,
        lemma: 'adorable',
        state: PersonalFamiliarityState.mastered,
        source: FamiliaritySource.userExplicit,
        updatedAt: 1700000000000,
      ).valueOrNull!;
      final writeRes = await root.container
          .read(personalFamiliarityStorePortProvider)
          .upsertFamiliarity(StudyLibraryId.en, famRecord);
      expect(writeRes.isOk, isTrue);
      await inFlight.result;

      final afterRevNum = root.container.read(personalFamiliarityRevisionProvider);
      expect(afterRevNum, greaterThan(beforeRevNum));
      expect(inFlight.cancelToken.isCancelled, isTrue);

      final availAfter =
          root.container.read(playerBlindGlossPackAvailabilityProvider);
      expect(availAfter.version, isNot(equals(availBefore.version)));

      final revAfter = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-fam',
        primaryTrackBindingId: 'b-fam',
        effectiveSubtitleDigest: 'd-fam',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: availAfter.version,
      ).valueOrNull!;
      final secondRes = await analyzer
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: revAfter,
              userLevel: ObjectiveCefrLevel.b1,
              cues: const <PreAnalysisCueInput>[
                PreAnalysisCueInput(
                  cueId: 'cue-0',
                  cueIndex: 0,
                  text: 'adorable',
                ),
              ],
            ),
          )
          .result;
      expect(secondRes.isOk, isTrue);
      expect(
        analyzer.getReadySnapshot(revAfter, 'cue-0')!.entries.single.decision,
        BlindRevealDecision.maskedMastered,
      );
    },
  );

  test(
    'basicLexiconGlossPortProvider rejects unmatched glossLanguage (ja/ko) instead of leaking Chinese glosses (ADR-0010 P1-1)',
    () async {
      final root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      final basicPort = root.container.read(basicLexiconGlossPortProvider);
      final zhRes = await basicPort.lookupBasicGloss(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'adorable',
        lemma: 'adorable',
        glossLanguage: LanguageTag('zh-CN'),
      );
      expect(zhRes.isOk, isTrue);
      expect(zhRes.valueOrNull?.shortGloss, '可爱的；讨人喜欢的');

      final enRes = await basicPort.lookupBasicGloss(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'adorable',
        lemma: 'adorable',
        glossLanguage: LanguageTag('en-US'),
      );
      expect(enRes.isOk, isTrue);
      expect(enRes.valueOrNull?.shortGloss, isNotEmpty);

      final jaRes = await basicPort.lookupBasicGloss(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'adorable',
        lemma: 'adorable',
        glossLanguage: LanguageTag('ja'),
      );
      expect(jaRes.isOk, isTrue);
      expect(jaRes.valueOrNull, isNull);
    },
  );

  test(
    'half-corrupt enhanced pack degrades idempotently to Basic Mode without infinite refresh loops (ADR-0010 P1-2)',
    () async {
      final halfCorruptManifest = LanguageResourcePackManifest.create(
        studyLanguage: StudyLibraryId.en,
        packId: 'en-half-corrupt',
        version: '9.9.9-broken',
        glossLanguage: LanguageTag('zh-Hans'),
        noticeSha256: 'a' * 64,
        fileSha256s: <String, String>{'gloss_db.sqlite': 'b' * 64},
        expandedBytes: 1024,
      ).valueOrNull!;

      final root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
        languageResourcePackPort: _AlwaysAvailablePackPort(halfCorruptManifest),
        lemmaDifficultyPort: const _DummyDifficultyPort(),
        contextSenseResolverPort: const _DummySenseResolverPort(),
        cueGlossBatchExecutor: const _AlwaysResourceUnavailableExecutor(),
      );
      addTearDown(root.dispose);

      // Wait for async pack availability inspection to resolve enhanced mode.
      await root.container.read(
        activeLanguageResourcePackAvailabilityProvider.future,
      );
      final initialCap = root.container.read(activeGlossCapabilityProvider);
      expect(initialCap.mode, GlossExecutionMode.enhanced);

      final initialTick =
          root.container.read(semanticResourcePackRefreshTickProvider);
      final initialAvail =
          root.container.read(playerBlindGlossPackAvailabilityProvider);
      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-corrupt',
        primaryTrackBindingId: 'b-corrupt',
        effectiveSubtitleDigest: 'd-corrupt',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: initialAvail.version,
      ).valueOrNull!;

      final analyzer = root.container.read(blindGlossPreAnalyzerProvider);
      final failRes = await analyzer
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: rev,
              userLevel: ObjectiveCefrLevel.b1,
              cues: const <PreAnalysisCueInput>[
                PreAnalysisCueInput(
                  cueId: 'cue-0',
                  cueIndex: 0,
                  text: 'adorable',
                ),
              ],
            ),
          )
          .result;
      expect(failRes.isErr, isTrue);
      // Allow scheduled microtask to latch degraded state.
      await Future<void>.delayed(Duration.zero);

      expect(
        root.container.read(degradedEnhancedPackVersionsProvider)[
            StudyLibraryId.en],
        '9.9.9-broken',
      );
      final tickAfterFirst =
          root.container.read(semanticResourcePackRefreshTickProvider);
      expect(tickAfterFirst, initialTick + 1);
      expect(
        root.container.read(activeGlossCapabilityProvider).mode,
        GlossExecutionMode.basic,
      );

      // Re-running with the same stale enhanced revision must be strictly
      // idempotent (zero additional refresh-tick bumps).
      final failRes2 = await analyzer
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: rev,
              userLevel: ObjectiveCefrLevel.b1,
              cues: const <PreAnalysisCueInput>[
                PreAnalysisCueInput(
                  cueId: 'cue-0',
                  cueIndex: 0,
                  text: 'adorable',
                ),
              ],
            ),
          )
          .result;
      expect(failRes2.isErr, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(
        root.container.read(semanticResourcePackRefreshTickProvider),
        tickAfterFirst,
      );
    },
  );
}

final class _AlwaysAvailablePackPort implements LanguageResourcePackPort {
  const _AlwaysAvailablePackPort(this._manifest);

  final LanguageResourcePackManifest _manifest;

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async =>
      studyLanguage == _manifest.studyLanguage
          ? Ok<LanguageResourcePackAvailability, EchoError>(
              LanguageResourcePackAvailability.available(manifest: _manifest),
            )
          : Ok<LanguageResourcePackAvailability, EchoError>(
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

final class _DummyDifficultyPort implements LemmaDifficultyPort {
  const _DummyDifficultyPort();

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  }) async =>
      const Ok<LemmaDifficultyEntry?, EchoError>(null);
}

final class _DummySenseResolverPort implements ContextSenseResolverPort {
  const _DummySenseResolverPort();

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async =>
      const Ok<CoarseSense?, EchoError>(null);
}

final class _AlwaysResourceUnavailableExecutor implements CueGlossBatchExecutor {
  const _AlwaysResourceUnavailableExecutor();

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async =>
      const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'Simulated half-corrupt enhanced pack read failure',
          cause: ResourceUnavailableReason.integrityCheckFailed,
        ),
      );

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}
