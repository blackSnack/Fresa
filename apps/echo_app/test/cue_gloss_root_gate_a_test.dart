import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:crypto/crypto.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

Future<Directory> _createSyntheticEnPack(Directory dir) async {
  await dir.create(recursive: true);
  final filterData = LanguageFilterPackData.create(
    studyLanguage: StudyLibraryId.en,
    filterWords: const <String>['hmm', 'a', 'and'],
    abbreviationExclusions: const <String>['mr'],
    uppercaseTechnicalAcronyms: const <String>['HMM'],
    functionPosTags: const <String>['det'],
  );
  final filterBytes = utf8.encode(jsonEncode(filterData.toJson()));
  final noticeBytes = utf8.encode('Synthetic Gate A NOTICE (test fixture only)');
  final payloadBytes = utf8.encode('synthetic-tier1-fixture');

  await File(p.join(dir.path, LanguageResourcePackManifest.noticeFileName))
      .writeAsBytes(noticeBytes);
  await File(p.join(dir.path, LanguageResourcePackManifest.filterDataFileName))
      .writeAsBytes(filterBytes);
  final dataFile = File(p.join(dir.path, 'data', 'tier1.bin'));
  await dataFile.parent.create(recursive: true);
  await dataFile.writeAsBytes(payloadBytes);

  final manifest = LanguageResourcePackManifest.create(
    studyLanguage: StudyLibraryId.en,
    packId: 'en-gate-a-synthetic',
    version: '1.0.0',
    glossLanguage: LanguageTag('zh-Hans'),
    noticeSha256: _sha256Hex(noticeBytes),
    fileSha256s: <String, String>{
      LanguageResourcePackManifest.filterDataFileName: _sha256Hex(filterBytes),
      'data/tier1.bin': _sha256Hex(payloadBytes),
    },
    expandedBytes:
        noticeBytes.length + filterBytes.length + payloadBytes.length,
  ).valueOrNull!;
  await File(p.join(dir.path, LanguageResourcePackManifest.manifestFileName))
      .writeAsString(jsonEncode(manifest.toJson()));
  return dir;
}

final class _InMemoryEnDictionaryPort implements DictionaryPort {
  _InMemoryEnDictionaryPort(this._dictionary)
      : _lemmatizer = EnglishLemmatizer(hasHeadword: _dictionary.containsLemma);

  static final RegExp _edgePunct = RegExp(r'^[^\w\x27]+|[^\w\x27]+$');
  final CoreEnDictionary _dictionary;
  final EnglishLemmatizer _lemmatizer;

  String _norm(String raw) => raw.trim().toLowerCase().replaceAll(_edgePunct, '');

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) =>
      Ok<String, EchoError>(_lemmatizer.lemmatize(_norm(surfaceWord)));

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    final key = _lemmatizer.lemmatize(_norm(surfaceWord));
    final e = _dictionary.findExact(key);
    if (e == null) return const Ok<DictionaryEntryDetail?, EchoError>(null);
    return Ok<DictionaryEntryDetail?, EchoError>(
      DictionaryEntryDetail(
        lemma: e.lemma,
        pos: e.pos,
        ipaUk: e.ipaUk,
        ipaUs: e.ipaUs,
        meanings: <String>[e.meaningZh],
        examples: e.example.isEmpty ? const <String>[] : <String>[e.example],
        sourceId: 'test-en-dict',
        cefrLevel: e.cefr,
        meaningEn: e.meaningEn,
      ),
    );
  }
}

final class _SpyDictionaryPort implements DictionaryPort {
  _SpyDictionaryPort(this._delegate);

  final DictionaryPort _delegate;
  int lookupCount = 0;

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) =>
      _delegate.normalizeLemma(
        studyLanguage: studyLanguage,
        surfaceWord: surfaceWord,
      );

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) {
    lookupCount++;
    return _delegate.lookupWord(
      studyLanguage: studyLanguage,
      surfaceWord: surfaceWord,
      glossLanguage: glossLanguage,
    );
  }
}

final class _SpyDifficultyPort
    implements LemmaDifficultyPort, LemmaBaselineDifficultyPort {
  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
    required String pos,
  }) async {
    if (lemma == 'read' || lemma == 'room') {
      return Ok<LemmaDifficultyEntry?, EchoError>(
        LemmaDifficultyEntry.create(
          lemma: lemma,
          pos: pos,
          level: ObjectiveCefrLevel.a1,
          sourceId: 'synthetic-layer0',
        ).valueOrNull,
      );
    }
    if (lemma == 'book' || lemma == 'cartographer') {
      return Ok<LemmaDifficultyEntry?, EchoError>(
        LemmaDifficultyEntry.create(
          lemma: lemma,
          pos: pos,
          level: ObjectiveCefrLevel.c2,
          sourceId: 'synthetic-layer0',
        ).valueOrNull,
      );
    }
    return const Ok<LemmaDifficultyEntry?, EchoError>(null);
  }

  @override
  Future<Result<LemmaDifficultyEntry?, EchoError>> lookupLemmaDifficulty({
    required StudyLibraryId studyLanguage,
    required String lemma,
  }) =>
      lookupDifficulty(
        studyLanguage: studyLanguage,
        lemma: lemma,
        pos: 'n',
      );
}

final class _SpySenseResolver implements ContextSenseResolverPort {
  int resolveCount = 0;

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async {
    resolveCount++;
    if (query.lemma == 'book' && query.token.occurrenceIndex == 0) {
      return Ok<CoarseSense?, EchoError>(
        CoarseSense.create(
          senseId: 'cs:book:n:1',
          lemma: 'book',
          pos: 'n',
          shortGloss: '书',
          glossLanguage: query.subtitleRevision.glossLanguage,
        ).valueOrNull,
      );
    }
    if (query.lemma == 'book' && query.token.occurrenceIndex == 1) {
      return Ok<CoarseSense?, EchoError>(
        CoarseSense.create(
          senseId: 'cs:book:v:2',
          lemma: 'book',
          pos: 'v',
          shortGloss: '预订',
          glossLanguage: query.subtitleRevision.glossLanguage,
        ).valueOrNull,
      );
    }
    if (query.lemma == 'book' && query.token.occurrenceIndex == 2) {
      return Ok<CoarseSense?, EchoError>(
        CoarseSense.create(
          senseId: 'cs:book:n:1',
          lemma: 'book',
          pos: 'n',
          shortGloss: '书',
          glossLanguage: query.subtitleRevision.glossLanguage,
        ).valueOrNull,
      );
    }
    return const Ok<CoarseSense?, EchoError>(null);
  }
}

final class _PipelineCueExecutor implements CueGlossBatchExecutor {
  _PipelineCueExecutor(this._pipeline);

  final BlindGlossPipeline _pipeline;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) {
    final enriched = request.tokens.map((tok) {
      final lower = tok.surface.toLowerCase();
      final pos = lower == 'book'
          ? (tok.occurrenceIndex == 1 ? 'v' : 'n')
          : (lower == 'read' ? 'v' : 'n');
      final lemma = lower == 'cartographers' ? 'cartographer' : lower;
      return CueTokenInput.create(
        tokenIndex: tok.tokenIndex,
        occurrenceIndex: tok.occurrenceIndex,
        surface: tok.surface,
        utf16Span: tok.utf16Span,
        lemma: lemma,
        pos: pos,
      ).valueOrNull!;
    }).toList(growable: false);

    final req = CueGlossRequest.create(
      subtitleRevision: request.subtitleRevision,
      cueId: request.cueId,
      cueText: request.cueText,
      userLevel: request.userLevel,
      tokens: enriched,
      familiarityByLemma: request.familiarityByLemma,
    ).valueOrNull!;
    return _pipeline.analyzeCue(req, cancelToken: cancelToken);
  }

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}

final class _InMemoryPackPort implements LanguageResourcePackPort {
  _InMemoryPackPort(this.availability);

  LanguageResourcePackAvailability availability;
  final List<StudyLibraryId> uninstalled = <StudyLibraryId>[];

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async {
    if (availability.studyLanguage != studyLanguage) {
      return Ok<LanguageResourcePackAvailability, EchoError>(
        LanguageResourcePackAvailability.unavailable(
          studyLanguage: studyLanguage,
          reason: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    return Ok<LanguageResourcePackAvailability, EchoError>(availability);
  }

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageFilterPackData, EchoError>(
        LanguageFilterPackData.create(
          studyLanguage: StudyLibraryId.en,
          filterWords: const <String>['hmm', 'a', 'and'],
          abbreviationExclusions: const <String>['mr'],
          uppercaseTechnicalAcronyms: const <String>['HMM'],
          functionPosTags: const <String>['det'],
        ),
      );

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async {
    uninstalled.add(studyLanguage);
    availability = LanguageResourcePackAvailability.unavailable(
      studyLanguage: studyLanguage,
      reason: ResourceUnavailableReason.packUninstalled,
    );
    return const Ok<void, EchoError>(null);
  }
}

final class _InMemoryCachePort implements CueGlossCachePort {
  final Map<(StudyLibraryId, String, String), CueGlossSnapshot> _store =
      <(StudyLibraryId, String, String), CueGlossSnapshot>{};

  @override
  Future<Result<int, EchoError>> deleteAllForLibrary(
    StudyLibraryId libraryId,
  ) async {
    final before = _store.length;
    _store.removeWhere((k, _) => k.$1 == libraryId);
    return Ok<int, EchoError>(before - _store.length);
  }

  @override
  Future<Result<int, EchoError>> deleteByRevision(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  ) async {
    final before = _store.length;
    _store.removeWhere((k, _) => k.$1 == libraryId && k.$2 == revision.canonicalKey);
    return Ok<int, EchoError>(before - _store.length);
  }

  @override
  Future<Result<int, EchoError>> deleteByMedia(
    StudyLibraryId libraryId,
    String mediaId,
  ) async {
    final before = _store.length;
    _store.removeWhere(
      (k, v) => k.$1 == libraryId && v.subtitleRevision.mediaId == mediaId,
    );
    return Ok<int, EchoError>(before - _store.length);
  }

  @override
  Future<Result<int, EchoError>> deleteByResourcePackVersion(
    StudyLibraryId libraryId,
    String? packVersion,
  ) async {
    final before = _store.length;
    _store.removeWhere(
      (k, v) =>
          k.$1 == libraryId &&
          v.subtitleRevision.activeResourcePackVersion == packVersion,
    );
    return Ok<int, EchoError>(before - _store.length);
  }

  @override
  Future<Result<CueGlossSnapshot?, EchoError>> getSnapshot(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
    String cueId,
  ) async =>
      Ok<CueGlossSnapshot?, EchoError>(
        _store[(libraryId, revision.canonicalKey, cueId)],
      );

  @override
  Future<Result<Set<String>, EchoError>> listCachedCueIds(
    StudyLibraryId libraryId,
    SubtitleRevision revision,
  ) async =>
      Ok<Set<String>, EchoError>(
        _store.keys
            .where((k) => k.$1 == libraryId && k.$2 == revision.canonicalKey)
            .map((k) => k.$3)
            .toSet(),
      );

  @override
  Future<Result<void, EchoError>> putSnapshot(
    StudyLibraryId libraryId,
    CueGlossSnapshot snapshot, {
    MediaTaskExpectation? expectation,
    bool verifyLiveSubtitle = false,
    String subtitleCefrLevel = 'B1',
  }) async {
    _store[(
      libraryId,
      snapshot.subtitleRevision.canonicalKey,
      snapshot.cueId,
    )] = snapshot;
    return const Ok<void, EchoError>(null);
  }
}

final class _InMemoryFamiliarityPort implements PersonalFamiliarityStorePort {
  final Map<(StudyLibraryId, String), PersonalFamiliarityRecord> _records =
      <(StudyLibraryId, String), PersonalFamiliarityRecord>{};

  @override
  Future<Result<PersonalFamiliarityRecord?, EchoError>> getFamiliarity(
    StudyLibraryId libraryId,
    String lemma,
  ) async =>
      Ok<PersonalFamiliarityRecord?, EchoError>(
        _records[(libraryId, lemma.trim().toLowerCase())],
      );

  @override
  Future<Result<Map<String, PersonalFamiliarityState>, EchoError>>
      getFamiliarityMap(
    StudyLibraryId libraryId,
    Iterable<String> lemmas,
  ) async {
    final out = <String, PersonalFamiliarityState>{};
    for (final lemma in lemmas) {
      final key = lemma.trim().toLowerCase();
      final rec = _records[(libraryId, key)];
      if (rec != null) out[key] = rec.state;
    }
    return Ok<Map<String, PersonalFamiliarityState>, EchoError>(out);
  }

  @override
  Future<Result<List<PersonalFamiliarityRecord>, EchoError>> listFamiliarities(
    StudyLibraryId libraryId, {
    PersonalFamiliarityState? state,
  }) async {
    final out = _records.entries
        .where(
          (e) =>
              e.key.$1 == libraryId &&
              (state == null || e.value.state == state),
        )
        .map((e) => e.value)
        .toList(growable: false);
    return Ok<List<PersonalFamiliarityRecord>, EchoError>(out);
  }

  @override
  Future<Result<void, EchoError>> deleteFamiliarity(
    StudyLibraryId libraryId,
    String lemma,
  ) async {
    _records.remove((libraryId, lemma.trim().toLowerCase()));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> upsertFamiliarity(
    StudyLibraryId libraryId,
    PersonalFamiliarityRecord record,
  ) async {
    _records[(libraryId, record.lemma)] = record;
    return const Ok<void, EchoError>(null);
  }
}

final class _StubSpeaker implements PronunciationSpeaker {
  final List<(String text, PronunciationAccent accent)> spoken =
      <(String, PronunciationAccent)>[];

  @override
  Future<Result<void, EchoError>> speak(
    String text, {
    required PronunciationAccent accent,
  }) async {
    spoken.add((text, accent));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<void> stop() async {}
}

CoreEnDictionary _buildTestCoreDict() => CoreEnDictionary.inMemory()
  ..upsertEntries(const <DictEntry>[
    DictEntry(
      lemma: 'book',
      pos: 'n.',
      ipaUk: '/bʊk/',
      ipaUs: '/bʊk/',
      meaningZh: '书；预订',
      meaningEn: 'a printed work; reserve',
      cefr: CefrLevel.b2,
    ),
    DictEntry(
      lemma: 'cartographer',
      pos: 'n.',
      ipaUk: '/kɑːˈtɒɡrəfə/',
      ipaUs: '/kɑːrˈtɑːɡrəfər/',
      meaningZh: '地图制图师',
      meaningEn: 'one who makes maps',
      cefr: CefrLevel.c2,
    ),
    DictEntry(
      lemma: 'hmm',
      pos: 'n.',
      ipaUk: '',
      ipaUs: '',
      meaningZh: '隐马尔可夫模型',
      meaningEn: 'Hidden Markov Model',
      cefr: CefrLevel.c2,
    ),
  ]);

void main() {
  test(
    'real SQLite study_en.sqlite + SemanticResourcePackManager: dual-channel spy, cue_gloss_cache write/read, and zero-damage uninstall',
    () async {
      final tempDir =
          await Directory.systemTemp.createTemp('echo_f2_04_sqlite_');
      final srcPackDir =
          await Directory.systemTemp.createTemp('echo_f2_04_sqlite_src_');
      final bundle = SqliteStorageBundle.open(rootDir: tempDir);
      final db = EchoDatabase.inMemory();
      try {
        expect(
          (await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en)).isOk,
          isTrue,
        );
        final coreDict = _buildTestCoreDict();
        final packMgr = SemanticResourcePackManager(
          packsRootDir: bundle.paths.semanticResourcePacksDir,
          isolatedDirs: <Directory>[
            bundle.paths.persistentAssetsRootDir,
            bundle.paths.sharedDownloadsDir,
          ],
          onClearCueGlossCache: (StudyLibraryId lang) =>
              bundle.cueGlossCache.deleteAllForLibrary(lang),
        );
        final senseResolver = _SpySenseResolver();
        final difficultyPort = _SpyDifficultyPort();
        final lemmatizer = EnglishLemmatizer(hasHeadword: coreDict.containsLemma);
        final pipeline = BlindGlossPipeline(
          packPort: packMgr,
          difficultyPort: difficultyPort,
          senseResolver: senseResolver,
          lemmatizer: (surface, {pos}) => lemmatizer.lemmatize(surface),
        );
        final executor = _PipelineCueExecutor(pipeline);
        late _SpyDictionaryPort spyDict;

        final container = ProviderContainer(
          overrides: <Override>[
            ...buildRootProviderOverrides(
              database: db,
              storageBundle: bundle,
              initialActiveLibraryId: StudyLibraryId.en,
              storageRoot: tempDir,
              coreEnDictionary: coreDict,
              languageResourcePackPort: packMgr,
              lemmaDifficultyPort: difficultyPort,
              contextSenseResolverPort: senseResolver,
              contextGlossPort: pipeline,
              cueGlossBatchExecutor: executor,
              mediaEngine: FakeMediaEngine(duration: const Duration(seconds: 20)),
              playbackTransport: InMemoryPlaybackTransportPort(),
              audioSessionBridge: FakeAudioSessionBridge(),
              pronunciationSpeaker: _StubSpeaker(),
              hostOs: HostOperatingSystem.windows,
              hostFormFactor: DeviceFormFactor.desktop,
              initialNativeLanguageCode: 'zh-Hans',
              animateDictationBreathing: false,
              seedBundledDemo: false,
            ),
            dictionaryPortProvider.overrideWith((ref) {
              spyDict = _SpyDictionaryPort(
                _InMemoryEnDictionaryPort(ref.watch(coreEnDictionaryProvider)),
              );
              return spyDict;
            }),
          ],
        );
        try {
          container.read(dictionaryPortProvider);
          final srcDir = await _createSyntheticEnPack(
            Directory(p.join(srcPackDir.path, 'en')),
          );
          expect(
            (await packMgr
                    .installFromDirectory(
                      studyLanguage: StudyLibraryId.en,
                      sourceDir: srcDir,
                    )
                    .result)
                .isOk,
            isTrue,
          );
          const savedProfile = LanguageProfileRecord(
            languageCode: 'en',
            levelLabel: 'B1',
            updatedAt: 100,
          );
          final savedFam = PersonalFamiliarityRecord.create(
            libraryId: StudyLibraryId.en,
            lemma: 'book',
            state: PersonalFamiliarityState.learning,
            source: FamiliaritySource.userExplicit,
            updatedAt: 101,
          ).valueOrNull!;
          await bundle.lifecycle
              .saveLanguageProfile(StudyLibraryId.en, savedProfile);
          await bundle.personalFamiliarity
              .upsertFamiliarity(StudyLibraryId.en, savedFam);

          container
              .read(semanticResourcePackRefreshTickProvider.notifier)
              .state++;
          final installedAvail = await container
              .read(activeLanguageResourcePackAvailabilityProvider.future);
          expect(installedAvail.isAvailable, isTrue);

          const cueText = 'Hmm, read a book, book a room, book cartographers.';
          final rev = SubtitleRevision.create(
            studyLanguage: StudyLibraryId.en,
            mediaId: 'm-gate-a',
            primaryTrackBindingId: 'bind-en-gate-a',
            effectiveSubtitleDigest: 'digest-gate-a',
            glossLanguage: LanguageTag('zh-Hans'),
            activeResourcePackVersion: installedAvail.version,
          ).valueOrNull!;

          final analyzer = container.read(blindGlossPreAnalyzerProvider);
          final runRes = await analyzer
              .startFullTrack(
                PreAnalysisTrackInput(
                  subtitleRevision: rev,
                  userLevel: ObjectiveCefrLevel.b1,
                  cues: const <PreAnalysisCueInput>[
                    PreAnalysisCueInput(
                      cueId: 'cue-0',
                      cueIndex: 0,
                      text: cueText,
                    ),
                  ],
                ),
              )
              .result;
          expect(runRes.isOk, isTrue);
          expect(runRes.valueOrNull!.computedCues, 1);
          expect(spyDict.lookupCount, 0);
          expect(senseResolver.resolveCount, greaterThan(0));

          final cached = await bundle.cueGlossCache
              .getSnapshot(StudyLibraryId.en, rev, 'cue-0');
          expect(cached.valueOrNull, isNotNull);
          expect(
            cached.valueOrNull!
                .deduplicatedStudyEntries()
                .map((e) => (e.lemma, e.coarseSense?.senseId, e.shortGloss))
                .toList(),
            <(String, String?, String?)>[
              ('book', 'cs:book:n:1', '书'),
              ('book', 'cs:book:v:2', '预订'),
              ('cartographer', null, null),
            ],
          );

          // Manual lookup never invokes ContextGlossPort resolver.
          final resolveBefore = senseResolver.resolveCount;
          final manualRes = await container
              .read(dictionaryPortProvider)
              .lookupWord(
                studyLanguage: StudyLibraryId.en,
                surfaceWord: 'cartographer',
                glossLanguage: LanguageTag('zh-Hans'),
              );
          expect(manualRes.valueOrNull?.meanings.single, '地图制图师');
          expect(spyDict.lookupCount, 1);
          expect(senseResolver.resolveCount, resolveBefore);

          // Uninstall clears cue_gloss_cache and preserves learning data.
          expect((await packMgr.uninstallPack(StudyLibraryId.en)).isOk, isTrue);
          expect(
            (await bundle.cueGlossCache
                    .getSnapshot(StudyLibraryId.en, rev, 'cue-0'))
                .valueOrNull,
            isNull,
          );
          expect(
            (await bundle.personalFamiliarity
                    .getFamiliarity(StudyLibraryId.en, 'book'))
                .valueOrNull,
            equals(savedFam),
          );
          expect(
            (await bundle.lifecycle.getLanguageProfile(StudyLibraryId.en))
                .valueOrNull,
            equals(savedProfile),
          );
        } finally {
          container.dispose();
        }
      } finally {
        await bundle.closeAll();
        await db.close();
        for (final dir in <Directory>[tempDir, srcPackDir]) {
          if (await dir.exists()) await dir.delete(recursive: true);
        }
      }
    },
  );

  testWidgets(
    'composition root three-view Gate A widget verification: verbatim parity, homographs, zero fallback, and pack uninstall terminal state',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 20));
      addTearDown(fakeEngine.dispose);
      final speaker = _StubSpeaker();
      final coreDict = _buildTestCoreDict();
      final db = EchoDatabase.inMemory();
      addTearDown(db.close);

      final packAvail = LanguageResourcePackAvailability.available(
        manifest: LanguageResourcePackManifest.create(
          studyLanguage: StudyLibraryId.en,
          packId: 'en-gate-a-widget',
          version: '1.0.0',
          glossLanguage: LanguageTag('zh-Hans'),
          noticeSha256: 'a' * 64,
          fileSha256s: <String, String>{
            LanguageResourcePackManifest.filterDataFileName: 'b' * 64,
          },
          expandedBytes: 128,
        ).valueOrNull!,
      );
      final packPort = _InMemoryPackPort(packAvail);
      final cachePort = _InMemoryCachePort();
      final familiarityPort = _InMemoryFamiliarityPort();
      await familiarityPort.upsertFamiliarity(
        StudyLibraryId.en,
        PersonalFamiliarityRecord.create(
          libraryId: StudyLibraryId.en,
          lemma: 'book',
          state: PersonalFamiliarityState.learning,
          source: FamiliaritySource.userExplicit,
          updatedAt: 101,
        ).valueOrNull!,
      );
      final senseResolver = _SpySenseResolver();
      final difficultyPort = _SpyDifficultyPort();
      final lemmatizer = EnglishLemmatizer(hasHeadword: coreDict.containsLemma);
      final pipeline = BlindGlossPipeline(
        packPort: packPort,
        difficultyPort: difficultyPort,
        senseResolver: senseResolver,
        lemmatizer: (surface, {pos}) => lemmatizer.lemmatize(surface),
      );
      final executor = _PipelineCueExecutor(pipeline);
      final preAnalyzer = BlindGlossPreAnalyzer(
        packPort: packPort,
        executor: executor,
        lemmatizer: (surface, {studyLanguage, pos}) =>
            lemmatizer.lemmatize(surface),
        familiarityLookup: familiarityPort.getFamiliarityMap,
        writeSnapshot: cachePort.putSnapshot,
        readSnapshot: cachePort.getSnapshot,
        listCachedCueIds: cachePort.listCachedCueIds,
        deleteByRevision: cachePort.deleteByRevision,
      );
      addTearDown(preAnalyzer.dispose);

      late _SpyDictionaryPort spyDict;
      final baseOverrides = buildRootProviderOverrides(
        database: db,
        initialActiveLibraryId: StudyLibraryId.en,
        coreEnDictionary: coreDict,
        languageResourcePackPort: packPort,
        lemmaDifficultyPort: difficultyPort,
        contextSenseResolverPort: senseResolver,
        contextGlossPort: pipeline,
        cueGlossBatchExecutor: executor,
        mediaEngine: fakeEngine,
        playbackTransport: InMemoryPlaybackTransportPort(),
        audioSessionBridge: FakeAudioSessionBridge(),
        pronunciationSpeaker: speaker,
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        initialNativeLanguageCode: 'zh-Hans',
        animateDictationBreathing: false,
        seedBundledDemo: false,
      );
      final packStateProvider =
          StateProvider<LanguageResourcePackAvailability>((_) => packAvail);

      final container = ProviderContainer(
        overrides: <Override>[
          ...baseOverrides,
          videoSurfaceWidgetBuilderProvider.overrideWithValue(
            (_, __, ___) => const SizedBox.shrink(),
          ),
          cueGlossCachePortProvider.overrideWithValue(cachePort),
          personalFamiliarityStorePortProvider
              .overrideWithValue(familiarityPort),
          playerBlindGlossPreAnalyzerProvider.overrideWithValue(preAnalyzer),
          playerBlindGlossPackAvailabilityProvider
              .overrideWith((ref) => ref.watch(packStateProvider)),
          dictionaryPortProvider.overrideWith((ref) {
            spyDict = _SpyDictionaryPort(
              _InMemoryEnDictionaryPort(ref.watch(coreEnDictionaryProvider)),
            );
            return spyDict;
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(dictionaryPortProvider);

      const cueText = 'Hmm, read a book, book a room, book cartographers.';
      final effSnap = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId.en,
        mediaId: 'm-gate-a-ui',
        cefrLevel: 'B1',
        primary: const RawSubtitleTrackData(
          bindingId: 'bind-en-ui',
          languageCode: 'en',
          originType: 'external',
          rawCues: <ParsedSubtitleCue>[
            ParsedSubtitleCue(
              index: 0,
              startMs: 0,
              endMs: 5000,
              text: cueText,
              translation: '嗯，读一本书，订房间，制图师。',
            ),
          ],
        ),
        secondary: null,
      );
      final digest = computeEffectiveSubtitleDigest(effSnap)!;
      final req = PlayerLaunchRequest(
        mediaId: 'm-gate-a-ui',
        title: 'Gate A UI Fixture',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        primaryTrackBindingId: 'bind-en-ui',
        effectiveSubtitleDigest: digest,
        primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
        cues: const <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 0,
            endMs: 5000,
            text: cueText,
            translation: '嗯，读一本书，订房间，制图师。',
          ),
        ],
      );

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      Widget wrap(Widget child) => UncontrolledProviderScope(
            container: container,
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: Scaffold(body: child),
              ),
            ),
          );

      // 1. Normal Playback in Blind Mode.
      await tester.pumpWidget(
        wrap(IntensivePlayerView(request: req, onBack: () {})),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pumpAndSettle();

      expect(spyDict.lookupCount, 0);
      expect(senseResolver.resolveCount, greaterThan(0));
      expect(
        tester
            .widgetList<BlindGlossHint>(find.byType(BlindGlossHint))
            .map((h) => h.entry?.shortGloss)
            .toList(),
        <String?>['书', '预订', '书', null],
      );
      expect(find.textContaining('隐马尔可夫'), findsNothing);
      expect(find.text('地图制图师'), findsNothing);

      // 2. Single-Sentence Study matches verbatim & splits homograph `book`.
      await tester.tap(
        find.byKey(const ValueKey<String>('player_sentence_info_btn')),
      );
      await tester.pumpAndSettle();
      final sheet = find.byType(SentenceStudySheet);
      final sheetList = find.descendant(
        of: find.descendant(of: sheet, matching: find.byType(ListView)),
        matching: find.byType(Scrollable),
      );
      expect(
        find.descendant(of: sheet, matching: find.text('book')),
        findsNWidgets(2),
      );
      await tester.scrollUntilVisible(
        find.descendant(of: sheet, matching: find.text('cartographer')),
        120,
        scrollable: sheetList,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<BlindGlossHint>(
              find.descendant(of: sheet, matching: find.byType(BlindGlossHint)),
            )
            .map((h) => h.entry?.shortGloss)
            .toList(),
        <String?>['书', '预订', null],
      );
      expect(
        find.descendant(of: sheet, matching: find.text('地图制图师')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sentence_study_close_btn')),
      );
      await tester.pumpAndSettle();

      // 3. Fullscreen Playback renders verbatim same CueGlossSnapshot.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey<String>('gate_a_fs'),
          child: wrap(
            FullscreenPlayerOverlay(
              request: req,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      while (container
              .read(intensivePlayerControllerProvider(req))
              .displayMode !=
          PlayerSubtitleDisplayMode.blind) {
        container
            .read(intensivePlayerControllerProvider(req).notifier)
            .cycleDisplayMode();
      }
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<BlindGlossHint>(find.byType(BlindGlossHint))
            .map((h) => h.entry?.shortGloss)
            .toList(),
        <String?>['书', '预订', '书', null],
      );

      // 4. Uninstall pack -> blanks immediately, disables switch with reason.
      await packPort.uninstallPack(StudyLibraryId.en);
      container.read(packStateProvider.notifier).state =
          const LanguageResourcePackAvailability.unavailable(
        studyLanguage: StudyLibraryId.en,
        reason: ResourceUnavailableReason.packUninstalled,
      );
      await tester.pumpAndSettle();
      expect(find.byType(BlindGlossHint), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('fullscreen_subtitle_settings_btn')),
      );
      await tester.pumpAndSettle();
      final swFinder =
          find.byKey(const ValueKey<String>('player_blind_show_gloss_switch'));
      await tester.ensureVisible(swFinder);
      final tile = tester.widget<SwitchListTile>(swFinder);
      expect(tile.onChanged, isNull);
      expect(tile.value, isFalse);
      expect(
        find.byKey(const ValueKey<String>('player_blind_show_gloss_reason')),
        findsOneWidget,
      );
    },
  );
}
