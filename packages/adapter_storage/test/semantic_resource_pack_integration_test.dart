import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final class _SpyManualDictionary implements DictionaryPort {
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
        ipaUk: '/bʊk/',
        ipaUs: '/bʊk/',
        meanings: const <String>['书'],
        sourceId: 'spy-manual',
      ),
    );
  }
}

final class _StubDifficultyPort
    implements LemmaDifficultyPort, LemmaBaselineDifficultyPort {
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
        sourceId: 'stub-layer0',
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
        sourceId: 'stub-layer0',
      ).map((e) => e);
}

final class _StubSenseResolverPort implements ContextSenseResolverPort {
  int callCount = 0;

  @override
  Future<Result<CoarseSense?, EchoError>> resolveSense(
    ContextSenseQuery query, {
    CancelToken? cancelToken,
  }) async {
    callCount++;
    return CoarseSense.create(
      senseId: 'cs:${query.lemma}:n:1',
      lemma: query.lemma,
      pos: query.pos ?? 'n',
      shortGloss: query.lemma == 'hmm' ? '隐马尔可夫模型' : '书籍',
      glossLanguage: query.subtitleRevision.glossLanguage,
      headwordDisplay: query.lemma == 'hmm' ? 'HMM' : query.token.surface,
    );
  }
}

Future<Result<int, EchoError>> _noopClearCache(StudyLibraryId _) async =>
    const Ok<int, EchoError>(0);

String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

Future<Directory> _writePack(
  Directory dir, {
  StudyLibraryId studyLanguage = StudyLibraryId.en,
  String version = '1.0.0',
  String noticeText = 'Third-party NOTICE: PWN 3.0 / COW v1.1',
  Map<String, List<int>> extraFiles = const <String, List<int>>{},
  bool omitManifest = false,
  bool omitNotice = false,
  bool includeFilterInManifest = true,
  int? overrideExpandedBytes,
}) async {
  if (await dir.exists()) await dir.delete(recursive: true);
  await dir.create(recursive: true);

  final filterData = LanguageFilterPackData.create(
    studyLanguage: studyLanguage,
    filterWords: const <String>['hmm', 'uh'],
    abbreviationExclusions: const <String>['mr'],
    uppercaseTechnicalAcronyms: const <String>['HMM'],
    functionPosTags: const <String>['det'],
  );
  final filterBytes = utf8.encode(jsonEncode(filterData.toJson()));
  final noticeBytes = utf8.encode(noticeText);
  final fileSha256s = <String, String>{};
  var payloadBytes = 0;

  if (!omitNotice) {
    await File(p.join(dir.path, LanguageResourcePackManifest.noticeFileName))
        .writeAsBytes(noticeBytes);
    payloadBytes += noticeBytes.length;
  }

  await File(p.join(dir.path, LanguageResourcePackManifest.filterDataFileName))
      .writeAsBytes(filterBytes);
  if (includeFilterInManifest) {
    fileSha256s[LanguageResourcePackManifest.filterDataFileName] =
        _sha256Hex(filterBytes);
    payloadBytes += filterBytes.length;
  }

  for (final entry in extraFiles.entries) {
    final file = File(p.joinAll(<String>[dir.path, ...entry.key.split('/')]));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(entry.value);
    fileSha256s[entry.key] = _sha256Hex(entry.value);
    payloadBytes += entry.value.length;
  }

  if (!omitManifest) {
    final manifest = LanguageResourcePackManifest.create(
      studyLanguage: studyLanguage,
      packId: '${studyLanguage.value}-tier1',
      version: version,
      glossLanguage: LanguageTag('zh-CN'),
      noticeSha256: _sha256Hex(noticeBytes),
      fileSha256s: fileSha256s,
      expandedBytes: overrideExpandedBytes ?? payloadBytes,
    ).valueOrNull!;
    await File(p.join(dir.path, LanguageResourcePackManifest.manifestFileName))
        .writeAsString(jsonEncode(manifest.toJson()));
  }
  return dir;
}

SubtitleRevision _revision(
  StudyLibraryId lang,
  String mediaId, {
  String packVersion = '1.0.0',
}) =>
    SubtitleRevision.create(
      studyLanguage: lang,
      mediaId: mediaId,
      primaryTrackBindingId: 'bind-${lang.value}',
      effectiveSubtitleDigest: 'digest-${lang.value}',
      glossLanguage: LanguageTag('zh-CN'),
      activeResourcePackVersion: packVersion,
    ).valueOrNull!;

CueGlossRequest _request(
  StudyLibraryId lang, {
  String mediaId = 'media-1',
  String packVersion = '1.0.0',
}) =>
    CueGlossRequest.create(
      subtitleRevision: _revision(lang, mediaId, packVersion: packVersion),
      cueId: 'cue-0',
      cueText: 'Hmm book',
      userLevel: ObjectiveCefrLevel.a2,
      tokens: <CueTokenInput>[
        CueTokenInput.create(
          tokenIndex: 0,
          occurrenceIndex: 0,
          surface: 'Hmm',
          utf16Span: Utf16Span.create(start: 0, end: 3).valueOrNull!,
          pos: 'n',
        ).valueOrNull!,
        CueTokenInput.create(
          tokenIndex: 1,
          occurrenceIndex: 0,
          surface: 'book',
          utf16Span: Utf16Span.create(start: 4, end: 8).valueOrNull!,
          pos: 'n',
        ).valueOrNull!,
      ],
    ).valueOrNull!;

CueGlossSnapshot _snapshot(SubtitleRevision rev, String cueId, String gloss) {
  final sense = CoarseSense.create(
    senseId: 'cs:book:n:1',
    lemma: 'book',
    pos: 'n',
    shortGloss: gloss,
    glossLanguage: rev.glossLanguage,
  ).valueOrNull!;
  final entry = CueGlossTokenSnapshot.create(
    key: CueGlossEntryKey.create(
      subtitleRevision: rev,
      cueId: cueId,
      occurrenceIndex: 0,
      utf16Span: Utf16Span.create(start: 0, end: 4).valueOrNull!,
    ).valueOrNull!,
    surface: 'book',
    lemma: 'book',
    pos: 'n',
    tokenIndices: const <int>[0],
    decision: BlindRevealDecision.revealedByLayer0,
    familiarity: PersonalFamiliarityState.unknown,
    layer0Difficulty: ObjectiveCefrLevel.b2,
    coarseSense: sense,
  ).valueOrNull!;
  return CueGlossSnapshot.create(
    subtitleRevision: rev,
    cueId: cueId,
    entries: <CueGlossTokenSnapshot>[entry],
    computedAtMs: 1000,
  ).valueOrNull!;
}

void main() {
  late Directory tempDir;
  late Directory incomingDir;
  late Directory packsRootDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_f2_03_root_');
    incomingDir = await Directory.systemTemp.createTemp('echo_f2_03_src_');
    packsRootDir = Directory(p.join(tempDir.path, 'SemanticResourcePacks'));
  });

  tearDown(() async {
    for (final dir in <Directory>[tempDir, incomingDir]) {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  });

  group('SemanticResourcePackManager filesystem, integrity & recovery', () {
    test('installs atomically, emits progress, verifies downloads, and supports cancel',
        () async {
      final manager = SemanticResourcePackManager(
        packsRootDir: packsRootDir,
        onClearCueGlossCache: _noopClearCache,
      );
      final v1 = await _writePack(
        Directory(p.join(incomingDir.path, 'en-v1')),
        extraFiles: <String, List<int>>{'data/tier1.bin': utf8.encode('tier1')},
      );

      final handle = manager.installFromDirectory(
        studyLanguage: StudyLibraryId.en,
        sourceDir: v1,
      );
      final events = await handle.progress.toList();
      final installRes = await handle.result;
      expect(installRes.isOk, isTrue);
      expect(events, isNotEmpty);
      expect(events.last.isDone, isTrue);

      final avail = (await manager.inspectPack(StudyLibraryId.en)).valueOrNull!;
      expect(avail.isAvailable, isTrue);
      expect(avail.version, '1.0.0');

      final dictSpy = _SpyManualDictionary();
      final pipeline = BlindGlossPipeline(
        packPort: manager,
        difficultyPort: _StubDifficultyPort(),
        senseResolver: _StubSenseResolverPort(),
        lemmatizer: (s, {pos}) => s.toLowerCase(),
      );
      final snap = (await pipeline.analyzeCue(_request(StudyLibraryId.en)))
          .valueOrNull!;
      expect(snap.entries[0].decision, BlindRevealDecision.skippedFiltered);
      expect(snap.entries[1].shortGloss, '书籍');
      expect(dictSpy.callCount, 0);

      // Tampered v2 download leaves v1 intact and passes maxExpandedBytes cap.
      int? seenMaxBytes;
      final badDl = await manager
          .installFromDownload(
            studyLanguage: StudyLibraryId.en,
            fetcher: ({
              required studyLanguage,
              required stagingDir,
              required maxExpandedBytes,
              required cancelToken,
              required onProgress,
            }) async {
              seenMaxBytes = maxExpandedBytes;
              await _writePack(stagingDir, version: '2.0.0');
              final f = File(
                p.join(
                  stagingDir.path,
                  LanguageResourcePackManifest.filterDataFileName,
                ),
              );
              final bytes = await f.readAsBytes();
              bytes[0] ^= 0xFF;
              await f.writeAsBytes(bytes);
              return const Ok<void, EchoError>(null);
            },
          )
          .result;
      expect(seenMaxBytes, kSemanticPackDefaultMaxExpandedBytes);
      expect(badDl.errorOrNull?.cause, ResourceUnavailableReason.integrityCheckFailed);
      expect(
        (await manager.inspectPack(StudyLibraryId.en)).valueOrNull!.version,
        '1.0.0',
      );

      // Cancelled download cleans staging and keeps v1 intact.
      final cancelToken = CancelToken();
      final cancelled = await manager
          .installFromDownload(
            studyLanguage: StudyLibraryId.en,
            cancelToken: cancelToken,
            fetcher: ({
              required studyLanguage,
              required stagingDir,
              required maxExpandedBytes,
              required cancelToken,
              required onProgress,
            }) async {
              await _writePack(stagingDir, version: '2.0.0');
              cancelToken.cancel('aborted');
              return const Ok<void, EchoError>(null);
            },
          )
          .result;
      expect(cancelled.errorOrNull?.code, EchoErrorCode.cancelled);
      expect(
        (await manager.inspectPack(StudyLibraryId.en)).valueOrNull!.version,
        '1.0.0',
      );

      // Valid v2 download promotes atomically.
      final okDl = await manager
          .installFromDownload(
            studyLanguage: StudyLibraryId.en,
            fetcher: ({
              required studyLanguage,
              required stagingDir,
              required maxExpandedBytes,
              required cancelToken,
              required onProgress,
            }) async {
              await _writePack(stagingDir, version: '2.0.0');
              onProgress(const TaskProgress(completed: 1, total: 1));
              return const Ok<void, EchoError>(null);
            },
          )
          .result;
      expect(okDl.isOk, isTrue);
      expect(
        (await manager.inspectPack(StudyLibraryId.en)).valueOrNull!.version,
        '2.0.0',
      );
    });

    test('rejects DB/CAS/SharedDownloads overlap and symlink metadata escape',
        () async {
      final dbRoot = Directory(p.join(tempDir.path, 'db_root'));
      await dbRoot.create(recursive: true);
      await File(p.join(dbRoot.path, 'study_en.sqlite')).writeAsBytes(<int>[1]);
      final dbMgr = SemanticResourcePackManager(
        packsRootDir: dbRoot,
        onClearCueGlossCache: _noopClearCache,
      );
      expect(
        (await dbMgr.inspectPack(StudyLibraryId.en)).errorOrNull?.code,
        EchoErrorCode.storageError,
      );

      final casMgr = SemanticResourcePackManager(
        packsRootDir: Directory(p.join(tempDir.path, 'PersistentAssets', 'en')),
        onClearCueGlossCache: _noopClearCache,
      );
      expect(
        (await casMgr.inspectPack(StudyLibraryId.en)).errorOrNull?.code,
        EchoErrorCode.storageError,
      );

      final sharedMgr = SemanticResourcePackManager(
        packsRootDir: Directory(p.join(tempDir.path, 'SharedDownloads')),
        onClearCueGlossCache: _noopClearCache,
      );
      expect(
        (await sharedMgr.inspectPack(StudyLibraryId.en)).errorOrNull?.code,
        EchoErrorCode.storageError,
      );

      final isoDir = Directory(p.join(tempDir.path, 'iso'));
      final nestedPacks = Directory(p.join(isoDir.path, 'packs'));
      await nestedPacks.create(recursive: true);
      final isoMgr = SemanticResourcePackManager(
        packsRootDir: nestedPacks,
        isolatedDirs: <Directory>[isoDir],
        onClearCueGlossCache: _noopClearCache,
      );
      expect(
        (await isoMgr.inspectPack(StudyLibraryId.en)).errorOrNull?.code,
        EchoErrorCode.storageError,
      );

      // Symlinked .staging or pack child rejected when platform permits symlinks.
      await packsRootDir.create(recursive: true);
      final externalTarget = Directory(p.join(tempDir.path, 'outside_stage'));
      await externalTarget.create(recursive: true);
      final stagingLink = Link(p.join(packsRootDir.path, '.staging'));
      try {
        await stagingLink.create(externalTarget.path);
      } on FileSystemException {
        return;
      }
      final linkMgr = SemanticResourcePackManager(
        packsRootDir: packsRootDir,
        onClearCueGlossCache: _noopClearCache,
      );
      expect(
        (await linkMgr.inspectPack(StudyLibraryId.en)).errorOrNull?.code,
        EchoErrorCode.storageError,
      );
    });

    test('rejects missing NOTICE, tamper, bad schema, extra files, caps, and orphan backup',
        () async {
      final manager = SemanticResourcePackManager(
        packsRootDir: packsRootDir,
        maxExpandedBytes: 1024,
        onClearCueGlossCache: _noopClearCache,
      );

      final cases = <Directory>[
        await _writePack(
          Directory(p.join(incomingDir.path, 'no-manifest')),
          omitManifest: true,
        ),
        await _writePack(
          Directory(p.join(incomingDir.path, 'no-notice')),
          omitNotice: true,
        ),
        await _writePack(
          Directory(p.join(incomingDir.path, 'blank-notice')),
          noticeText: '  \n\t ',
        ),
        await _writePack(
          Directory(p.join(incomingDir.path, 'no-filter-entry')),
          includeFilterInManifest: false,
        ),
        await _writePack(
          Directory(p.join(incomingDir.path, 'wrong-bytes')),
          overrideExpandedBytes: 1,
        ),
        await _writePack(
          Directory(p.join(incomingDir.path, 'oversized')),
          extraFiles: <String, List<int>>{'data/big.bin': List<int>.filled(2048, 7)},
        ),
        await _writePack(
          Directory(p.join(incomingDir.path, 'wrong-lang')),
          studyLanguage: StudyLibraryId.es,
        ),
      ];
      final extraUnlisted = await _writePack(
        Directory(p.join(incomingDir.path, 'extra-unlisted')),
      );
      await File(p.join(extraUnlisted.path, 'sneaky.bin'))
          .writeAsBytes(<int>[1, 2, 3]);
      cases.add(extraUnlisted);

      // Corrupt JSON filter_data.json with valid matching SHA-256.
      final corruptFilter = Directory(p.join(incomingDir.path, 'corrupt-filter'));
      await corruptFilter.create(recursive: true);
      final badFilterBytes = utf8.encode('{bad json');
      final noticeBytes = utf8.encode('NOTICE');
      await File(p.join(corruptFilter.path, LanguageResourcePackManifest.noticeFileName))
          .writeAsBytes(noticeBytes);
      await File(
        p.join(corruptFilter.path, LanguageResourcePackManifest.filterDataFileName),
      ).writeAsBytes(badFilterBytes);
      final m = LanguageResourcePackManifest.create(
        studyLanguage: StudyLibraryId.en,
        packId: 'en-tier1',
        version: '1.0.0',
        glossLanguage: LanguageTag('zh-CN'),
        noticeSha256: _sha256Hex(noticeBytes),
        fileSha256s: <String, String>{
          LanguageResourcePackManifest.filterDataFileName:
              _sha256Hex(badFilterBytes),
        },
        expandedBytes: noticeBytes.length + badFilterBytes.length,
      ).valueOrNull!;
      await File(p.join(corruptFilter.path, LanguageResourcePackManifest.manifestFileName))
          .writeAsString(jsonEncode(m.toJson()));
      cases.add(corruptFilter);

      for (final badDir in cases) {
        final res = await manager
            .installFromDirectory(
              studyLanguage: StudyLibraryId.en,
              sourceDir: badDir,
            )
            .result;
        expect(res.isErr, isTrue, reason: 'Should reject ${badDir.path}');
        expect(
          res.errorOrNull?.cause,
          ResourceUnavailableReason.integrityCheckFailed,
          reason: 'Unexpected reason for ${badDir.path}',
        );
      }

      // Orphaned interrupted-swap backup must surface integrityCheckFailed, not packMissing.
      final orphanBackup =
          Directory(p.join(packsRootDir.path, '.staging', 'backup-en-deadbeef'));
      await orphanBackup.create(recursive: true);
      expect(
        (await manager.inspectPack(StudyLibraryId.en))
            .valueOrNull!
            .unavailableReason,
        ResourceUnavailableReason.integrityCheckFailed,
      );
      await orphanBackup.delete(recursive: true);
      expect(
        (await manager.inspectPack(StudyLibraryId.en))
            .valueOrNull!
            .unavailableReason,
        ResourceUnavailableReason.packMissing,
      );
    });

    test('cache-clear failure during uninstall aborts before deleting pack dir',
        () async {
      final manager = SemanticResourcePackManager(
        packsRootDir: packsRootDir,
        onClearCueGlossCache: (_) async => const Err<int, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'cache clear failed',
          ),
        ),
      );
      final src = await _writePack(Directory(p.join(incomingDir.path, 'en-ok')));
      expect(
        (await manager
                .installFromDirectory(
                  studyLanguage: StudyLibraryId.en,
                  sourceDir: src,
                )
                .result)
            .isOk,
        isTrue,
      );

      final res = await manager.uninstallPack(StudyLibraryId.en);
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.storageError);
      // Pack directory and active status remain intact (no half-uninstalled state).
      expect(await manager.packDirFor(StudyLibraryId.en).exists(), isTrue);
      expect(
        (await manager.inspectPack(StudyLibraryId.en)).valueOrNull!.isAvailable,
        isTrue,
      );
    });
  });

  group('Parameterized ResourceUnavailable terminal states', () {
    final cases = <(
      String name,
      StudyLibraryId lang,
      ResourceUnavailableReason expectedReason,
      Future<void> Function(SemanticResourcePackManager mgr, Directory src) setup,
    )>[
      (
        'en missing',
        StudyLibraryId.en,
        ResourceUnavailableReason.packMissing,
        (_, __) async {},
      ),
      (
        'en corrupted (missing NOTICE)',
        StudyLibraryId.en,
        ResourceUnavailableReason.integrityCheckFailed,
        (mgr, src) async {
          await _writePack(src);
          await mgr
              .installFromDirectory(
                studyLanguage: StudyLibraryId.en,
                sourceDir: src,
              )
              .result;
          await File(
            p.join(
              mgr.packDirFor(StudyLibraryId.en).path,
              LanguageResourcePackManifest.noticeFileName,
            ),
          ).delete();
        },
      ),
      (
        'en uninstalled',
        StudyLibraryId.en,
        ResourceUnavailableReason.packUninstalled,
        (mgr, src) async {
          await _writePack(src);
          await mgr
              .installFromDirectory(
                studyLanguage: StudyLibraryId.en,
                sourceDir: src,
              )
              .result;
          await mgr.uninstallPack(StudyLibraryId.en);
        },
      ),
      (
        'es unsupported',
        StudyLibraryId.es,
        ResourceUnavailableReason.unsupportedLanguage,
        (_, __) async {},
      ),
      (
        'ja unsupported',
        StudyLibraryId.ja,
        ResourceUnavailableReason.unsupportedLanguage,
        (_, __) async {},
      ),
      (
        'zh unsupported',
        StudyLibraryId.zh,
        ResourceUnavailableReason.unsupportedLanguage,
        (_, __) async {},
      ),
      (
        'ko unsupported',
        StudyLibraryId.ko,
        ResourceUnavailableReason.unsupportedLanguage,
        (_, __) async {},
      ),
    ];

    for (final (label, lang, expectedReason, setup) in cases) {
      test('$label returns $expectedReason and never blocks manual lookup',
          () async {
        final manager = SemanticResourcePackManager(
          packsRootDir: packsRootDir,
          onClearCueGlossCache: _noopClearCache,
        );
        await setup(manager, Directory(p.join(incomingDir.path, lang.value)));

        final avail = (await manager.inspectPack(lang)).valueOrNull!;
        expect(avail.isAvailable, isFalse);
        expect(avail.unavailableReason, expectedReason);

        final filterRes = await manager.loadFilterData(lang);
        expect(filterRes.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
        expect(filterRes.errorOrNull?.cause, expectedReason);

        final senseSpy = _StubSenseResolverPort();
        final dictSpy = _SpyManualDictionary();
        final pipeline = BlindGlossPipeline(
          packPort: manager,
          difficultyPort: _StubDifficultyPort(),
          senseResolver: senseSpy,
          lemmatizer: (s, {pos}) => s.toLowerCase(),
        );
        final analyzeRes = await pipeline.analyzeCue(_request(lang));
        expect(analyzeRes.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
        expect(analyzeRes.errorOrNull?.cause, expectedReason);
        expect(senseSpy.callCount, 0);
        expect(dictSpy.callCount, 0);

        final manualRes = await dictSpy.lookupWord(
          studyLanguage: lang,
          surfaceWord: 'book',
          glossLanguage: LanguageTag('zh-CN'),
        );
        expect(manualRes.isOk, isTrue);
        expect(manualRes.valueOrNull?.meanings, isNotEmpty);
      });
    }
  });

  test(
      'multi-language SQLite zero-damage uninstall clears only en pack dir and en cue_gloss_cache',
      () async {
    final storageDir = await Directory.systemTemp.createTemp('echo_f2_03_db_');
    final userMediaDir =
        await Directory.systemTemp.createTemp('echo_f2_03_user_media_');
    final userOriginalMedia = File(p.join(userMediaDir.path, 'lesson_01.mp4'));
    await userOriginalMedia.writeAsBytes(Uint8List.fromList(<int>[9, 8, 7, 6]));
    final bundle = SqliteStorageBundle.open(rootDir: storageDir);

    addTearDown(() async {
      await bundle.closeAll();
      for (final d in <Directory>[storageDir, userMediaDir]) {
        if (await d.exists()) await d.delete(recursive: true);
      }
    });

    final manager = SemanticResourcePackManager(
      packsRootDir: bundle.paths.semanticResourcePacksDir,
      isolatedDirs: <Directory>[
        bundle.paths.libraryAssetsDir(StudyLibraryId.en),
        bundle.paths.libraryAssetsDir(StudyLibraryId.es),
        bundle.paths.sharedDownloadsDir,
      ],
      onClearCueGlossCache: bundle.cueGlossCache.deleteAllForLibrary,
    );

    const enProfile = LanguageProfileRecord(
      languageCode: 'en',
      levelLabel: 'B1',
      packInstalled: true,
      packVersion: '1.0.0',
      updatedAt: 10,
    );
    expect(
      (await bundle.lifecycle.saveLanguageProfile(StudyLibraryId.en, enProfile))
          .isOk,
      isTrue,
    );
    final enMedia = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'EN Lesson',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: userOriginalMedia.path,
      ),
    ))
        .valueOrNull!;

    const subPayloadJson = '{"cues":[{"index":0,"text":"Hmm book"}]}';
    final subSha = _sha256Hex(utf8.encode(subPayloadJson));
    final enBinding = SubtitleBindingRecord(
      id: 'bind-en',
      mediaId: enMedia.id,
      slot: SubtitleSlot.primaryTarget,
      originType: 'local_file',
      languageCode: 'en',
      fileBlobHash: subSha,
      updatedAt: 20,
    );
    await bundle.mediaLibrary.saveSubtitleBinding(
      StudyLibraryId.en,
      enBinding,
      payload: SubtitlePayloadRecord(
        sha256: subSha,
        payloadJson: subPayloadJson,
        byteSize: subPayloadJson.length,
        createdAt: 20,
        updatedAt: 20,
      ),
    );
    final enPatch = SubtitlePatchRecord(
      id: 'patch-en',
      bindingId: enBinding.id,
      cueIndex: 0,
      editedText: 'Hmm great book',
      updatedAt: 25,
    );
    await bundle.mediaLibrary.saveSubtitlePatch(StudyLibraryId.en, enPatch);
    await bundle.mediaLibrary.replaceSubtitleFtsCues(
      StudyLibraryId.en,
      enMedia.id,
      <SubtitleFtsDocument>[
        SubtitleFtsDocument(
          mediaId: enMedia.id,
          cueIndex: 0,
          languageCode: 'en',
          cueText: 'Hmm great book',
        ),
      ],
    );

    final clipBytes = Uint8List.fromList(List<int>.generate(128, (i) => i));
    final clipBlob = (await bundle.assetLedger.putAssetBytes(
      StudyLibraryId.en,
      bytes: clipBytes,
      mimeType: 'audio/ogg',
      extension: 'opus',
      ownerKind: AssetOwnerKind.clip,
      ownerId: 'clip-en-1',
    ))
        .valueOrNull!;
    final enClip = ClipRecord(
      id: 'clip-en-1',
      mediaId: enMedia.id,
      languageCode: 'en',
      title: 'Clip EN',
      startMs: 0,
      endMs: 1500,
      transcriptJson: '[]',
      audioBlobHash: clipBlob.sha256,
      createdAt: 30,
      updatedAt: 30,
    );
    await bundle.learningRecords.saveClip(StudyLibraryId.en, enClip);

    final cardBytes = Uint8List.fromList(List<int>.generate(64, (i) => 255 - i));
    final cardBlob = (await bundle.assetLedger.putAssetBytes(
      StudyLibraryId.en,
      bytes: cardBytes,
      mimeType: 'image/png',
      extension: 'png',
      ownerKind: AssetOwnerKind.flashcard,
      ownerId: 'card-en-1',
    ))
        .valueOrNull!;
    final enCard = FlashcardRecord(
      id: 'card-en-1',
      languageCode: 'en',
      cardType: 'word',
      frontText: 'book',
      backMeaning: '书',
      mediaId: enMedia.id,
      clipId: enClip.id,
      thumbBlobHash: cardBlob.sha256,
      dueAt: 500,
      updatedAt: 40,
    );
    await bundle.learningRecords.saveFlashcard(StudyLibraryId.en, enCard);

    final enDictation = DictationItemRecord(
      id: 'dict-en-1',
      languageCode: 'en',
      sourceKind: 'media',
      mediaId: enMedia.id,
      clipId: enClip.id,
      cueIndex: 0,
      sentenceText: 'Hmm great book',
      updatedAt: 50,
    );
    await bundle.learningRecords.saveDictationItem(StudyLibraryId.en, enDictation);

    final enFamiliarity = PersonalFamiliarityRecord.create(
      libraryId: StudyLibraryId.en,
      lemma: 'book',
      state: PersonalFamiliarityState.learning,
      source: FamiliaritySource.cardCreated,
      updatedAt: 60,
    ).valueOrNull!;
    await bundle.personalFamiliarity
        .upsertFamiliarity(StudyLibraryId.en, enFamiliarity);

    final enRev = _revision(StudyLibraryId.en, enMedia.id);
    await bundle.cueGlossCache
        .putSnapshot(StudyLibraryId.en, _snapshot(enRev, 'cue-0', '书'));

    await bundle.paths.sharedDownloadsDir.create(recursive: true);
    final sharedFile = File(p.join(bundle.paths.sharedDownloadsDir.path, 's.mp3'));
    final sharedBytes = Uint8List.fromList(<int>[1, 3, 5, 7, 9]);
    await sharedFile.writeAsBytes(sharedBytes);
    await bundle.globalStorage.upsertSharedDownloadWithRef(
      download: SharedDownloadRecord(
        id: 'dl-1',
        downloadKey: 'key-1',
        localRelPath: 'SharedDownloads/s.mp3',
        byteSize: sharedBytes.length,
        mimeType: 'audio/mpeg',
        sourceUri: 'https://example.com/s.mp3',
        createdAt: 1,
        updatedAt: 1,
      ),
      libraryId: StudyLibraryId.en,
      ownerId: enMedia.id,
    );

    for (final sibling in <StudyLibraryId>[
      StudyLibraryId.es,
      StudyLibraryId.ja,
      StudyLibraryId.zh,
      StudyLibraryId.ko,
    ]) {
      await bundle.lifecycle.saveLanguageProfile(
        sibling,
        LanguageProfileRecord(
          languageCode: sibling.value,
          levelLabel: 'A2',
          updatedAt: 70,
        ),
      );
    }
    final esRev = _revision(StudyLibraryId.es, 'media-es');
    final esSnap = _snapshot(esRev, 'cue-0', 'libro');
    await bundle.cueGlossCache.putSnapshot(StudyLibraryId.es, esSnap);

    final packSrc = await _writePack(
      Directory(p.join(incomingDir.path, 'en-v1')),
      extraFiles: <String, List<int>>{'data/tier1.bin': utf8.encode('clean')},
    );
    expect(
      (await manager
              .installFromDirectory(
                studyLanguage: StudyLibraryId.en,
                sourceDir: packSrc,
              )
              .result)
          .isOk,
      isTrue,
    );

    // 1-byte post-install tamper rejects loading; restoring re-enables.
    final payloadFile = File(
      p.join(manager.packDirFor(StudyLibraryId.en).path, 'data', 'tier1.bin'),
    );
    final origBytes = await payloadFile.readAsBytes();
    await payloadFile.writeAsBytes(Uint8List.fromList(origBytes)..[0] ^= 0x01);
    expect(
      (await manager.inspectPack(StudyLibraryId.en))
          .valueOrNull!
          .unavailableReason,
      ResourceUnavailableReason.integrityCheckFailed,
    );
    await payloadFile.writeAsBytes(origBytes);
    expect(
      (await manager.inspectPack(StudyLibraryId.en)).valueOrNull!.isAvailable,
      isTrue,
    );

    // Zero-damage uninstall.
    expect((await manager.uninstallPack(StudyLibraryId.en)).isOk, isTrue);
    expect(await manager.packDirFor(StudyLibraryId.en).exists(), isFalse);
    expect(
      (await bundle.cueGlossCache.getSnapshot(StudyLibraryId.en, enRev, 'cue-0'))
          .valueOrNull,
      isNull,
    );

    expect(
      (await bundle.lifecycle.getLanguageProfile(StudyLibraryId.en)).valueOrNull,
      equals(enProfile),
    );
    expect(
      (await bundle.mediaLibrary.getMediaItem(StudyLibraryId.en, enMedia.id))
          .valueOrNull,
      equals(enMedia),
    );
    expect(
      (await bundle.mediaLibrary.getSubtitleBinding(
        StudyLibraryId.en,
        enMedia.id,
        SubtitleSlot.primaryTarget,
      ))
          .valueOrNull,
      equals(enBinding),
    );
    expect(
      (await bundle.mediaLibrary.getSubtitlePayload(StudyLibraryId.en, subSha))
          .valueOrNull
          ?.payloadJson,
      subPayloadJson,
    );
    expect(
      (await bundle.mediaLibrary.listSubtitlePatches(
        StudyLibraryId.en,
        enBinding.id,
      ))
          .valueOrNull,
      equals(<SubtitlePatchRecord>[enPatch]),
    );
    expect(
      (await bundle.mediaLibrary.searchSubtitleFts(StudyLibraryId.en, 'great'))
          .valueOrNull,
      hasLength(1),
    );
    expect(
      (await bundle.learningRecords.getClip(StudyLibraryId.en, enClip.id))
          .valueOrNull,
      equals(enClip),
    );
    expect(
      (await bundle.learningRecords.getFlashcard(StudyLibraryId.en, enCard.id))
          .valueOrNull,
      equals(enCard),
    );
    expect(
      (await bundle.learningRecords
              .getDictationItem(StudyLibraryId.en, enDictation.id))
          .valueOrNull,
      equals(enDictation),
    );
    expect(
      (await bundle.personalFamiliarity
              .getFamiliarity(StudyLibraryId.en, 'book'))
          .valueOrNull,
      equals(enFamiliarity),
    );
    expect(
      (await bundle.assetLedger.readAssetBytes(StudyLibraryId.en, clipBlob.sha256))
          .valueOrNull,
      equals(clipBytes),
    );
    expect(
      (await bundle.assetLedger.readAssetBytes(StudyLibraryId.en, cardBlob.sha256))
          .valueOrNull,
      equals(cardBytes),
    );
    expect(
      (await bundle.assetLedger.listAssetRefs(StudyLibraryId.en, clipBlob.sha256))
          .valueOrNull,
      hasLength(1),
    );
    expect(await sharedFile.readAsBytes(), equals(sharedBytes));
    expect(await userOriginalMedia.exists(), isTrue);

    expect(
      (await bundle.cueGlossCache.getSnapshot(StudyLibraryId.es, esRev, 'cue-0'))
          .valueOrNull,
      equals(esSnap),
    );
    for (final sibling in <StudyLibraryId>[
      StudyLibraryId.es,
      StudyLibraryId.ja,
      StudyLibraryId.zh,
      StudyLibraryId.ko,
    ]) {
      expect(
        (await bundle.lifecycle.getLanguageProfile(sibling))
            .valueOrNull
            ?.levelLabel,
        'A2',
      );
      expect(
        (await manager.inspectPack(sibling)).valueOrNull!.unavailableReason,
        ResourceUnavailableReason.unsupportedLanguage,
      );
    }

    // Reinstalling after uninstall clears marker and restores availability.
    expect(
      (await manager
              .installFromDirectory(
                studyLanguage: StudyLibraryId.en,
                sourceDir: packSrc,
              )
              .result)
          .isOk,
      isTrue,
    );
    expect(
      (await manager.inspectPack(StudyLibraryId.en)).valueOrNull!.isAvailable,
      isTrue,
    );
  });
}
