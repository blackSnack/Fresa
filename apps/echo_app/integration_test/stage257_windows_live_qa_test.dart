import 'dart:io';
import 'dart:ui' as ui;

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/adapters/media_kit_cas_backend.dart';
import 'package:echo_app/src/cas_audio_player.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:echo_app/src/platform_audio_session.dart';
import 'package:echo_app/src/platform_pronunciation_speaker.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_import/feature_import.dart'
    hide LocalMediaScanner, NaturalSort;
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../test/support/echo_app_test_bootstrap.dart';

const String _kBaseEnLexiconAssetPath = 'assets/dict/en_base_lexicon.sqlite';
const String _kIsolatedOctanoveAssetPath =
    'assets/dict/isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv';
const String _kIsolatedOctanoveRelPath =
    'isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv';
const String _kDemoAssetPath = 'assets/demo/demo_sprite_fright.mp4';
const String _kDemoEnSrtAssetPath = 'assets/demo/demo_sprite_fright_en.srt';
const String _kDemoZhSrtAssetPath = 'assets/demo/demo_sprite_fright_zh.srt';

const String _kFixtureRootDefine = String.fromEnvironment('ECHO_FIXTURE_ROOT');
const String _kScreenshotDirDefine =
    String.fromEnvironment('ECHO_SCREENSHOT_DIR');

String _joinPath(String base, String part1, [String? part2]) {
  final sep = Platform.pathSeparator;
  final first = base.endsWith(sep) || base.endsWith('/')
      ? '$base$part1'
      : '$base$sep$part1';
  if (part2 == null) return first;
  return '$first$sep$part2';
}

String _stemOf(String fileName) {
  final idx = fileName.lastIndexOf('.');
  return idx > 0 ? fileName.substring(0, idx) : fileName;
}

Directory _resolveFixtureRoot() {
  final defined = _kFixtureRootDefine.trim();
  if (defined.isNotEmpty) {
    return Directory(defined);
  }
  final env = Platform.environment['ECHO_FIXTURE_ROOT']?.trim() ?? '';
  if (env.isNotEmpty) {
    return Directory(env);
  }
  final cwd = Directory.current;
  final candidates = <Directory>[
    Directory(_joinPath(cwd.path, 'build', 'test_fixtures')),
    Directory(_joinPath(cwd.parent.parent.path, 'build', 'test_fixtures')),
  ];
  for (final candidate in candidates) {
    if (candidate.existsSync()) {
      return candidate;
    }
  }
  return candidates.first;
}

Directory _resolveScreenshotDir() {
  final defined = _kScreenshotDirDefine.trim();
  if (defined.isNotEmpty) {
    return Directory(defined);
  }
  final env = Platform.environment['ECHO_SCREENSHOT_DIR']?.trim() ?? '';
  if (env.isNotEmpty) {
    return Directory(env);
  }
  return Directory(
      _joinPath(Directory.current.path, 'build', 'qa_screenshots'));
}

({File sourceFile, String mediaType}) _resolveCaseEMedia(
  Directory fixtureRoot,
) {
  final mp4 = File(
    _joinPath(fixtureRoot.path, 'CaseE_AudioSmartDelete', 'podcast_source.mp4'),
  );
  if (mp4.existsSync()) {
    return (sourceFile: mp4, mediaType: 'video');
  }
  final m4a = File(
    _joinPath(
      fixtureRoot.path,
      'CaseE_AudioSmartDelete',
      'podcast_dialogue.m4a',
    ),
  );
  return (sourceFile: m4a, mediaType: 'audio');
}

void _assertScenarioFixturesProvisioned(Directory fixtureRoot) {
  const instructions = 'Provision Case A-E scenario fixtures first via:\n'
      '  powershell -ExecutionPolicy Bypass -File tool/fixtures/fetch_scenario_fixtures.ps1 -OutputDir build/test_fixtures\n'
      'or synthesize synced local fixtures via:\n'
      '  powershell -ExecutionPolicy Bypass -File tool/fixtures/build_synced_fixtures.ps1 -OutputRoot build/test_fixtures\n'
      'and pass --dart-define=ECHO_FIXTURE_ROOT=<dir> (or set ECHO_FIXTURE_ROOT).';

  if (!fixtureRoot.existsSync()) {
    fail(
      'PRECONDITION NOT MET: External scenario fixture directory not found at '
      '"${fixtureRoot.path}".\n$instructions',
    );
  }

  final requiredPaths = <String>[
    _joinPath(fixtureRoot.path, 'CaseA_Bilingual', 'dialogue_short.mp4'),
    _joinPath(fixtureRoot.path, 'CaseA_Bilingual', 'dialogue.en.srt'),
    _joinPath(fixtureRoot.path, 'CaseA_Bilingual', 'dialogue.zh.srt'),
    _joinPath(
      fixtureRoot.path,
      'CaseB_NoSubtitles',
      'dialogue_no_subtitles.mp4',
    ),
    _joinPath(
      fixtureRoot.path,
      'CaseC_MultiFormatDirtySubtitles',
      'effects_bilingual.ass',
    ),
    _joinPath(
      fixtureRoot.path,
      'CaseC_MultiFormatDirtySubtitles',
      'styled.vtt',
    ),
    _joinPath(
      fixtureRoot.path,
      'CaseC_MultiFormatDirtySubtitles',
      'timed.lrc',
    ),
    _joinPath(
      fixtureRoot.path,
      'CaseC_MultiFormatDirtySubtitles',
      'gbk.srt',
    ),
    _joinPath(
      fixtureRoot.path,
      'CaseC_MultiFormatDirtySubtitles',
      'shift_jis.srt',
    ),
    _joinPath(fixtureRoot.path, 'CaseD_SeriesNaturalSort', 'Ep1.mp4'),
    _joinPath(fixtureRoot.path, 'CaseD_SeriesNaturalSort', 'Ep2.mp4'),
    _joinPath(fixtureRoot.path, 'CaseD_SeriesNaturalSort', 'Ep10.mp4'),
    _joinPath(fixtureRoot.path, 'CaseE_AudioSmartDelete', 'podcast.en.srt'),
  ];

  final missing = <String>[
    for (final path in requiredPaths)
      if (!File(path).existsSync()) path,
  ];
  final caseEMedia = _resolveCaseEMedia(fixtureRoot);
  if (!caseEMedia.sourceFile.existsSync()) {
    missing.add(
      _joinPath(
        fixtureRoot.path,
        'CaseE_AudioSmartDelete',
        'podcast_source.mp4 (or podcast_dialogue.m4a)',
      ),
    );
  }
  if (missing.isNotEmpty) {
    fail(
      'PRECONDITION NOT MET: Scenario fixture root "${fixtureRoot.path}" is '
      'missing required files:\n  - ${missing.join('\n  - ')}\n$instructions',
    );
  }
}

Future<SqliteBaseEnLexiconBackend> _loadBundledBaseEnLexicon(
  Directory workDir,
) async {
  final dictFile = File(_joinPath(workDir.path, 'en_base_lexicon.sqlite'));
  final data = await rootBundle.load(_kBaseEnLexiconAssetPath);
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final tmpFile = File('${dictFile.path}.${UuidV4.generate()}.tmp');
  try {
    await tmpFile.writeAsBytes(bytes, flush: true);
    await tmpFile.rename(dictFile.path);
  } catch (_) {
    if (await tmpFile.exists()) {
      await tmpFile.delete();
    }
    rethrow;
  }

  String? octanovePath;
  try {
    final sep = Platform.pathSeparator;
    final targetFile = File(
      _joinPath(workDir.path, _kIsolatedOctanoveRelPath.replaceAll('/', sep)),
    );
    final overlayData = await rootBundle.load(_kIsolatedOctanoveAssetPath);
    final overlayBytes = overlayData.buffer.asUint8List(
      overlayData.offsetInBytes,
      overlayData.lengthInBytes,
    );
    if (!await targetFile.parent.exists()) {
      await targetFile.parent.create(recursive: true);
    }
    await targetFile.writeAsBytes(overlayBytes, flush: true);
    octanovePath = targetFile.path;
  } catch (_) {
    octanovePath = null;
  }

  return openBaseEnLexiconFile(
    dictFile.path,
    isolatedOctanoveCsvPath: octanovePath,
  );
}

Future<Uint8List> _loadAssetBytes(String assetPath) async {
  final data = await rootBundle.load(assetPath);
  return Uint8List.fromList(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
}

Future<void> _pumpFrames(
  WidgetTester tester, {
  int count = 6,
  Duration step = const Duration(milliseconds: 60),
}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(step);
  }
}

/// Pumps until [finder] resolves; split-DB detail reloads after player exit
/// complete on asynchronous event-loop work rather than synchronously.
Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxPumps = 120,
  Duration step = const Duration(milliseconds: 50),
}) async {
  for (var i = 0; i < maxPumps && finder.evaluate().isEmpty; i++) {
    await tester.pump(step);
  }
  expect(finder, findsOneWidget);
}

/// Pumps frames while awaiting a split-port future.
///
/// Pre-UI seeding imports invoke the real headless media_kit metadata probe,
/// whose `VideoController` creates its native texture from a post-frame
/// callback. A plain `await` before `pumpWidget` never runs that callback, so
/// keep pumping until the import/series future completes or fails.
Future<T> _pumpUntilDone<T>(
  WidgetTester tester,
  Future<T> future, {
  int maxPumps = 1200,
  Duration step = const Duration(milliseconds: 50),
}) async {
  var done = false;
  late T value;
  Object? error;
  StackTrace? stack;
  future.then<void>(
    (v) {
      value = v;
      done = true;
    },
    onError: (Object e, StackTrace s) {
      error = e;
      stack = s;
      done = true;
    },
  ).ignore();
  for (var i = 0; i < maxPumps && !done; i++) {
    await tester.pump(step);
  }
  if (!done) {
    throw StateError('Future did not complete after $maxPumps pumps');
  }
  if (error != null) {
    Error.throwWithStackTrace(error!, stack!);
  }
  return value;
}

Future<void> _captureScreenshot(
  WidgetTester tester,
  GlobalKey boundaryKey,
  Directory screenshotDir,
  String fileName,
) async {
  await _pumpFrames(tester, count: 6, step: const Duration(milliseconds: 50));
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1.0);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      throw StateError('Failed to encode screenshot $fileName');
    }
    final outFile = File(_joinPath(screenshotDir.path, fileName));
    outFile.writeAsBytesSync(bytes.buffer.asUint8List(), flush: true);
    expect(outFile.existsSync(), isTrue);
    expect(outFile.lengthSync(), greaterThan(0));
  } finally {
    image.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  late Directory tempDir;
  late Directory storageRoot;
  late Directory screenshotDir;
  EchoCompositionRoot? root;
  SqliteBaseEnLexiconBackend? baseEnLexicon;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_stage257_live_qa_');
    storageRoot = Directory(_joinPath(tempDir.path, 'storage'))
      ..createSync(recursive: true);
    final resolvedShots = _resolveScreenshotDir();
    screenshotDir = resolvedShots;
    if (!screenshotDir.existsSync()) {
      screenshotDir.createSync(recursive: true);
    }
    root = null;
    baseEnLexicon = null;
  });

  tearDown(() async {
    final activeRoot = root;
    root = null;
    if (activeRoot != null) {
      await activeRoot.dispose();
    }
    final activeLexicon = baseEnLexicon;
    baseEnLexicon = null;
    if (activeLexicon != null) {
      try {
        activeLexicon.close();
      } catch (_) {}
    }
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  testWidgets(
    'Windows real hardware audio/TTS/extractor + Case A-E + 3 skins Visual QA (split storageBundle)',
    (tester) async {
      final fixtureRoot = _resolveFixtureRoot();
      _assertScenarioFixturesProvisioned(fixtureRoot);

      // -----------------------------------------------------------------------
      // 0. Bootstrap Pure Split-DB Composition Root (global.sqlite + study_en.sqlite)
      // -----------------------------------------------------------------------
      final lexiconWorkDir = Directory(_joinPath(tempDir.path, 'lexicon'))
        ..createSync(recursive: true);
      baseEnLexicon = await _loadBundledBaseEnLexicon(lexiconWorkDir);
      final hostIdentity = await resolveLiveHostDeviceIdentity();
      root = await bootstrapEchoCompositionRoot(
        storageRoot: storageRoot,
        baseEnLexicon: baseEnLexicon,
        hostOs: hostIdentity.hostOs,
        hostFormFactor: hostIdentity.hostFormFactor,
        animateDictationBreathing: false,
      );
      final compositionRoot = root!;
      final container = compositionRoot.container;
      final bundle = compositionRoot.bundle;

      expect(compositionRoot.activeLibraryId, StudyLibraryId.en);
      expect(bundle.paths.globalDbFile.existsSync(), isTrue);
      expect(bundle.paths.studyDbFile(StudyLibraryId.en).existsSync(), isTrue);
      expect(
        () => container.read(echoDatabaseProvider),
        throwsA(isA<StateError>()),
        reason: 'Legacy EchoDatabase must be disabled in split-DB live QA.',
      );

      // -----------------------------------------------------------------------
      // 1. Real Windows Native Bridges (ZERO Fake/Stub): SAPI5, MF M4A, CAS, WASAPI
      // -----------------------------------------------------------------------
      final speaker = PlatformPronunciationSpeaker();
      final ukSpeak = await speaker.speak(
        'cartographer',
        accent: PronunciationAccent.uk,
      );
      expect(ukSpeak.isOk, isTrue, reason: 'Windows SAPI UK speak failed');
      final usSpeak = await speaker.speak(
        'cartographer',
        accent: PronunciationAccent.us,
      );
      expect(usSpeak.isOk, isTrue, reason: 'Windows SAPI US speak failed');
      await speaker.stop();

      final caseAMp4 = File(
        _joinPath(fixtureRoot.path, 'CaseA_Bilingual', 'dialogue_short.mp4'),
      );
      expect(caseAMp4.existsSync(), isTrue);

      final extractor = PlatformAudioExtractor(
        tempDirectory: Directory(_joinPath(storageRoot.path, 'TempCache')),
      );
      final extractRes = await extractor.extractClip(
        sourceUri: caseAMp4.path,
        startMs: 1000,
        endMs: 4500,
      );
      expect(
        extractRes.isOk,
        isTrue,
        reason: 'Windows MediaFoundation clip extraction failed: '
            '${extractRes.errorOrNull?.message}',
      );
      final realExtracted = extractRes.valueOrNull!;
      expect(
        AudioContainerValidator.isValidMp4FtypHeader(realExtracted.m4aBytes),
        isTrue,
      );
      expect(realExtracted.m4aBytes.length, greaterThan(4096));
      expect(realExtracted.m4aBytes.length, lessThan(120 * 1024));

      final casPlayer = CasAudioBytesPlayer(
        storageRoot: storageRoot,
        backendFactory: MediaKitCasPlaybackBackend.create,
      );
      await casPlayer.playBytes(realExtracted.m4aBytes, 1.0);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await casPlayer.playBytes(realExtracted.m4aBytes, 0.8);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await casPlayer.dispose();

      final audioBridge = MethodChannelAudioSessionBridge();
      addTearDown(audioBridge.dispose);
      final audioDevicesRes = await audioBridge.listAudioDevices();
      expect(audioDevicesRes.isOk, isTrue);
      expect(audioDevicesRes.valueOrNull, isA<List<AudioDeviceInfo>>());

      // -----------------------------------------------------------------------
      // 2. Real Scenario Cases A-E Seeded Strictly Through Split storageBundle
      // -----------------------------------------------------------------------
      final importRepo = container.read(importRepositoryProvider);
      final subRepo = container.read(echoSubtitleRepositoryProvider);
      final clipUseCase = container.read(clipUseCaseProvider)!;
      final smartDelete = container.read(smartDeleteServiceProvider);

      // Case A: Bilingual sidecar import
      final caseAEnSrt = File(
        _joinPath(fixtureRoot.path, 'CaseA_Bilingual', 'dialogue.en.srt'),
      );
      final caseAZhSrt = File(
        _joinPath(fixtureRoot.path, 'CaseA_Bilingual', 'dialogue.zh.srt'),
      );
      // Establish a render root so headless probe post-frame callbacks can run.
      await tester.pumpWidget(const SizedBox.shrink());
      final caseARes = await _pumpUntilDone(
        tester,
        importRepo.importSingleMedia(
          filePath: caseAMp4.path,
          mediaType: 'video',
          sidecarSubtitlePath: caseAEnSrt.path,
          companionSubtitlePaths: <String>[caseAZhSrt.path],
          durationMs: 120000,
        ),
      );
      expect(caseARes.isOk, isTrue);
      final caseAMediaId = caseARes.valueOrNull!;
      final caseAZhTrack = await subRepo.bindLocalSubtitle(
        mediaId: caseAMediaId,
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: caseAZhSrt.readAsBytesSync(),
        fileName: 'dialogue.zh.srt',
      );
      expect(caseAZhTrack.isOk, isTrue);
      final caseATracks = await subRepo.loadAlignedTrack(caseAMediaId);
      expect(caseATracks.valueOrNull!.primaryBindingId, isNotNull);
      expect(caseATracks.valueOrNull!.cues, isNotEmpty);

      // Case B: Video with no subtitles
      final caseBMp4 = File(
        _joinPath(
          fixtureRoot.path,
          'CaseB_NoSubtitles',
          'dialogue_no_subtitles.mp4',
        ),
      );
      final caseBRes = await _pumpUntilDone(
        tester,
        importRepo.importSingleMedia(
          filePath: caseBMp4.path,
          mediaType: 'video',
          durationMs: 60000,
        ),
      );
      expect(caseBRes.isOk, isTrue);
      final caseBMediaId = caseBRes.valueOrNull!;
      expect(
        (await subRepo.loadAlignedTrack(caseBMediaId))
            .valueOrNull!
            .primaryBindingId,
        isNull,
      );

      // Case C: Multi-format & dirty encoding pressure set (.ass / .vtt / .lrc / GBK / Shift-JIS)
      final caseCDir = _joinPath(
        fixtureRoot.path,
        'CaseC_MultiFormatDirtySubtitles',
      );
      for (final fileName in <String>[
        'effects_bilingual.ass',
        'styled.vtt',
        'timed.lrc',
        'gbk.srt',
        'shift_jis.srt',
      ]) {
        final rawBytes = File(_joinPath(caseCDir, fileName)).readAsBytesSync();
        final decoded = EncodingDetector.detectAndDecode(rawBytes);
        expect(decoded.isOk, isTrue, reason: 'Failed decoding $fileName');
        expect(decoded.valueOrNull!.text.contains('\uFFFD'), isFalse);
        final parsed = FormatParser.parse(
          rawText: decoded.valueOrNull!.text,
          fileName: fileName,
          rawBytes: rawBytes,
        );
        expect(parsed.isOk, isTrue, reason: 'Failed parsing $fileName');
        final normalized = SubtitleNormalizer.normalize(parsed.valueOrNull!);
        expect(normalized, isNotEmpty);
        if (fileName == 'effects_bilingual.ass') {
          final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
          expect(split.isBilingualDetected, isTrue);
        }
      }

      const caseCTrackFileName = 'styled.vtt';
      final caseCTrackBytes =
          File(_joinPath(caseCDir, caseCTrackFileName)).readAsBytesSync();
      final caseCBind = await subRepo.bindLocalSubtitle(
        mediaId: caseBMediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: caseCTrackBytes,
        fileName: caseCTrackFileName,
      );
      expect(caseCBind.isOk, isTrue);
      final caseCAligned = await subRepo.loadAlignedTrack(caseBMediaId);
      expect(caseCAligned.isOk, isTrue);
      expect(caseCAligned.valueOrNull!.primaryBindingId, isNotNull);
      expect(caseCAligned.valueOrNull!.cues, isNotEmpty);
      final caseCDeactivate = await subRepo.deactivateSlot(
        mediaId: caseBMediaId,
        slot: SubtitleSlot.primaryTarget,
      );
      expect(caseCDeactivate.isOk, isTrue);
      expect(
        (await subRepo.loadAlignedTrack(caseBMediaId))
            .valueOrNull!
            .primaryBindingId,
        isNull,
      );

      // Case D: Non-recursive folder scan, natural sort (Ep1 -> Ep2 -> Ep10), duplicate series block
      final caseDDir = _joinPath(fixtureRoot.path, 'CaseD_SeriesNaturalSort');
      final scannedD = LocalMediaScanner.scanDirectoryNonRecursive(caseDDir);
      final sortedD = List<ScannedMediaFile>.from(scannedD)
        ..sort((a, b) => NaturalSort.compare(a.fileName, b.fileName));
      expect(
        sortedD.map((e) => _stemOf(e.fileName)).toList(),
        <String>['Ep1', 'Ep2', 'Ep10'],
      );
      final createSeries1 = await _pumpUntilDone(
        tester,
        importRepo.createVirtualSeries(
          title: 'CaseD Natural Series',
          episodes: sortedD.map(SeriesEpisodeDraft.fromScanned).toList(),
        ),
      );
      expect(createSeries1.isOk, isTrue);
      final createSeriesDup = await _pumpUntilDone(
        tester,
        importRepo.createVirtualSeries(
          title: 'CaseD Natural Series',
          episodes: sortedD.map(SeriesEpisodeDraft.fromScanned).toList(),
        ),
      );
      expect(createSeriesDup.isErr, isTrue);
      expect(
        createSeriesDup.errorOrNull!.code,
        EchoErrorCode.duplicateSeriesName,
      );

      // Case E: Real MediaFoundation Clip + Smart Delete (preserve disk + detached CAS playback)
      final caseEMedia = _resolveCaseEMedia(fixtureRoot);
      final caseESourceFile = caseEMedia.sourceFile;
      final caseEEnSrt = File(
        _joinPath(fixtureRoot.path, 'CaseE_AudioSmartDelete', 'podcast.en.srt'),
      );
      final caseERes = await _pumpUntilDone(
        tester,
        importRepo.importSingleMedia(
          filePath: caseESourceFile.path,
          mediaType: caseEMedia.mediaType,
          sidecarSubtitlePath: caseEEnSrt.path,
          durationMs: 120000,
        ),
      );
      expect(caseERes.isOk, isTrue);
      final caseEMediaId = caseERes.valueOrNull!;

      final clipRes = await clipUseCase.createClip(
        CreateClipCommand(
          libraryId: StudyLibraryId.en,
          mediaId: caseEMediaId,
          source: MediaSourceHandle(
            uri: caseESourceFile.path,
            scheme: MediaSourceScheme.local,
          ),
          title: 'VOA Detached Offline Clip',
          startMs: 1000,
          endMs: 4500,
          transcriptText: 'Real extracted audio survives Smart Delete.',
          translationText: '真实剥离的切片音频在智能移除后仍可播放。',
        ),
      );
      expect(
        clipRes.isOk,
        isTrue,
        reason: 'Atomic split-DB clip commit failed: '
            '${clipRes.errorOrNull?.message}',
      );
      final committedClip = clipRes.valueOrNull!;

      final delRes = await smartDelete.deleteMedia(
        mediaId: caseEMediaId,
        mode: SmartDeleteMode.keepLearningRecords,
      );
      expect(delRes.isOk, isTrue);
      expect(delRes.valueOrNull!.detachedClipCount, 1);
      // Original file on disk MUST remain untouched and CAS audio stays readable.
      expect(caseESourceFile.existsSync(), isTrue);
      final detachedAudioRes = await bundle.assetLedger.readAssetBytes(
        StudyLibraryId.en,
        committedClip.clip.audioBlobHash,
      );
      expect(detachedAudioRes.isOk, isTrue);
      expect(detachedAudioRes.valueOrNull, isNotNull);
      expect(detachedAudioRes.valueOrNull!.length, greaterThan(4096));

      // Seed one word card with `cartographer` into split learningRecords
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final wordCardRes = await bundle.learningRecords.saveFlashcard(
        StudyLibraryId.en,
        FlashcardRecord(
          id: 'qa-word-cartographer',
          languageCode: 'en',
          cardType: 'word',
          frontText: 'cartographer',
          cefrLevel: 'C2',
          backMeaning: 'n. 制图师；地图绘制者',
          contextSentence: 'To take on board our new dark matter cartographer.',
          contextTrans: '欢迎我们新来的暗物质制图师登船。',
          mediaId: caseAMediaId,
          timestampMs: 1500,
          dueAt: now,
          updatedAt: now + 50000,
        ),
      );
      expect(wordCardRes.isOk, isTrue);

      // Seed bundled Sprite Fright video into split storageBundle for V6 rich word lookup + 3-skin QA
      final demoImportRes = await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Sprite Fright 2021（内置演示短片）',
          sourceScheme: MediaSourceScheme.asset,
          sourceUri: _kDemoAssetPath,
          durationMs: 30000,
        ),
      );
      expect(demoImportRes.isOk, isTrue);
      final demoMediaId = demoImportRes.valueOrNull!.id;
      final demoEnBindRes = await subRepo.bindLocalSubtitle(
        mediaId: demoMediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: await _loadAssetBytes(_kDemoEnSrtAssetPath),
        fileName: 'demo_sprite_fright_en.srt',
      );
      expect(demoEnBindRes.isOk, isTrue);
      final demoZhBindRes = await subRepo.bindLocalSubtitle(
        mediaId: demoMediaId,
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: await _loadAssetBytes(_kDemoZhSrtAssetPath),
        fileName: 'demo_sprite_fright_zh.srt',
      );
      expect(demoZhBindRes.isOk, isTrue);

      final uiCasPlayback = <({int byteLength, double speed})>[];

      // -----------------------------------------------------------------------
      // 3. Boot Full EchoApp on Real Windows UI & Capture 3-Skin x Light/Dark Screenshots
      // -----------------------------------------------------------------------
      expect(container.read(onboardingCompletedProvider), isFalse);
      container.read(styleIdProvider.notifier).state =
          EchoStyleRegistry.defaultStyleId;
      container.read(themeModeProvider.notifier).state = ThemeMode.light;

      final boundaryKey = GlobalKey();
      final viewportNotifier = ValueNotifier<Size>(const Size(1240, 780));
      addTearDown(viewportNotifier.dispose);
      final rootCasAudioPlay = container.read(casAudioPlayBytesProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: ProviderScope(
            overrides: <Override>[
              casAudioPlayBytesProvider.overrideWith((ref) {
                return (bytes, speed) async {
                  uiCasPlayback.add((byteLength: bytes.length, speed: speed));
                  await rootCasAudioPlay(bytes, speed);
                };
              }),
            ],
            child: ValueListenableBuilder<Size>(
              valueListenable: viewportNotifier,
              builder: (context, size, _) {
                return Center(
                  child: RepaintBoundary(
                    key: boundaryKey,
                    child: SizedBox(
                      width: size.width,
                      height: size.height,
                      child: const EchoApp(),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await _pumpFrames(tester, count: 12);

      // (1) Onboarding Cobalt Light (1240x780)
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '01_onboarding_cobalt_light.png',
      );
      await tester
          .tap(find.byKey(const ValueKey<String>('onboarding_skip_btn')));
      await _pumpFrames(tester, count: 10);

      // (2) Library Home Cobalt Light (1240x780)
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '02_library_cobalt_light.png',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('library_more_menu_btn')),
      );
      await _pumpFrames(tester, count: 4);
      expect(find.text('切换列表视图'), findsOneWidget);
      expect(find.text('按名称排序'), findsOneWidget);
      expect(find.text('+ 新建分组'), findsOneWidget);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '02b_library_popover_cobalt_light.png',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('library_more_menu_btn')),
      );
      await _pumpFrames(tester, count: 4);
      expect(
        find.byKey(const ValueKey<String>('library_menu_new_group')),
        findsNothing,
      );

      // (3) Series Detail (Case D naturally sorted Ep1 -> Ep2 -> Ep10)
      final seriesCard = find.text('CaseD Natural Series').last;
      await tester.ensureVisible(seriesCard);
      await _pumpFrames(tester, count: 4);
      await tester.tap(seriesCard);
      await _pumpFrames(tester, count: 8);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '04_series_detail_cobalt_light.png',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('series_detail_back_btn')),
      );
      await _pumpFrames(tester, count: 6);

      // (4) Media Detail -> Intensive Player (Case A real video + bilingual subtitles)
      final caseACard =
          find.byKey(ValueKey<String>('library_card_$caseAMediaId'));
      await tester.ensureVisible(caseACard);
      await _pumpFrames(tester, count: 4);
      await tester.tap(caseACard);
      await _pumpFrames(tester, count: 8);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '03_media_detail_cobalt_light.png',
      );

      await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
      await _pumpFrames(tester, count: 14);
      // Verify Case A real MP4 bilingual cues rendered inside IntensivePlayerView
      expect(
          find.text('Morning, Maya. Did you bring the map?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
      await _pumpFrames(tester, count: 6);
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('detail_back_btn')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('detail_back_btn')));
      await _pumpFrames(tester, count: 6);

      // Also open seeded Demo video for V6 rich word lookup + 3-skin QA
      final demoCard =
          find.byKey(ValueKey<String>('library_card_$demoMediaId'));
      await tester.ensureVisible(demoCard);
      await _pumpFrames(tester, count: 4);
      await tester.tap(demoCard);
      await _pumpFrames(tester, count: 8);
      await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
      await _pumpFrames(tester, count: 14);

      // Tap unfamiliar C1 word `adorable` -> real SAPI5 UK & US TTS buttons + populated dict card
      final targetWordFinder = find.text('adorable');
      if (targetWordFinder.evaluate().isNotEmpty) {
        await tester.tap(targetWordFinder.first);
        await _pumpFrames(tester, count: 6);
        final ukBtn = find.byKey(const ValueKey<String>('pronounce_uk_btn'));
        final usBtn = find.byKey(const ValueKey<String>('pronounce_us_btn'));
        if (ukBtn.evaluate().isNotEmpty) {
          await tester.tap(ukBtn);
          await _pumpFrames(tester, count: 4);
        }
        if (usBtn.evaluate().isNotEmpty) {
          await tester.tap(usBtn);
          await _pumpFrames(tester, count: 4);
        }
      }

      // Toggle Player Stage screenshot (with V6 highlighted words + populated Dict Card)
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '05_player_cobalt_light.png',
      );

      // Switch to Kyoto Light on Player
      container.read(styleIdProvider.notifier).state =
          EchoStyleRegistry.kyotoStyleId;
      container.read(themeModeProvider.notifier).state = ThemeMode.light;
      await _pumpFrames(tester, count: 8);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '10_player_kyoto_light.png',
      );

      // Switch to Braun Dark on Player + start the one-tap Shadowing mic.
      container.read(styleIdProvider.notifier).state =
          EchoStyleRegistry.braunStyleId;
      container.read(themeModeProvider.notifier).state = ThemeMode.dark;
      await _pumpFrames(tester, count: 8);
      await tester.tap(
        find.byKey(const ValueKey<String>('player_shadow_toggle_btn')),
      );
      await _pumpFrames(tester, count: 8);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '11_player_braun_dark_shadow.png',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('player_shadow_toggle_btn')),
      );
      await _pumpFrames(tester, count: 8);

      // Open Magnetic Clipper in Cobalt Light after recording has stopped.
      container.read(styleIdProvider.notifier).state =
          EchoStyleRegistry.defaultStyleId;
      container.read(themeModeProvider.notifier).state = ThemeMode.light;
      await tester.tap(
        find.byKey(const ValueKey<String>('player_clipper_toggle_btn')),
      );
      await _pumpFrames(tester, count: 8);
      expect(
        find.byKey(const ValueKey<String>('clipper_cancel_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('player_control_dock')),
        findsNothing,
      );
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '05b_player_clipper_cobalt_light.png',
      );
      await tester
          .tap(find.byKey(const ValueKey<String>('clipper_cancel_btn')));
      await _pumpFrames(tester, count: 6);
      expect(
        find.byKey(const ValueKey<String>('player_control_dock')),
        findsOneWidget,
      );

      // Exit Player & Detail back to Shell
      await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
      await _pumpFrames(tester, count: 6);
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('detail_back_btn')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('detail_back_btn')));
      await _pumpFrames(tester, count: 6);

      // (5) Dictation Entry + Zen Mode + Real Offline CAS Playback (Case E detached clip)
      container.read(activeTabProvider.notifier).state = EchoNavTab.dictation;
      await _pumpFrames(tester, count: 6);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '06_dictation_entry_cobalt_light.png',
      );
      await tester
          .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      for (var i = 0;
          i < 30 &&
              find
                  .byKey(const ValueKey<String>('dictation_replay_pill'))
                  .evaluate()
                  .isEmpty;
          i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await _pumpFrames(tester, count: 8);
      expect(
        find.byKey(const ValueKey<String>('dictation_replay_pill')),
        findsOneWidget,
      );
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '06b_dictation_zen_cobalt_light.png',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('dictation_exit_zen_btn')),
      );
      await _pumpFrames(tester, count: 6);

      // (6) Flashcards + Real CAS Audio Playback + FSRS Rating
      container.read(activeTabProvider.notifier).state = EchoNavTab.flashcards;
      await _pumpFrames(tester, count: 10);
      final wordCategory = find.byKey(const ValueKey<String>('fc_cat_word'));
      if (wordCategory.evaluate().isNotEmpty) {
        await tester.tap(wordCategory);
        await _pumpFrames(tester, count: 6);
      }
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '07_flashcards_cobalt_light.png',
      );

      final clipCategory = find.byKey(const ValueKey<String>('fc_cat_clip'));
      expect(clipCategory, findsOneWidget);
      await tester.tap(clipCategory);
      await _pumpFrames(tester, count: 6);
      final clipPlayButton =
          find.byKey(const ValueKey<String>('flashcard_play_audio_btn'));
      expect(clipPlayButton, findsOneWidget);
      await tester.tap(clipPlayButton);
      await _pumpFrames(tester, count: 8);
      expect(uiCasPlayback, isNotEmpty);
      expect(uiCasPlayback.last.byteLength, greaterThan(0));
      expect(uiCasPlayback.last.speed, 1.0);

      // (7) Import Center (7 compact cards, zero language badges, SMB never NAS)
      container.read(activeTabProvider.notifier).state =
          EchoNavTab.importCenter;
      await _pumpFrames(tester, count: 8);
      expect(find.text('SMB'), findsOneWidget);
      expect(find.textContaining('NAS'), findsNothing);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '08_import_center_cobalt_light.png',
      );

      // (8) Profile & Settings (Profile Cobalt Light + Settings/Appearance Kyoto Dark + CEFR Cobalt Light)
      container.read(styleIdProvider.notifier).state =
          EchoStyleRegistry.defaultStyleId;
      container.read(themeModeProvider.notifier).state = ThemeMode.light;
      container.read(profileOpenSettingsRequestProvider.notifier).state = false;
      container.read(activeTabProvider.notifier).state = EchoNavTab.profile;
      await _pumpFrames(tester, count: 10);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '09a_profile_cobalt_light.png',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('profile_open_settings_btn')),
      );
      container.read(styleIdProvider.notifier).state =
          EchoStyleRegistry.kyotoStyleId;
      container.read(themeModeProvider.notifier).state = ThemeMode.dark;
      await _pumpFrames(tester, count: 10);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '09_settings_kyoto_dark.png',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_appearance_btn')),
      );
      await _pumpFrames(tester, count: 8);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '09b_appearance_kyoto_dark.png',
      );

      await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
      container.read(styleIdProvider.notifier).state =
          EchoStyleRegistry.defaultStyleId;
      container.read(themeModeProvider.notifier).state = ThemeMode.light;
      await _pumpFrames(tester, count: 8);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_langs_btn')),
      );
      await _pumpFrames(tester, count: 8);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_lang_row_en')),
      );
      await _pumpFrames(tester, count: 8);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '09c_cefr_picker_cobalt_light.png',
      );

      await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
      await _pumpFrames(tester, count: 8);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_audio_btn')),
      );
      await _pumpFrames(tester, count: 8);
      final settingsAudioCard = find.byKey(
        const ValueKey<String>('settings_audio_routing_card'),
      );
      await tester.ensureVisible(settingsAudioCard);
      await _pumpFrames(tester, count: 4);
      expect(settingsAudioCard, findsOneWidget);
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '09d_settings_audio_desktop_cobalt_light.png',
      );
      await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
      await _pumpFrames(tester, count: 8);

      // (9) Mobile Portrait DeviceClass (390x844 via ADR-0005 debug override) Bottom 5-Tab Bar in Cobalt Light
      container.read(styleIdProvider.notifier).state =
          EchoStyleRegistry.defaultStyleId;
      container.read(themeModeProvider.notifier).state = ThemeMode.light;
      container.read(profileOpenSettingsRequestProvider.notifier).state = false;
      container.read(activeTabProvider.notifier).state = EchoNavTab.library;
      container.read(settingsDebugDevicePreviewProvider.notifier).state =
          kEchoDevicePreviewPresets.first.toOverride();
      viewportNotifier.value = const Size(390, 844);
      await _pumpFrames(tester, count: 10);
      expect(
        find.byKey(const ValueKey<String>('echo_bottom_nav')),
        findsOneWidget,
      );
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '12_phone_library_390x844.png',
      );

      // Restore Desktop DeviceClass and verify Case B Empty Subtitle Guide in Player on desktop
      container.read(settingsDebugDevicePreviewProvider.notifier).state = null;
      viewportNotifier.value = const Size(1240, 780);
      await _pumpFrames(tester, count: 8);
      final caseBCard =
          find.byKey(ValueKey<String>('library_card_$caseBMediaId'));
      await tester.ensureVisible(caseBCard);
      await _pumpFrames(tester, count: 4);
      await tester.tap(caseBCard);
      await _pumpFrames(tester, count: 6);
      await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
      await _pumpFrames(tester, count: 12);
      expect(find.text('当前资源尚未绑定字幕'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('empty_sub_local_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('empty_sub_online_btn')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('empty_sub_ai_btn')),
        findsNothing,
      );
      await _captureScreenshot(
        tester,
        boundaryKey,
        screenshotDir,
        '05c_player_empty_sub_guide_cobalt_light.png',
      );
      await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
      await _pumpFrames(tester, count: 6);
    },
  );
}
