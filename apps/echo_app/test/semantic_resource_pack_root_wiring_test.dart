import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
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

String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

Future<Directory> _buildValidEnPack(Directory dir) async {
  await dir.create(recursive: true);
  final filterData = LanguageFilterPackData.create(
    studyLanguage: StudyLibraryId.en,
    filterWords: const <String>['hmm'],
    abbreviationExclusions: const <String>['mr'],
    uppercaseTechnicalAcronyms: const <String>['HMM'],
    functionPosTags: const <String>['det'],
  );
  final filterBytes = utf8.encode(jsonEncode(filterData.toJson()));
  final noticeBytes = utf8.encode('Third-party NOTICE: test attribution');
  final binBytes = utf8.encode('tier1-fixture');

  await File(p.join(dir.path, LanguageResourcePackManifest.noticeFileName))
      .writeAsBytes(noticeBytes);
  await File(p.join(dir.path, LanguageResourcePackManifest.filterDataFileName))
      .writeAsBytes(filterBytes);
  final binFile = File(p.join(dir.path, 'data', 'tier1.bin'));
  await binFile.parent.create(recursive: true);
  await binFile.writeAsBytes(binBytes);

  final manifest = LanguageResourcePackManifest.create(
    studyLanguage: StudyLibraryId.en,
    packId: 'en-tier1-fixture',
    version: '1.0.0',
    glossLanguage: LanguageTag('zh-CN'),
    noticeSha256: _sha256Hex(noticeBytes),
    fileSha256s: <String, String>{
      LanguageResourcePackManifest.filterDataFileName: _sha256Hex(filterBytes),
      'data/tier1.bin': _sha256Hex(binBytes),
    },
    expandedBytes: noticeBytes.length + filterBytes.length + binBytes.length,
  ).valueOrNull!;
  await File(p.join(dir.path, LanguageResourcePackManifest.manifestFileName))
      .writeAsString(jsonEncode(manifest.toJson()));
  return dir;
}

CueGlossRequest _cueRequest(StudyLibraryId lang, {String? packVersion}) =>
    CueGlossRequest.create(
      subtitleRevision: SubtitleRevision.create(
        studyLanguage: lang,
        mediaId: 'm-1',
        primaryTrackBindingId: 'b-1',
        effectiveSubtitleDigest: 'd-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: packVersion,
      ).valueOrNull!,
      cueId: 'cue-0',
      cueText: 'book',
      userLevel: ObjectiveCefrLevel.a2,
      tokens: <CueTokenInput>[
        CueTokenInput.create(
          tokenIndex: 0,
          occurrenceIndex: 0,
          surface: 'book',
          utf16Span: Utf16Span.create(start: 0, end: 4).valueOrNull!,
          pos: 'n',
        ).valueOrNull!,
      ],
    ).valueOrNull!;

void main() {
  late Directory tempDir;
  late Directory incomingDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_f2_root_wiring_');
    incomingDir = await Directory.systemTemp.createTemp('echo_f2_root_src_');
  });

  tearDown(() async {
    for (final dir in <Directory>[tempDir, incomingDir]) {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  });

  test('verifyCompositionRootPorts enforces F2 blind-gloss port overrides', () {
    final bundle = SqliteStorageBundle.open(rootDir: tempDir);
    addTearDown(bundle.closeAll);

    final missingF2 = ProviderContainer(
      overrides: <Override>[
        activeStudyLibraryIdProvider.overrideWith((_) => StudyLibraryId.en),
        globalStoragePortProvider.overrideWithValue(bundle.globalStorage),
        studyLibraryLifecyclePortProvider.overrideWithValue(bundle.lifecycle),
        mediaLibraryPortProvider.overrideWithValue(bundle.mediaLibrary),
        containerAndGroupPortProvider.overrideWithValue(bundle.containerAndGroup),
        learningRecordPortProvider.overrideWithValue(bundle.learningRecords),
        assetLedgerPortProvider.overrideWithValue(bundle.assetLedger),
        smartDeletePortProvider.overrideWithValue(bundle.smartDelete),
        personalFamiliarityStorePortProvider
            .overrideWithValue(bundle.personalFamiliarity),
        cueGlossCachePortProvider.overrideWithValue(bundle.cueGlossCache),
      ],
    );
    addTearDown(missingF2.dispose);

    expect(
      () => verifyCompositionRootPorts(missingF2),
      throwsA(
        isA<UnboundPortError>().having(
          (e) => e.portName,
          'portName',
          'languageResourcePackPort',
        ),
      ),
    );
  });

  test(
      'root wires SemanticResourcePackManager to isolated dir, clears en cache on uninstall, preserves learning data, and keeps manual dict alive',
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

    // 1. Clean install en -> semantic pack is packMissing, while universal
    // capability automatically resolves to Basic Mode (ADR-0010).
    final initialAvail = await root.container
        .read(activeLanguageResourcePackAvailabilityProvider.future);
    expect(initialAvail.isAvailable, isFalse);
    expect(initialAvail.unavailableReason, ResourceUnavailableReason.packMissing);
    final initialCap = root.container.read(activeGlossCapabilityProvider);
    expect(initialCap.mode, GlossExecutionMode.basic);
    expect(initialCap.enhancedFallbackReason, ResourceUnavailableReason.packMissing);
    expect(
      root.container.read(playerBlindGlossPackAvailabilityProvider).isAvailable,
      isTrue,
    );
    expect(
      root.container.read(settingsBlindGlossPackAvailabilityProvider).isAvailable,
      isTrue,
    );

    final basicRes = await root.container
        .read(contextGlossPortProvider)
        .analyzeCue(
          _cueRequest(
            StudyLibraryId.en,
            packVersion: initialCap.buildVersionFingerprint(
              userLevel: ObjectiveCefrLevel.b1,
            ),
          ),
        );
    expect(basicRes.isOk, isTrue);

    // 2. Install valid en pack via concrete manager wired at root.
    final packPort = root.container.read(languageResourcePackPortProvider);
    expect(packPort, isA<SemanticResourcePackManager>());
    final packMgr = packPort as SemanticResourcePackManager;
    expect(
      packMgr.packsRootDir.path,
      root.bundle.paths.semanticResourcePacksDir.path,
    );

    final src = await _buildValidEnPack(Directory(p.join(incomingDir.path, 'en')));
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
    root.container.read(semanticResourcePackRefreshTickProvider.notifier).state++;
    final installedAvail = await root.container
        .read(activeLanguageResourcePackAvailabilityProvider.future);
    expect(installedAvail.isAvailable, isTrue);

    // Installed pack missing Layer 0/Tier-1 payload files fails explicitly when
    // pinned to an enhanced composite revision (triggering pre-analyzer downgrade
    // to Basic Mode without mixing enhanced & basic cache keys).
    final enhancedPinnedFp = GlossCapabilitySnapshot.enhanced(
      studyLanguage: StudyLibraryId.en,
      enhancedManifest: installedAvail.manifest!,
    ).buildVersionFingerprint(userLevel: ObjectiveCefrLevel.b1);
    final tierUnavailableRes = await root.container
        .read(contextGlossPortProvider)
        .analyzeCue(
          _cueRequest(StudyLibraryId.en, packVersion: enhancedPinnedFp),
        );
    expect(
      tierUnavailableRes.errorOrNull?.code,
      EchoErrorCode.resourceUnavailable,
    );
    expect(
      tierUnavailableRes.errorOrNull?.cause,
      ResourceUnavailableReason.tierUnavailable,
    );

    // 3. Seed en familiarity, profile, and cue_gloss_cache snapshot.
    const profile = LanguageProfileRecord(
      languageCode: 'en',
      levelLabel: 'B1',
      updatedAt: 100,
    );
    await root.bundle.lifecycle.saveLanguageProfile(StudyLibraryId.en, profile);
    final fam = PersonalFamiliarityRecord.create(
      libraryId: StudyLibraryId.en,
      lemma: 'book',
      state: PersonalFamiliarityState.learning,
      source: FamiliaritySource.userExplicit,
      updatedAt: 101,
    ).valueOrNull!;
    await root.bundle.personalFamiliarity
        .upsertFamiliarity(StudyLibraryId.en, fam);
    final rev = _cueRequest(StudyLibraryId.en, packVersion: '1.0.0')
        .subtitleRevision;
    final snap = CueGlossSnapshot.create(
      subtitleRevision: rev,
      cueId: 'cue-0',
      entries: const <CueGlossTokenSnapshot>[],
      computedAtMs: 102,
    ).valueOrNull!;
    await root.bundle.cueGlossCache.putSnapshot(StudyLibraryId.en, snap);

    // 4. Uninstall en pack -> cache cleared, learning data preserved, packUninstalled exposed.
    expect((await packPort.uninstallPack(StudyLibraryId.en)).isOk, isTrue);
    expect(
      (await root.bundle.cueGlossCache
              .getSnapshot(StudyLibraryId.en, rev, 'cue-0'))
          .valueOrNull,
      isNull,
    );
    expect(
      (await root.bundle.personalFamiliarity
              .getFamiliarity(StudyLibraryId.en, 'book'))
          .valueOrNull,
      equals(fam),
    );
    expect(
      (await root.bundle.lifecycle.getLanguageProfile(StudyLibraryId.en))
          .valueOrNull,
      equals(profile),
    );

    root.container.read(semanticResourcePackRefreshTickProvider.notifier).state++;
    final afterUninstall = await root.container
        .read(activeLanguageResourcePackAvailabilityProvider.future);
    expect(afterUninstall.isAvailable, isFalse);
    expect(
      afterUninstall.unavailableReason,
      ResourceUnavailableReason.packUninstalled,
    );
    // Universal capability automatically degrades back to Basic Mode for en.
    final capAfterUninstall = root.container.read(activeGlossCapabilityProvider);
    expect(capAfterUninstall.mode, GlossExecutionMode.basic);
    expect(
      capAfterUninstall.enhancedFallbackReason,
      ResourceUnavailableReason.packUninstalled,
    );
    expect(
      root.container.read(playerBlindGlossPackAvailabilityProvider).isAvailable,
      isTrue,
    );
    expect(
      root.container.read(settingsBlindGlossPackAvailabilityProvider).isAvailable,
      isTrue,
    );

    // 5. Uninstalling an unopened non-English language never pre-creates its sqlite DB.
    for (final lang in <StudyLibraryId>[
      StudyLibraryId.es,
      StudyLibraryId.ja,
      StudyLibraryId.zh,
      StudyLibraryId.ko,
    ]) {
      expect((await packPort.uninstallPack(lang)).isOk, isTrue);
      expect(await root.bundle.paths.studyDbFile(lang).exists(), isFalse);
      final langAvail = (await packPort.inspectPack(lang)).valueOrNull!;
      expect(
        langAvail.unavailableReason,
        ResourceUnavailableReason.unsupportedLanguage,
      );
    }

    // 6. Manual dictionary channel remains completely unaffected.
    final manualDict = root.container.read(coreEnDictionaryProvider);
    expect(manualDict, isNotNull);
  });
}
