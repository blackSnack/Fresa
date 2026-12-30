import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/echo_app_test_bootstrap.dart';
import 'support/test_dictionary_port.dart';

Uint8List _srtBytes(String text) => Uint8List.fromList(utf8.encode(text));

Future<void> _seedMediaItem(
  EchoDatabase db, {
  required String id,
  required String title,
  required String sourceUri,
}) async {
  final now = DateTime.now().toUtc().millisecondsSinceEpoch;
  await db.into(db.mediaItems).insert(
        MediaItemsCompanion.insert(
          id: id,
          mediaType: 'video',
          title: title,
          sourceScheme: 'local',
          sourceUri: sourceUri,
          durationMs: const Value(30000),
          updatedAt: now,
        ),
      );
}

PlayerLaunchRequest _buildPlayerRequestFromSnapshot({
  required MediaDetailSnapshot detail,
  required EffectiveSubtitleSnapshot snap,
}) {
  return PlayerLaunchRequest(
    mediaId: detail.id,
    title: detail.title,
    sourceScheme: detail.sourceScheme,
    sourceUri: detail.sourceUri,
    primaryLanguageCode: snap.primaryLanguageCode,
    primarySlotLabel: snap.primarySlotLabel,
    secondarySlotLabel: snap.secondarySlotLabel,
    secondaryOffsetMs: snap.secondaryOffsetMs,
    primaryLanguageMatchStatus: snap.primaryLanguageMatchStatus,
    cues: snap.cues
        .map(
          (c) => PlayerCueItem(
            index: c.index,
            startMs: c.startMs,
            endMs: c.endMs,
            text: c.text,
            translation: c.translation,
          ),
        )
        .toList(growable: false),
  );
}

void main() {
  late EchoDatabase db;
  late Directory tempDir;
  late File dualVideo;
  late File secondaryOnlyVideo;
  late File jaVideo;

  setUp(() async {
    db = EchoDatabase.inMemory();
    tempDir = await Directory.systemTemp.createTemp('echo_snap_consistency_');
    dualVideo = File('${tempDir.path}${Platform.pathSeparator}dual.mp4');
    secondaryOnlyVideo =
        File('${tempDir.path}${Platform.pathSeparator}sec_only.mp4');
    jaVideo = File('${tempDir.path}${Platform.pathSeparator}ja.mp4');
    await dualVideo.writeAsBytes(const <int>[0, 1, 2, 3]);
    await secondaryOnlyVideo.writeAsBytes(const <int>[0, 1, 2, 3]);
    await jaVideo.writeAsBytes(const <int>[0, 1, 2, 3]);
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
      'root overrides bind library, dictation, and player to one SubtitleSnapshotPort and keep all 5 consumers cue- and ms-identical (#153)',
      () async {
    final bundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
    addTearDown(bundle.closeAll);
    final container = ProviderContainer(
      overrides: buildRootProviderOverrides(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        database: db,
        storageBundle: bundle,
        storageRoot: tempDir,
        initialActiveLibraryId: StudyLibraryId.en,
        initialCefrLevel: CefrLevel.b1,
        mediaEngine: FakeMediaEngine(),
        seedBundledDemo: false,
        animateDictationBreathing: false,
      ),
    );
    addTearDown(container.dispose);

    final sharedPort = container.read(echoSubtitleSnapshotPortProvider);
    expect(
      identical(container.read(librarySubtitleSnapshotPortProvider), sharedPort),
      isTrue,
    );
    expect(
      identical(
        container.read(dictationSubtitleSnapshotPortProvider),
        sharedPort,
      ),
      isTrue,
    );
    expect(
      identical(container.read(playerSubtitleSnapshotPortProvider), sharedPort),
      isTrue,
    );
    expect(container.read(playerActiveLibraryIdProvider), StudyLibraryId.en);

    // Media A: dual track + pre-offset raw patch + independent primary/secondary offsets.
    // Import into study_en.sqlite first so DictationScheduler (pure per-library ports)
    // resolves the exact same media ID against sharedPort.
    final dualMediaRes = await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'Dual Patched Video',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: dualVideo.path,
      ),
    );
    expect(dualMediaRes.isOk, isTrue);
    final dualMediaId = dualMediaRes.valueOrNull!.id;
    expect(
      (await bundle.mediaLibrary.saveSubtitleBinding(
        StudyLibraryId.en,
        SubtitleBindingRecord(
          id: 'sb-dual-mirror',
          mediaId: dualMediaId,
          slot: SubtitleSlot.primaryTarget,
          originType: 'local_file',
          languageCode: 'en',
          fileBlobHash: 'b' * 64,
          updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
        ),
        payload: SubtitlePayloadRecord(
          sha256: 'b' * 64,
          payloadJson:
              '[{"index":0,"startMs":1000,"endMs":3000,"text":"Original first line."}]',
          byteSize: 70,
          createdAt: DateTime.now().toUtc().millisecondsSinceEpoch,
          updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
        ),
      ))
          .isOk,
      isTrue,
    );
    await _seedMediaItem(
      db,
      id: dualMediaId,
      title: 'Dual Patched Video',
      sourceUri: dualVideo.path,
    );
    // Media B: secondary-only track.
    await _seedMediaItem(
      db,
      id: 'media_secondary_only',
      title: 'Secondary Only Video',
      sourceUri: secondaryOnlyVideo.path,
    );
    // Media C: Japanese primary subtitle inside English study library (mismatch).
    await _seedMediaItem(
      db,
      id: 'media_ja_in_en',
      title: 'Japanese In English',
      sourceUri: jaVideo.path,
    );

    final subRepo = DriftSubtitleRepository(db: db);

    final dualBindRes = await subRepo.bindLocalSubtitle(
      mediaId: dualMediaId,
      slot: SubtitleSlot.primaryTarget,
      languageCode: 'en',
      bytes: _srtBytes(
        '1\n00:00:01,000 --> 00:00:03,000\nOriginal first line.\n\n'
        '2\n00:00:04,000 --> 00:00:06,000\nSecond line.\n',
      ),
      fileName: 'dual_en.srt',
    );
    expect(dualBindRes.isOk, isTrue);
    final primaryBindingId = dualBindRes.valueOrNull!.primaryBindingId!;

    final dualSecRes = await subRepo.bindLocalSubtitle(
      mediaId: dualMediaId,
      slot: SubtitleSlot.secondaryNative,
      languageCode: 'zh',
      bytes: _srtBytes(
        '1\n00:00:01,500 --> 00:00:03,500\n原始第一句\n\n'
        '2\n00:00:04,300 --> 00:00:06,300\n第二句\n',
      ),
      fileName: 'dual_zh.srt',
    );
    expect(dualSecRes.isOk, isTrue);

    // Non-destructive patch anchored to raw pre-offset cue 0 timestamps.
    final patchRes = await sharedPort.saveCuePatch(
      StudyLibraryId.en,
      bindingId: primaryBindingId,
      cueIndex: 0,
      startMs: 1200,
      endMs: 3200,
      editedText: 'Patched first line.',
    );
    expect(patchRes.isOk, isTrue);

    expect(
      (await subRepo.updateTrackOffset(
        mediaId: dualMediaId,
        slot: SubtitleSlot.primaryTarget,
        offsetMs: 500,
      ))
          .isOk,
      isTrue,
    );
    expect(
      (await subRepo.updateTrackOffset(
        mediaId: dualMediaId,
        slot: SubtitleSlot.secondaryNative,
        offsetMs: 200,
      ))
          .isOk,
      isTrue,
    );

    // Secondary-only media item.
    expect(
      (await subRepo.bindLocalSubtitle(
        mediaId: 'media_secondary_only',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: _srtBytes('1\n00:00:01,000 --> 00:00:02,500\n只有副字幕\n'),
        fileName: 'sec_only_zh.srt',
      ))
          .isOk,
      isTrue,
    );
    expect(
      (await subRepo.updateTrackOffset(
        mediaId: 'media_secondary_only',
        slot: SubtitleSlot.secondaryNative,
        offsetMs: 300,
      ))
          .isOk,
      isTrue,
    );

    // Mismatched language media item (`ja` primary inside `en` study library).
    expect(
      (await subRepo.bindLocalSubtitle(
        mediaId: 'media_ja_in_en',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'ja',
        bytes: _srtBytes('1\n00:00:01,000 --> 00:00:03,000\nこんにちは世界\n'),
        fileName: 'jp.srt',
      ))
          .isOk,
      isTrue,
    );

    // --- Consumer Check for Media A (dual patched + offsets) ---
    final snapRes = await sharedPort.loadEffectiveSnapshot(
      StudyLibraryId.en,
      dualMediaId,
      cefrLevel: 'B1',
    );
    expect(snapRes.isOk, isTrue);
    final snap = snapRes.valueOrNull!;
    expect(snap.primaryLanguageMatchStatus, SubtitleLanguageMatchStatus.matched);
    expect(snap.secondaryOffsetMs, 200);
    expect(snap.primarySlotLabel, '主字幕 · en');
    expect(snap.secondarySlotLabel, '副字幕 · zh');
    expect(snap.cues, hasLength(2));
    // Raw patch 1200..3200 shifted by primary offset +500 => 1700..3700.
    expect(snap.cues[0].startMs, 1700);
    expect(snap.cues[0].endMs, 3700);
    expect(snap.cues[0].text, 'Patched first line.');
    expect(snap.cues[0].translation, '原始第一句');
    expect(snap.cues[1].startMs, 4500);
    expect(snap.cues[1].endMs, 6500);
    expect(snap.cues[1].text, 'Second line.');
    expect(snap.cues[1].translation, '第二句');

    // 1. LibraryRepository.loadMediaDetail
    final libraryDetail = (await container
            .read(libraryRepositoryProvider)
            .loadMediaDetail(dualMediaId))
        .valueOrNull!;
    expect(libraryDetail.primaryLanguageMatchStatus, snap.primaryLanguageMatchStatus);
    expect(libraryDetail.isPrimaryLanguageMismatch, isFalse);
    expect(
      libraryDetail.cues
          .map((c) => (c.index, c.startMs, c.endMs, c.text, c.translation))
          .toList(),
      snap.cues
          .map((c) => (c.index, c.startMs, c.endMs, c.text, c.translation))
          .toList(),
    );

    // 2. Normal player launch request + 3. Fullscreen player + 4. Single-cue study
    //    + 5. Magnetic clipper (all read from intensivePlayerControllerProvider).
    final launchReq = _buildPlayerRequestFromSnapshot(
      detail: libraryDetail,
      snap: snap,
    );
    expect(launchReq.secondarySlotLabel, '副字幕 · zh');
    expect(launchReq.secondaryOffsetMs, 200);
    expect(launchReq.isPrimaryLanguageMismatch, isFalse);

    final playerSub = container.listen(
      intensivePlayerControllerProvider(launchReq),
      (_, __) {},
    );
    addTearDown(playerSub.close);
    final playerState = container.read(
      intensivePlayerControllerProvider(launchReq),
    );
    final fullscreenCues = playerState.launchRequest.cues;
    final clipperCues = playerState.launchRequest.cues;
    final studyCue = playerState.activeCue!;

    for (final list in <List<PlayerCueItem>>[
      launchReq.cues,
      fullscreenCues,
      clipperCues,
    ]) {
      expect(
        list
            .map((c) => (c.index, c.startMs, c.endMs, c.text, c.translation))
            .toList(),
        snap.cues
            .map((c) => (c.index, c.startMs, c.endMs, c.text, c.translation))
            .toList(),
      );
    }
    expect(studyCue.index, snap.cues.first.index);
    expect(studyCue.startMs, snap.cues.first.startMs);
    expect(studyCue.endMs, snap.cues.first.endMs);
    expect(studyCue.text, snap.cues.first.text);
    expect(studyCue.translation, snap.cues.first.translation);

    // 6. DictationScheduler.scheduleBatch
    final scheduler = container.read(dictationSchedulerProvider);
    final saveCfgRes = await scheduler.saveConfig(
      'en',
      const DictationDeckConfig(
        batchSize: 0,
        enableClipsAndFavorites: false,
        enableIntensiveCues: true,
        enableMistakePool: false,
      ),
    );
    expect(saveCfgRes.isOk, isTrue);

    final batchRes = await scheduler.scheduleBatch('en', cefrLevel: 'B1');
    expect(batchRes.isOk, isTrue);
    final batch = batchRes.valueOrNull!;
    final dualDictationItems =
        batch.where((i) => i.mediaId == dualMediaId).toList();
    expect(
      dualDictationItems.map((i) => (i.sentenceText, i.translationText)).toList(),
      snap.cues.map((c) => (c.text, c.translation)).toList(),
    );

    // --- Secondary-only media item ---
    final secSnap = (await sharedPort.loadEffectiveSnapshot(
      StudyLibraryId.en,
      'media_secondary_only',
      cefrLevel: 'B1',
    ))
        .valueOrNull!;
    expect(secSnap.isSecondaryOnly, isTrue);
    expect(secSnap.primarySlotLabel, '未绑定主字幕');
    expect(secSnap.secondarySlotLabel, '副字幕 · zh');
    expect(secSnap.secondaryOffsetMs, 300);
    expect(secSnap.cues, hasLength(1));
    expect(secSnap.cues.single.startMs, 1300);
    expect(secSnap.cues.single.endMs, 2800);
    expect(secSnap.cues.single.text, '只有副字幕');
    expect(secSnap.cues.single.translation, isEmpty);

    final secDetail = (await container
            .read(libraryRepositoryProvider)
            .loadMediaDetail('media_secondary_only'))
        .valueOrNull!;
    expect(
      secDetail.cues
          .map((c) => (c.index, c.startMs, c.endMs, c.text, c.translation))
          .toList(),
      secSnap.cues
          .map((c) => (c.index, c.startMs, c.endMs, c.text, c.translation))
          .toList(),
    );
    expect(
      batch.where((i) => i.mediaId == 'media_secondary_only'),
      isEmpty,
    );

    // --- Cross-language mismatch (`ja` in `en`) ---
    final jaSnap = (await sharedPort.loadEffectiveSnapshot(
      StudyLibraryId.en,
      'media_ja_in_en',
      cefrLevel: 'B1',
    ))
        .valueOrNull!;
    expect(jaSnap.isPrimaryLanguageMismatch, isTrue);
    expect(jaSnap.primaryLanguageMatchStatus, SubtitleLanguageMatchStatus.mismatch);

    final jaDetail = (await container
            .read(libraryRepositoryProvider)
            .loadMediaDetail('media_ja_in_en'))
        .valueOrNull!;
    expect(jaDetail.isPrimaryLanguageMismatch, isTrue);

    final jaLaunchReq = _buildPlayerRequestFromSnapshot(
      detail: jaDetail,
      snap: jaSnap,
    );
    expect(jaLaunchReq.isPrimaryLanguageMismatch, isTrue);
    expect(
      batch.where((i) => i.mediaId == 'media_ja_in_en'),
      isEmpty,
    );
  });

  testWidgets(
      'EchoShell opens player from PlayerSubtitleSnapshotPort with patched cues and mismatch metadata (#153)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _seedMediaItem(
      db,
      id: 'shell_ja_media',
      title: 'Shell JA Mismatch',
      sourceUri: jaVideo.path,
    );
    final subRepo = DriftSubtitleRepository(db: db);
    final bindRes = await subRepo.bindLocalSubtitle(
      mediaId: 'shell_ja_media',
      slot: SubtitleSlot.primaryTarget,
      languageCode: 'ja',
      bytes: _srtBytes('1\n00:00:01,000 --> 00:00:03,000\n元の文\n'),
      fileName: 'shell_ja.srt',
    );
    expect(bindRes.isOk, isTrue);
    final bindingId = bindRes.valueOrNull!.primaryBindingId!;
    expect(
      (await subRepo.saveCuePatch(
        StudyLibraryId.en,
        bindingId: bindingId,
        cueIndex: 0,
        startMs: 1100,
        endMs: 3100,
        editedText: 'パッチ済みの文',
      ))
          .isOk,
      isTrue,
    );
    expect(
      (await subRepo.updateTrackOffset(
        mediaId: 'shell_ja_media',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: 400,
      ))
          .isOk,
      isTrue,
    );

    final bundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
    addTearDown(bundle.closeAll);
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildEchoAppTestOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          database: db,
          storageBundle: bundle,
          storageRoot: tempDir,
          initialActiveLibraryId: StudyLibraryId.en,
          initialCefrLevel: CefrLevel.b1,
          mediaEngine: FakeMediaEngine(duration: const Duration(seconds: 30)),
          seedBundledDemo: false,
          animateDictationBreathing: false,
        ),
        child: const EchoApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Shell JA Mismatch'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
    await tester.pumpAndSettle();

    final playerFinder = find.byType(IntensivePlayerView);
    expect(playerFinder, findsOneWidget);
    final playerWidget = tester.widget<IntensivePlayerView>(playerFinder);
    final req = playerWidget.request;
    expect(req.isPrimaryLanguageMismatch, isTrue);
    expect(req.primaryLanguageCode, 'ja');
    expect(req.primarySlotLabel, '主字幕 · ja');
    expect(req.cues, hasLength(1));
    expect(req.cues.single.startMs, 1500);
    expect(req.cues.single.endMs, 3500);
    expect(req.cues.single.text, 'パッチ済みの文');
  });
}
