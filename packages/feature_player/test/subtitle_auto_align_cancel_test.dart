import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

final class _InstantEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    return Ok(
      AudioSpeechEnvelope.fromSpeechSpans(
        const <AudioSpeechSpan>[
          AudioSpeechSpan(startMs: 1000, endMs: 3000),
        ],
        durationMs: 10000,
        frameMs: frameMs,
        isNeuralVad: true,
      ),
    );
  }
}

final class _RecordingAlignRepo extends Fake implements SubtitleRepository {
  CancelToken? receivedCancelToken;
  final Completer<
      Result<
          ({
            AlignedSubtitleTrack track,
            int appliedOffsetMs,
            int segmentCount,
            double scale,
            double confidence,
            bool isReliable,
          }),
          EchoError>> completer = Completer();

  static const _track = AlignedSubtitleTrack(
    mediaId: 'm1',
    primaryBindingId: 'b1',
    primaryLanguageCode: 'en',
    primaryOriginType: 'local_file',
    cues: [],
  );

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId, {
    StudyLibraryId? libraryId,
  }) async =>
      const Ok(_track);

  @override
  Future<Result<List<SubtitleTrackCandidate>, EchoError>> listSlotCandidates({
    required String mediaId,
    required SubtitleSlot slot,
  }) async =>
      const Ok(<SubtitleTrackCandidate>[]);

  @override
  Future<
      Result<
          ({
            AlignedSubtitleTrack track,
            int appliedOffsetMs,
            int segmentCount,
            double scale,
            double confidence,
            bool isReliable,
          }),
          EchoError>> autoAlignTrackWithAudio({
    required String mediaId,
    required SubtitleSlot slot,
    required AudioSpeechEnvelope envelope,
    int maxShiftMs = 120000,
    CancelToken? cancelToken,
  }) {
    receivedCancelToken = cancelToken;
    return completer.future;
  }
}

void main() {
  testWidgets(
    'SubtitleTrackManagerSheet forwards CancelToken into autoAlignTrackWithAudio (#230)',
    (tester) async {
      final repo = _RecordingAlignRepo();
      var trackUpdated = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...requiredFakePlayerPortOverrides(),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            playerAudioEnvelopeExtractorProvider
                .overrideWithValue(_InstantEnvelopeExtractor()),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(
              EchoStyleRegistry.resolve(brightness: Brightness.light),
              Brightness.light,
            ),
            home: Scaffold(
              body: SubtitleTrackManagerSheet(
                mediaId: 'm1',
                sourceUri: '/tmp/demo.mp4',
                repository: PlayerSubtitleTrackFacade(repo),
                pickLocalSubtitle: () async => null,
                slotController: ValueNotifier<SubtitleSlot?>(
                  SubtitleSlot.primaryTarget,
                ),
                onTrackUpdated: (_) => trackUpdated = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final alignBtn = find.byKey(const ValueKey<String>('sub_auto_align_btn'));
      expect(alignBtn, findsOneWidget);
      await tester.tap(alignBtn);
      await tester.pump();

      expect(
        repo.receivedCancelToken,
        isNotNull,
        reason: 'autoAlignTrackWithAudio must receive the active CancelToken',
      );
      expect(repo.receivedCancelToken!.isCancelled, isFalse);

      // Tapping again cancels the active token, shows one warning toast, and
      // prevents stale UI update.
      await tester.tap(alignBtn);
      await tester.pump();
      expect(repo.receivedCancelToken!.isCancelled, isTrue);
      expect(
        find.byKey(const ValueKey<String>('echo_overlay_toast')),
        findsOneWidget,
      );
      expect(find.text('已取消自动对齐'), findsOneWidget);

      repo.completer.complete(
        const Err(EchoError(code: EchoErrorCode.cancelled, message: 'cancelled')),
      );
      await tester.pumpAndSettle();
      expect(trackUpdated, isFalse);
    },
  );

  testWidgets(
    'SubtitleTrackManagerSheet clears spinner on error, preserves manual delay, and succeeds on retry (#263)',
    (tester) async {
      final repo = _SequencedAlignRepo();
      var attempt = 0;
      final extractor = _CallbackEnvelopeExtractor((_) async {
        attempt++;
        if (attempt == 1) {
          return const Err(
            EchoError(
              code: EchoErrorCode.networkError,
              message: '提取远程/SMB 音轨长时间无进展，已自动中止，请检查网络后重试',
            ),
          );
        }
        return Ok(
          AudioSpeechEnvelope.fromSpeechSpans(
            const <AudioSpeechSpan>[
              AudioSpeechSpan(startMs: 1000, endMs: 3000),
            ],
            durationMs: 10000,
            frameMs: 100,
            isNeuralVad: true,
          ),
        );
      });

      AlignedSubtitleTrack? lastUpdated;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...requiredFakePlayerPortOverrides(),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            playerAudioEnvelopeExtractorProvider.overrideWithValue(extractor),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(
              EchoStyleRegistry.resolve(brightness: Brightness.light),
              Brightness.light,
            ),
            home: Scaffold(
              body: SubtitleTrackManagerSheet(
                mediaId: 'm1',
                sourceScheme: 'smb',
                sourceUri: 'http://127.0.0.1:57856/tok/4/Shameless.S01E01.mkv',
                repository: PlayerSubtitleTrackFacade(repo),
                pickLocalSubtitle: () async => null,
                slotController: ValueNotifier<SubtitleSlot?>(
                  SubtitleSlot.primaryTarget,
                ),
                onTrackUpdated: (t) => lastUpdated = t,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final alignBtn = find.byKey(const ValueKey<String>('sub_auto_align_btn'));
      // 1. First tap fails with truthful error and clears spinner.
      await tester.tap(alignBtn);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('长时间无进展'), findsOneWidget);
      expect(lastUpdated, isNull);

      // 2. Manual delay nudge remains functional after error.
      await tester.tap(find.byKey(const ValueKey<String>('sub_offset_plus_btn')));
      await tester.pumpAndSettle();
      expect(repo.manualOffsets, <int>[100]);

      // 3. Retry tap succeeds and updates track.
      await tester.tap(alignBtn);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(lastUpdated, isNotNull);
      expect(lastUpdated!.primaryOffsetMs, 400);
      expect(find.textContaining('已自动对齐视频音频'), findsOneWidget);
    },
  );

  testWidgets(
    'SubtitleTrackManagerSheet cancels SMB auto-align on app backgrounding and media switch without late writebacks (#263)',
    (tester) async {
      final repo = _SequencedAlignRepo();
      final pendingEnv = Completer<Result<AudioSpeechEnvelope, EchoError>>();
      CancelToken? activeToken;
      final extractor = _CallbackEnvelopeExtractor((token) {
        activeToken = token;
        return pendingEnv.future;
      });

      var updatedCount = 0;
      String currentMediaId = 'm1';
      final slotController = ValueNotifier<SubtitleSlot?>(
        SubtitleSlot.primaryTarget,
      );
      addTearDown(slotController.dispose);
      late StateSetter outerSetState;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...requiredFakePlayerPortOverrides(),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            playerAudioEnvelopeExtractorProvider.overrideWithValue(extractor),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(
              EchoStyleRegistry.resolve(brightness: Brightness.light),
              Brightness.light,
            ),
            home: StatefulBuilder(
              builder: (context, setState) {
                outerSetState = setState;
                return Scaffold(
                  body: SubtitleTrackManagerSheet(
                    mediaId: currentMediaId,
                    sourceScheme: 'smb',
                    sourceUri: 'http://127.0.0.1:57856/tok/4/Shameless.S01E01.mkv',
                    repository: PlayerSubtitleTrackFacade(repo),
                    pickLocalSubtitle: () async => null,
                    slotController: slotController,
                    onTrackUpdated: (_) => updatedCount++,
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final alignBtn = find.byKey(const ValueKey<String>('sub_auto_align_btn'));
      await tester.tap(alignBtn);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(activeToken, isNotNull);
      expect(activeToken!.isCancelled, isFalse);

      // Screen lock / backgrounding must NOT kill active alignment at ms 0:
      // allow iOS beginBackgroundTask grace period to finish or return
      // BACKGROUND_EXPIRED, and defer toast display until AppLifecycleState.resumed
      // so the user never misses feedback while the screen is locked (#263).
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(activeToken!.isCancelled, isFalse);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Simulate native BACKGROUND_EXPIRED while screen is locked:
      // toast is held (not flashed to a dark screen) until resume.
      pendingEnv.complete(
        const Err(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: '锁屏或后台时间过长，自动对齐已暂停，返回后可点击重试',
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('锁屏或后台时间过长'), findsNothing);
      expect(updatedCount, 0);

      // Unlocking / returning to foreground clears spinner and surfaces the deferred notice.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('锁屏或后台时间过长'), findsOneWidget);

      // Switch media while a new align is running: spinner clears immediately.
      final pendingEnv2 = Completer<Result<AudioSpeechEnvelope, EchoError>>();
      extractor.handler = (token) {
        activeToken = token;
        return pendingEnv2.future;
      };
      await tester.tap(alignBtn);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      outerSetState(() => currentMediaId = 'm2');
      await tester.pump();
      expect(activeToken!.isCancelled, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      pendingEnv2.complete(
        Ok(
          AudioSpeechEnvelope.fromSpeechSpans(
            const <AudioSpeechSpan>[
              AudioSpeechSpan(startMs: 1000, endMs: 3000),
            ],
            durationMs: 10000,
            frameMs: 100,
            isNeuralVad: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(updatedCount, 0);
    },
  );

  testWidgets(
    'SubtitleTrackManagerSheet uses audioController active track + httpHeaders, keeps delay row label free of inline stage text, and isolates per-slot aligning (#263)',
    (tester) async {
      final repo = _SequencedAlignRepo();
      String? capturedTrackId;
      Map<String, String>? capturedHeaders;
      final pending = Completer<Result<AudioSpeechEnvelope, EchoError>>();
      void Function(TaskProgress)? capturedOnProgress;
      final extractor = _CapturingEnvelopeExtractor((
        trackId,
        headers,
        onProgress,
      ) {
        capturedTrackId = trackId;
        capturedHeaders = headers;
        capturedOnProgress = onProgress;
        return pending.future;
      });
      final audioController = AudioTrackSessionController(
        mediaId: 'm1',
        tracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(id: '1', title: 'Music Only', languageCode: 'und'),
          AudioTrackDescriptor(id: '2', title: 'English DD5.1', languageCode: 'eng'),
        ],
        initialActiveTrackId: '2',
      );
      addTearDown(audioController.dispose);
      final slotController = ValueNotifier<SubtitleSlot?>(
        SubtitleSlot.primaryTarget,
      );
      addTearDown(slotController.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...requiredFakePlayerPortOverrides(),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            playerAudioEnvelopeExtractorProvider.overrideWithValue(extractor),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(
              EchoStyleRegistry.resolve(brightness: Brightness.light),
              Brightness.light,
            ),
            home: Scaffold(
              body: SubtitleTrackManagerSheet(
                mediaId: 'm1',
                sourceScheme: 'webdav',
                sourceUri: 'https://dav.example.com/ep1.mkv',
                httpHeaders: const <String, String>{'Authorization': 'Basic dGVzdA=='},
                audioController: audioController,
                repository: PlayerSubtitleTrackFacade(repo),
                pickLocalSubtitle: () async => null,
                slotController: slotController,
                onTrackUpdated: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final alignBtn = find.byKey(const ValueKey<String>('sub_auto_align_btn'));
      final beforeAlignBtnRect = tester.getRect(alignBtn);
      expect(find.text('延迟时间'), findsOneWidget);

      // Tap auto-align on Primary without touching Audio tab: MUST forward
      // activeTrackId='2' and httpHeaders, keep the delay row label static
      // (zero inline stage text), and indicate busy state only inside the
      // 32x28 auto-align button.
      await tester.tap(alignBtn);
      await tester.pump();
      expect(capturedTrackId, '2');
      expect(capturedHeaders?['Authorization'], 'Basic dGVzdA==');
      expect(find.text('延迟时间'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('sub_auto_align_progress')), findsNothing);
      expect(find.textContaining('正在准备'), findsNothing);
      expect(find.textContaining('再点一次'), findsNothing);
      expect(
        find.descendant(
          of: alignBtn,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(tester.getRect(alignBtn), beforeAlignBtnRect);

      capturedOnProgress?.call(
        const TaskProgress(completed: 1, total: 3, message: '正在解码全片音轨…'),
      );
      await tester.pump();
      expect(find.text('延迟时间'), findsOneWidget);
      expect(find.textContaining('正在解码全片音轨'), findsNothing);
      // Real determinate progress ring renders inside the existing 32x28 button.
      final indicator = tester.widget<CircularProgressIndicator>(
        find.descendant(
          of: alignBtn,
          matching: find.byType(CircularProgressIndicator),
        ),
      );
      expect(indicator.value, isNotNull);
      expect(indicator.value!, closeTo(0.316, 0.05));
      expect(tester.getRect(alignBtn), beforeAlignBtnRect);

      // Switching to Secondary while Primary aligns must NOT show Secondary as aligning.
      slotController.value = SubtitleSlot.secondaryNative;
      await tester.pump();
      expect(
        find.descendant(
          of: alignBtn,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );

      // Switch back to Primary and finish cleanly.
      slotController.value = SubtitleSlot.primaryTarget;
      await tester.pump();
      expect(
        find.descendant(
          of: alignBtn,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      pending.complete(
        Ok(
          AudioSpeechEnvelope.fromSpeechSpans(
            const <AudioSpeechSpan>[
              AudioSpeechSpan(startMs: 1000, endMs: 3000),
            ],
            durationMs: 10000,
            frameMs: 100,
            isNeuralVad: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: alignBtn,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
      expect(find.text('延迟时间'), findsOneWidget);
      expect(find.textContaining('正在计算'), findsNothing);
    },
  );

  testWidgets(
    'SubtitleTrackManagerSheet escalates to Pass-2 fallback sparse windows without re-decoding Pass-1 when Pass-1 is inconclusive (#263)',
    (tester) async {
      final longCues = <ParsedSubtitleCue>[
        for (var i = 0; i < 60; i++)
          ParsedSubtitleCue(
            index: i + 1,
            startMs: 10000 + i * 5500,
            endMs: 10000 + i * 5500 + 2400,
            text: 'Sentence $i with typical spoken duration.',
          ),
      ];
      final repo = _Pass2EscalatingAlignRepo(longCues);
      final extractor = _SparsePassRecordingExtractor();
      AlignedSubtitleTrack? updated;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...requiredFakePlayerPortOverrides(),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            playerAudioEnvelopeExtractorProvider.overrideWithValue(extractor),
          ],
          child: MaterialApp(
            theme: buildEchoTheme(
              EchoStyleRegistry.resolve(brightness: Brightness.light),
              Brightness.light,
            ),
            home: Scaffold(
              body: SubtitleTrackManagerSheet(
                mediaId: 'm_long',
                sourceScheme: 'smb',
                sourceUri: 'http://127.0.0.1:57856/tok/4/long.mkv',
                repository: PlayerSubtitleTrackFacade(repo),
                pickLocalSubtitle: () async => null,
                slotController: ValueNotifier<SubtitleSlot?>(
                  SubtitleSlot.primaryTarget,
                ),
                onTrackUpdated: (t) => updated = t,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('sub_auto_align_btn')));
      await tester.pumpAndSettle();

      expect(extractor.requestedPrimarySets, hasLength(2));
      expect(extractor.requestedPrimarySets[0], hasLength(3));
      expect(extractor.requestedPrimarySets[1], hasLength(2));
      expect(repo.seenWindowCounts, <int>[3, 5]);
      expect(updated, isNotNull);
      expect(updated!.primaryOffsetMs, -3200);
      expect(find.textContaining('已自动对齐视频音频'), findsOneWidget);
    },
  );

  test(
    'PlayerSubtitleTrackFacade.planAudioProbeWindows uses authoritative primaryRawCues for scaled and multi-segment timelineMaps without lossy inverse math (#263)',
    () {
      const scale = 25.0 / 23.976023976; // ~1.04271
      final rawCues = List<ParsedSubtitleCue>.generate(
        80,
        (i) => ParsedSubtitleCue(
          index: i + 1,
          startMs: 10000 + i * 6000,
          endMs: 12400 + i * 6000,
          text: 'Dialogue line ${i + 1}',
        ),
      );
      const multiSegMap = SubtitleTimelineMap(
        scale: scale,
        segments: <SubtitleTimelineSegment>[
          SubtitleTimelineSegment(
            startCueIndex: 1,
            endCueIndex: 40,
            offsetMs: 1200,
          ),
          SubtitleTimelineSegment(
            startCueIndex: 41,
            endCueIndex: 80,
            offsetMs: 14500,
          ),
        ],
      );
      final facade = PlayerSubtitleTrackFacade(_SequencedAlignRepo());

      final unscaledSnap = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId.en,
        mediaId: 'm_scale',
        cefrLevel: 'B1',
        primary: RawSubtitleTrackData(
          bindingId: 'b1',
          languageCode: 'en',
          originType: 'local',
          rawCues: rawCues,
        ),
        secondary: null,
      );
      final transformedSnap = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId.en,
        mediaId: 'm_scale',
        cefrLevel: 'B1',
        primary: RawSubtitleTrackData(
          bindingId: 'b1',
          languageCode: 'en',
          originType: 'local',
          offsetMs: -750,
          timelineMap: multiSegMap,
          rawCues: rawCues,
        ),
        secondary: null,
      );

      final unscaledPlan = facade.planAudioProbeWindows(
        track: unscaledSnap.toAlignedTrack(),
        slot: SubtitleSlot.primaryTarget,
        mediaDurationMs: 520000,
      );
      final transformedPlan = facade.planAudioProbeWindows(
        track: transformedSnap.toAlignedTrack(),
        slot: SubtitleSlot.primaryTarget,
        mediaDurationMs: 520000,
      );

      expect(transformedPlan.primary, hasLength(unscaledPlan.primary.length));
      for (var i = 0; i < unscaledPlan.primary.length; i++) {
        expect(
          transformedPlan.primary[i].targetStartMs,
          equals(unscaledPlan.primary[i].targetStartMs),
        );
      }
    },
  );
}

final class _CapturingEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  _CapturingEnvelopeExtractor(this.handler);

  final Future<Result<AudioSpeechEnvelope, EchoError>> Function(
    String? audioTrackId,
    Map<String, String>? httpHeaders,
    void Function(TaskProgress)? onProgress,
  ) handler;

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) =>
      handler(audioTrackId, httpHeaders, onProgress);
}

final class _CallbackEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  _CallbackEnvelopeExtractor(this.handler);

  Future<Result<AudioSpeechEnvelope, EchoError>> Function(CancelToken? token)
      handler;

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) =>
      handler(cancelToken);
}

final class _SequencedAlignRepo extends Fake implements SubtitleRepository {
  final List<int> manualOffsets = <int>[];

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId, {
    StudyLibraryId? libraryId,
  }) async =>
      Ok(
        AlignedSubtitleTrack(
          mediaId: mediaId,
          primaryBindingId: 'b1',
          primaryLanguageCode: 'en',
          primaryOriginType: 'online',
          cues: const [],
        ),
      );

  @override
  Future<Result<List<SubtitleTrackCandidate>, EchoError>> listSlotCandidates({
    required String mediaId,
    required SubtitleSlot slot,
  }) async =>
      const Ok(<SubtitleTrackCandidate>[]);

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> updateTrackOffset({
    required String mediaId,
    required SubtitleSlot slot,
    required int offsetMs,
  }) async {
    manualOffsets.add(offsetMs);
    return Ok(
      AlignedSubtitleTrack(
        mediaId: mediaId,
        primaryBindingId: 'b1',
        primaryLanguageCode: 'en',
        primaryOriginType: 'online',
        primaryOffsetMs: offsetMs,
        cues: const [],
      ),
    );
  }

  @override
  Future<
      Result<
          ({
            AlignedSubtitleTrack track,
            int appliedOffsetMs,
            int segmentCount,
            double scale,
            double confidence,
            bool isReliable,
          }),
          EchoError>> autoAlignTrackWithAudio({
    required String mediaId,
    required SubtitleSlot slot,
    required AudioSpeechEnvelope envelope,
    int maxShiftMs = 120000,
    CancelToken? cancelToken,
  }) async {
    return Ok((
      track: AlignedSubtitleTrack(
        mediaId: mediaId,
        primaryBindingId: 'b1',
        primaryLanguageCode: 'en',
        primaryOriginType: 'online',
        primaryOffsetMs: 400,
        cues: const [],
      ),
      appliedOffsetMs: 400,
      segmentCount: 1,
      scale: 1.0,
      confidence: 5.2,
      isReliable: true,
    ));
  }
}

final class _Pass2EscalatingAlignRepo extends Fake implements SubtitleRepository {
  _Pass2EscalatingAlignRepo(this._cues);

  final List<ParsedSubtitleCue> _cues;
  final List<int> seenWindowCounts = <int>[];

  @override
  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId, {
    StudyLibraryId? libraryId,
  }) async =>
      Ok(
        AlignedSubtitleTrack(
          mediaId: mediaId,
          primaryBindingId: 'b1',
          primaryLanguageCode: 'en',
          primaryOriginType: 'online',
          cues: _cues,
        ),
      );

  @override
  Future<Result<List<SubtitleTrackCandidate>, EchoError>> listSlotCandidates({
    required String mediaId,
    required SubtitleSlot slot,
  }) async =>
      const Ok(<SubtitleTrackCandidate>[]);

  @override
  Future<
      Result<
          ({
            AlignedSubtitleTrack track,
            int appliedOffsetMs,
            int segmentCount,
            double scale,
            double confidence,
            bool isReliable,
          }),
          EchoError>> autoAlignTrackWithAudio({
    required String mediaId,
    required SubtitleSlot slot,
    required AudioSpeechEnvelope envelope,
    int maxShiftMs = 120000,
    CancelToken? cancelToken,
  }) async {
    seenWindowCounts.add(envelope.probeWindows.length);
    if (envelope.probeWindows.length < 5) {
      return const Err(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '音频特征不足以自动对齐，请手动微调',
        ),
      );
    }
    return Ok((
      track: AlignedSubtitleTrack(
        mediaId: mediaId,
        primaryBindingId: 'b1',
        primaryLanguageCode: 'en',
        primaryOriginType: 'online',
        primaryOffsetMs: -3200,
        cues: _cues,
      ),
      appliedOffsetMs: -3200,
      segmentCount: 1,
      scale: 1.0,
      confidence: 7.4,
      isReliable: true,
    ));
  }
}

final class _SparsePassRecordingExtractor
    implements MediaAudioEnvelopeExtractor {
  final List<List<AudioProbeWindow>> requestedPrimarySets =
      <List<AudioProbeWindow>>[];

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    requestedPrimarySets.add(List<AudioProbeWindow>.of(probeWindows));
    onProgress?.call(const TaskProgress(completed: 100, total: 100, isDone: true));
    return Ok(
      AudioSpeechEnvelope.fromProbeWindows(
        probeWindows
            .map(
              (w) => AudioSpeechWindow(
                startMs: w.targetStartMs,
                durationMs: w.durationMs,
                speechSpans: <AudioSpeechSpan>[
                  AudioSpeechSpan(
                    startMs: w.targetStartMs + 2000,
                    endMs: w.targetStartMs + 12000,
                  ),
                ],
              ),
            )
            .toList(growable: false),
        frameMs: frameMs,
      ),
    );
  }
}
