import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:engine_language/engine_language.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

Future<Directory> _buildMiniV34Pack(
  Directory dir, {
  String version = '3.4.0-rc1-internal',
  String glossLanguage = 'zh-Hans',
  String electronGloss = '电子',
  bool injectNonNullObjectiveLevel = false,
}) async {
  if (await dir.exists()) await dir.delete(recursive: true);
  await dir.create(recursive: true);

  final noticeBytes = utf8.encode(
    'NOTICE: PWN 3.0 / COW v1.1 / CEFR-J 1.5 / Octanove 1.0 CC BY-SA (test fixture)\n',
  );
  final filterData = LanguageFilterPackData.create(
    studyLanguage: StudyLibraryId.en,
    filterWords: const <String>['hmm', 'uh', 'the'],
    abbreviationExclusions: const <String>['mr'],
    uppercaseTechnicalAcronyms: const <String>['HMM', 'CPU'],
    functionPosTags: const <String>['det'],
  );
  final filterBytes = utf8.encode(jsonEncode(filterData.toJson()));

  const cefrjCsv = 'headword,pos,CEFR,CoreInventory 1,CoreInventory 2,Threshold\n'
      'a,determiner,A1,,,\n'
      'a.m./A.M./am/AM,adverb,A1,,,\n'
      'abandon,verb,B1,,,\n'
      'ability,noun,A2,,,\n'
      'complexity,noun,C2,,,\n';
  final cefrjBytes = utf8.encode(cefrjCsv);

  const octanoveCsv = 'headword,pos,CEFR,notes\n'
      'electron,noun,C1,\n'
      'complexity,noun,C1,\n'
      'exterior,noun,C1,\n'
      'calibrate,vern,C2,\n';
  final octanoveBytes = utf8.encode(octanoveCsv);

  final dbFile = File(p.join(dir.path, kSemanticPackGlossDbRelPath));
  final db = sqlite3.open(dbFile.path);
  try {
    db.execute('''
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
    db.execute(
      '''
      INSERT INTO coarse_senses VALUES (
        'cs-v1:electron:n:1', 1, 'electron', 'n', 'standard_keep', 1, 0, '',
        ?, '["电子"]', '["09271000-n"]', ?, 'pwn', 'test', 1,
        'eligible_strict_complete_monosemy', 'candidate', 0, 0
      );
      ''',
      <Object?>[electronGloss, injectNonNullObjectiveLevel ? 'B2' : null],
    );
    db.execute(
      '''
      INSERT INTO coarse_senses VALUES (
        'cs-v1:complexity:n:1', 2, 'complexity', 'n', 'standard_keep', 1, 0, '',
        '复杂性', '["复杂性"]', '["04766275-n"]', NULL, 'pwn', 'test', 1,
        'eligible_strict_complete_monosemy', 'candidate', 0, 0
      );
      ''',
    );
    // Multi-sense / ineligible lemma must remain strictly Tier-3 blank.
    db.execute(
      '''
      INSERT INTO coarse_senses VALUES (
        'cs-v1:abandoned:a:1', 3, 'abandoned', 'a', 'context_required_only', 1, 1, '',
        '被遗弃的', '["被遗弃的"]', '["00001-a"]', NULL, 'pwn', 'test', 0,
        'multiple_pack_rows_for_lemma', 'candidate', 0, 0
      );
      ''',
    );
    db.execute(
      '''
      INSERT INTO coarse_senses VALUES (
        'cs-v1:hiddenword:n:1', 4, 'hiddenword', 'n', 'WITHHOLD', 0, 0, '',
        '不应展示', '["不应展示"]', '["00002-n"]', NULL, 'pwn', 'test', 1,
        'row_hidden', 'candidate', 0, 0
      );
      ''',
    );
  } finally {
    db.close();
  }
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
    glossLanguage: LanguageTag(glossLanguage),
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

ContextSenseQuery _query({
  required String lemma,
  String? pos,
  String version = '3.4.0-rc1-internal',
  String glossLanguage = 'zh-Hans',
  StudyLibraryId studyLanguage = StudyLibraryId.en,
}) {
  final rev = SubtitleRevision.create(
    studyLanguage: studyLanguage,
    mediaId: 'm-1',
    primaryTrackBindingId: 'b-1',
    effectiveSubtitleDigest: 'd-1',
    glossLanguage: LanguageTag(glossLanguage),
    activeResourcePackVersion: version,
  ).valueOrNull!;
  return ContextSenseQuery(
    subtitleRevision: rev,
    cueId: 'cue-0',
    cueText: lemma,
    token: CueTokenInput.create(
      tokenIndex: 0,
      occurrenceIndex: 0,
      surface: lemma,
      utf16Span: Utf16Span.create(start: 0, end: lemma.length).valueOrNull!,
      lemma: lemma,
      pos: pos,
    ).valueOrNull!,
    lemma: lemma,
    pos: pos,
  );
}

void main() {
  late Directory tempDir;
  late Directory incomingDir;
  late Directory packsRoot;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_f2_05_adapters_');
    incomingDir = await Directory.systemTemp.createTemp('echo_f2_05_src_');
    packsRoot = Directory(p.join(tempDir.path, 'SemanticResourcePacks'));
  });

  tearDown(() async {
    for (final d in <Directory>[tempDir, incomingDir]) {
      if (await d.exists()) await d.delete(recursive: true);
    }
  });

  test(
    'Layer 0 and Tier-1 adapters enforce verification, fail-closed blanking, versioned upgrade, tamper rejection, and Windows-safe uninstall',
    () async {
      final manager = SemanticResourcePackManager(
        packsRootDir: packsRoot,
        maxExpandedBytes: kSemanticPackTier1MaxExpandedBytes,
        onClearCueGlossCache: (_) async => const Ok<int, EchoError>(0),
      );
      final layer0 = SemanticPackLayer0DifficultyAdapter(packManager: manager);
      final tier1 = SemanticPackTier1SenseResolverAdapter(packManager: manager);

      // 1. Clean install -> packMissing for en, unsupportedLanguage for es/ja/zh/ko.
      final missingL0 = await layer0.lookupDifficulty(
        studyLanguage: StudyLibraryId.en,
        lemma: 'abandon',
        pos: 'v',
      );
      expect(missingL0.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
      expect(missingL0.errorOrNull?.cause, ResourceUnavailableReason.packMissing);

      for (final lang in <StudyLibraryId>[
        StudyLibraryId.es,
        StudyLibraryId.ja,
        StudyLibraryId.zh,
        StudyLibraryId.ko,
      ]) {
        final unsupported = await layer0.lookupDifficulty(
          studyLanguage: lang,
          lemma: 'abandon',
          pos: 'v',
        );
        expect(
          unsupported.errorOrNull?.cause,
          ResourceUnavailableReason.unsupportedLanguage,
        );
      }

      // 2. Install v1 pack -> Layer 0 reads CEFR-J + isolated Octanove separately.
      final v1Dir = await _buildMiniV34Pack(
        Directory(p.join(incomingDir.path, 'v1')),
      );
      expect(
        (await manager
                .installFromDirectory(
                  studyLanguage: StudyLibraryId.en,
                  sourceDir: v1Dir,
                )
                .result)
            .isOk,
        isTrue,
      );

      final abandonRes = await layer0.lookupDifficulty(
        studyLanguage: StudyLibraryId.en,
        lemma: 'abandon',
        pos: 'v',
      );
      expect(abandonRes.valueOrNull?.level, ObjectiveCefrLevel.b1);
      expect(abandonRes.valueOrNull?.sourceId, 'cefrj-1.5');

      // Slash headword from CEFR-J.
      final amRes = await layer0.lookupDifficulty(
        studyLanguage: StudyLibraryId.en,
        lemma: 'am',
        pos: 'r',
      );
      expect(amRes.valueOrNull?.level, ObjectiveCefrLevel.a1);

      // Lowest CEFR rank wins across CEFR-J (C2) and isolated Octanove (C1).
      final complexityL0 = await layer0.lookupDifficulty(
        studyLanguage: StudyLibraryId.en,
        lemma: 'complexity',
        pos: 'n',
      );
      expect(complexityL0.valueOrNull?.level, ObjectiveCefrLevel.c1);
      expect(complexityL0.valueOrNull?.sourceId, 'octanove-1.0-cc-by-sa');

      // Octanove typo 'vern' normalized to 'v'.
      final calibrateL0 = await layer0.lookupDifficulty(
        studyLanguage: StudyLibraryId.en,
        lemma: 'calibrate',
        pos: 'v',
      );
      expect(calibrateL0.valueOrNull?.level, ObjectiveCefrLevel.c2);

      // 3. Tier-1 resolves strictly eligible monosemous words with objectiveLevel == null.
      final electron = await tier1.resolveSense(_query(lemma: 'electron'));
      expect(electron.isOk, isTrue);
      expect(electron.valueOrNull?.shortGloss, '电子');
      expect(electron.valueOrNull?.objectiveLevel, isNull);
      expect(electron.valueOrNull?.sourceSynsetIds, equals(<String>['09271000-n']));

      // Multi-sense, hidden, POS-mismatched, and absent lemmas fail closed to Ok(null).
      expect(
        (await tier1.resolveSense(_query(lemma: 'electron', pos: 'v'))).valueOrNull,
        isNull,
      );
      expect(
        (await tier1.resolveSense(_query(lemma: 'abandoned'))).valueOrNull,
        isNull,
      );
      expect(
        (await tier1.resolveSense(_query(lemma: 'hiddenword'))).valueOrNull,
        isNull,
      );
      expect(
        (await tier1.resolveSense(_query(lemma: 'unknownword'))).valueOrNull,
        isNull,
      );

      // Version mismatch returns staleTarget.
      final staleVer = await tier1.resolveSense(
        _query(lemma: 'electron', version: '9.9.9'),
      );
      expect(staleVer.errorOrNull?.code, EchoErrorCode.staleTarget);

      // 4. Versioned upgrade v1 -> v2 succeeds with zero Windows SQLite lock!
      final v2Dir = await _buildMiniV34Pack(
        Directory(p.join(incomingDir.path, 'v2')),
        version: '3.4.1-rc2-internal',
        electronGloss: '电子V2',
      );
      expect(
        (await manager
                .installFromDirectory(
                  studyLanguage: StudyLibraryId.en,
                  sourceDir: v2Dir,
                )
                .result)
            .isOk,
        isTrue,
      );
      final electronV2 = await tier1.resolveSense(
        _query(lemma: 'electron', version: '3.4.1-rc2-internal'),
      );
      expect(electronV2.valueOrNull?.shortGloss, '电子V2');

      // 5. Post-install 1-byte tamper on gloss_db.sqlite fails closed.
      final dbFile = File(
        p.join(
          manager.packDirFor(StudyLibraryId.en).path,
          kSemanticPackGlossDbRelPath,
        ),
      );
      final orig = await dbFile.readAsBytes();
      await dbFile.writeAsBytes(Uint8List.fromList(orig)..[0] ^= 0xFF);
      final tampered = await tier1.resolveSense(
        _query(lemma: 'electron', version: '3.4.1-rc2-internal'),
      );
      expect(tampered.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
      expect(
        tampered.errorOrNull?.cause,
        ResourceUnavailableReason.integrityCheckFailed,
      );

      // 6. Uninstall succeeds with zero file lock and surfaces packUninstalled.
      expect((await manager.uninstallPack(StudyLibraryId.en)).isOk, isTrue);
      final afterUninstall = await tier1.resolveSense(
        _query(lemma: 'electron', version: '3.4.1-rc2-internal'),
      );
      expect(
        afterUninstall.errorOrNull?.cause,
        ResourceUnavailableReason.packUninstalled,
      );
    },
  );

  test(
    'rejects gloss_db.sqlite that violates objective_level IS NULL invariant',
    () async {
      final manager = SemanticResourcePackManager(
        packsRootDir: packsRoot,
        maxExpandedBytes: kSemanticPackTier1MaxExpandedBytes,
        onClearCueGlossCache: (_) async => const Ok<int, EchoError>(0),
      );
      final badDir = await _buildMiniV34Pack(
        Directory(p.join(incomingDir.path, 'bad-obj')),
        injectNonNullObjectiveLevel: true,
      );
      expect(
        (await manager
                .installFromDirectory(
                  studyLanguage: StudyLibraryId.en,
                  sourceDir: badDir,
                )
                .result)
            .isOk,
        isTrue,
      );
      final tier1 = SemanticPackTier1SenseResolverAdapter(packManager: manager);
      final res = await tier1.resolveSense(_query(lemma: 'electron'));
      expect(res.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
      expect(
        res.errorOrNull?.cause,
        ResourceUnavailableReason.integrityCheckFailed,
      );
    },
  );

  test(
    'ScopedSemanticPackContextGlossPort and runWithVerifiedPackScope reuse one full verification per job while invalidating on replace, uninstall, and tamper',
    () async {
      final manager = SemanticResourcePackManager(
        packsRootDir: packsRoot,
        maxExpandedBytes: kSemanticPackTier1MaxExpandedBytes,
        onClearCueGlossCache: (_) async => const Ok<int, EchoError>(0),
      );
      final layer0 = SemanticPackLayer0DifficultyAdapter(packManager: manager);
      final tier1 = SemanticPackTier1SenseResolverAdapter(packManager: manager);
      final scopedGlossPort = ScopedSemanticPackContextGlossPort(
        packManager: manager,
        delegate: BlindGlossPipeline(
          packPort: manager,
          difficultyPort: layer0,
          senseResolver: tier1,
          lemmatizer: (surface, {pos}) => surface.toLowerCase(),
        ),
      );

      final v1Dir = await _buildMiniV34Pack(
        Directory(p.join(incomingDir.path, 'scope-v1')),
      );
      final installV1 = await manager
          .installFromDirectory(
            studyLanguage: StudyLibraryId.en,
            sourceDir: v1Dir,
          )
          .result;
      expect(installV1.isOk, isTrue);

      final revV1 = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-scope',
        primaryTrackBindingId: 'b-scope',
        effectiveSubtitleDigest: 'd-scope',
        glossLanguage: LanguageTag('zh-Hans'),
        activeResourcePackVersion: '3.4.0-rc1-internal',
      ).valueOrNull!;

      final tokens = <CueTokenInput>[
        CueTokenInput.create(
          tokenIndex: 0,
          occurrenceIndex: 0,
          surface: 'electron',
          utf16Span: Utf16Span.create(start: 0, end: 8).valueOrNull!,
          lemma: 'electron',
          pos: 'n',
        ).valueOrNull!,
        CueTokenInput.create(
          tokenIndex: 1,
          occurrenceIndex: 0,
          surface: 'complexity',
          utf16Span: Utf16Span.create(start: 9, end: 19).valueOrNull!,
          lemma: 'complexity',
          pos: 'n',
        ).valueOrNull!,
        CueTokenInput.create(
          tokenIndex: 2,
          occurrenceIndex: 0,
          surface: 'exterior',
          utf16Span: Utf16Span.create(start: 20, end: 28).valueOrNull!,
          lemma: 'exterior',
          pos: 'n',
        ).valueOrNull!,
        CueTokenInput.create(
          tokenIndex: 3,
          occurrenceIndex: 0,
          surface: 'calibrate',
          utf16Span: Utf16Span.create(start: 29, end: 38).valueOrNull!,
          lemma: 'calibrate',
          pos: 'v',
        ).valueOrNull!,
        CueTokenInput.create(
          tokenIndex: 4,
          occurrenceIndex: 0,
          surface: 'abandoned',
          utf16Span: Utf16Span.create(start: 39, end: 48).valueOrNull!,
          lemma: 'abandoned',
          pos: 'a',
        ).valueOrNull!,
      ];

      // 1. Multi-token analyzeCue performs exactly 1 full pack verification
      //    instead of re-hashing the whole pack on loadFilterData + every token.
      final verificationsBeforeCue = manager.fullVerificationCount;
      final cueRes = await scopedGlossPort.analyzeCue(
        CueGlossRequest.create(
          subtitleRevision: revV1,
          cueId: 'cue-0',
          cueText: 'electron complexity exterior calibrate abandoned',
          tokens: tokens,
          userLevel: ObjectiveCefrLevel.b1,
          familiarityByLemma: const <String, PersonalFamiliarityState>{},
        ).valueOrNull!,
      );
      expect(cueRes.isOk, isTrue, reason: '${cueRes.errorOrNull}');
      expect(manager.fullVerificationCount - verificationsBeforeCue, 1);
      final snap = cueRes.valueOrNull!;
      expect(
        snap.entries.firstWhere((e) => e.lemma == 'electron').shortGloss,
        '电子',
      );
      expect(
        snap.entries.firstWhere((e) => e.lemma == 'complexity').shortGloss,
        '复杂性',
      );
      expect(
        snap.entries.firstWhere((e) => e.lemma == 'abandoned').shortGloss,
        isNull,
      );

      // 2. Inside a single runWithVerifiedPackScope, repeated Layer 0 + Tier-1
      //    lookups reuse 1 verification, while replacement & uninstall
      //    immediately invalidate the cached snapshot.
      await manager.runWithVerifiedPackScope(() async {
        final beforeScope = manager.fullVerificationCount;
        expect(
          (await layer0.lookupDifficulty(
            studyLanguage: StudyLibraryId.en,
            lemma: 'abandon',
            pos: 'v',
          ))
              .valueOrNull
              ?.level,
          ObjectiveCefrLevel.b1,
        );
        expect(
          (await layer0.lookupDifficulty(
            studyLanguage: StudyLibraryId.en,
            lemma: 'calibrate',
            pos: 'v',
          ))
              .valueOrNull
              ?.level,
          ObjectiveCefrLevel.c2,
        );
        expect(
          (await tier1.resolveSense(_query(lemma: 'electron')))
              .valueOrNull
              ?.shortGloss,
          '电子',
        );
        expect(
          (await tier1.resolveSense(_query(lemma: 'complexity')))
              .valueOrNull
              ?.shortGloss,
          '复杂性',
        );
        expect(manager.fullVerificationCount - beforeScope, 1);

        // Replace with v2 inside the same scope -> cache invalidated immediately.
        final v2Dir = await _buildMiniV34Pack(
          Directory(p.join(incomingDir.path, 'scope-v2')),
          version: '3.4.2-rc3-internal',
          electronGloss: '电子V2',
        );
        expect(
          (await manager
                  .installFromDirectory(
                    studyLanguage: StudyLibraryId.en,
                    sourceDir: v2Dir,
                  )
                  .result)
              .isOk,
          isTrue,
        );
        final beforeV2Lookup = manager.fullVerificationCount;
        final electronV2 = await tier1.resolveSense(
          _query(lemma: 'electron', version: '3.4.2-rc3-internal'),
        );
        expect(electronV2.valueOrNull?.shortGloss, '电子V2');
        expect(manager.fullVerificationCount - beforeV2Lookup, 1);

        // Explicit invalidation catches 1-byte tamper even within the same scope.
        final dbFile = File(
          p.join(
            manager.packDirFor(StudyLibraryId.en).path,
            kSemanticPackGlossDbRelPath,
          ),
        );
        final origBytes = await dbFile.readAsBytes();
        await dbFile.writeAsBytes(Uint8List.fromList(origBytes)..[0] ^= 0xFF);
        manager.invalidateVerificationCache(StudyLibraryId.en);
        final tamperedInScope = await tier1.resolveSense(
          _query(lemma: 'electron', version: '3.4.2-rc3-internal'),
        );
        expect(
          tamperedInScope.errorOrNull?.cause,
          ResourceUnavailableReason.integrityCheckFailed,
        );

        // Restore bytes, re-verify, then uninstall inside the same scope.
        await dbFile.writeAsBytes(origBytes);
        expect(
          (await tier1.resolveSense(
            _query(lemma: 'electron', version: '3.4.2-rc3-internal'),
          ))
              .valueOrNull
              ?.shortGloss,
          '电子V2',
        );
        expect((await manager.uninstallPack(StudyLibraryId.en)).isOk, isTrue);
        final uninstalledInScope = await tier1.resolveSense(
          _query(lemma: 'electron', version: '3.4.2-rc3-internal'),
        );
        expect(
          uninstalledInScope.errorOrNull?.cause,
          ResourceUnavailableReason.packUninstalled,
        );
      });

      // 3. Reinstall and verify post-install 1-byte tamper is caught on the
      //    next ScopedSemanticPackContextGlossPort.analyzeCue job boundary.
      final reinstall = await manager
          .installFromDirectory(
            studyLanguage: StudyLibraryId.en,
            sourceDir: v1Dir,
          )
          .result;
      expect(reinstall.isOk, isTrue);
      final dbFile = File(
        p.join(
          manager.packDirFor(StudyLibraryId.en).path,
          kSemanticPackGlossDbRelPath,
        ),
      );
      final orig = await dbFile.readAsBytes();
      await dbFile.writeAsBytes(Uint8List.fromList(orig)..[0] ^= 0x01);
      final tamperedCue = await scopedGlossPort.analyzeCue(
        CueGlossRequest.create(
          subtitleRevision: revV1,
          cueId: 'cue-1',
          cueText: 'electron',
          tokens: <CueTokenInput>[tokens.first],
          userLevel: ObjectiveCefrLevel.b1,
          familiarityByLemma: const <String, PersonalFamiliarityState>{},
        ).valueOrNull!,
      );
      expect(tamperedCue.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
      expect(
        tamperedCue.errorOrNull?.cause,
        ResourceUnavailableReason.integrityCheckFailed,
      );
    },
  );

  final realPackPath = Platform.environment['FRESA_V34_PACK_DIR'];
  final hasRealPack = realPackPath != null &&
      realPackPath.trim().isNotEmpty &&
      Directory(realPackPath).existsSync();

  test(
    'loads real built v3.4 internal candidate pack through Layer 0 and Tier-1 adapters',
    () async {
      final manager = SemanticResourcePackManager(
        packsRootDir: packsRoot,
        maxExpandedBytes: kSemanticPackTier1MaxExpandedBytes,
        onClearCueGlossCache: (_) async => const Ok<int, EchoError>(0),
      );
      final installRes = await manager
          .installFromDirectory(
            studyLanguage: StudyLibraryId.en,
            sourceDir: Directory(realPackPath!),
          )
          .result;
      expect(installRes.isOk, isTrue, reason: '${installRes.errorOrNull}');
      final manifest = installRes.valueOrNull!;

      final layer0 = SemanticPackLayer0DifficultyAdapter(packManager: manager);
      final tier1 = SemanticPackTier1SenseResolverAdapter(packManager: manager);

      // complexity appears in CEFR-J (B2) and Octanove (C1) -> lowest rank B2 wins.
      final complexityL0 = await layer0.lookupDifficulty(
        studyLanguage: StudyLibraryId.en,
        lemma: 'complexity',
        pos: 'n',
      );
      expect(complexityL0.valueOrNull?.level, ObjectiveCefrLevel.b2);
      expect(complexityL0.valueOrNull?.sourceId, 'cefrj-1.5');

      // exterior comes strictly from isolated Octanove C1-C2 CSV.
      final exteriorL0 = await layer0.lookupDifficulty(
        studyLanguage: StudyLibraryId.en,
        lemma: 'exterior',
        pos: 'n',
      );
      expect(exteriorL0.valueOrNull?.level, ObjectiveCefrLevel.c1);
      expect(exteriorL0.valueOrNull?.sourceId, 'octanove-1.0-cc-by-sa');

      final electron = await tier1.resolveSense(
        _query(lemma: 'electron', version: manifest.version),
      );
      expect(electron.isOk, isTrue);
      expect(electron.valueOrNull?.shortGloss, '电子');
      expect(electron.valueOrNull?.objectiveLevel, isNull);

      // Multi-sense word must stay strictly blank (Tier-3).
      final abandoned = await tier1.resolveSense(
        _query(lemma: 'abandoned', version: manifest.version),
      );
      expect(abandoned.isOk, isTrue);
      expect(abandoned.valueOrNull, isNull);

      expect((await manager.uninstallPack(StudyLibraryId.en)).isOk, isTrue);
    },
    skip: hasRealPack
        ? false
        : 'Set FRESA_V34_PACK_DIR to run against the local built v3.4 pack.',
  );
}
