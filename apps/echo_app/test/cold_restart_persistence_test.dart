import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:echo_app/src/study_library_switcher.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_srs/engine_srs.dart' as srs;
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_flashcards/feature_flashcards.dart' as fc;
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'support/test_dictionary_port.dart';

/// Deterministic valid 1x1 JPEG bytes for CAS thumbnail tests.
final Uint8List _kSampleJpeg = Uint8List.fromList(<int>[
  0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01,
  0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xFF, 0xDB, 0x00, 0x43,
  0x00, 0x08, 0x06, 0x06, 0x07, 0x06, 0x05, 0x08, 0x07, 0x07, 0x07, 0x09,
  0x09, 0x08, 0x0A, 0x0C, 0x14, 0x0D, 0x0C, 0x0B, 0x0B, 0x0C, 0x19, 0x12,
  0x13, 0x0F, 0x14, 0x1D, 0x1A, 0x1F, 0x1E, 0x1D, 0x1A, 0x1C, 0x1C, 0x20,
  0x24, 0x2E, 0x27, 0x20, 0x22, 0x2C, 0x23, 0x1C, 0x1C, 0x28, 0x37, 0x29,
  0x2C, 0x30, 0x31, 0x34, 0x34, 0x34, 0x1F, 0x27, 0x39, 0x3D, 0x38, 0x32,
  0x3C, 0x2E, 0x33, 0x34, 0x32, 0xFF, 0xD9,
]);

Future<EchoCompositionRoot> _openProdRoot(Directory storageRoot) {
  // Explicitly omit transitionalDatabase to exercise the exact production
  // main.dart bootstrap path.
  return bootstrapEchoCompositionRoot(
      dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
    storageRoot: storageRoot,
    mediaEngine: FakeMediaEngine(),
    playbackTransport: InMemoryPlaybackTransportPort(),
    hostOs: HostOperatingSystem.windows,
    hostFormFactor: DeviceFormFactor.desktop,
    animateDictationBreathing: false,
  );
}

void main() {
  late Directory storageRoot;
  late Directory mediaDir;
  late File sampleVideo;
  late File sampleVideoEnSrt;
  late File sampleVideoZhSrt;
  late File detachedSourceVideo;
  late File zhVideo;

  setUp(() async {
    storageRoot = Directory.systemTemp.createTempSync('echo_cold_restart_');
    mediaDir = Directory.systemTemp.createTempSync('echo_cold_media_');

    sampleVideo = File(p.join(mediaDir.path, 'lesson_one.mp4'));
    await sampleVideo.writeAsBytes(const <int>[0, 1, 2, 3, 4, 5, 6, 7]);

    sampleVideoEnSrt = File(p.join(mediaDir.path, 'lesson_one.en.srt'));
    await sampleVideoEnSrt.writeAsString(
      '1\n00:00:01,000 --> 00:00:03,000\nHello world from disk.\n\n'
      '2\n00:00:04,000 --> 00:00:06,500\nCold restart keeps records.\n',
    );

    sampleVideoZhSrt = File(p.join(mediaDir.path, 'lesson_one.zh.srt'));
    await sampleVideoZhSrt.writeAsString(
      '1\n00:00:01,000 --> 00:00:03,000\n来自磁盘的你好世界。\n\n'
      '2\n00:00:04,000 --> 00:00:06,500\n冷重启保留学习记录。\n',
    );

    detachedSourceVideo = File(p.join(mediaDir.path, 'to_detach.mp4'));
    await detachedSourceVideo.writeAsBytes(const <int>[9, 8, 7, 6, 5, 4, 3, 2]);

    zhVideo = File(p.join(mediaDir.path, 'mandarin_ep1.mp4'));
    await zhVideo.writeAsBytes(const <int>[1, 3, 5, 7, 9]);
  });

  tearDown(() async {
    if (storageRoot.existsSync()) {
      await storageRoot.delete(recursive: true);
    }
    if (mediaDir.existsSync()) {
      await mediaDir.delete(recursive: true);
    }
  });

  group('Production cold-restart split-DB persistence (#145)', () {
    test(
      'persists onboarding, settings, media, subtitles, patches, flashcards, review logs, providers, remote connections, and CAS across cold restart without transitionalDatabase',
      () async {
        final clipBytes = Uint8List.fromList(List<int>.generate(64, (i) => i));
        late String mainMediaId;
        late String detachMediaId;
        late String seriesId;
        late String wordCardId;
        late String clipAudioHash;
        late String seriesCoverHash;
        late String webdavConnId;
        late String customProviderId;
        late String installId;
        late String primaryBindingId;

        // ===== Session 1 =====
        final root1 = await _openProdRoot(storageRoot);
        try {
          // Legacy EchoDatabase must NEVER be wired in production split-DB mode.
          expect(
            () => root1.container.read(echoDatabaseProvider),
            throwsA(isA<StateError>()),
          );

          final c1 = root1.container;
          final settings1 = c1.read(settingsPortProvider);
          final installRes = await settings1.loadOrCreateInstallId();
          expect(installRes.isOk, isTrue);
          installId = installRes.valueOrNull!;

          expect((await settings1.markOnboardingCompleted()).isOk, isTrue);
          expect((await settings1.saveThemeModeName('dark')).isOk, isTrue);
          expect((await settings1.saveStyleId(EchoStyleRegistry.defaultStyleId)).isOk, isTrue);
          expect((await settings1.saveNativeLanguageCode('ja')).isOk, isTrue);
          expect(
            (await settings1.saveStudyPlaybackSettings(
              const StudyPlaybackSettings(
                autoPauseOnWordTap: false,
                backgroundPlayback: false,
              ),
            ))
                .isOk,
            isTrue,
          );
          expect(
            (await settings1.saveExitBehavior(
              SettingsExitBehavior.miniFloatingPlayer,
            ))
                .isOk,
            isTrue,
          );
          expect((await settings1.saveShadowAutoCompare(false)).isOk, isTrue);
          expect((await settings1.saveClipMaxDurationSec(30)).isOk, isTrue);
          expect(
            (await settings1.saveShadowingConfig(
              const ShadowingConfig(
                repeatCount: 3,
                echoAutoPause: true,
                echoPauseDurationMs: 3200,
                skipSilence: true,
                minSilenceGapMs: 1800,
                antiHfpEnabled: false,
                preferredInputDeviceId: 'mic-1',
                preferredOutputDeviceId: 'spk-1',
              ),
            ))
                .isOk,
            isTrue,
          );
          expect(
            (await settings1.saveCoverScraperSettings(
              const CoverScraperSettings(
                enabled: false,
                autoScrapeOnImport: false,
              ),
            ))
                .isOk,
            isTrue,
          );
          expect(
            (await settings1.saveDictationSfx(
              const DictationSfxSettings(
                enabled: false,
                keySfxId: '02',
                volume: 42,
              ),
            ))
                .isOk,
            isTrue,
          );
          expect(
            (await settings1.updateCefrLevel('en', CefrLevel.b2)).isOk,
            isTrue,
          );
          expect(
            (await settings1.saveVocabPrefs(
              'en',
              const VocabRecognitionPrefs(
                highlightUnfamiliar: false,
                blindRevealUnfamiliarOnly: true,
                autoAddToFlashcards: false,
              ),
            ))
                .isOk,
            isTrue,
          );
          expect(
            (await settings1.saveDictationConfig(
              'en',
              const DictationDeckSettings(
                batchSize: 7,
                enableClipsAndFavorites: true,
                enableIntensiveCues: false,
                enableMistakePool: true,
                defaultInputMode: 'fullSentence',
              ),
            ))
                .isOk,
            isTrue,
          );

          // Flashcard global settings (including extended sidebar flag).
          final fcRepo1 = c1.read(fc.flashcardRepositoryProvider);
          expect(
            (await fcRepo1.saveSettings(
              const srs.FlashcardSettings(
                defaultViewMode: srs.FlashcardViewMode.list,
                autoPlayAudio: false,
                englishAccentTag: 'en-US',
                audioSpeed: 1.25,
              ),
            ))
                .isOk,
            isTrue,
          );
          expect(
            (await c1.read(fc.flashcardsAppSettingStoreProvider).setSetting(
                  fc.FlashcardSettings.settingsKey,
                  jsonEncode(
                    const fc.FlashcardSettings(
                      defaultViewMode: fc.FlashcardViewMode.list,
                      autoPlayAudio: false,
                      englishAccentTag: 'en-US',
                      audioSpeed: 1.25,
                      sidebarNetwork: true,
                    ).toJson(),
                  ),
                ))
                .isOk,
            isTrue,
          );

          // Global remote connection with encrypted credentials.
          final remote1 = c1.read(remoteConnectionStoreProvider);
          final connRes = await remote1.saveConnection(
            protocol: VfsProtocol.webdav,
            name: 'Test NAS WebDAV',
            endpointUrl: 'https://nas.example.test/dav',
            credentials: const VfsCredentials(
              username: 'alice',
              password: 'secret-password-123',
            ),
            lastBrowseDir: '/media/en',
          );
          expect(connRes.isOk, isTrue, reason: '${connRes.errorOrNull}');
          webdavConnId = connRes.valueOrNull!.id;

          // Global service provider catalog, encrypted secret, consent, & quota.
          final catalog1 = c1.read(settingsProviderCatalogPortProvider);
          expect((await catalog1.ensureSeededAndMigrated()).isOk, isTrue);
          customProviderId = 'custom_subdl_test';
          final savedProvRes = await catalog1.saveInstance(
            ServiceProviderInstance(
              instanceId: customProviderId,
              domain: ServiceDomains.subtitleSearch,
              typeId: ProviderTypeIds.subdlOfficial,
              displayName: 'SubDL Test',
              enabled: true,
              priority: 15,
              updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
            ),
            secretPlaintext: 'subdl-secret-key-xyz',
          );
          expect(savedProvRes.isOk, isTrue);
          expect(
            (await c1
                    .read(serviceProviderStoreProvider)
                    .grantKeylessSubtitleConsent())
                .isOk,
            isTrue,
          );
          expect(
            (await c1.read(providerQuotaPortProvider).recordDownload(
                  savedProvRes.valueOrNull!,
                  serverRemaining: 41,
                ))
                .isOk,
            isTrue,
          );

          // Import standalone media with sidecar .en.srt.
          final import1 = c1.read(importRepositoryProvider);
          final mainImportRes = await import1.importSingleMedia(
            filePath: sampleVideo.path,
            mediaType: 'video',
            sidecarSubtitlePath: sampleVideoEnSrt.path,
            durationMs: 12000,
          );
          expect(mainImportRes.isOk, isTrue, reason: '${mainImportRes.errorOrNull}');
          mainMediaId = mainImportRes.valueOrNull!;

          // Attach secondary subtitle, adjust offset, and apply non-destructive cue patch.
          final subRepo1 = c1.read(echoSubtitleRepositoryProvider);
          final bindZhRes = await subRepo1.bindLocalSubtitle(
            mediaId: mainMediaId,
            slot: SubtitleSlot.secondaryNative,
            languageCode: 'zh',
            bytes: await sampleVideoZhSrt.readAsBytes(),
            fileName: 'lesson_one.zh.srt',
          );
          expect(bindZhRes.isOk, isTrue, reason: '${bindZhRes.errorOrNull}');
          expect(
            (await subRepo1.updateTrackOffset(
              mediaId: mainMediaId,
              slot: SubtitleSlot.secondaryNative,
              offsetMs: 300,
            ))
                .isOk,
            isTrue,
          );
          final primaryInfo = await subRepo1.loadPrimaryBindingInfo(mainMediaId);
          expect(primaryInfo.valueOrNull?.bindingId, isNotNull);
          primaryBindingId = primaryInfo.valueOrNull!.bindingId!;
          expect(
            (await subRepo1.saveCuePatch(
              StudyLibraryId.en,
              bindingId: primaryBindingId,
              cueIndex: 0,
              editedText: 'Hello patched world.',
            ))
                .isOk,
            isTrue,
          );

          // Import virtual series and persist a cover CAS blob with explicit ref.
          final ep1 = File(p.join(mediaDir.path, 'Show_Ep1.mp4'));
          final ep2 = File(p.join(mediaDir.path, 'Show_Ep2.mp4'));
          await ep1.writeAsBytes(const <int>[10, 20]);
          await ep2.writeAsBytes(const <int>[30, 40]);
          final seriesRes = await import1.createVirtualSeries(
            title: 'Test Show',
            episodes: <SeriesEpisodeDraft>[
              SeriesEpisodeDraft(
                filePath: ep2.path,
                title: 'Show_Ep2',
                mediaType: 'video',
              ),
              SeriesEpisodeDraft(
                filePath: ep1.path,
                title: 'Show_Ep1',
                mediaType: 'video',
              ),
            ],
            lastBrowseDir: mediaDir.path,
            deferMetadataProbe: true,
          );
          expect(seriesRes.isOk, isTrue, reason: '${seriesRes.errorOrNull}');
          seriesId = seriesRes.valueOrNull!;
          final coverReplacer = c1.read(seriesCoverLedgerReplacerProvider)!;
          final coverRes = await coverReplacer(
            containerId: seriesId,
            bytes: _kSampleJpeg,
            mimeType: 'image/jpeg',
            extension: 'jpg',
          );
          expect(coverRes.isOk, isTrue, reason: '${coverRes.errorOrNull}');
          seriesCoverHash = coverRes.valueOrNull!;

          // Import a second video, add word flashcard + atomic clip bundle, review Forgot,
          // then Smart Delete with keepLearningRecords.
          final detachImportRes = await import1.importSingleMedia(
            filePath: detachedSourceVideo.path,
            mediaType: 'video',
            durationMs: 10000,
          );
          expect(detachImportRes.isOk, isTrue);
          detachMediaId = detachImportRes.valueOrNull!;

          final profile1 = c1.read(languageProfileServiceProvider)!;
          final wordRes = await profile1.saveWordToFlashcard(
            languageCode: 'en',
            entry: const DictEntry(
              lemma: 'resilient',
              cefr: CefrLevel.b2,
              ipaUk: '/rɪˈzɪl.i.ənt/',
              ipaUs: '/rɪˈzɪl.jənt/',
              pos: 'adj.',
              meaningZh: '有韧性的',
              meaningEn: 'able to recover quickly',
            ),
            contextSentence: 'Cold restart keeps records.',
            mediaId: detachMediaId,
            timestampMs: 4000,
          );
          expect(wordRes.isOk, isTrue, reason: '${wordRes.errorOrNull}');
          wordCardId = wordRes.valueOrNull!;

          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          final clipCommitRes =
              await c1.read(learningRecordPortProvider).saveClipBundleAtomically(
                    StudyLibraryId.en,
                    AtomicClipCommitRequest(
                      audioBytes: clipBytes,
                      mimeType: 'audio/mp4',
                      extension: 'm4a',
                      clip: ClipRecord(
                        id: 'clip-cold-1',
                        mediaId: detachMediaId,
                        languageCode: 'en',
                        title: 'Sample Clip',
                        startMs: 1000,
                        endMs: 3000,
                        transcriptJson: '[]',
                        audioBlobHash: '',
                        createdAt: now,
                        updatedAt: now,
                      ),
                      flashcard: FlashcardRecord(
                        id: 'card-clip-cold-1',
                        languageCode: 'en',
                        cardType: 'clip',
                        frontText: 'Sample Clip',
                        contextSentence: 'Hello world from disk.',
                        mediaId: detachMediaId,
                        clipId: 'clip-cold-1',
                        dueAt: now,
                        updatedAt: now,
                      ),
                      dictationItem: DictationItemRecord(
                        id: 'dict-clip-cold-1',
                        languageCode: 'en',
                        sourceKind: 'intensive',
                        mediaId: detachMediaId,
                        clipId: 'clip-cold-1',
                        sentenceText: 'Hello world from disk.',
                        updatedAt: now,
                      ),
                    ),
                  );
          expect(clipCommitRes.isOk, isTrue, reason: '${clipCommitRes.errorOrNull}');
          clipAudioHash = clipCommitRes.valueOrNull!.assetBlob.sha256;

          final reviewRes = await fcRepo1.reviewCard(
            cardId: wordCardId,
            rating: ReviewRating.forgot,
            elapsedMs: 1200,
          );
          expect(reviewRes.isOk, isTrue, reason: '${reviewRes.errorOrNull}');

          final smartDelRes = await c1.read(smartDeleteServiceProvider).deleteMedia(
                mediaId: detachMediaId,
                mode: SmartDeleteMode.keepLearningRecords,
              );
          expect(smartDelRes.isOk, isTrue, reason: '${smartDelRes.errorOrNull}');
          expect(await detachedSourceVideo.exists(), isTrue);

          // Verify playback position persists across restart.
          expect(
            (await c1
                    .read(mediaMetadataWritePortProvider)
                    .updatePlaybackPosition(
                      mediaId: mainMediaId,
                      positionMs: 5432,
                    ))
                .isOk,
            isTrue,
          );
        } finally {
          await root1.dispose();
        }

        // ===== Direct SQLite forensics between restarts =====
        expect(File(p.join(storageRoot.path, 'echo_speak.sqlite')).existsSync(), isFalse);
        expect(File(p.join(storageRoot.path, 'study_es.sqlite')).existsSync(), isFalse);
        expect(File(p.join(storageRoot.path, 'study_zh.sqlite')).existsSync(), isFalse);
        expect(File(p.join(storageRoot.path, 'study_ja.sqlite')).existsSync(), isFalse);
        expect(File(p.join(storageRoot.path, 'study_ko.sqlite')).existsSync(), isFalse);

        final studyDb = await StudyLibraryDatabase.openFile(
          File(p.join(storageRoot.path, 'study_en.sqlite')),
        );
        try {
          expect((await studyDb.select(studyDb.studyMediaItems).get()).length, 3);
          expect((await studyDb.select(studyDb.studyMediaContainers).get()).length, 1);
          expect((await studyDb.select(studyDb.studySubtitleBindings).get()).length, 2);
          expect((await studyDb.select(studyDb.studySubtitlePayloads).get()).length, 2);
          expect((await studyDb.select(studyDb.studySubtitlePatches).get()).length, 1);
          expect((await studyDb.select(studyDb.studyFlashcards).get()).length, 2);
          expect((await studyDb.select(studyDb.studyReviewLogs).get()).length, 1);
          expect((await studyDb.select(studyDb.studyClips).get()).length, 1);
          expect((await studyDb.select(studyDb.studyDictationItems).get()).length, 2);
          expect((await studyDb.select(studyDb.studyAssetBlobRefs).get()).isNotEmpty, isTrue);
        } finally {
          await studyDb.close();
        }

        // ===== Session 2 (cold restart on exact same storageRoot) =====
        final root2 = await _openProdRoot(storageRoot);
        try {
          expect(root2.startupPrefs.onboardingCompleted, isTrue);
          expect(root2.startupPrefs.themeMode, ThemeMode.dark);
          expect(root2.startupPrefs.nativeLanguageCode, 'ja');
          expect(root2.startupPrefs.cefrLevel, CefrLevel.b2);
          expect(root2.startupPrefs.vocabPrefs.highlightUnfamiliar, isFalse);
          expect(root2.startupPrefs.vocabPrefs.blindRevealUnfamiliarOnly, isTrue);
          expect(root2.startupPrefs.dictationSfx.enabled, isFalse);
          expect(root2.startupPrefs.dictationSfx.keySfxId, '02');
          expect(root2.startupPrefs.dictationSfx.volume, 42);
          expect(root2.startupPrefs.studyPlayback.autoPauseOnWordTap, isFalse);
          expect(root2.startupPrefs.studyPlayback.backgroundPlayback, isFalse);
          expect(root2.startupPrefs.coverScraperSettings.enabled, isFalse);
          expect(root2.startupPrefs.coverScraperSettings.autoScrapeOnImport, isFalse);

          // Run post-frame maintenance (includes orphan sweep) and confirm zero data loss.
          final maintenance = await root2.runPostFrameMaintenance(
            orphanMinAge: Duration.zero,
          );
          expect(maintenance.errors, isEmpty);

          final c2 = root2.container;

          // Media & series survived.
          final entriesRes = await c2.read(libraryRepositoryProvider).loadLibraryEntries();
          expect(entriesRes.isOk, isTrue);
          final entries = entriesRes.valueOrNull!;
          expect(entries.length, 2); // 1 standalone video + 1 virtual series
          expect(entries.any((e) => e.id == mainMediaId && e.lastPositionMs == 5432), isTrue);
          expect(entries.any((e) => e.id == seriesId && e.isContainer && e.episodeCount == 2), isTrue);
          expect(entries.any((e) => e.id == detachMediaId), isFalse);

          // FTS5 search finds patched cue text.
          final ftsEntries = await c2
              .read(libraryRepositoryProvider)
              .loadLibraryEntries(searchQuery: 'patched');
          expect(ftsEntries.valueOrNull?.any((e) => e.id == mainMediaId), isTrue);

          // Subtitle snapshot, offset, patch, and candidate history survived orphan sweep.
          final snapRes = await c2
              .read(echoSubtitleRepositoryProvider)
              .loadEffectiveSnapshot(StudyLibraryId.en, mainMediaId);
          expect(snapRes.isOk, isTrue);
          final snap = snapRes.valueOrNull!;
          expect(snap.secondaryOffsetMs, 300);
          expect(snap.cues.first.text, 'Hello patched world.');
          final cands = await c2.read(echoSubtitleRepositoryProvider).listSlotCandidates(
                mediaId: mainMediaId,
                slot: SubtitleSlot.primaryTarget,
              );
          expect(cands.valueOrNull?.length, 1);

          // CAS bytes for both series cover and detached clip audio survived sweep.
          final coverRead =
              await c2.read(libraryCasAssetStoreProvider).readBytes(seriesCoverHash);
          expect(coverRead.valueOrNull, equals(_kSampleJpeg));
          final clipRead =
              await c2.read(fc.flashcardsCasAssetStoreProvider).readBytes(clipAudioHash);
          expect(clipRead.valueOrNull, equals(clipBytes));

          // Flashcards, review state, mistake pool, and settings survived.
          final cardsRes = await c2
              .read(fc.flashcardRepositoryProvider)
              .loadCards(languageCode: 'en', statusFilter: srs.FlashcardStatusFilter.all);
          expect(cardsRes.isOk, isTrue);
          final cards = cardsRes.valueOrNull!;
          expect(cards.length, 2);
          final wordCard = cards.firstWhere((c) => c.card.id == wordCardId);
          expect(wordCard.isSourceDetached, isTrue);
          expect(wordCard.card.lapses, 1);
          final fcSettings = await c2.read(fc.flashcardSettingsProvider.future);
          expect(fcSettings.defaultViewMode, fc.FlashcardViewMode.list);
          expect(fcSettings.sidebarNetwork, isTrue);
          final mistakes = await c2
              .read(learningRecordPortProvider)
              .listDictationItems(StudyLibraryId.en, sourceKind: 'mistake');
          expect(mistakes.valueOrNull?.any((m) => m.sentenceText == 'Cold restart keeps records.'), isTrue);

          // Remaining global & per-library settings survived.
          final settings2 = c2.read(settingsPortProvider);
          expect((await settings2.loadOrCreateInstallId()).valueOrNull, installId);
          expect((await settings2.loadExitBehavior()).valueOrNull, SettingsExitBehavior.miniFloatingPlayer);
          expect((await settings2.loadShadowAutoCompare()).valueOrNull, isFalse);
          expect((await settings2.loadClipMaxDurationSec()).valueOrNull, 30);
          final shadow2 = (await settings2.loadShadowingConfig()).valueOrNull!;
          expect(shadow2.repeatCount, 3);
          expect(shadow2.preferredInputDeviceId, 'mic-1');
          expect(shadow2.preferredOutputDeviceId, 'spk-1');
          final dictCfg2 = (await settings2.loadDictationConfig('en')).valueOrNull!;
          expect(dictCfg2.batchSize, 7);
          expect(dictCfg2.defaultInputMode, 'fullSentence');

          // Global remote connection & encrypted credentials survived.
          final conn2 = (await c2.read(remoteConnectionStoreProvider).getConnection(webdavConnId)).valueOrNull;
          expect(conn2, isNotNull);
          expect(conn2!.lastBrowseDir, '/media/en');
          final creds2 = (await c2.read(remoteConnectionStoreProvider).loadCredentials(webdavConnId)).valueOrNull;
          expect(creds2?.username, 'alice');
          expect(creds2?.password, 'secret-password-123');

          // Global service provider secret, consent, & quota survived.
          final prov2 = (await c2.read(serviceProviderStoreProvider).getById(customProviderId)).valueOrNull;
          expect(prov2, isNotNull);
          expect(
            (await c2.read(serviceProviderStoreProvider).readSecretForInstance(prov2!)).valueOrNull,
            'subdl-secret-key-xyz',
          );
          expect(
            (await c2.read(serviceProviderStoreProvider).hasKeylessSubtitleConsent()).valueOrNull,
            isTrue,
          );
          final quota2 = (await c2.read(providerQuotaPortProvider).loadSnapshot(prov2)).valueOrNull;
          expect(quota2?.remaining, 41);

          // Level mirror matches authoritative profile.
          final mirrors = (await c2.read(globalStoragePortProvider).listLevelMirrors()).valueOrNull!;
          expect(mirrors.firstWhere((m) => m.languageCode == 'en').levelLabel, 'B2');
        } finally {
          await root2.dispose();
        }
      },
    );

    test(
      'isolates media, flashcards, dictation config, and vocab prefs across study library switch and cold restart while sharing global settings',
      () async {
        late String enMediaId;
        late String zhMediaId;
        late String webdavId;

        final root1 = await _openProdRoot(storageRoot);
        try {
          final c1 = root1.container;
          final settings1 = c1.read(settingsPortProvider);
          await settings1.saveThemeModeName('dark');
          await settings1.updateCefrLevel('en', CefrLevel.b2);
          final connRes = await c1.read(remoteConnectionStoreProvider).saveConnection(
                protocol: VfsProtocol.webdav,
                name: 'Shared Global WebDAV',
                endpointUrl: 'https://shared.example.test/dav',
              );
          expect(connRes.isOk, isTrue);
          webdavId = connRes.valueOrNull!.id;

          final enImport = await c1.read(importRepositoryProvider).importSingleMedia(
                filePath: sampleVideo.path,
                mediaType: 'video',
              );
          expect(enImport.isOk, isTrue);
          enMediaId = enImport.valueOrNull!;
          expect(
            (await c1.read(languageProfileServiceProvider)!.saveWordToFlashcard(
                  languageCode: 'en',
                  entry: const DictEntry(
                    lemma: 'anchor',
                    cefr: CefrLevel.b2,
                    ipaUk: '/ˈæŋ.kər/',
                    ipaUs: '/ˈæŋ.kɚ/',
                    pos: 'n.',
                    meaningZh: '锚',
                    meaningEn: 'a heavy object used to moor a ship',
                  ),
                ))
                .isOk,
            isTrue,
          );

          // Switch en -> zh via production switcher.
          final switchToZh = await c1
              .read(studyLibrarySwitcherProvider.notifier)
              .switchTo(StudyLibraryId.zh);
          expect(switchToZh.isOk, isTrue, reason: '${switchToZh.errorOrNull}');
          expect(c1.read(fc.flashcardActiveLanguageProvider), 'zh');

          // zh library starts empty and shares global WebDAV connection.
          expect(
            (await c1.read(libraryRepositoryProvider).loadLibraryEntries()).valueOrNull,
            isEmpty,
          );
          expect(
            (await c1.read(remoteConnectionStoreProvider).getConnection(webdavId)).valueOrNull,
            isNotNull,
          );
          expect(
            (await c1.read(fc.flashcardRepositoryProvider).loadCards(
                  languageCode: 'zh',
                  statusFilter: srs.FlashcardStatusFilter.all,
                ))
                .valueOrNull,
            isEmpty,
          );

          // Seed zh-only data.
          final zhImport = await c1.read(importRepositoryProvider).importSingleMedia(
                filePath: zhVideo.path,
                mediaType: 'video',
              );
          expect(zhImport.isOk, isTrue);
          zhMediaId = zhImport.valueOrNull!;
          expect(
            (await c1.read(languageProfileServiceProvider)!.saveWordToFlashcard(
                  languageCode: 'zh',
                  entry: const DictEntry(
                    lemma: '你好',
                    cefr: CefrLevel.a2,
                    ipaUk: '',
                    ipaUs: '',
                    pos: 'interj.',
                    meaningZh: 'hello',
                    meaningEn: 'hello',
                  ),
                ))
                .isOk,
            isTrue,
          );
          expect(
            (await c1.read(settingsPortProvider).saveDictationConfig(
                  'zh',
                  const DictationDeckSettings(batchSize: 5),
                ))
                .isOk,
            isTrue,
          );
          expect(
            (await c1.read(settingsPortProvider).saveVocabPrefs(
                  'zh',
                  const VocabRecognitionPrefs(
                    highlightUnfamiliar: false,
                    blindRevealUnfamiliarOnly: false,
                    autoAddToFlashcards: false,
                  ),
                ))
                .isOk,
            isTrue,
          );
        } finally {
          await root1.dispose();
        }

        // Cold restart reopens active library zh with zero en leakage.
        final root2 = await _openProdRoot(storageRoot);
        try {
          expect(root2.activeLibraryId, StudyLibraryId.zh);
          expect(root2.startupPrefs.themeMode, ThemeMode.dark);
          expect(root2.startupPrefs.vocabPrefs.highlightUnfamiliar, isFalse);

          final c2 = root2.container;
          expect(c2.read(fc.flashcardActiveLanguageProvider), 'zh');
          final zhEntries = (await c2.read(libraryRepositoryProvider).loadLibraryEntries()).valueOrNull!;
          expect(zhEntries.map((e) => e.id), <String>[zhMediaId]);
          final zhCards = (await c2.read(fc.flashcardRepositoryProvider).loadCards(
                languageCode: 'zh',
                statusFilter: srs.FlashcardStatusFilter.all,
              ))
              .valueOrNull!;
          expect(zhCards.map((c) => c.card.frontText), <String>['你好']);
          expect(
            (await c2.read(settingsPortProvider).loadDictationConfig('zh')).valueOrNull?.batchSize,
            5,
          );
          expect(
            (await c2.read(remoteConnectionStoreProvider).getConnection(webdavId)).valueOrNull,
            isNotNull,
          );

          // Switch back zh -> en and verify en data is intact & isolated.
          final switchToEn = await c2
              .read(studyLibrarySwitcherProvider.notifier)
              .switchTo(StudyLibraryId.en);
          expect(switchToEn.isOk, isTrue, reason: '${switchToEn.errorOrNull}');
          expect(c2.read(fc.flashcardActiveLanguageProvider), 'en');
          final enEntries = (await c2.read(libraryRepositoryProvider).loadLibraryEntries()).valueOrNull!;
          expect(enEntries.map((e) => e.id), <String>[enMediaId]);
          final enCards = (await c2.read(fc.flashcardRepositoryProvider).loadCards(
                languageCode: 'en',
                statusFilter: srs.FlashcardStatusFilter.all,
              ))
              .valueOrNull!;
          expect(enCards.map((c) => c.card.frontText), <String>['anchor']);
          expect(c2.read(activeCefrLevelProvider), CefrLevel.b2);

          // Unused libraries were never created.
          expect(File(p.join(storageRoot.path, 'study_es.sqlite')).existsSync(), isFalse);
          expect(File(p.join(storageRoot.path, 'study_ja.sqlite')).existsSync(), isFalse);
          expect(File(p.join(storageRoot.path, 'study_ko.sqlite')).existsSync(), isFalse);
        } finally {
          await root2.dispose();
        }
      },
    );

    test(
      'deleting a global remote connection marks imported media sourceUnavailable across restart without touching unopened libraries',
      () async {
        late String connId;
        late String remoteMediaId;

        final root1 = await _openProdRoot(storageRoot);
        try {
          final c1 = root1.container;
          final connRes = await c1.read(remoteConnectionStoreProvider).saveConnection(
                protocol: VfsProtocol.webdav,
                name: 'Temp WebDAV',
                endpointUrl: 'https://temp.example.test/dav',
              );
          expect(connRes.isOk, isTrue);
          connId = connRes.valueOrNull!.id;
          final importRes = await c1.read(importRepositoryProvider).importRemoteMedia(
                sourceScheme: 'webdav',
                sourceUri: 'https://temp.example.test/dav/ep1.mp4',
                title: 'Remote Ep1',
                mediaType: 'video',
                sourceConnId: connId,
              );
          expect(importRes.isOk, isTrue);
          remoteMediaId = importRes.valueOrNull!;

          expect(
            (await c1.read(remoteConnectionStoreProvider).deleteConnection(connId)).isOk,
            isTrue,
          );
          expect(File(p.join(storageRoot.path, 'study_zh.sqlite')).existsSync(), isFalse);
        } finally {
          await root1.dispose();
        }

        final root2 = await _openProdRoot(storageRoot);
        try {
          final entries = (await root2.container.read(libraryRepositoryProvider).loadLibraryEntries())
              .valueOrNull!;
          final item = entries.firstWhere((e) => e.id == remoteMediaId);
          expect(item.sourceStatus, MediaSourceStatus.sourceUnavailable);
        } finally {
          await root2.dispose();
        }
      },
    );

    test(
      'preserves inactive subtitle candidates across orphan sweep, reclaims removed candidate payloads, and cleans up on Smart Delete',
      () async {
        late String mediaId;
        late String candV1Id;
        late String candV2Id;
        late String v2Hash;
        late String smartTransPrimaryHash;

        final root1 = await _openProdRoot(storageRoot);
        try {
          final c1 = root1.container;
          // Use a video in a clean directory with no auto-discoverable sidecar SRT.
          final cleanDir = Directory(p.join(mediaDir.path, 'no_sidecar'));
          await cleanDir.create(recursive: true);
          final noSidecarVideo = File(p.join(cleanDir.path, 'plain.mp4'));
          await noSidecarVideo.writeAsBytes(const <int>[2, 4, 6, 8]);
          mediaId = (await c1.read(importRepositoryProvider).importSingleMedia(
                    filePath: noSidecarVideo.path,
                    mediaType: 'video',
                    durationMs: 9000,
                  ))
              .valueOrNull!;

          final subRepo = c1.read(echoSubtitleRepositoryProvider);
          expect(
            (await subRepo.bindLocalSubtitle(
              mediaId: mediaId,
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'en',
              bytes: Uint8List.fromList(
                utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nVersion one line.\n'),
              ),
              fileName: 'v1.en.srt',
            ))
                .isOk,
            isTrue,
          );
          final p1Info = (await subRepo.loadPrimaryBindingInfo(mediaId)).valueOrNull!;
          final v1Hash = p1Info.fileBlobHash!;

          expect(
            (await subRepo.bindLocalSubtitle(
              mediaId: mediaId,
              slot: SubtitleSlot.primaryTarget,
              languageCode: 'en',
              bytes: Uint8List.fromList(
                utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nVersion two line.\n'),
              ),
              fileName: 'v2.en.srt',
            ))
                .isOk,
            isTrue,
          );
          final p2Info = (await subRepo.loadPrimaryBindingInfo(mediaId)).valueOrNull!;
          v2Hash = p2Info.fileBlobHash!;
          smartTransPrimaryHash = v2Hash;

          final smartRes = await subRepo.bindSmartTranslationTrack(
            mediaId: mediaId,
            primaryBlobHash: smartTransPrimaryHash,
            targetLanguageCode: 'zh',
            translatedCues: const <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 1,
                startMs: 1000,
                endMs: 2000,
                text: '第二版译文。',
              ),
            ],
          );
          expect(smartRes.isOk, isTrue, reason: '${smartRes.errorOrNull}');

          final cands = (await subRepo.listSlotCandidates(
            mediaId: mediaId,
            slot: SubtitleSlot.primaryTarget,
          ))
              .valueOrNull!;
          expect(cands.length, 2);
          candV1Id = cands.firstWhere((c) => c.fileBlobHash == v1Hash).id;
          candV2Id = cands.firstWhere((c) => c.fileBlobHash == v2Hash).id;

          // Ownerless direct CAS putBytes must fail closed (ADR-0008).
          final ownerlessPut = await c1.read(libraryCasAssetStoreProvider).putBytes(
                bytes: _kSampleJpeg,
                mimeType: 'image/jpeg',
                extension: 'jpg',
              );
          expect(ownerlessPut.isErr, isTrue);
          expect(ownerlessPut.errorOrNull?.code, EchoErrorCode.invalidInput);

          // loadMediaOptions reads study_<lang>.sqlite cleanly.
          final mediaOpts = (await c1.read(settingsPortProvider).loadMediaOptions('en'))
              .valueOrNull!;
          expect(mediaOpts.map((m) => m.id), contains(mediaId));
        } finally {
          await root1.dispose();
        }

        // Cold restart + aggressive orphan sweep: BOTH v1 candidate and cached smart translation survive.
        final root2 = await _openProdRoot(storageRoot);
        try {
          final report = await root2.runPostFrameMaintenance(orphanMinAge: Duration.zero);
          expect(report.errors, isEmpty);

          final subRepo2 = root2.container.read(echoSubtitleRepositoryProvider);
          final cachedSmart = await subRepo2.loadCachedSmartTranslation(
            primaryBlobHash: smartTransPrimaryHash,
            targetLanguageCode: 'zh',
          );
          expect(cachedSmart.valueOrNull?.first.text, '第二版译文。');

          // Activate v1 candidate back.
          final activated = await subRepo2.activateSlotCandidate(
            mediaId: mediaId,
            slot: SubtitleSlot.primaryTarget,
            candidateId: candV1Id,
          );
          expect(activated.isOk, isTrue);
          expect(activated.valueOrNull?.cues.first.text, 'Version one line.');

          // Remove v2 candidate and confirm payload is reclaimed.
          final removed = await subRepo2.removeSlotCandidate(
            mediaId: mediaId,
            slot: SubtitleSlot.primaryTarget,
            candidateId: candV2Id,
          );
          expect(removed.isOk, isTrue);
          final v2Payload = await root2.container
              .read(subtitlePayloadStoreProvider)
              .readPayload(v2Hash);
          expect(v2Payload.valueOrNull, isNull);

          // Smart Delete with deleteWithRecords removes candidate settings & refs.
          final delRes = await root2.container
              .read(smartDeleteServiceProvider)
              .deleteMedia(
                mediaId: mediaId,
                mode: SmartDeleteMode.deleteWithRecords,
              );
          expect(delRes.isOk, isTrue);
          expect(await sampleVideo.exists(), isTrue);
        } finally {
          await root2.dispose();
        }

        final studyDb = await StudyLibraryDatabase.openFile(
          File(p.join(storageRoot.path, 'study_en.sqlite')),
        );
        try {
          expect(await studyDb.select(studyDb.studySubtitleBindings).get(), isEmpty);
          expect(await studyDb.select(studyDb.studyAssetBlobRefs).get(), isEmpty);
          expect(await studyDb.select(studyDb.studySubtitlePayloads).get(), isEmpty);
        } finally {
          await studyDb.close();
        }
      },
    );

    test(
      'storage maintenance clears TempCache and orphan files while preserving active CAS assets across restart',
      () async {
        late String activeCoverHash;
        late File tempFile;
        late File orphanFile;

        final root1 = await _openProdRoot(storageRoot);
        try {
          final c1 = root1.container;
          final seriesId = (await c1.read(importRepositoryProvider).createVirtualSeries(
                    title: 'Maint Show',
                    episodes: <SeriesEpisodeDraft>[
                      SeriesEpisodeDraft(
                        filePath: sampleVideo.path,
                        title: 'Ep1',
                        mediaType: 'video',
                      ),
                    ],
                    deferMetadataProbe: true,
                  ))
              .valueOrNull!;
          activeCoverHash = (await c1.read(seriesCoverLedgerReplacerProvider)!(
            containerId: seriesId,
            bytes: _kSampleJpeg,
            mimeType: 'image/jpeg',
            extension: 'jpg',
          ))
              .valueOrNull!;

          tempFile = File(p.join(storageRoot.path, 'TempCache', 'preview.tmp'));
          await tempFile.parent.create(recursive: true);
          await tempFile.writeAsBytes(const <int>[1, 2, 3, 4, 5]);

          orphanFile = File(
            p.join(
              storageRoot.path,
              'PersistentAssets',
              'en',
              'ff',
              '${'f' * 64}.jpg',
            ),
          );
          await orphanFile.parent.create(recursive: true);
          await orphanFile.writeAsBytes(const <int>[6, 7, 8, 9]);

          final maint = c1.read(settingsStorageMaintenancePortProvider);
          final stats = (await maint.inspectStorage()).valueOrNull!;
          expect(stats.tempCacheBytes, 5);
          expect(stats.persistentAssetBytes, _kSampleJpeg.length);

          final clean = (await maint.cleanCacheAndOrphans()).valueOrNull!;
          expect(clean.deletedTempBytes, 5);
          expect(clean.deletedOrphanCount, 1);
          expect(clean.preservedPersistentBytes, _kSampleJpeg.length);
          expect(await tempFile.exists(), isFalse);
          expect(await orphanFile.exists(), isFalse);
        } finally {
          await root1.dispose();
        }

        final root2 = await _openProdRoot(storageRoot);
        try {
          final cover = await root2.container
              .read(libraryCasAssetStoreProvider)
              .readBytes(activeCoverHash);
          expect(cover.valueOrNull, equals(_kSampleJpeg));
        } finally {
          await root2.dispose();
        }
      },
    );

    test(
      'preserves device key under concurrent secret/connection writes, rejects empty duplicate series, cleans smart_trans on candidate removal, and rejects missing IDs / corrupt installId',
      () async {
        late String connId;
        late String secretRef;
        late String v2Hash;
        late String candV2Id;

        final root1 = await _openProdRoot(storageRoot);
        try {
          final c1 = root1.container;
          // Concurrent first-time secret + remote connection encryption on a
          // fresh global.sqlite must share ONE vfs.device_key_v1.
          final results = await Future.wait<Object>(<Future<Object>>[
            root1.bundle.globalSecretStore.putSecret(
              plaintext: 'sk-concurrent-secret',
            ),
            c1.read(remoteConnectionStoreProvider).saveConnection(
                  protocol: VfsProtocol.webdav,
                  name: 'Concurrent DAV',
                  endpointUrl: 'https://concurrent.example.test/dav',
                  credentials: const VfsCredentials(
                    username: 'alice',
                    password: 'pw-concurrent',
                  ),
                ),
          ]);
          final secRes = results[0] as Result<String, EchoError>;
          final connRes = results[1] as Result<VfsConnectionConfig, EchoError>;
          expect(secRes.isOk, isTrue, reason: '${secRes.errorOrNull}');
          expect(connRes.isOk, isTrue, reason: '${connRes.errorOrNull}');
          secretRef = secRes.valueOrNull!;
          connId = connRes.valueOrNull!.id;

          // Missing-ID updates must return EchoErrorCode.notFound.
          expect(
            (await c1
                    .read(remoteConnectionStoreProvider)
                    .updateLastBrowseDir('missing-conn', '/a'))
                .errorOrNull
                ?.code,
            EchoErrorCode.notFound,
          );
          expect(
            (await c1
                    .read(fc.flashcardRepositoryProvider)
                    .editCardNote('missing-card', 'note'))
                .errorOrNull
                ?.code,
            EchoErrorCode.notFound,
          );
          expect(
            (await c1
                    .read(fc.flashcardRepositoryProvider)
                    .setArchived('missing-card', archived: true))
                .errorOrNull
                ?.code,
            EchoErrorCode.notFound,
          );

          // Duplicate-only createVirtualSeries must fail without leaving an empty container.
          final mediaId = (await c1
                  .read(importRepositoryProvider)
                  .importSingleMedia(
                    filePath: sampleVideo.path,
                    mediaType: 'video',
                    durationMs: 5000,
                  ))
              .valueOrNull!;
          final dupSeriesRes =
              await c1.read(importRepositoryProvider).createVirtualSeries(
                    title: 'All Dup Show',
                    episodes: <SeriesEpisodeDraft>[
                      SeriesEpisodeDraft(
                        filePath: sampleVideo.path,
                        title: 'Ep1',
                        mediaType: 'video',
                      ),
                    ],
                    deferMetadataProbe: true,
                  );
          expect(dupSeriesRes.errorOrNull?.code, EchoErrorCode.duplicatePath);
          final entries = (await c1
                  .read(libraryRepositoryProvider)
                  .loadLibraryEntries())
              .valueOrNull!;
          expect(entries.where((e) => e.isContainer), isEmpty);

          // Removing primary candidate releases its smart_trans ref and pointer.
          final subRepo = c1.read(echoSubtitleRepositoryProvider);
          await subRepo.bindLocalSubtitle(
            mediaId: mediaId,
            slot: SubtitleSlot.primaryTarget,
            languageCode: 'en',
            bytes: Uint8List.fromList(
              utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nTemp primary.\n'),
            ),
            fileName: 'temp.en.srt',
          );
          v2Hash = (await subRepo.loadPrimaryBindingInfo(mediaId))
              .valueOrNull!
              .fileBlobHash!;
          await subRepo.bindSmartTranslationTrack(
            mediaId: mediaId,
            primaryBlobHash: v2Hash,
            targetLanguageCode: 'zh',
            translatedCues: const <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 1,
                startMs: 1000,
                endMs: 2000,
                text: '临时译文。',
              ),
            ],
          );
          candV2Id = (await subRepo.listSlotCandidates(
            mediaId: mediaId,
            slot: SubtitleSlot.primaryTarget,
          ))
              .valueOrNull!
              .firstWhere((c) => c.fileBlobHash == v2Hash)
              .id;
          final secondaryCands = (await subRepo.listSlotCandidates(
            mediaId: mediaId,
            slot: SubtitleSlot.secondaryNative,
          ))
              .valueOrNull!;
          expect(
            (await subRepo.removeSlotCandidate(
              mediaId: mediaId,
              slot: SubtitleSlot.primaryTarget,
              candidateId: candV2Id,
            ))
                .isOk,
            isTrue,
          );
          for (final sec in secondaryCands) {
            expect(
              (await subRepo.removeSlotCandidate(
                mediaId: mediaId,
                slot: SubtitleSlot.secondaryNative,
                candidateId: sec.id,
              ))
                  .isOk,
              isTrue,
            );
          }
          expect(
            (await subRepo.loadCachedSmartTranslation(
              primaryBlobHash: v2Hash,
              targetLanguageCode: 'zh',
            ))
                .valueOrNull,
            isNull,
          );

          // Corrupt installId returns Err rather than throwing uncaught TypeError.
          await root1.bundle.globalStorage.setSetting('app.installId', '12345');
          final installRes =
              await c1.read(settingsPortProvider).loadOrCreateInstallId();
          expect(installRes.isErr, isTrue);

          // Bare providers must fail fast with UnboundPortError (zero in-memory fallback).
          final bare = ProviderContainer();
          addTearDown(bare.dispose);
          expect(
            () => bare.read(echoDatabaseProvider),
            throwsA(isA<UnboundPortError>()),
          );
          expect(
            () => bare.read(echoCasAssetStoreProvider),
            throwsA(isA<UnboundPortError>()),
          );

          // buildRootProviderOverrides with storageBundle and no database wires
          // all split-DB ports except composition-root backfiller/active-lang.
          expect(
            () => verifySplitDbCompositionRootPorts(root1.container),
            returnsNormally,
          );
          final splitOnly = ProviderContainer(
            overrides: buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
              storageBundle: root1.bundle,
              initialActiveLibraryId: StudyLibraryId.ja,
            ),
          );
          addTearDown(splitOnly.dispose);
          expect(splitOnly.read(settingsActiveLanguageProvider), 'ja');
          expect(splitOnly.read(fc.flashcardActiveLanguageProvider), 'ja');
          expect(
            () => verifySplitDbCompositionRootPorts(splitOnly),
            throwsA(isA<StateError>()),
          );
          final missingCoverLedger = ProviderContainer(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                  dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                storageBundle: root1.bundle,
                initialActiveLibraryId: StudyLibraryId.en,
              ),
              libraryMetadataBackfillerProvider.overrideWithValue(null),
              seriesCoverLedgerReplacerProvider.overrideWithValue(null),
            ],
          );
          addTearDown(missingCoverLedger.dispose);
          expect(
            () => verifySplitDbCompositionRootPorts(missingCoverLedger),
            throwsA(isA<StateError>()),
          );
          final broken = ProviderContainer(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                  dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                initialActiveLibraryId: StudyLibraryId.en,
              ),
              echoDatabaseProvider.overrideWith(
                (_) => throw StateError('disabled'),
              ),
            ],
          );
          addTearDown(broken.dispose);
          expect(
            () => verifySplitDbCompositionRootPorts(broken),
            throwsA(isA<StateError>()),
          );
        } finally {
          await root1.dispose();
        }

        final root2 = await _openProdRoot(storageRoot);
        try {
          expect(
            (await root2.bundle.globalSecretStore.getSecret(secretRef))
                .valueOrNull,
            'sk-concurrent-secret',
          );
          final creds = (await root2.container
                  .read(remoteConnectionStoreProvider)
                  .loadCredentials(connId))
              .valueOrNull!;
          expect(creds.username, 'alice');
          expect(creds.password, 'pw-concurrent');
        } finally {
          await root2.dispose();
        }

        // Verify outboundDnsLookup passed to bootstrapEchoCompositionRoot is
        // forwarded cleanly without touching EchoDatabase.
        final lookedUpHosts = <String>[];
        final dnsRoot = await bootstrapEchoCompositionRoot(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          storageRoot: storageRoot,
          mediaEngine: FakeMediaEngine(),
          playbackTransport: InMemoryPlaybackTransportPort(),
          hostOs: HostOperatingSystem.windows,
          hostFormFactor: DeviceFormFactor.desktop,
          animateDictationBreathing: false,
          outboundDnsLookup: (host) async {
            lookedUpHosts.add(host);
            return <InternetAddress>[InternetAddress.loopbackIPv4];
          },
        );
        try {
          final registry =
              dnsRoot.container.read(contentProviderRegistryProvider);
          final secretRef = (await dnsRoot.bundle.globalSecretStore
                  .putSecret(plaintext: 'test-dns-key'))
              .valueOrNull!;
          final echoSub = registry.build(
            ServiceProviderInstance(
              instanceId: 'dns_test_echo_sub',
              domain: ServiceDomains.subtitleSearch,
              typeId: ProviderTypeIds.echoHttpSubtitle,
              displayName: 'DNS Test Echo Sub',
              enabled: true,
              priority: 1,
              credentialRef: secretRef,
              config: const <String, Object?>{
                'baseUrl': 'https://dns-registry.example.test',
              },
              updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
            ),
          ) as SubtitleSearchProvider;
          final searchRes = await echoSub.search(
            const SubtitleSearchQuery(
              rawQuery: 'sample',
              language: 'en',
            ),
          );
          expect(searchRes.isErr, isTrue);
          expect(lookedUpHosts, contains('dns-registry.example.test'));

          final valRes = await dnsRoot.container
              .read(streamUrlValidatorProvider)
              .validate('https://dns-parity.example.test/sample.mp4');
          expect(valRes.isErr, isTrue);
          expect(lookedUpHosts, contains('dns-parity.example.test'));
        } finally {
          await dnsRoot.dispose();
        }
      },
    );
  });
}
