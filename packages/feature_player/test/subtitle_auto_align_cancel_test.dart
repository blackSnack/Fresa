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
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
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

      // Backgrounding cancels active SMB alignment immediately and clears spinner.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(activeToken!.isCancelled, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('应用进入后台'), findsOneWidget);

      // Late completion must be discarded cleanly.
      pendingEnv.complete(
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
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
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
