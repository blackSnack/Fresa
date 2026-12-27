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
}
