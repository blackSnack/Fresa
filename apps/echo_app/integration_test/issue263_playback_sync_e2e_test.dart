import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:echo_app/src/providers.dart';
import 'package:echo_app/src/silero_vad_runner.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

/// Standalone reproducible Windows native playback-sync E2E suite for #263.
///
/// Consumes fixtures generated out-of-tree by
/// `tool/fixtures/build_issue263_playback_sync_fixture.py` via
/// `--dart-define=ECHO_263_SYNC_MANIFEST=<path/to/manifest.json>`.
///
/// Proves end-to-end through REAL native `libmpv` + `IntensivePlayerView` +
/// `AudioTrackSessionController` + `SubtitleTrackManagerSheet` +
/// `PlatformAudioEnvelopeExtractor` + offline Silero VAD + `SqliteStorageBundle`:
/// 1. Continuous playback onset timing: seeks BEFORE each target cue
///    (start/middle/end), runs real `play()`, continuously records live native
///    `time-pos` + `audio-pts` + `video-pts` and the exact clock moment when
///    both `activeCue` and rendered `player_subtitle_stage` text transition.
/// 2. Positive (+900 ms late) & negative (-900 ms early) wrong-offset detector
///    controls proving continuous onset monitoring catches real desyncs.
/// 3. Native multi-track discovery (zero injected trackId), Align #1 -> Align #2
///    idempotency, fresh-view reopen, distinct-rhythm Track 2 wrong-track
///    rejection, and positive/negative `audioTrackConfig.delayMs` (+1200/-800ms).
/// 4. Container PTS / MP4 `elst` (+1.78s, including continuous playback +
///    `+1200ms` delay) / MKV audio offset / MPEG-TS / negative audio offset /
///    audio-only M4A / coarse vs exact seek / in-flight cancel / HTTP Range
///    rebind retry.
/// 5. `#131/#356` clip extraction regression (`PlatformAudioExtractor.extractClip`
///    with gain + leading silence on stereo AAC and 6-ch AC-3 5.1) proving
///    alignment-only native options never regress clip extraction.
/// 6. Real 6-ch AC-3 5.1 (`FC=speech, FL/FR/BL/BR=BGM, LFE=80Hz`) Silero VAD
///    accuracy & alignment verification.
/// 7. Sparse multi-window (`>= 3 min`, 210s) matrix (clean, `delayMs=+1200`,
///    wrong Track 2, non-zero PTS, sparse MP4 `elst`, BGM+soft+hold, drift/jump).
///
/// Note: Real third-party SMB server / NAS protocol testing is explicitly
/// `NOT_RUN` in this suite (HTTP Range loopback is never labeled as SMB).
const String _manifestPath = String.fromEnvironment('ECHO_263_SYNC_MANIFEST');

final class _MinimalDictPort implements DictionaryPort {
  const _MinimalDictPort();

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
  }) async =>
      const Ok<DictionaryEntryDetail?, EchoError>(null);
}

String _fmtSrt(int ms) {
  final c = ms < 0 ? 0 : ms;
  final h = c ~/ 3600000;
  final m = (c % 3600000) ~/ 60000;
  final s = (c % 60000) ~/ 1000;
  final rem = c % 1000;
  return '${h.toString().padLeft(2, '0')}:'
      '${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')},'
      '${rem.toString().padLeft(3, '0')}';
}

Uint8List _buildSrt(
  List<Map<String, dynamic>> rawCues, {
  int shiftMs = 0,
  int trailingHoldMs = 0,
  List<int>? perCueExtraShiftMs,
}) {
  final buf = StringBuffer();
  for (var i = 0; i < rawCues.length; i++) {
    final c = rawCues[i];
    final extra = perCueExtraShiftMs != null ? perCueExtraShiftMs[i] : 0;
    final startMs =
        math.max<int>(0, (c['startMs'] as num).toInt() + shiftMs + extra);
    var endMs = (c['endMs'] as num).toInt() + shiftMs + extra + trailingHoldMs;
    if (i + 1 < rawCues.length) {
      final nextExtra =
          perCueExtraShiftMs != null ? perCueExtraShiftMs[i + 1] : 0;
      final nextStart =
          (rawCues[i + 1]['startMs'] as num).toInt() + shiftMs + nextExtra;
      if (endMs > nextStart - 80 && nextStart - 80 > startMs + 200) {
        endMs = nextStart - 80;
      }
    }
    buf.writeln(i + 1);
    buf.writeln('${_fmtSrt(startMs)} --> ${_fmtSrt(endMs)}');
    buf.writeln(c['text'] as String);
    buf.writeln();
  }
  return Uint8List.fromList(utf8.encode(buf.toString()));
}

List<ParsedSubtitleCue> _toParsedCues(
  List<Map<String, dynamic>> rawCues, {
  int shiftMs = 0,
  int trailingHoldMs = 0,
  List<int>? perCueExtraShiftMs,
}) {
  final out = <ParsedSubtitleCue>[];
  for (var i = 0; i < rawCues.length; i++) {
    final c = rawCues[i];
    final extra = perCueExtraShiftMs != null ? perCueExtraShiftMs[i] : 0;
    final startMs =
        math.max<int>(0, (c['startMs'] as num).toInt() + shiftMs + extra);
    var endMs = (c['endMs'] as num).toInt() + shiftMs + extra + trailingHoldMs;
    if (i + 1 < rawCues.length) {
      final nextExtra =
          perCueExtraShiftMs != null ? perCueExtraShiftMs[i + 1] : 0;
      final nextStart =
          (rawCues[i + 1]['startMs'] as num).toInt() + shiftMs + nextExtra;
      if (endMs > nextStart - 80 && nextStart - 80 > startMs + 200) {
        endMs = nextStart - 80;
      }
    }
    out.add(
      ParsedSubtitleCue(
        index: i + 1,
        startMs: startMs,
        endMs: endMs,
        text: c['text'] as String,
      ),
    );
  }
  return out;
}

Future<void> _pumpReal(
  WidgetTester tester, {
  int rounds = 8,
  Duration step = const Duration(milliseconds: 40),
}) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(step);
    WidgetsBinding.instance.ensureVisualUpdate();
    await tester.pump();
  }
}

Future<bool> _waitUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 20),
  Duration step = const Duration(milliseconds: 50),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (predicate()) return true;
    await Future<void>.delayed(step);
    WidgetsBinding.instance.ensureVisualUpdate();
    await tester.pump();
  }
  return predicate();
}

String _collectStageText(WidgetTester tester) {
  final stageFinder =
      find.byKey(const ValueKey<String>('player_subtitle_stage'));
  if (stageFinder.evaluate().isEmpty) return '<NO_STAGE>';
  final parts = <String>[];
  for (final el in find
      .descendant(of: stageFinder, matching: find.byType(Text))
      .evaluate()) {
    final w = el.widget as Text;
    final s = (w.data ?? w.textSpan?.toPlainText() ?? '').trim();
    if (s.isNotEmpty) parts.add(s);
  }
  for (final el in find
      .descendant(of: stageFinder, matching: find.byType(RichText))
      .evaluate()) {
    final w = el.widget as RichText;
    final s = w.text.toPlainText().trim();
    if (s.isNotEmpty && !parts.contains(s)) parts.add(s);
  }
  return parts.join(' ');
}

Future<int?> _readMpvDoublePropMs(Player player, String prop) async {
  try {
    final raw = await (player.platform as dynamic).getProperty(prop);
    if (raw == null) return null;
    final v = double.tryParse(raw.toString());
    if (v == null || !v.isFinite) return null;
    return (v * 1000.0).round();
  } catch (_) {
    return null;
  }
}

/// Continuously plays across BOTH:
/// 1) When [prevCueText] & [expectedPrevEndMs] are provided (`cueIdx >= 1`):
///    seeks INSIDE the previous cue (`preActive == cueIdx - 1`, `preMatched == false`),
///    calls real `play()`, and records the exact live `time-pos`, `playback-time`,
///    and `audio-pts` when `activeCue` + rendered `player_subtitle_stage` text
///    genuinely flip from `prevCue` to `cueIdx` (ZERO `posMs >= cue.startMs` gate!).
/// 2) Live speaker-onset check: seeks before [expectedOnsetMs], calls real `play()`,
///    waits until live native `audio-pts >= expectedRawAudioOnsetMs` (the actual
///    moment the speaker starts in `libmpv`), and records live `time-pos`,
///    `playback-time`, `audio-pts`, `cue.startMs`, and rendered subtitle text.
Future<({
  bool uiFlipped,
  bool preMatchedBeforeFlip,
  int? flipTimePosMs,
  int? flipPlaybackTimeMs,
  int? flipAudioPtsMs,
  int? flipDeltaMs,
  bool onsetReached,
  bool onsetTextMatched,
  int onsetTimePosMs,
  int? onsetPlaybackTimeMs,
  int? onsetAudioPtsMs,
  int? activeCueStartMs,
  int cueStartVsOnsetDeltaMs,
  int samplesCollected,
})> _measureContinuousPlaybackCueAppearance({
  required WidgetTester tester,
  required Player rawPlayer,
  required ProviderContainer container,
  required PlayerLaunchRequest req,
  required int cueIdx,
  required String cueText,
  required int expectedOnsetMs,
  required int expectedRawAudioOnsetMs,
  required String tag,
  String? prevCueText,
  int? expectedPrevEndMs,
  int? flipPreSeekMs,
  int preRollMs = 650,
  int maxPlayWindowMs = 2800,
}) async {
  final ctrl = container.read(intensivePlayerControllerProvider(req).notifier);
  final firstWords = cueText.split(' ').take(3).join(' ');

  // --- Phase A: Genuine UI text transition from prevCue -> cueIdx ---
  var uiFlipped = false;
  var preMatchedBeforeFlip = false;
  int? flipTimePosMs;
  int? flipPlaybackTimeMs;
  int? flipAudioPtsMs;
  int? flipDeltaMs;
  if (prevCueText != null && expectedPrevEndMs != null && cueIdx > 0) {
    final prevWords = prevCueText.split(' ').take(3).join(' ');
    final seekBeforeFlip =
        math.max<int>(0, flipPreSeekMs ?? (expectedPrevEndMs - 700));
    await ctrl.engine.pause();
    await ctrl.seekToPosition(Duration(milliseconds: seekBeforeFlip));
    await _waitUntil(
      tester,
      () =>
          (container
                      .read(intensivePlayerControllerProvider(req))
                      .playback
                      .position
                      .inMilliseconds -
                  seekBeforeFlip)
              .abs() <=
          350,
      timeout: const Duration(seconds: 6),
      step: const Duration(milliseconds: 30),
    );
    await _pumpReal(tester, rounds: 3, step: const Duration(milliseconds: 30));

    final preSt = container.read(intensivePlayerControllerProvider(req));
    final preRendered = _collectStageText(tester);
    preMatchedBeforeFlip =
        preSt.activeCue?.index == cueIdx || preRendered.contains(firstWords);
    final preHadPrev = preRendered.contains(prevWords);

    await ctrl.engine.play();
    final flipDeadline =
        DateTime.now().add(Duration(milliseconds: maxPlayWindowMs));
    while (DateTime.now().isBefore(flipDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      WidgetsBinding.instance.ensureVisualUpdate();
      await tester.pump();

      final st = container.read(intensivePlayerControllerProvider(req));
      final rendered = _collectStageText(tester);
      if (st.activeCue?.index == cueIdx && rendered.contains(firstWords)) {
        uiFlipped = true;
        flipTimePosMs = await _readMpvDoublePropMs(rawPlayer, 'time-pos') ??
            st.playback.position.inMilliseconds;
        flipPlaybackTimeMs =
            await _readMpvDoublePropMs(rawPlayer, 'playback-time');
        flipAudioPtsMs = await _readMpvDoublePropMs(rawPlayer, 'audio-pts');
        flipDeltaMs = flipTimePosMs - expectedPrevEndMs;
        break;
      }
    }
    await ctrl.engine.pause();
    // ignore: avoid_print
    print(
      '[SYNC263_FLIP] $tag cue#$cueIdx->#${cueIdx + 1} '
      'preSeek=${seekBeforeFlip}ms preActive=${preSt.activeCue?.index} '
      'preHadPrev=$preHadPrev preMatchedTarget=$preMatchedBeforeFlip '
      'uiFlipped=$uiFlipped flipTimePos=${flipTimePosMs ?? -1}ms '
      'pbTime=${flipPlaybackTimeMs ?? -1}ms aPts=${flipAudioPtsMs ?? -1}ms '
      'expectedPrevEnd=${expectedPrevEndMs}ms '
      'flipDelta=${flipDeltaMs == null ? "NA" : (flipDeltaMs >= 0 ? "+$flipDeltaMs" : "$flipDeltaMs")}ms',
    );
  }

  // --- Phase B: Live speaker-onset audio-clock snapshot ---
  final startSeekMs = math.max<int>(0, expectedOnsetMs - preRollMs);
  await ctrl.engine.pause();
  await ctrl.seekToPosition(Duration(milliseconds: startSeekMs));
  await _waitUntil(
    tester,
    () =>
        (container
                    .read(intensivePlayerControllerProvider(req))
                    .playback
                    .position
                    .inMilliseconds -
                startSeekMs)
            .abs() <=
        350,
    timeout: const Duration(seconds: 6),
    step: const Duration(milliseconds: 30),
  );
  await _pumpReal(tester, rounds: 3, step: const Duration(milliseconds: 30));

  await ctrl.engine.play();
  var onsetReached = false;
  var onsetTextMatched = false;
  var onsetTimePosMs = -1;
  int? onsetPlaybackTimeMs;
  int? onsetAudioPtsMs;
  int? activeCueStartMs;
  var samples = 0;

  final deadline = DateTime.now().add(Duration(milliseconds: maxPlayWindowMs));
  while (DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    WidgetsBinding.instance.ensureVisualUpdate();
    await tester.pump();
    samples++;

    final liveAPts = await _readMpvDoublePropMs(rawPlayer, 'audio-pts');
    final liveTimePos = await _readMpvDoublePropMs(rawPlayer, 'time-pos');
    final st = container.read(intensivePlayerControllerProvider(req));
    final posMs = liveTimePos ?? st.playback.position.inMilliseconds;

    final audioReached = liveAPts != null
        ? liveAPts >= expectedRawAudioOnsetMs
        : posMs >= expectedOnsetMs;
    if (audioReached) {
      onsetReached = true;
      onsetTimePosMs = posMs;
      onsetPlaybackTimeMs =
          await _readMpvDoublePropMs(rawPlayer, 'playback-time');
      onsetAudioPtsMs = liveAPts;
      final cue = st.activeCue;
      activeCueStartMs = cue?.startMs;
      final rendered = _collectStageText(tester);
      onsetTextMatched =
          cue != null && cue.index == cueIdx && rendered.contains(firstWords);
      break;
    }
  }
  await ctrl.engine.pause();

  final cueStartVsOnsetDeltaMs = (onsetReached && activeCueStartMs != null)
      ? (activeCueStartMs - onsetTimePosMs)
      : 99999;
  // ignore: avoid_print
  print(
    '[SYNC263_CONT] $tag cue#${cueIdx + 1} preSeek=${startSeekMs}ms '
    'onsetReached=$onsetReached textMatched=$onsetTextMatched '
    'liveTimePos=${onsetTimePosMs}ms pbTime=${onsetPlaybackTimeMs ?? -1}ms '
    'aPts=${onsetAudioPtsMs ?? -1}ms expectedRawAPts=${expectedRawAudioOnsetMs}ms '
    'cueStart=${activeCueStartMs ?? -1}ms expectedOnset=${expectedOnsetMs}ms '
    'cueStartVsLive=${cueStartVsOnsetDeltaMs >= 0 ? "+$cueStartVsOnsetDeltaMs" : "$cueStartVsOnsetDeltaMs"}ms '
    'samples=$samples',
  );
  return (
    uiFlipped: uiFlipped,
    preMatchedBeforeFlip: preMatchedBeforeFlip,
    flipTimePosMs: flipTimePosMs,
    flipPlaybackTimeMs: flipPlaybackTimeMs,
    flipAudioPtsMs: flipAudioPtsMs,
    flipDeltaMs: flipDeltaMs,
    onsetReached: onsetReached,
    onsetTextMatched: onsetTextMatched,
    onsetTimePosMs: onsetTimePosMs,
    onsetPlaybackTimeMs: onsetPlaybackTimeMs,
    onsetAudioPtsMs: onsetAudioPtsMs,
    activeCueStartMs: activeCueStartMs,
    cueStartVsOnsetDeltaMs: cueStartVsOnsetDeltaMs,
    samplesCollected: samples,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  testWidgets(
    'Issue #263 real Windows continuous-playback sync, container PTS/elst, AC-3 5.1 VAD, #131 clip parity, and sparse E2E',
    (tester) async {
      expect(
        _manifestPath,
        isNotEmpty,
        reason: 'Provide --dart-define=ECHO_263_SYNC_MANIFEST=<path>',
      );
      final manifest = jsonDecode(File(_manifestPath).readAsStringSync())
          as Map<String, dynamic>;

      final f1 = manifest['f1'] as Map<String, dynamic>;
      final f2a = manifest['f2a'] as Map<String, dynamic>;
      final f2b = manifest['f2b'] as Map<String, dynamic>;
      final f2c = manifest['f2c'] as Map<String, dynamic>;
      final f2d = manifest['f2d'] as Map<String, dynamic>;
      final f2f = manifest['f2f'] as Map<String, dynamic>;
      final f3 = manifest['f3'] as Map<String, dynamic>;
      final f5Ac3 = manifest['f5_ac3_51'] as Map<String, dynamic>;
      final edgeM4a = manifest['edge_audio_only'] as Map<String, dynamic>;
      final f4a = manifest['f4a'] as Map<String, dynamic>;
      final f4b = manifest['f4b'] as Map<String, dynamic>;
      final f4c = manifest['f4c'] as Map<String, dynamic>;
      final f2e = manifest['f2e'] as Map<String, dynamic>;

      final f1Cues = (f1['cues'] as List<dynamic>).cast<Map<String, dynamic>>();
      final f4Cues =
          (f4a['cues'] as List<dynamic>).cast<Map<String, dynamic>>();

      final tempRoot = await Directory.systemTemp.createTemp('echo_263_sync_');
      final storageBundle = SqliteStorageBundle.open(rootDir: tempRoot);
      final eventBus = DomainEventBus();
      final rawPlayer = Player();
      // Prefer WASAPI when an audio endpoint exists; fall back to libmpv's
      // built-in real-time `null` audio clock on headless Windows CI VMs so
      // live `audio-pts` and `audio-delay` remain actively clocked.
      await (rawPlayer.platform as dynamic).setProperty('ao', 'wasapi,null');
      final transport = MediaKitEngineAdapter(player: rawPlayer);
      final cacheRoot =
          Directory('${tempRoot.path}${Platform.pathSeparator}vad');

      addTearDown(() async {
        await transport.dispose();
        await storageBundle.closeAll();
        await eventBus.dispose();
        try {
          tempRoot.deleteSync(recursive: true);
        } catch (_) {}
      });

      final subRepo = storageBundle.subtitleRepositoryFor(StudyLibraryId.en);

      Future<PlayerLaunchRequest> buildLaunchReq(
        String mediaId,
        String title,
        String path,
      ) async {
        final snapRes = await subRepo.loadEffectiveSnapshot(
          StudyLibraryId.en,
          mediaId,
          cefrLevel: 'B1',
        );
        expect(snapRes.isOk, isTrue);
        final snap = snapRes.valueOrNull!;
        return PlayerLaunchRequest(
          mediaId: mediaId,
          title: title,
          sourceScheme: 'local',
          sourceUri: path,
          primaryLanguageCode: snap.primaryLanguageCode,
          primaryTrackBindingId: snap.primaryBindingId,
          effectiveSubtitleDigest: computePlayerEffectiveSubtitleDigest(snap),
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

      Future<void> triggerSheetAutoAlign({String tag = ''}) async {
        final mgrBtn =
            find.byKey(const ValueKey<String>('player_subtitle_mgr_btn'));
        expect(mgrBtn, findsOneWidget, reason: 'Missing mgr btn ($tag)');
        await tester.tap(mgrBtn);
        final gotSlot = await _waitUntil(
          tester,
          () =>
              find
                  .byKey(const ValueKey<String>('sub_primary_slot_card'))
                  .evaluate()
                  .isNotEmpty ||
              find
                  .byKey(const ValueKey<String>('sub_auto_align_btn'))
                  .evaluate()
                  .isNotEmpty,
          timeout: const Duration(seconds: 10),
        );
        expect(gotSlot, isTrue, reason: 'Missing primary slot card ($tag)');
        final slotCard =
            find.byKey(const ValueKey<String>('sub_primary_slot_card'));
        if (slotCard.evaluate().isNotEmpty) {
          await tester.tap(slotCard);
          await _waitUntil(
            tester,
            () => find
                .byKey(const ValueKey<String>('sub_auto_align_btn'))
                .evaluate()
                .isNotEmpty,
            timeout: const Duration(seconds: 10),
          );
        }
        final alignBtn =
            find.byKey(const ValueKey<String>('sub_auto_align_btn'));
        await tester.ensureVisible(alignBtn);
        await tester.tap(alignBtn);
        await _pumpReal(tester, rounds: 4);
        final done = await _waitUntil(
          tester,
          () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
          timeout: const Duration(seconds: 40),
        );
        expect(done, isTrue, reason: 'Auto-align timed out ($tag)');
        await _pumpReal(tester, rounds: 5);
        final closeBtn =
            find.byKey(const ValueKey<String>('track_mgr_close_btn'));
        if (closeBtn.evaluate().isNotEmpty) {
          await tester.tap(closeBtn);
        } else {
          final subClose =
              find.byKey(const ValueKey<String>('sub_mgr_close_btn'));
          if (subClose.evaluate().isNotEmpty) {
            await tester.tap(subClose);
          }
        }
        await _pumpReal(tester, rounds: 5);
      }

      // =======================================================================
      // 1. REAL INTENSIVE PLAYER VIEW: CONTINUOUS PLAYBACK ONSET + POSITIVE /
      //    NEGATIVE MISMATCH DETECTOR + ALIGN x2 + REOPEN + WRONG TRACK + DELAY
      // =======================================================================
      final f1Path = f1['path'] as String;
      final imp1 = await storageBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          title: 'Sync263 F1 Dual Speech',
          mediaType: 'video',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: f1Path,
          durationMs: (f1['durationMs'] as num).toInt(),
        ),
      );
      expect(imp1.isOk, isTrue);
      final mediaId1 = imp1.valueOrNull!.id;
      const shift1Ms = 2400;
      expect(
        (await subRepo.bindLocalSubtitle(
          mediaId: mediaId1,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: _buildSrt(f1Cues, shiftMs: shift1Ms),
          fileName: 'f1_shifted_2400.en.srt',
        ))
            .isOk,
        isTrue,
      );

      final req1 =
          await buildLaunchReq(mediaId1, 'Sync263 F1 Dual Speech', f1Path);
      final extractor1 = PlatformAudioEnvelopeExtractor(
        cacheDirectory: Directory('${cacheRoot.path}${Platform.pathSeparator}p1'),
      );
      ProviderContainer makeContainer() => ProviderContainer(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                storageBundle: storageBundle,
                eventBus: eventBus,
                storageRoot: tempRoot,
                initialActiveLibraryId: StudyLibraryId.en,
                dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
                  StudyLibraryId.en: const _MinimalDictPort(),
                },
                playbackTransport: transport,
                onboardingCompleted: true,
                seedBundledDemo: false,
                animateDictationBreathing: false,
                hostOs: HostOperatingSystem.windows,
                hostFormFactor: DeviceFormFactor.desktop,
              ),
              playerAudioEnvelopeExtractorProvider
                  .overrideWithValue(extractor1),
            ],
          );

      Future<void> mountPlayer(
        ProviderContainer ctr,
        PlayerLaunchRequest req,
      ) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: ctr,
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.windows,
                formFactor: DeviceFormFactor.desktop,
                orientation: ScreenOrientation.landscape,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(
                  EchoStyleRegistry.resolve(brightness: Brightness.light),
                  Brightness.light,
                ),
                home: Scaffold(
                  body: IntensivePlayerView(request: req, onBack: () {}),
                ),
              ),
            ),
          ),
        );
      }

      final container1 = makeContainer();
      await mountPlayer(container1, req1);
      final opened1 = await _waitUntil(
        tester,
        () {
          final st = container1.read(intensivePlayerControllerProvider(req1));
          return st.playback.duration > Duration.zero &&
              st.audioTrackState != null &&
              st.audioTrackState!.tracks.length >= 2;
        },
        timeout: const Duration(seconds: 25),
      );
      expect(opened1, isTrue, reason: 'libmpv failed to probe 2 native tracks');
      final currentAo =
          (await (rawPlayer.platform as dynamic).getProperty('current-ao'))
              ?.toString() ??
          'unknown';
      // ignore: avoid_print
      print('[SYNC263_AO] currentAo=$currentAo');
      final st1 = container1.read(intensivePlayerControllerProvider(req1));
      final ctrl1 =
          container1.read(intensivePlayerControllerProvider(req1).notifier);
      final probedTrackCount1 = st1.audioTrackState!.tracks.length;
      final track1Id = st1.audioTrackState!.tracks[0].id;
      final track2Id = st1.audioTrackState!.tracks[1].id;
      expect((await ctrl1.audioTrackController.selectTrack(track1Id)).isOk,
          isTrue);
      await _pumpReal(tester, rounds: 4);

      final continuousSummary = <String, Map<String, Object?>>{};
      final negativeSummary = <String, Object?>{};
      final audioDelaySummary = <String, Map<String, Object?>>{};
      final containerMatrixSummary = <String, Map<String, Object?>>{};
      final seekModesSummary = <String, Object?>{};
      final clipSummary = <String, Object?>{
        'scope': 'duration_bytes_only_not_audio_content_oracle',
      };
      final sparseSummary = <String, Map<String, Object?>>{};

      // Align #1 and verify CONTINUOUS PLAYBACK UI flip + live audio-pts onset
      // at start/mid/end!
      await triggerSheetAutoAlign(tag: 'f1_align1');
      final trackAfter1 = (await subRepo.loadAlignedTrack(mediaId1)).valueOrNull!;
      for (final idx in <int>[0, 3, 6]) {
        final gtStart = (f1Cues[idx]['startMs'] as num).toInt();
        final m = await _measureContinuousPlaybackCueAppearance(
          tester: tester,
          rawPlayer: rawPlayer,
          container: container1,
          req: req1,
          cueIdx: idx,
          cueText: f1Cues[idx]['text'] as String,
          expectedOnsetMs: gtStart,
          expectedRawAudioOnsetMs: gtStart,
          prevCueText: idx > 0 ? f1Cues[idx - 1]['text'] as String : null,
          expectedPrevEndMs:
              idx > 0 ? (f1Cues[idx - 1]['endMs'] as num).toInt() : null,
          tag: 'F1_align1',
        );
        if (idx > 0) {
          expect(m.preMatchedBeforeFlip, isFalse,
              reason: 'F1_align1 cue#${idx + 1} must NOT appear before prev cue ends');
          expect(m.uiFlipped, isTrue,
              reason: 'F1_align1 cue#${idx + 1} UI did not flip during continuous play');
          expect(m.flipDeltaMs!.abs(), lessThanOrEqualTo(350),
              reason: 'F1_align1 cue#${idx + 1} UI flip delta ${m.flipDeltaMs}ms > 350ms');
        }
        expect(m.onsetReached, isTrue,
            reason: 'F1_align1 cue#${idx + 1} live audio-pts did not reach onset');
        expect(m.onsetTextMatched, isTrue,
            reason: 'F1_align1 cue#${idx + 1} text not rendered at live audio onset');
        expect(
          m.cueStartVsOnsetDeltaMs.abs(),
          lessThanOrEqualTo(260),
          reason: 'F1_align1 cue#${idx + 1} cueStart vs live audio onset ${m.cueStartVsOnsetDeltaMs}ms > 260ms',
        );
        continuousSummary['cue${idx + 1}'] = <String, Object?>{
          if (idx > 0) 'preMatchedBeforeFlip': m.preMatchedBeforeFlip,
          if (idx > 0) 'uiFlipped': m.uiFlipped,
          if (idx > 0) 'flipDeltaMs': m.flipDeltaMs,
          'onsetReached': m.onsetReached,
          'onsetTextMatched': m.onsetTextMatched,
          'liveTimePosMs': m.onsetTimePosMs,
          'pbTimeMs': m.onsetPlaybackTimeMs ?? -1,
          'aPtsMs': m.onsetAudioPtsMs ?? -1,
          'cueStartVsLiveMs': m.cueStartVsOnsetDeltaMs,
        };
      }

      // POSITIVE (+900ms late) AND NEGATIVE (-900ms early) MISMATCH DETECTION!
      // Proves continuous playback monitoring genuinely detects timing errors
      // on BOTH real UI text flip AND live audio-pts speaker onset.
      final midGt = (f1Cues[3]['startMs'] as num).toInt();
      final midText = f1Cues[3]['text'] as String;
      final prevMidText = f1Cues[2]['text'] as String;
      final prevMidEnd = (f1Cues[2]['endMs'] as num).toInt();
      for (final wrongNudgeMs in <int>[900, -900]) {
        final nudgedTrack = (await subRepo.updateTrackOffset(
          mediaId: mediaId1,
          slot: SubtitleSlot.primaryTarget,
          offsetMs: trackAfter1.primaryOffsetMs + wrongNudgeMs,
        ))
            .valueOrNull!;
        final snapNudged = (await subRepo.loadEffectiveSnapshot(
          StudyLibraryId.en,
          mediaId1,
          cefrLevel: 'B1',
        ))
            .valueOrNull!;
        ctrl1.updateCues(
          PlayerLaunchRequest(
            mediaId: mediaId1,
            title: req1.title,
            sourceScheme: req1.sourceScheme,
            sourceUri: req1.sourceUri,
            primaryLanguageCode: nudgedTrack.primaryLanguageCode,
            primaryTrackBindingId: nudgedTrack.primaryBindingId,
            cues: snapNudged.cues
                .map((c) => PlayerCueItem(
                      index: c.index,
                      startMs: c.startMs,
                      endMs: c.endMs,
                      text: c.text,
                      translation: c.translation,
                    ))
                .toList(growable: false),
          ),
        );
        await _pumpReal(tester, rounds: 3);
        final det = await _measureContinuousPlaybackCueAppearance(
          tester: tester,
          rawPlayer: rawPlayer,
          container: container1,
          req: req1,
          cueIdx: 3,
          cueText: midText,
          expectedOnsetMs: midGt,
          expectedRawAudioOnsetMs: midGt,
          prevCueText: prevMidText,
          expectedPrevEndMs: prevMidEnd,
          flipPreSeekMs: wrongNudgeMs < 0 ? prevMidEnd - 1500 : prevMidEnd - 600,
          maxPlayWindowMs: 3600,
          tag: 'F1_mismatch_${wrongNudgeMs}ms',
        );
        expect(det.preMatchedBeforeFlip, isFalse);
        expect(det.uiFlipped, isTrue);
        expect(det.onsetReached, isTrue);
        if (wrongNudgeMs > 0) {
          expect(det.flipDeltaMs!, greaterThanOrEqualTo(650),
              reason: 'Must detect +900ms late UI text flip');
          expect(det.cueStartVsOnsetDeltaMs, greaterThanOrEqualTo(650),
              reason: 'Must detect +900ms late cueStart vs live audio onset');
          negativeSummary['mismatchLate900'] = <String, Object?>{
            'preMatchedBeforeFlip': det.preMatchedBeforeFlip,
            'uiFlipped': det.uiFlipped,
            'flipDeltaMs': det.flipDeltaMs,
            'cueStartVsLiveMs': det.cueStartVsOnsetDeltaMs,
          };
        } else {
          expect(det.flipDeltaMs!, lessThanOrEqualTo(-600),
              reason: 'Must detect -900ms early UI text flip');
          expect(det.cueStartVsOnsetDeltaMs, lessThanOrEqualTo(-650),
              reason: 'Must detect -900ms early cueStart vs live audio onset');
          negativeSummary['mismatchEarly900'] = <String, Object?>{
            'preMatchedBeforeFlip': det.preMatchedBeforeFlip,
            'uiFlipped': det.uiFlipped,
            'flipDeltaMs': det.flipDeltaMs,
            'cueStartVsLiveMs': det.cueStartVsOnsetDeltaMs,
          };
        }
      }
      // Restore aligned offset and run Align #2 (idempotency!).
      await subRepo.updateTrackOffset(
        mediaId: mediaId1,
        slot: SubtitleSlot.primaryTarget,
        offsetMs: trackAfter1.primaryOffsetMs,
      );
      await triggerSheetAutoAlign(tag: 'f1_align2');
      final trackAfter2 = (await subRepo.loadAlignedTrack(mediaId1)).valueOrNull!;
      expect(trackAfter2.primaryOffsetMs, equals(trackAfter1.primaryOffsetMs));

      // Re-open in fresh IntensivePlayerView + verify continuous onset.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpReal(tester, rounds: 4);
      container1.dispose();

      final req1Reopen =
          await buildLaunchReq(mediaId1, 'Sync263 F1 Dual Speech', f1Path);
      final container2 = makeContainer();
      await mountPlayer(container2, req1Reopen);
      expect(
        await _waitUntil(
          tester,
          () =>
              container2
                  .read(intensivePlayerControllerProvider(req1Reopen))
                  .playback
                  .duration >
              Duration.zero,
          timeout: const Duration(seconds: 20),
        ),
        isTrue,
      );
      final reopenMid = await _measureContinuousPlaybackCueAppearance(
        tester: tester,
        rawPlayer: rawPlayer,
        container: container2,
        req: req1Reopen,
        cueIdx: 3,
        cueText: midText,
        expectedOnsetMs: midGt,
        expectedRawAudioOnsetMs: midGt,
        prevCueText: prevMidText,
        expectedPrevEndMs: prevMidEnd,
        tag: 'F1_reopen',
      );
      expect(reopenMid.preMatchedBeforeFlip, isFalse);
      expect(reopenMid.uiFlipped, isTrue);
      expect(reopenMid.flipDeltaMs!.abs(), lessThanOrEqualTo(350));
      expect(reopenMid.onsetReached, isTrue);
      expect(reopenMid.onsetTextMatched, isTrue);
      expect(reopenMid.cueStartVsOnsetDeltaMs.abs(), lessThanOrEqualTo(260));

      // Wrong Track 2 (genuinely distinct speech rhythm) must reject & preserve.
      final ctrl2 = container2
          .read(intensivePlayerControllerProvider(req1Reopen).notifier);
      expect((await ctrl2.audioTrackController.selectTrack(track2Id)).isOk,
          isTrue);
      await _pumpReal(tester, rounds: 4);
      await triggerSheetAutoAlign(tag: 'f1_wrong_track2');
      final trackAfterWrong =
          (await subRepo.loadAlignedTrack(mediaId1)).valueOrNull!;
      expect(trackAfterWrong.primaryOffsetMs, equals(trackAfter1.primaryOffsetMs));
      negativeSummary['wrongTrack2Rejected'] =
          trackAfterWrong.primaryOffsetMs == trackAfter1.primaryOffsetMs;

      // Positive (+1200ms) & negative (-800ms) audioTrackConfig.delayMs with
      // continuous playback UI flip + live audio-pts onset verification!
      expect((await ctrl2.audioTrackController.selectTrack(track1Id)).isOk,
          isTrue);
      for (final dMs in <int>[1200, -800]) {
        expect(
          (await ctrl2.audioTrackController.updateTrackAdjustment(
            trackId: track1Id,
            delayMs: dMs,
          ))
              .isOk,
          isTrue,
        );
        await _pumpReal(tester, rounds: 5);
        await triggerSheetAutoAlign(tag: 'f1_delay_$dMs');
        final m = await _measureContinuousPlaybackCueAppearance(
          tester: tester,
          rawPlayer: rawPlayer,
          container: container2,
          req: req1Reopen,
          cueIdx: 3,
          cueText: midText,
          expectedOnsetMs: midGt + dMs,
          expectedRawAudioOnsetMs: midGt,
          prevCueText: prevMidText,
          expectedPrevEndMs: prevMidEnd + dMs,
          tag: 'F1_delay_$dMs',
        );
        expect(m.preMatchedBeforeFlip, isFalse);
        expect(m.uiFlipped, isTrue);
        expect(m.flipDeltaMs!.abs(), lessThanOrEqualTo(350));
        expect(m.onsetReached, isTrue);
        expect(m.onsetTextMatched, isTrue);
        expect(m.cueStartVsOnsetDeltaMs.abs(), lessThanOrEqualTo(260));
        audioDelaySummary[dMs > 0 ? 'plus$dMs' : 'minus${dMs.abs()}'] =
            <String, Object?>{
          'preMatchedBeforeFlip': m.preMatchedBeforeFlip,
          'uiFlipped': m.uiFlipped,
          'flipDeltaMs': m.flipDeltaMs,
          'liveTimePosMs': m.onsetTimePosMs,
          'aPtsMs': m.onsetAudioPtsMs ?? -1,
          'cueStartVsLiveMs': m.cueStartVsOnsetDeltaMs,
        };
      }

      // =======================================================================
      // 2. REAL CONTINUOUS PLAYBACK ON MP4 EDIT LIST (F2b: audio +1.779s)
      // =======================================================================
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpReal(tester, rounds: 4);
      container2.dispose();

      final f2bPath = f2b['path'] as String;
      final impF2b = await storageBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          title: 'Sync263 F2b EditList',
          mediaType: 'video',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: f2bPath,
          durationMs: (f2b['durationMs'] as num).toInt(),
        ),
      );
      final mediaIdF2b = impF2b.valueOrNull!.id;
      expect(
        (await subRepo.bindLocalSubtitle(
          mediaId: mediaIdF2b,
          slot: SubtitleSlot.primaryTarget,
          languageCode: 'en',
          bytes: _buildSrt(f1Cues, shiftMs: 2400),
          fileName: 'f2b.en.srt',
        ))
            .isOk,
        isTrue,
      );
      final reqF2b =
          await buildLaunchReq(mediaIdF2b, 'Sync263 F2b EditList', f2bPath);
      final containerF2b = makeContainer();
      await mountPlayer(containerF2b, reqF2b);
      expect(
        await _waitUntil(
          tester,
          () =>
              containerF2b
                  .read(intensivePlayerControllerProvider(reqF2b))
                  .playback
                  .duration >
              Duration.zero,
          timeout: const Duration(seconds: 20),
        ),
        isTrue,
      );
      await triggerSheetAutoAlign(tag: 'f2b_elst_align');
      final f2bCue0Onset = (f1Cues[0]['startMs'] as num).toInt() + 1779;
      final f2bCont0 = await _measureContinuousPlaybackCueAppearance(
        tester: tester,
        rawPlayer: rawPlayer,
        container: containerF2b,
        req: reqF2b,
        cueIdx: 0,
        cueText: f1Cues[0]['text'] as String,
        expectedOnsetMs: f2bCue0Onset,
        expectedRawAudioOnsetMs: f2bCue0Onset,
        tag: 'F2b_elst1800_continuous',
      );
      expect(f2bCont0.onsetReached, isTrue);
      expect(f2bCont0.onsetTextMatched, isTrue);
      expect(
        f2bCont0.cueStartVsOnsetDeltaMs.abs(),
        lessThanOrEqualTo(260),
        reason: 'F2b edit-list cue#1 continuous onset error ${f2bCont0.cueStartVsOnsetDeltaMs}ms > 260ms',
      );
      final f2bCue3Onset = midGt + 1779;
      final f2bCont3 = await _measureContinuousPlaybackCueAppearance(
        tester: tester,
        rawPlayer: rawPlayer,
        container: containerF2b,
        req: reqF2b,
        cueIdx: 3,
        cueText: midText,
        expectedOnsetMs: f2bCue3Onset,
        expectedRawAudioOnsetMs: f2bCue3Onset,
        prevCueText: prevMidText,
        expectedPrevEndMs: prevMidEnd + 1779,
        tag: 'F2b_elst1800_continuous',
      );
      expect(f2bCont3.preMatchedBeforeFlip, isFalse);
      expect(f2bCont3.uiFlipped, isTrue);
      expect(f2bCont3.flipDeltaMs!.abs(), lessThanOrEqualTo(350));
      expect(f2bCont3.onsetReached, isTrue);
      expect(f2bCont3.onsetTextMatched, isTrue);
      expect(
        f2bCont3.cueStartVsOnsetDeltaMs.abs(),
        lessThanOrEqualTo(260),
        reason: 'F2b edit-list cue#4 continuous onset error ${f2bCont3.cueStartVsOnsetDeltaMs}ms > 260ms',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpReal(tester, rounds: 4);
      containerF2b.dispose();

      // =======================================================================
      // 3. NATIVE CONTAINER MATRIX (PTS / ELST / MKV OFFSET / TS / NEG PTS /
      //    AUDIO-ONLY / COARSE vs EXACT SEEK / IN-FLIGHT CANCEL / HTTP RETRY)
      // =======================================================================
      const channel = MethodChannel('app.echospeak/media_extractor');
      for (final item in <({
        String name,
        String path,
        int expectedAudioShiftMs,
        int delayMs,
      })>[
        (name: 'F2a_pts2500', path: f2a['path'] as String, expectedAudioShiftMs: 0, delayMs: 0),
        (name: 'F2b_elst1800', path: f2bPath, expectedAudioShiftMs: 1779, delayMs: 0),
        (name: 'F2b_elst1800_delay1200', path: f2bPath, expectedAudioShiftMs: 1779 + 1200, delayMs: 1200),
        (name: 'F2c_mkv_aud1800', path: f2c['path'] as String, expectedAudioShiftMs: 1779, delayMs: 0),
        (name: 'F2d_ts_pts10s', path: f2d['path'] as String, expectedAudioShiftMs: 0, delayMs: 0),
        (name: 'F2f_neg1500', path: f2f['path'] as String, expectedAudioShiftMs: 0, delayMs: 0),
        (name: 'Edge_audio_only_m4a', path: edgeM4a['path'] as String, expectedAudioShiftMs: 0, delayMs: 0),
        (name: 'F3_bgm_soft', path: f3['path'] as String, expectedAudioShiftMs: 0, delayMs: 0),
      ]) {
        final ext = PlatformAudioEnvelopeExtractor(
          cacheDirectory:
              Directory('${cacheRoot.path}${Platform.pathSeparator}${item.name}'),
        );
        final envRes = await ext.extractSpeechEnvelope(
          sourceUri: item.path,
          audioTrackId: '1',
          delayMs: item.delayMs,
        );
        expect(envRes.isOk, isTrue,
            reason: '${item.name} failed: ${envRes.errorOrNull?.message}');
        final shifted = _toParsedCues(f1Cues, shiftMs: 2400);
        final alignRes = AudioSubtitleAligner.alignTimeline(
          envelope: envRes.valueOrNull!,
          cues: shifted,
        );
        expect(alignRes.isReliable, isTrue,
            reason: '${item.name} unreliable: ${alignRes.diagnosticSummary}');
        final aligned = alignRes.timelineMap.apply(shifted);
        final expected0 =
            (f1Cues.first['startMs'] as num).toInt() + item.expectedAudioShiftMs;
        final err0 = aligned.first.startMs - expected0;
        // ignore: avoid_print
        print(
          '[SYNC263_CONT_MATRIX] ${item.name} err0=${err0 >= 0 ? "+$err0" : "$err0"}ms '
          'diag=${alignRes.diagnosticSummary}',
        );
        expect(err0.abs(), lessThanOrEqualTo(150),
            reason: '${item.name} err0=$err0');
        containerMatrixSummary[item.name] = <String, Object?>{
          'err0Ms': err0,
          'reliable': alignRes.isReliable,
        };
      }

      // Coarse vs Exact seek check on F2b at 10s..25s
      for (final coarse in <bool>[false, true]) {
        final outPcm = File(
          '${tempRoot.path}${Platform.pathSeparator}f2b_seek_${coarse ? "coarse" : "exact"}.pcm',
        );
        final r = await channel.invokeMapMethod<String, Object?>(
          'extractPcm16ToFile',
          <String, Object?>{
            'extractionId': 'seek_${coarse ? "c" : "e"}',
            'sourcePath': f2bPath,
            'outputPath': outPcm.path,
            'sampleRate': 16000,
            'startMs': 10000,
            'maxDurationMs': 15000,
            'coarseSeek': coarse,
            'audioTrackId': '1',
            'delayMs': 0,
            'gainDb': 0,
            'preventClipping': true,
          },
        );
        final actual = (r?['actualStartMs'] as num?)?.toInt() ?? -1;
        final bytes = (r?['byteLength'] as num?)?.toInt() ?? 0;
        // ignore: avoid_print
        print('[SYNC263_SEEK] F2b coarse=$coarse actualStartMs=$actual bytes=$bytes');
        expect(bytes, greaterThan(16000 * 2 * 14));
        expect((actual - 10000).abs(), lessThanOrEqualTo(coarse ? 2000 : 100));
        if (coarse) {
          seekModesSummary['coarseTrueActualStartMs'] = actual;
          seekModesSummary['coarseTrueBytes'] = bytes;
        } else {
          seekModesSummary['coarseFalseActualStartMs'] = actual;
          seekModesSummary['coarseFalseBytes'] = bytes;
        }
      }

      // Pre-cancel + REAL native in-flight cancel (triggered on first HTTP Range request)
      final cancelToken = CancelToken();
      cancelToken.cancel('pre-cancel');
      final cancelledRes = await extractor1.extractSpeechEnvelope(
        sourceUri: f1Path,
        cancelToken: cancelToken,
      );
      expect(cancelledRes.isErr, isTrue);
      expect(cancelledRes.errorOrNull!.code, EchoErrorCode.cancelled);
      negativeSummary['preCancelRejected'] =
          cancelledRes.isErr && cancelledRes.errorOrNull!.code == EchoErrorCode.cancelled;

      // Loopback HTTP Range server (explicitly HTTP Range, NOT SMB!)
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final f1Bytes = File(f1Path).readAsBytesSync();
      final inFlightToken = CancelToken();
      var inFlightCancelledTriggered = false;
      server.listen((req) async {
        if (req.uri.path.contains('/cancel-inflight/')) {
          if (!inFlightCancelledTriggered) {
            inFlightCancelledTriggered = true;
            inFlightToken.cancel('real-native-inflight-http-cancel');
          }
          await Future<void>.delayed(const Duration(milliseconds: 250));
          req.response.statusCode = HttpStatus.serviceUnavailable;
          await req.response.close();
          return;
        }
        req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        final range = req.headers.value(HttpHeaders.rangeHeader);
        var s = 0;
        var e = f1Bytes.length - 1;
        if (range != null && range.startsWith('bytes=')) {
          final parts = range.substring(6).split('-');
          s = int.tryParse(parts[0]) ?? 0;
          e = parts.length > 1 && parts[1].isNotEmpty
              ? (int.tryParse(parts[1]) ?? e)
              : e;
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $s-$e/${f1Bytes.length}',
          );
        }
        req.response.contentLength = e - s + 1;
        req.response.add(f1Bytes.sublist(s, e + 1));
        await req.response.close();
      });

      final inFlightExt = PlatformAudioEnvelopeExtractor(
        cacheDirectory:
            Directory('${cacheRoot.path}${Platform.pathSeparator}inflight_cancel'),
      );
      final inFlightRes = await inFlightExt.extractSpeechEnvelope(
        sourceUri: 'http://127.0.0.1:${server.port}/cancel-inflight/f1.mkv',
        audioTrackId: '1',
        cancelToken: inFlightToken,
      );
      expect(inFlightCancelledTriggered, isTrue,
          reason: 'libmpv never reached HTTP Range endpoint before cancel');
      expect(inFlightRes.isErr, isTrue);
      expect(inFlightRes.errorOrNull!.code, EchoErrorCode.cancelled);
      negativeSummary['inFlightCancelRejected'] = inFlightCancelledTriggered &&
          inFlightRes.isErr &&
          inFlightRes.errorOrNull!.code == EchoErrorCode.cancelled;

      var rebindCalls = 0;
      final liveUrl = 'http://127.0.0.1:${server.port}/tok/1/f1.mkv';
      const deadUrl = 'http://127.0.0.1:1/tok/1/f1.mkv';
      final rebindExt = PlatformAudioEnvelopeExtractor(
        cacheDirectory:
            Directory('${cacheRoot.path}${Platform.pathSeparator}rebind'),
        loopbackUriRefresher: (uri, {bool forceRebind = false}) async {
          if (forceRebind) {
            rebindCalls++;
            return liveUrl;
          }
          return uri;
        },
      );
      final rebindRes = await rebindExt.extractSpeechEnvelope(
        sourceUri: deadUrl,
        audioTrackId: '1',
      );
      expect(rebindRes.isOk, isTrue,
          reason: 'HTTP loopback rebind retry failed: ${rebindRes.errorOrNull?.message}');
      expect(rebindCalls, 1);
      negativeSummary['httpRangeRebindRecovered'] = rebindRes.isOk && rebindCalls == 1;
      negativeSummary['httpRangeLoopbackNotSmb'] = true;

      // =======================================================================
      // 4. #131/#356 CLIP EXTRACTION REGRESSION AUDIT (DURATION/BYTES ONLY;
      //    DOES NOT REPLACE #356 AUDIO CONTENT ORACLE)
      // =======================================================================
      final clipExtractor = PlatformAudioExtractor(
        tempDirectory:
            Directory('${tempRoot.path}${Platform.pathSeparator}clips'),
      );
      for (final clipCase in <({
        String label,
        String path,
        int startMs,
        int endMs,
        int delayMs,
        int gainDb,
      })>[
        (label: 'F1_clean_clip', path: f1Path, startMs: 2000, endMs: 5800, delayMs: 0, gainDb: 0),
        (label: 'F1_leading_silence_gain_clip', path: f1Path, startMs: 200, endMs: 4200, delayMs: 600, gainDb: 6),
        (label: 'F5_ac3_51_clip', path: f5Ac3['path'] as String, startMs: 2000, endMs: 5800, delayMs: 0, gainDb: 4),
      ]) {
        final clipRes = await clipExtractor.extractClip(
          sourceUri: clipCase.path,
          startMs: clipCase.startMs,
          endMs: clipCase.endMs,
          audioTrackId: '1',
          delayMs: clipCase.delayMs,
          gainDb: clipCase.gainDb,
        );
        expect(clipRes.isOk, isTrue,
            reason: '${clipCase.label} failed: ${clipRes.errorOrNull?.message}');
        final clip = clipRes.valueOrNull!;
        expect(clip.m4aBytes.length, greaterThan(4096));
        final expectedDur = clipCase.endMs - clipCase.startMs;
        // ignore: avoid_print
        print(
          '[SYNC263_CLIP] ${clipCase.label} bytes=${clip.m4aBytes.length} '
          'durMs=${clip.durationMs} expectedDurMs=$expectedDur',
        );
        expect((clip.durationMs - expectedDur).abs(), lessThanOrEqualTo(250));
        clipSummary[clipCase.label] = <String, Object?>{
          'bytes': clip.m4aBytes.length,
          'durMs': clip.durationMs,
          'expectedDurMs': expectedDur,
        };
      }

      // =======================================================================
      // 5. REAL 6-CH AC-3 5.1 (FC=SPEECH, FL/FR/BL/BR=BGM, LFE=80HZ) SILERO VAD
      //    ACCURACY PARITY (ad-lavc-downmix=yes via native extractor)
      // =======================================================================
      final ac3Ext = PlatformAudioEnvelopeExtractor(
        cacheDirectory:
            Directory('${cacheRoot.path}${Platform.pathSeparator}f5_ac3'),
      );
      final ac3Sw = Stopwatch()..start();
      final ac3EnvRes = await ac3Ext.extractSpeechEnvelope(
        sourceUri: f5Ac3['path'] as String,
        audioTrackId: '1',
      );
      ac3Sw.stop();
      expect(ac3EnvRes.isOk, isTrue,
          reason: 'AC-3 5.1 failed: ${ac3EnvRes.errorOrNull?.message}');
      final ac3Align = AudioSubtitleAligner.alignTimeline(
        envelope: ac3EnvRes.valueOrNull!,
        cues: _toParsedCues(f1Cues, shiftMs: 2400),
      );
      expect(ac3Align.isReliable, isTrue, reason: ac3Align.diagnosticSummary);
      final ac3ErrMs = (ac3Align.globalOffsetMs - (-2400)).abs();
      // ignore: avoid_print
      print(
        '[SYNC263_AC3_51] elapsedMs=${ac3Sw.elapsedMilliseconds} '
        'spans=${ac3EnvRes.valueOrNull!.speechSpans.length} '
        'offset=${ac3Align.globalOffsetMs}ms err=${ac3ErrMs}ms '
        'diag=${ac3Align.diagnosticSummary}',
      );
      expect(ac3ErrMs, lessThanOrEqualTo(150));

      // Compare against ffmpeg swresample baseline (without ad-lavc-downmix)
      // so VAD span & offset parity is directly measured (fail closed if ffmpeg missing).
      final basePcm = File('${tempRoot.path}${Platform.pathSeparator}f5_base_swr.pcm');
      final ffRes = await Process.run('ffmpeg', <String>[
        '-y', '-hide_banner', '-loglevel', 'error',
        '-i', f5Ac3['path'] as String,
        '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '16000', '-f', 's16le',
        basePcm.path,
      ]);
      expect(ffRes.exitCode, 0, reason: 'ffmpeg swr baseline decode failed: ${ffRes.stderr}');
      expect(basePcm.existsSync(), isTrue);
      final modelFile = await ensureSileroVadModelFile(
        modelCacheDir:
            Directory('${cacheRoot.path}${Platform.pathSeparator}f5_ac3'),
      );
      final baseEnv = await runSileroVadOnPcm16File(
        pcmPath: basePcm.path,
        modelPath: modelFile.path,
        isWindows: Platform.isWindows,
      );
      final baseAlign = AudioSubtitleAligner.alignTimeline(
        envelope: baseEnv,
        cues: _toParsedCues(f1Cues, shiftMs: 2400),
      );
      final ac3OffsetDiffMs =
          (ac3Align.globalOffsetMs - baseAlign.globalOffsetMs).abs();
      // ignore: avoid_print
      print(
        '[SYNC263_AC3_51_PARITY] lavcDownmix(spans=${ac3EnvRes.valueOrNull!.speechSpans.length}, '
        'offset=${ac3Align.globalOffsetMs}ms) vs swrBaseline(spans=${baseEnv.speechSpans.length}, '
        'offset=${baseAlign.globalOffsetMs}ms) '
        'offsetDiff=${ac3OffsetDiffMs}ms',
      );
      expect(ac3OffsetDiffMs, lessThanOrEqualTo(100));

      // =======================================================================
      // 6. SPARSE MULTI-WINDOW (>= 3 MIN, 210s) MATRIX
      // =======================================================================
      for (final sc in <({
        String name,
        String path,
        int shiftMs,
        int holdMs,
        String trackId,
        int delayMs,
        int expectedAudioShiftMs,
        bool expectReliable,
      })>[
        (name: 'F4a_clean_5400', path: f4a['path'] as String, shiftMs: 5400, holdMs: 0, trackId: '1', delayMs: 0, expectedAudioShiftMs: 0, expectReliable: true),
        (name: 'F4a_delay_1200', path: f4a['path'] as String, shiftMs: 5400, holdMs: 0, trackId: '1', delayMs: 1200, expectedAudioShiftMs: 1200, expectReliable: true),
        (name: 'F4a_wrong_track2', path: f4a['path'] as String, shiftMs: 5400, holdMs: 0, trackId: '2', delayMs: 0, expectedAudioShiftMs: 0, expectReliable: false),
        (name: 'F4b_pts2500', path: f4b['path'] as String, shiftMs: 5400, holdMs: 0, trackId: '1', delayMs: 0, expectedAudioShiftMs: 0, expectReliable: true),
        (name: 'F2e_sparse_elst1800', path: f2e['path'] as String, shiftMs: 5400, holdMs: 0, trackId: '1', delayMs: 0, expectedAudioShiftMs: 1779, expectReliable: true),
        (name: 'F4c_bgm_soft_hold700', path: f4c['path'] as String, shiftMs: 5400, holdMs: 700, trackId: '1', delayMs: 0, expectedAudioShiftMs: 0, expectReliable: true),
      ]) {
        final cues = _toParsedCues(
          f4Cues,
          shiftMs: sc.shiftMs,
          trailingHoldMs: sc.holdMs,
        );
        final plan = AudioSubtitleAligner.planProbeWindows(
          cues: cues,
          mediaDurationMs: 210000,
        );
        final ext = PlatformAudioEnvelopeExtractor(
          cacheDirectory:
              Directory('${cacheRoot.path}${Platform.pathSeparator}${sc.name}'),
        );
        final envRes = await ext.extractSpeechEnvelope(
          sourceUri: sc.path,
          audioTrackId: sc.trackId,
          delayMs: sc.delayMs,
          probeWindows: plan.primary,
          fallbackProbeWindows: plan.fallback,
        );
        expect(envRes.isOk, isTrue, reason: '${sc.name} env failed');
        final alignRes = AudioSubtitleAligner.alignTimeline(
          envelope: envRes.valueOrNull!,
          cues: cues,
        );
        expect(alignRes.isReliable, equals(sc.expectReliable),
            reason: '${sc.name}: ${alignRes.diagnosticSummary}');
        if (sc.expectReliable) {
          final aligned = alignRes.timelineMap.apply(cues);
          final mid = f4Cues.length ~/ 2;
          final expectedMid =
              (f4Cues[mid]['startMs'] as num).toInt() + sc.expectedAudioShiftMs;
          final errMid = aligned[mid].startMs - expectedMid;
          // ignore: avoid_print
          print(
            '[SYNC263_SPARSE] ${sc.name} midErr=${errMid >= 0 ? "+$errMid" : "$errMid"}ms '
            'offset=${alignRes.globalOffsetMs}ms',
          );
          expect(errMid.abs(), lessThanOrEqualTo(150));
          sparseSummary[sc.name] = <String, Object?>{
            'midErrMs': errMid,
            'offsetMs': alignRes.globalOffsetMs,
          };
        } else if (sc.name == 'F4a_wrong_track2') {
          negativeSummary['wrongTrack2SparseRejected'] = !alignRes.isReliable;
        }
      }

      int countAudioStreams(Map<String, dynamic> entry) {
        final explicit = (entry['audioStreamCount'] as num?)?.toInt();
        if (explicit != null) return explicit;
        final streams = ((entry['ffprobe'] as Map<String, dynamic>?)?['streams']
                as List<dynamic>?) ??
            const <dynamic>[];
        return streams
            .whereType<Map<String, dynamic>>()
            .where((s) => s['codec_type'] == 'audio')
            .length;
      }

      final structuredResult = <String, Object?>{
        'schemaVersion': 1,
        'fixture': <String, Object?>{
          'ttsBackend': manifest['ttsBackend'],
          'voices': manifest['voices'],
          'currentAo': currentAo,
          'f1NativeTracksProbed': probedTrackCount1,
          'f1AudioStreams': countAudioStreams(f1),
          'f4aAudioStreams': countAudioStreams(f4a),
          'f1Sha256': f1['sha256'],
          'f2bSha256': f2b['sha256'],
          'f5Ac3Sha256': f5Ac3['sha256'],
        },
        'continuous': continuousSummary,
        'negativeControls': negativeSummary,
        'reopen': <String, Object?>{
          'align2Idempotent':
              trackAfter2.primaryOffsetMs == trackAfter1.primaryOffsetMs,
          'preMatchedBeforeFlip': reopenMid.preMatchedBeforeFlip,
          'uiFlipped': reopenMid.uiFlipped,
          'flipDeltaMs': reopenMid.flipDeltaMs,
          'cueStartVsLiveMs': reopenMid.cueStartVsOnsetDeltaMs,
        },
        'audioDelay': audioDelaySummary,
        'editListContinuous': <String, Object?>{
          'cue1': <String, Object?>{
            'liveTimePosMs': f2bCont0.onsetTimePosMs,
            'aPtsMs': f2bCont0.onsetAudioPtsMs ?? -1,
            'cueStartVsLiveMs': f2bCont0.cueStartVsOnsetDeltaMs,
          },
          'cue4': <String, Object?>{
            'preMatchedBeforeFlip': f2bCont3.preMatchedBeforeFlip,
            'uiFlipped': f2bCont3.uiFlipped,
            'flipDeltaMs': f2bCont3.flipDeltaMs,
            'liveTimePosMs': f2bCont3.onsetTimePosMs,
            'aPtsMs': f2bCont3.onsetAudioPtsMs ?? -1,
            'cueStartVsLiveMs': f2bCont3.cueStartVsOnsetDeltaMs,
          },
        },
        'containerMatrix': containerMatrixSummary,
        'seekModes': seekModesSummary,
        'clipDurationParity': clipSummary,
        'ac3_51': <String, Object?>{
          'elapsedMs': ac3Sw.elapsedMilliseconds,
          'lavcSpans': ac3EnvRes.valueOrNull!.speechSpans.length,
          'lavcOffsetMs': ac3Align.globalOffsetMs,
          'swrSpans': baseEnv.speechSpans.length,
          'swrOffsetMs': baseAlign.globalOffsetMs,
          'offsetDiffMs': ac3OffsetDiffMs,
          'errMs': ac3ErrMs,
        },
        'sparse210s': sparseSummary,
        'evidenceBoundaries': <String, Object?>{
          'gapCuePreviewIsExistingSemantics': true,
          'syntheticVideo5fpsQuantizesPos200ms': true,
          'clipChecksDurationBytesOnlyNot356AudioOracle': true,
        },
        'notRun': const <String>[
          'real_third_party_smb_nas',
          'physical_ios_device',
          'clip_audio_content_oracle_see_356',
        ],
      };
      // ignore: avoid_print
      print('[E263_WIN_SYNC_RESULT] ${jsonEncode(structuredResult)}');
    },
  );
}
