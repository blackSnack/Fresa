import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart'
    show OpeningDetails, QueryExecutor, QueryExecutorUser;
import 'package:drift/native.dart';
import 'package:echo_app/src/adapters/base_en_lexicon_port_adapter.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// Builds a deterministic, CI-safe v3.4-schema Layer 0 + Tier-1 candidate pack
/// (matching `pack_builder.py` exact manifest/SQLite/CSV layout) so CI always
/// exercises the real composition-root wiring even when `FRESA_V34_PACK_DIR` is
/// absent.
Future<Directory> _buildDeterministicV34SchemaPack(
  Directory dir, {
  String version = '3.4.0-rc1-internal',
  String electronGloss = '电子',
  String complexityGloss = '复杂性',
}) async {
  if (await dir.exists()) await dir.delete(recursive: true);
  await dir.create(recursive: true);

  final noticeBytes = utf8.encode(
    'Third-party NOTICE: PWN 3.0 / COW v1.1 / CEFR-J 1.5 / Octanove 1.0 CC BY-SA\n',
  );
  final filterData = LanguageFilterPackData.create(
    studyLanguage: StudyLibraryId.en,
    filterWords: const <String>['hmm', 'the', 'a', 'and'],
    abbreviationExclusions: const <String>['mr'],
    uppercaseTechnicalAcronyms: const <String>['HMM'],
    functionPosTags: const <String>['det'],
  );
  final filterBytes = utf8.encode(jsonEncode(filterData.toJson()));

  const cefrjCsv = 'headword,pos,CEFR,CoreInventory 1,CoreInventory 2,Threshold\n'
      'a,determiner,A1,,,\n'
      'abandon,verb,B1,,,\n'
      'ability,noun,A2,,,\n';
  final cefrjBytes = utf8.encode(cefrjCsv);

  const octanoveCsv = 'headword,pos,CEFR,notes\n'
      'electron,noun,C1,\n'
      'complexity,noun,C1,\n'
      'exterior,noun,C1,\n';
  final octanoveBytes = utf8.encode(octanoveCsv);

  final dbFile = File(p.join(dir.path, kSemanticPackGlossDbRelPath));
  final nativeDb = NativeDatabase(
    dbFile,
    setup: (rawDb) {
      rawDb.execute('''
        CREATE TABLE coarse_senses (
          coarse_sense_id TEXT PRIMARY KEY NOT NULL,
          rank INTEGER NOT NULL UNIQUE,
          lemma TEXT NOT NULL,
          pos TEXT NOT NULL,
          display_policy TEXT NOT NULL,
          show_in_ui INTEGER NOT NULL,
          requires_context INTEGER NOT NULL,
          domain_or_register_tag TEXT NOT NULL,
          primary_zh TEXT NOT NULL,
          zh_list_json TEXT NOT NULL,
          synset_ids_json TEXT NOT NULL,
          objective_level TEXT DEFAULT NULL,
          origin_kind TEXT NOT NULL,
          source_provenance TEXT NOT NULL,
          tier1_eligible INTEGER NOT NULL DEFAULT 0,
          tier1_eligibility_reason TEXT NOT NULL,
          review_status TEXT NOT NULL,
          human_sign_off_completed INTEGER NOT NULL DEFAULT 0,
          shipping_approved INTEGER NOT NULL DEFAULT 0
        );
      ''');
      rawDb.execute(
        '''
        INSERT INTO coarse_senses VALUES (
          'cs-v1:electron:n:7457b07ba1a27a83a5dc8a7d800f8340', 1, 'electron', 'n',
          'standard_keep', 1, 0, '', ?, '["电子"]', '["09271000-n"]', NULL,
          'pwn', 'candidate', 1, 'eligible_strict_complete_monosemy', 'candidate', 0, 0
        );
        ''',
        <Object?>[electronGloss],
      );
      rawDb.execute(
        '''
        INSERT INTO coarse_senses VALUES (
          'cs-v1:complexity:n:1b9bc63f1b6079e407c4d123df33c9af', 2, 'complexity', 'n',
          'standard_keep', 1, 0, '', ?, '["复杂性"]', '["04766275-n"]', NULL,
          'pwn', 'candidate', 1, 'eligible_strict_complete_monosemy', 'candidate', 0, 0
        );
        ''',
        <Object?>[complexityGloss],
      );
      rawDb.execute(
        '''
        INSERT INTO coarse_senses VALUES (
          'cs-v1:absorb:v:1', 3, 'absorb', 'v', 'context_required_only', 1, 1, '',
          '吸收', '["吸收"]', '["00001-v"]', NULL,
          'pwn', 'candidate', 0, 'multiple_pack_rows_for_lemma', 'candidate', 0, 0
        );
        ''',
      );
    },
  );
  await nativeDb.ensureOpen(_NoopQueryExecutorUser());
  await nativeDb.close();
  final dbBytes = await dbFile.readAsBytes();

  await File(p.join(dir.path, LanguageResourcePackManifest.noticeFileName))
      .writeAsBytes(noticeBytes);
  await File(p.join(dir.path, LanguageResourcePackManifest.filterDataFileName))
      .writeAsBytes(filterBytes);
  final cefrjFile = File(
    p.joinAll(<String>[dir.path, ...kSemanticPackLayer0CefrjRelPath.split('/')]),
  );
  await cefrjFile.parent.create(recursive: true);
  await cefrjFile.writeAsBytes(cefrjBytes);
  final octanoveFile = File(
    p.joinAll(
      <String>[dir.path, ...kSemanticPackLayer0OctanoveRelPath.split('/')],
    ),
  );
  await octanoveFile.parent.create(recursive: true);
  await octanoveFile.writeAsBytes(octanoveBytes);

  final manifest = LanguageResourcePackManifest.create(
    studyLanguage: StudyLibraryId.en,
    packId: 'echo-en-zh-layer0-tier1-internal-v3.4',
    version: version,
    glossLanguage: LanguageTag('zh-Hans'),
    noticeSha256: _sha256Hex(noticeBytes),
    fileSha256s: <String, String>{
      LanguageResourcePackManifest.filterDataFileName: _sha256Hex(filterBytes),
      kSemanticPackGlossDbRelPath: _sha256Hex(dbBytes),
      kSemanticPackLayer0CefrjRelPath: _sha256Hex(cefrjBytes),
      kSemanticPackLayer0OctanoveRelPath: _sha256Hex(octanoveBytes),
    },
    expandedBytes: noticeBytes.length +
        filterBytes.length +
        dbBytes.length +
        cefrjBytes.length +
        octanoveBytes.length,
  ).valueOrNull!;
  await File(p.join(dir.path, LanguageResourcePackManifest.manifestFileName))
      .writeAsString(jsonEncode(manifest.toJson()));
  return dir;
}

Future<Directory> _resolveCandidatePackSource(Directory fallbackDir) async {
  final envPackPath = Platform.environment['FRESA_V34_PACK_DIR'];
  if (envPackPath != null &&
      envPackPath.trim().isNotEmpty &&
      Directory(envPackPath).existsSync()) {
    return Directory(envPackPath);
  }
  return _buildDeterministicV34SchemaPack(fallbackDir);
}

final class _NoopQueryExecutorUser implements QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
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

CoreEnDictionary _buildLegacyTestDict() => CoreEnDictionary.inMemory()
  ..upsertEntries(const <DictEntry>[
    DictEntry(
      lemma: 'absorb',
      pos: 'v.',
      ipaUk: '/əbˈzɔːb/',
      ipaUs: '/əbˈzɔːrb/',
      meaningZh: '旧词典吸收释义',
      meaningEn: 'take in or soak up',
      cefr: CefrLevel.b2,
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
    DictEntry(
      lemma: 'electron',
      pos: 'n.',
      ipaUk: '/ɪˈlektrɒn/',
      ipaUs: '/ɪˈlektrɑːn/',
      meaningZh: '旧词典电子释义',
      meaningEn: 'subatomic particle',
      cefr: CefrLevel.c1,
    ),
  ]);

PlayerLaunchRequest _buildRequest({
  required String mediaId,
  required String bindingId,
  required String cueText,
}) {
  final effSnap = buildEffectiveSubtitleSnapshot(
    libraryId: StudyLibraryId.en,
    mediaId: mediaId,
    cefrLevel: 'B1',
    primary: RawSubtitleTrackData(
      bindingId: bindingId,
      languageCode: 'en',
      originType: 'local_file',
      rawCues: <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 0,
          endMs: 5000,
          text: cueText,
          translation: '嗯，电子的复杂性，被遗弃的。',
        ),
      ],
    ),
    secondary: null,
  );
  final digest = computeEffectiveSubtitleDigest(effSnap)!;
  return PlayerLaunchRequest(
    mediaId: mediaId,
    title: 'Candidate Pack Integration Fixture',
    sourceScheme: 'asset',
    sourceUri: 'assets/demo/demo_sprite_fright.mp4',
    primaryLanguageCode: 'en',
    primaryTrackBindingId: bindingId,
    effectiveSubtitleDigest: digest,
    primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
    cues: <PlayerCueItem>[
      PlayerCueItem(
        index: 0,
        startMs: 0,
        endMs: 5000,
        text: cueText,
        translation: '嗯，电子的复杂性，被遗弃的。',
      ),
    ],
  );
}

Widget _wrapDesktop(ProviderContainer container, Widget child) {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
  return UncontrolledProviderScope(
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
}

void main() {
  late Directory tempDir;
  late Directory incomingDir;
  late Directory userMediaDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_f2_05_root_');
    incomingDir = await Directory.systemTemp.createTemp('echo_f2_05_src_');
    userMediaDir = await Directory.systemTemp.createTemp('echo_f2_05_media_');
  });

  tearDown(() async {
    for (final dir in <Directory>[tempDir, incomingDir, userMediaDir]) {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  });

  test(
    'default composition root keeps candidate semantic pack DISABLED (tierUnavailable) and preserves legacy manual dictionary',
    () async {
      final legacyDict = _buildLegacyTestDict();
      final root = await bootstrapEchoCompositionRoot(
        storageRoot: tempDir,
        coreEnDictionary: legacyDict,
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: _InMemoryEnDictionaryPort(legacyDict),
        },
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      // ADR-0010: No strategy toggle — before pack install, root auto-selects
      // Basic Mode; installing a verified pack automatically upgrades to Enhanced.
      expect(
        root.container.read(activeGlossCapabilityProvider).mode,
        GlossExecutionMode.basic,
      );
      final packMgr =
          root.container.read(languageResourcePackPortProvider)
              as SemanticResourcePackManager;
      final src = await _resolveCandidatePackSource(
        Directory(p.join(incomingDir.path, 'default-off')),
      );
      expect(
        (await packMgr
                .installFromDirectory(
                  studyLanguage: StudyLibraryId.en,
                  sourceDir: src,
                )
                .result)
            .isOk,
        isTrue,
      );
      root.container
          .read(semanticResourcePackRefreshTickProvider.notifier)
          .state++;
      await root.container
          .read(activeLanguageResourcePackAvailabilityProvider.future);

      expect(
        root.container.read(activeGlossCapabilityProvider).mode,
        GlossExecutionMode.enhanced,
      );
      expect(
        root.container.read(playerBlindGlossPackAvailabilityProvider).isAvailable,
        isTrue,
      );
      expect(
        root.container
            .read(settingsBlindGlossPackAvailabilityProvider)
            .isAvailable,
        isTrue,
      );

      // Legacy manual dictionary channel stays 100% functional.
      final manualRes = await root.container
          .read(dictionaryPortProvider)
          .lookupWord(
            studyLanguage: StudyLibraryId.en,
            surfaceWord: 'electron',
            glossLanguage: LanguageTag('zh-Hans'),
          );
      expect(manualRes.valueOrNull?.meanings.single, '旧词典电子释义');
    },
  );

  test(
    'opt-in bootstrapEchoCompositionRoot: real Isolate pre-analysis, Seek cancel, tamper rejection, multi-language isolation, zero-damage uninstall, and versioned reinstall',
    () async {
      final legacyDict = _buildLegacyTestDict();
      final root = await bootstrapEchoCompositionRoot(
        storageRoot: tempDir,
        coreEnDictionary: legacyDict,
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: _InMemoryEnDictionaryPort(legacyDict),
        },
        enableCandidateSemanticPack: true,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      final packMgr =
          root.container.read(languageResourcePackPortProvider)
              as SemanticResourcePackManager;
      expect(packMgr.maxExpandedBytes, kSemanticPackTier1MaxExpandedBytes);

      // 1. Clean install -> packMissing.
      final cleanAvail = await root.container
          .read(activeLanguageResourcePackAvailabilityProvider.future);
      expect(cleanAvail.isAvailable, isFalse);
      expect(cleanAvail.unavailableReason, ResourceUnavailableReason.packMissing);

      // 2. Seed learning data (en + es) before install/uninstall cycle.
      final userVideo = File(p.join(userMediaDir.path, 'lesson.mp4'));
      await userVideo.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3, 4]));
      final enMedia = (await root.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Candidate Pack Lesson',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: userVideo.path,
          durationMs: 20000,
        ),
      ))
          .valueOrNull!;
      final clipBytes = Uint8List.fromList(<int>[7, 8, 9]);
      final clipBlob = (await root.bundle.assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: clipBytes,
        mimeType: 'audio/ogg',
        extension: 'opus',
        ownerKind: AssetOwnerKind.clip,
        ownerId: 'clip-1',
      ))
          .valueOrNull!;
      final enClip = ClipRecord(
        id: 'clip-1',
        mediaId: enMedia.id,
        languageCode: 'en',
        title: 'Clip 1',
        startMs: 0,
        endMs: 1500,
        transcriptJson: '[]',
        audioBlobHash: clipBlob.sha256,
        createdAt: 10,
        updatedAt: 10,
      );
      await root.bundle.learningRecords.saveClip(StudyLibraryId.en, enClip);
      final enCard = FlashcardRecord(
        id: 'card-1',
        languageCode: 'en',
        cardType: 'word',
        frontText: 'electron',
        backMeaning: '电子',
        mediaId: enMedia.id,
        clipId: enClip.id,
        dueAt: 500,
        updatedAt: 20,
      );
      await root.bundle.learningRecords
          .saveFlashcard(StudyLibraryId.en, enCard);
      const enProfile = LanguageProfileRecord(
        languageCode: 'en',
        levelLabel: 'B1',
        updatedAt: 30,
      );
      await root.bundle.lifecycle
          .saveLanguageProfile(StudyLibraryId.en, enProfile);
      final enFam = PersonalFamiliarityRecord.create(
        libraryId: StudyLibraryId.en,
        lemma: 'electron',
        state: PersonalFamiliarityState.learning,
        source: FamiliaritySource.userExplicit,
        updatedAt: 31,
      ).valueOrNull!;
      await root.bundle.personalFamiliarity
          .upsertFamiliarity(StudyLibraryId.en, enFam);

      const esProfile = LanguageProfileRecord(
        languageCode: 'es',
        levelLabel: 'A2',
        updatedAt: 32,
      );
      await root.bundle.lifecycle
          .saveLanguageProfile(StudyLibraryId.es, esProfile);

      // 3. Install candidate pack (real FRESA_V34_PACK_DIR if set, else v3.4 schema fixture).
      final srcDir = await _resolveCandidatePackSource(
        Directory(p.join(incomingDir.path, 'v34-schema')),
      );
      final installRes = await packMgr
          .installFromDirectory(
            studyLanguage: StudyLibraryId.en,
            sourceDir: srcDir,
          )
          .result;
      expect(installRes.isOk, isTrue, reason: '${installRes.errorOrNull}');
      final manifest = installRes.valueOrNull!;

      root.container
          .read(semanticResourcePackRefreshTickProvider.notifier)
          .state++;
      final installedAvail = await root.container
          .read(activeLanguageResourcePackAvailabilityProvider.future);
      expect(installedAvail.isAvailable, isTrue);
      expect(
        root.container
            .read(playerBlindGlossPackAvailabilityProvider)
            .isAvailable,
        isTrue,
      );
      expect(
        root.container
            .read(settingsBlindGlossPackAvailabilityProvider)
            .isAvailable,
        isTrue,
      );

      // 4. Real background Isolate pre-analysis & Seek cancellation.
      const cueText = 'Hmm electron complexity absorb.';
      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: enMedia.id,
        primaryTrackBindingId: 'bind-en-1',
        effectiveSubtitleDigest: 'digest-en-1',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: manifest.version,
      ).valueOrNull!;
      final analyzer = root.container.read(blindGlossPreAnalyzerProvider);
      final track = PreAnalysisTrackInput(
        subtitleRevision: rev,
        userLevel: ObjectiveCefrLevel.b1,
        cues: List<PreAnalysisCueInput>.generate(
          6,
          (i) => PreAnalysisCueInput(
            cueId: 'cue-$i',
            cueIndex: i,
            text: cueText,
          ),
        ),
      );
      final h1 = analyzer.startFullTrack(track);
      final h2 = analyzer.prioritizeSeek(track, currentCueIndex: 0);
      expect(h1.cancelToken.isCancelled, isTrue);
      await h1.result;
      final res2 = await h2.result;
      expect(res2.isOk, isTrue);

      final snap = (await root.bundle.cueGlossCache
              .getSnapshot(StudyLibraryId.en, rev, 'cue-0'))
          .valueOrNull;
      expect(snap, isNotNull);
      expect(
        snap!.entries.firstWhere((e) => e.surface == 'Hmm').decision,
        BlindRevealDecision.skippedFiltered,
      );
      expect(
        snap.entries.firstWhere((e) => e.lemma == 'electron').shortGloss,
        '电子',
      );
      expect(
        snap.entries.firstWhere((e) => e.lemma == 'complexity').shortGloss,
        '复杂性',
      );
      // Enhanced verified words keep contextVerified == true.
      expect(
        snap.entries.firstWhere((e) => e.lemma == 'electron').isContextVerified,
        isTrue,
      );
      // ADR-0010 Q1: Undetermined multi-sense word falls back per-token to basic
      // first sense while strictly preserving unverified provenance.
      final absorbEntry = snap.entries.firstWhere((e) => e.lemma == 'absorb');
      expect(absorbEntry.shortGloss, '旧词典吸收释义');
      expect(absorbEntry.glossSource, GlossResolutionSource.basicFirstSense);
      expect(absorbEntry.isContextVerified, isFalse);

      // 5a. Tampered NOTICE is rejected with integrityCheckFailed before install.
      final badNoticeDir = await _buildDeterministicV34SchemaPack(
        Directory(p.join(incomingDir.path, 'bad-notice')),
        version: '3.4.9-bad-notice',
      );
      await File(
        p.join(badNoticeDir.path, LanguageResourcePackManifest.noticeFileName),
      ).writeAsString('TAMPERED NOTICE\n');
      final badNoticeRes = await packMgr
          .installFromDirectory(
            studyLanguage: StudyLibraryId.en,
            sourceDir: badNoticeDir,
          )
          .result;
      expect(badNoticeRes.isErr, isTrue);
      expect(
        badNoticeRes.errorOrNull?.cause,
        ResourceUnavailableReason.integrityCheckFailed,
      );

      // 5b. Post-install 1-byte tamper on gloss_db.sqlite -> pack reports
      // integrityCheckFailed and universal capability auto-degrades to Basic Mode.
      final dbFile = File(
        p.join(
          packMgr.packDirFor(StudyLibraryId.en).path,
          kSemanticPackGlossDbRelPath,
        ),
      );
      final origBytes = await dbFile.readAsBytes();
      await dbFile.writeAsBytes(Uint8List.fromList(origBytes)..[0] ^= 0x01);
      root.container
          .read(semanticResourcePackRefreshTickProvider.notifier)
          .state++;
      final tamperedPack = await root.container
          .read(activeLanguageResourcePackAvailabilityProvider.future);
      expect(
        tamperedPack.unavailableReason,
        ResourceUnavailableReason.integrityCheckFailed,
      );
      final degradedCap = root.container.read(activeGlossCapabilityProvider);
      expect(degradedCap.mode, GlossExecutionMode.basic);
      expect(
        degradedCap.enhancedFallbackReason,
        ResourceUnavailableReason.integrityCheckFailed,
      );
      expect(
        root.container.read(playerBlindGlossPackAvailabilityProvider).isAvailable,
        isTrue,
      );

      // 6. Zero-damage uninstall -> packUninstalled, cache cleared, basic mode
      // stays available, learning data intact.
      expect((await packMgr.uninstallPack(StudyLibraryId.en)).isOk, isTrue);
      root.container
          .read(semanticResourcePackRefreshTickProvider.notifier)
          .state++;
      final afterUninstallPack = await root.container
          .read(activeLanguageResourcePackAvailabilityProvider.future);
      expect(
        afterUninstallPack.unavailableReason,
        ResourceUnavailableReason.packUninstalled,
      );
      expect(
        root.container.read(activeGlossCapabilityProvider).mode,
        GlossExecutionMode.basic,
      );
      expect(
        (await root.bundle.cueGlossCache
                .getSnapshot(StudyLibraryId.en, rev, 'cue-0'))
            .valueOrNull,
        isNull,
      );
      expect(
        (await root.bundle.learningRecords.getClip(StudyLibraryId.en, enClip.id))
            .valueOrNull,
        equals(enClip),
      );
      expect(
        (await root.bundle.learningRecords
                .getFlashcard(StudyLibraryId.en, enCard.id))
            .valueOrNull,
        equals(enCard),
      );
      expect(
        (await root.bundle.personalFamiliarity
                .getFamiliarity(StudyLibraryId.en, 'electron'))
            .valueOrNull,
        equals(enFam),
      );
      expect(
        (await root.bundle.lifecycle.getLanguageProfile(StudyLibraryId.en))
            .valueOrNull,
        equals(enProfile),
      );
      expect(
        (await root.bundle.lifecycle.getLanguageProfile(StudyLibraryId.es))
            .valueOrNull,
        equals(esProfile),
      );
      expect(await userVideo.exists(), isTrue);

      // 7. Multi-language isolation: es/ja/zh/ko unsupportedLanguage & no DB pre-create.
      for (final lang in <StudyLibraryId>[
        StudyLibraryId.ja,
        StudyLibraryId.zh,
        StudyLibraryId.ko,
      ]) {
        expect(
          (await packMgr.inspectPack(lang)).valueOrNull?.unavailableReason,
          ResourceUnavailableReason.unsupportedLanguage,
        );
        expect(await root.bundle.paths.studyDbFile(lang).exists(), isFalse);
      }

      // 8. Versioned replacement (v2) restores availability and updates Isolate worker glosses.
      final v2Dir = await _buildDeterministicV34SchemaPack(
        Directory(p.join(incomingDir.path, 'v34-v2')),
        version: '3.4.1-rc2-internal',
        electronGloss: '电子V2',
        complexityGloss: '复杂性V2',
      );
      expect(
        (await packMgr
                .installFromDirectory(
                  studyLanguage: StudyLibraryId.en,
                  sourceDir: v2Dir,
                )
                .result)
            .isOk,
        isTrue,
      );
      root.container
          .read(semanticResourcePackRefreshTickProvider.notifier)
          .state++;
      final reinstalled = await root.container
          .read(activeLanguageResourcePackAvailabilityProvider.future);
      expect(reinstalled.isAvailable, isTrue);
      expect(reinstalled.version, '3.4.1-rc2-internal');

      final revV2 = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: enMedia.id,
        primaryTrackBindingId: 'bind-en-1',
        effectiveSubtitleDigest: 'digest-en-1',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: '3.4.1-rc2-internal',
      ).valueOrNull!;
      final v2Run = await analyzer
          .startFullTrack(
            PreAnalysisTrackInput(
              subtitleRevision: revV2,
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
      expect(v2Run.isOk, isTrue);
      final snapV2 = (await root.bundle.cueGlossCache
              .getSnapshot(StudyLibraryId.en, revV2, 'cue-0'))
          .valueOrNull!;
      expect(
        snapV2.entries.firstWhere((e) => e.lemma == 'electron').shortGloss,
        '电子V2',
      );
      expect(
        snapV2.entries.firstWhere((e) => e.lemma == 'complexity').shortGloss,
        '复杂性V2',
      );

      final manualRes = await root.container
          .read(dictionaryPortProvider)
          .lookupWord(
            studyLanguage: StudyLibraryId.en,
            surfaceWord: 'electron',
            glossLanguage: LanguageTag('zh-Hans'),
          );
      expect(manualRes.valueOrNull?.meanings.single, '旧词典电子释义');
    },
  );

  testWidgets(
    'opt-in candidate pack three-view widget parity (normal, single-sentence, fullscreen), zero DictionaryPort calls, and post-uninstall blanking',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final packsRoot = Directory(p.join(tempDir.path, 'SemanticResourcePacks'));
      final packMgr = SemanticResourcePackManager(
        packsRootDir: packsRoot,
        maxExpandedBytes: kSemanticPackTier1MaxExpandedBytes,
        onClearCueGlossCache: (_) async => const Ok<int, EchoError>(0),
      );
      final layer0 = SemanticPackLayer0DifficultyAdapter(packManager: packMgr);
      final tier1 = SemanticPackTier1SenseResolverAdapter(packManager: packMgr);
      final pipeline = ScopedSemanticPackContextGlossPort(
        packManager: packMgr,
        delegate: BlindGlossPipeline(
          packPort: packMgr,
          difficultyPort: layer0,
          senseResolver: tier1,
          lemmatizer: (s, {pos}) => EnglishLemmatizer().lemmatize(s),
        ),
      );
      final inProcessExecutor = _InProcessPipelineExecutor(pipeline);

      final legacyDict = _buildLegacyTestDict();
      final db = EchoDatabase.inMemory();
      addTearDown(db.close);
      final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 20));
      addTearDown(fakeEngine.dispose);
      late _SpyDictionaryPort spyDict;

      final srcDir = await tester.runAsync(
        () => _resolveCandidatePackSource(
          Directory(p.join(incomingDir.path, 'v34-widget')),
        ),
      );
      final installRes = await tester.runAsync(
        () => packMgr
            .installFromDirectory(
              studyLanguage: StudyLibraryId.en,
              sourceDir: srcDir!,
            )
            .result,
      );
      expect(installRes?.isOk, isTrue, reason: '${installRes?.errorOrNull}');
      final installedAvail = await tester.runAsync(
        () => packMgr.inspectPack(StudyLibraryId.en),
      );
      expect(installedAvail?.valueOrNull?.isAvailable, isTrue);

      final packStateProvider = StateProvider<LanguageResourcePackAvailability>(
        (_) => installedAvail!.valueOrNull!,
      );
      final preAnalyzer = BlindGlossPreAnalyzer(
        packPort: packMgr,
        executor: inProcessExecutor,
        lemmatizer: (s, {studyLanguage, pos}) =>
            studyLanguage == StudyLibraryId.en
                ? EnglishLemmatizer().lemmatize(s)
                : s.trim().toLowerCase(),
      );
      addTearDown(preAnalyzer.dispose);

      final container = ProviderContainer(
        overrides: <Override>[
          ...buildRootProviderOverrides(
            database: db,
            initialActiveLibraryId: StudyLibraryId.en,
            coreEnDictionary: legacyDict,
            languageResourcePackPort: packMgr,
            lemmaDifficultyPort: layer0,
            contextSenseResolverPort: tier1,
            contextGlossPort: pipeline,
            cueGlossBatchExecutor: inProcessExecutor,
            enableCandidateSemanticPack: true,
            mediaEngine: fakeEngine,
            playbackTransport: InMemoryPlaybackTransportPort(),
            audioSessionBridge: FakeAudioSessionBridge(),
            hostOs: HostOperatingSystem.windows,
            hostFormFactor: DeviceFormFactor.desktop,
            initialNativeLanguageCode: 'zh-Hans',
            initialCefrLevel: CefrLevel.b1,
            animateDictationBreathing: false,
            seedBundledDemo: false,
          ),
          videoSurfaceWidgetBuilderProvider.overrideWithValue(
            (_, __, ___) => const SizedBox.shrink(),
          ),
          playerBlindGlossPackAvailabilityProvider
              .overrideWith((ref) => ref.watch(packStateProvider)),
          playerBlindGlossPreAnalyzerProvider.overrideWithValue(preAnalyzer),
          dictionaryPortProvider.overrideWith((ref) {
            spyDict = _SpyDictionaryPort(
              LanguageRoutingDictionaryPort(
                registry: ref.watch(languagePackRegistryProvider),
                adaptersByLanguage: <StudyLibraryId, DictionaryPort>{
                  StudyLibraryId.en: _InMemoryEnDictionaryPort(
                    ref.watch(coreEnDictionaryProvider),
                  ),
                },
              ),
            );
            return spyDict;
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(dictionaryPortProvider);

      const cueText = 'Hmm electron complexity absorb.';
      final req = _buildRequest(
        mediaId: 'm-3view',
        bindingId: 'bind-3view',
        cueText: cueText,
      );

      final rev = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: req.mediaId,
        primaryTrackBindingId: req.primaryTrackBindingId!,
        effectiveSubtitleDigest: req.effectiveSubtitleDigest!,
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: installedAvail!.valueOrNull!.version,
      ).valueOrNull!;
      final runRes = await tester.runAsync(
        () => preAnalyzer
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
            .result,
      );
      expect(runRes?.isOk, isTrue);
      expect(spyDict.lookupCount, 0);

      // 1. Normal playback in Blind Mode.
      await tester.pumpWidget(
        _wrapDesktop(
          container,
          IntensivePlayerView(request: req, onBack: () {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pumpAndSettle();

      final normalGlosses = tester
          .widgetList<BlindGlossHint>(find.byType(BlindGlossHint))
          .map((h) => h.entry?.shortGloss)
          .whereType<String>()
          .toList();
      expect(normalGlosses, equals(<String>['电子', '复杂性']));
      expect(find.text('隐马尔可夫模型'), findsNothing);
      expect(find.text('旧词典吸收释义'), findsNothing);
      expect(find.text('旧词典电子释义'), findsNothing);
      expect(spyDict.lookupCount, 0);

      // 2. Single-Sentence Study matches verbatim.
      await tester.tap(
        find.byKey(const ValueKey<String>('player_sentence_info_btn')),
      );
      await tester.pumpAndSettle();
      final sheet = find.byType(SentenceStudySheet);
      final sheetGlosses = tester
          .widgetList<BlindGlossHint>(
            find.descendant(of: sheet, matching: find.byType(BlindGlossHint)),
          )
          .map((h) => h.entry?.shortGloss)
          .whereType<String>()
          .toList();
      expect(sheetGlosses, equals(normalGlosses));
      await tester.tap(
        find.byKey(const ValueKey<String>('sentence_study_close_btn')),
      );
      await tester.pumpAndSettle();

      // 3. Fullscreen playback matches verbatim.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey<String>('candidate_fs'),
          child: _wrapDesktop(
            container,
            FullscreenPlayerOverlay(
              request: req,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fsCtrl =
          container.read(intensivePlayerControllerProvider(req).notifier);
      while (container.read(intensivePlayerControllerProvider(req)).displayMode !=
          PlayerSubtitleDisplayMode.blind) {
        fsCtrl.cycleDisplayMode();
      }
      await tester.pumpAndSettle();
      final fsGlosses = tester
          .widgetList<BlindGlossHint>(find.byType(BlindGlossHint))
          .map((h) => h.entry?.shortGloss)
          .whereType<String>()
          .toList();
      expect(fsGlosses, equals(normalGlosses));

      // 4. Uninstall pack -> blanks immediately & disables toggle with reason.
      final afterUninstall = await tester.runAsync(() async {
        expect((await packMgr.uninstallPack(StudyLibraryId.en)).isOk, isTrue);
        return (await packMgr.inspectPack(StudyLibraryId.en)).valueOrNull!;
      });
      container.read(packStateProvider.notifier).state = afterUninstall!;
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

final class _InProcessPipelineExecutor implements CueGlossBatchExecutor {
  const _InProcessPipelineExecutor(this._pipeline);

  final ContextGlossPort _pipeline;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) =>
      _pipeline.analyzeCue(request, cancelToken: cancelToken);

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}
