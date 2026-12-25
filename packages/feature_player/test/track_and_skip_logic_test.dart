import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/src/application/audio_track_session_controller.dart';
import 'package:feature_player/src/application/track_and_skip_models.dart';
import 'package:flutter_test/flutter_test.dart';

final class _SpyPlaybackTransport implements PlaybackTransportPort {
  _SpyPlaybackTransport({
    required List<PlaybackAudioTrack> tracks,
    String? initialActiveTrackId,
  }) : _state = PlaybackTransportState(
          duration: const Duration(minutes: 45),
          audioTracks: List<PlaybackAudioTrack>.unmodifiable(tracks),
          activeAudioTrackId: initialActiveTrackId,
        );

  final FakeVideoRenderSurface _surface = FakeVideoRenderSurface();
  final StreamController<PlaybackTransportState> _stateController =
      StreamController<PlaybackTransportState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  PlaybackTransportState _state;
  final List<({String trackId, AudioTrackConfig? config})> selectCalls =
      <({String trackId, AudioTrackConfig? config})>[];
  final List<({AudioTrackConfig config, bool preventClipping})> applyCalls =
      <({AudioTrackConfig config, bool preventClipping})>[];

  Result<void, EchoError>? nextApplyResult;
  Result<void, EchoError>? nextSelectResult;

  @override
  VideoRenderSurface get renderSurface => _surface;

  @override
  PlaybackTransportState get currentState => _state;

  @override
  Stream<PlaybackTransportState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Future<Result<void, EchoError>> open(
    MediaSourceHandle source, {
    Duration initialPosition = Duration.zero,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> play() async => const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> pause() async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> seek(Duration position) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> setRate(double rate) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(
    String trackId, {
    AudioTrackConfig? config,
  }) async {
    selectCalls.add((trackId: trackId, config: config));
    final forced = nextSelectResult;
    if (forced != null) return forced;
    _state = _state.copyWith(
      activeAudioTrackId: trackId,
      activeTrackConfig: config,
    );
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> applyAudioTrackConfig(
    AudioTrackConfig config, {
    bool preventClipping = true,
  }) async {
    applyCalls.add((config: config, preventClipping: preventClipping));
    final forced = nextApplyResult;
    if (forced != null) return forced;
    _state = _state.copyWith(activeTrackConfig: config);
    _stateController.add(_state);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> clearAbLoop() async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<CapturedVideoFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async =>
      const Err<CapturedVideoFrame, EchoError>(
        EchoError(code: EchoErrorCode.resourceUnavailable, message: 'unused'),
      );

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _positionController.close();
  }
}

void main() {
  group('AudioTrackDescriptor', () {
    test('maps to MediaTrackCandidate and supports value equality', () {
      const a = AudioTrackDescriptor(
        id: 't1',
        title: 'English 5.1',
        languageCode: 'en',
        isDefault: true,
      );
      const b = AudioTrackDescriptor(
        id: 't1',
        title: 'English 5.1',
        languageCode: 'en',
        isDefault: true,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.toString(), contains('t1'));

      final candidate = a.toCandidate();
      expect(candidate.id, 't1');
      expect(candidate.label, 'English 5.1');
      expect(candidate.languageTag, 'en');
      expect(candidate.isDefault, isTrue);
    });
  });

  group('AudioTrackAdjustmentRules', () {
    test('steps, snaps, and clamps delay within [-10000, +10000] at 50ms', () {
      expect(AudioTrackAdjustmentRules.stepDelayMs(0, 1), 50);
      expect(AudioTrackAdjustmentRules.stepDelayMs(0, -3), -150);
      expect(AudioTrackAdjustmentRules.stepDelayMs(9950, 5), 10000);
      expect(AudioTrackAdjustmentRules.stepDelayMs(-9950, -5), -10000);
      expect(AudioTrackAdjustmentRules.snapAndClampDelayMs(123), 100);
      expect(AudioTrackAdjustmentRules.snapAndClampDelayMs(126), 150);
      expect(AudioTrackAdjustmentRules.snapAndClampDelayMs(-126), -150);
      expect(AudioTrackAdjustmentRules.snapAndClampDelayMs(15000), 10000);
      expect(AudioTrackAdjustmentRules.snapAndClampDelayMs(-15000), -10000);
    });

    test('steps and clamps gain within [-20, +20] at 1dB', () {
      expect(AudioTrackAdjustmentRules.stepGainDb(0, 1), 1);
      expect(AudioTrackAdjustmentRules.stepGainDb(0, -4), -4);
      expect(AudioTrackAdjustmentRules.stepGainDb(19, 5), 20);
      expect(AudioTrackAdjustmentRules.stepGainDb(-19, -5), -20);
      expect(AudioTrackAdjustmentRules.clampGainDb(25), 20);
      expect(AudioTrackAdjustmentRules.clampGainDb(-25), -20);
    });

    test('resetDelay and resetGain reset independently', () {
      final original = AudioTrackConfig(
        trackId: 't1',
        delayMs: 350,
        gainDb: 6,
        language: LanguageTag('en'),
        title: 'English',
        isDefault: true,
      );

      final delayReset = AudioTrackAdjustmentRules.resetDelay(original);
      expect(delayReset.delayMs, 0);
      expect(delayReset.gainDb, 6);
      expect(delayReset.title, 'English');
      expect(delayReset.isDefault, isTrue);

      final gainReset = AudioTrackAdjustmentRules.resetGain(original);
      expect(gainReset.delayMs, 350);
      expect(gainReset.gainDb, 0);
      expect(gainReset.language, LanguageTag('en'));
    });

    test('formats delay ms and gain dB with explicit signs', () {
      expect(AudioTrackAdjustmentRules.formatDelayMs(0), '0 ms');
      expect(AudioTrackAdjustmentRules.formatDelayMs(500), '+500 ms');
      expect(AudioTrackAdjustmentRules.formatDelayMs(-150), '-150 ms');
      expect(AudioTrackAdjustmentRules.formatGainDb(0), '0 dB');
      expect(AudioTrackAdjustmentRules.formatGainDb(3), '+3 dB');
      expect(AudioTrackAdjustmentRules.formatGainDb(-5), '-5 dB');
    });

    test('maps video ranges to media audio ranges per D9', () {
      final positiveDelay = AudioTrackAdjustmentRules.mapVideoRangeToMediaRange(
        videoStartMs: 10000,
        videoEndMs: 13000,
        delayMs: 500,
      );
      expect(positiveDelay.isOk, isTrue);
      expect(positiveDelay.valueOrNull!.decodeStartMs, 9500);
      expect(positiveDelay.valueOrNull!.decodeEndMs, 12500);
      expect(positiveDelay.valueOrNull!.leadingSilenceMs, 0);
      expect(positiveDelay.valueOrNull!.clipDurationMs, 3000);
      expect(positiveDelay.valueOrNull!.shouldDecode, isTrue);

      final negativeDelay = AudioTrackAdjustmentRules.mapVideoRangeToMediaRange(
        videoStartMs: 10000,
        videoEndMs: 13000,
        delayMs: -500,
      );
      expect(negativeDelay.isOk, isTrue);
      expect(negativeDelay.valueOrNull!.decodeStartMs, 10500);
      expect(negativeDelay.valueOrNull!.decodeEndMs, 13500);
      expect(negativeDelay.valueOrNull!.leadingSilenceMs, 0);
      expect(negativeDelay.valueOrNull!.shouldDecode, isTrue);

      final partialLeadingSilence =
          AudioTrackAdjustmentRules.mapVideoRangeToMediaRange(
        videoStartMs: 1000,
        videoEndMs: 3000,
        delayMs: 1500,
      );
      expect(partialLeadingSilence.isOk, isTrue);
      expect(partialLeadingSilence.valueOrNull!.decodeStartMs, 0);
      expect(partialLeadingSilence.valueOrNull!.decodeEndMs, 1500);
      expect(partialLeadingSilence.valueOrNull!.leadingSilenceMs, 500);
      expect(partialLeadingSilence.valueOrNull!.clipDurationMs, 2000);
      expect(partialLeadingSilence.valueOrNull!.shouldDecode, isTrue);

      final fullyBeforeZero =
          AudioTrackAdjustmentRules.mapVideoRangeToMediaRange(
        videoStartMs: 1000,
        videoEndMs: 3000,
        delayMs: 3500,
      );
      expect(fullyBeforeZero.isOk, isTrue);
      expect(fullyBeforeZero.valueOrNull!.decodeStartMs, 0);
      expect(fullyBeforeZero.valueOrNull!.decodeEndMs, 0);
      expect(fullyBeforeZero.valueOrNull!.leadingSilenceMs, 2000);
      expect(fullyBeforeZero.valueOrNull!.clipDurationMs, 2000);
      expect(fullyBeforeZero.valueOrNull!.shouldDecode, isFalse);

      final invalid = AudioTrackAdjustmentRules.mapVideoRangeToMediaRange(
        videoStartMs: 5000,
        videoEndMs: 5000,
        delayMs: 0,
      );
      expect(invalid.isErr, isTrue);
      expect(invalid.errorOrNull!.code, EchoErrorCode.invalidInput);
    });
  });

  group('SeriesAudioTrackMatcher', () {
    test('matches built-in base packs, prefers isDefault, never falls back', () {
      const sourceJa = AudioTrackDescriptor(
        id: 'ep1-a2',
        title: 'Japanese Original',
        languageCode: 'ja',
      );

      final matched = SeriesAudioTrackMatcher.matchEpisodeTrack(
        sourceTrack: sourceJa,
        targetTracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(
            id: 'ep2-en',
            title: 'English',
            languageCode: 'en',
            isDefault: true,
          ),
          AudioTrackDescriptor(
            id: 'ep2-ja-1',
            title: 'JP Alt',
            languageCode: 'jpn',
          ),
          AudioTrackDescriptor(
            id: 'ep2-ja-2',
            title: 'JP Main',
            languageCode: 'ja',
            isDefault: true,
          ),
        ],
      );
      expect(matched, 'ep2-ja-2');

      final noMatch = SeriesAudioTrackMatcher.matchEpisodeTrack(
        sourceTrack: sourceJa,
        targetTracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(
            id: 'ep3-en',
            title: 'English',
            languageCode: 'en',
            isDefault: true,
          ),
          AudioTrackDescriptor(
            id: 'ep3-es',
            title: 'Spanish',
            languageCode: 'es',
          ),
        ],
      );
      expect(noMatch, isNull);
    });

    test('matches all 5 base packs including zh/es/ko/en aliases', () {
      const cases = <({String src, String dst})>[
        (src: 'en', dst: 'eng'),
        (src: 'es', dst: 'spa'),
        (src: 'ja', dst: 'jpn'),
        (src: 'zh', dst: 'zh-CN'),
        (src: 'ko', dst: 'kor'),
      ];
      for (final c in cases) {
        final result = SeriesAudioTrackMatcher.matchEpisodeTrack(
          sourceTrack: AudioTrackDescriptor(
            id: 'src',
            title: 'Source',
            languageCode: c.src,
          ),
          targetTracks: <AudioTrackDescriptor>[
            const AudioTrackDescriptor(
              id: 'other',
              title: 'French',
              languageCode: 'fr',
              isDefault: true,
            ),
            AudioTrackDescriptor(
              id: 'hit',
              title: 'Target',
              languageCode: c.dst,
            ),
          ],
        );
        expect(result, 'hit', reason: 'Expected ${c.src} to match ${c.dst}');
      }
    });

    test('matches non-base languages by normalized primary subtag', () {
      const sourceFr = AudioTrackDescriptor(
        id: 't-fr',
        title: 'French',
        languageCode: 'fr_CA',
      );
      final hit = SeriesAudioTrackMatcher.matchEpisodeTrack(
        sourceTrack: sourceFr,
        targetTracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(
            id: 'de',
            title: 'German',
            languageCode: 'de',
            isDefault: true,
          ),
          AudioTrackDescriptor(
            id: 'fr-1',
            title: 'French FR',
            languageCode: 'FR-fr',
          ),
          AudioTrackDescriptor(
            id: 'fr-2',
            title: 'French Default',
            languageCode: 'fr',
            isDefault: true,
          ),
        ],
      );
      expect(hit, 'fr-2');

      final miss = SeriesAudioTrackMatcher.matchEpisodeTrack(
        sourceTrack: sourceFr,
        targetTracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(
            id: 'de',
            title: 'German',
            languageCode: 'de',
            isDefault: true,
          ),
        ],
      );
      expect(miss, isNull);
    });

    test('falls back to normalized title match only when language is unknown', () {
      const unknownSource = AudioTrackDescriptor(
        id: 's1',
        title: '  Director Commentary  ',
        languageCode: 'und',
      );
      final matched = SeriesAudioTrackMatcher.matchEpisodeTrack(
        sourceTrack: unknownSource,
        targetTracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(
            id: 'a1',
            title: 'Main Audio',
            languageCode: 'en',
            isDefault: true,
          ),
          AudioTrackDescriptor(
            id: 'a2',
            title: 'director commentary',
          ),
        ],
      );
      expect(matched, 'a2');

      final skipped = SeriesAudioTrackMatcher.matchEpisodeTrack(
        sourceTrack: const AudioTrackDescriptor(
          id: 's2',
          title: 'Unknown Track',
          languageCode: '',
        ),
        targetTracks: const <AudioTrackDescriptor>[
          AudioTrackDescriptor(
            id: 'a1',
            title: 'Main Audio',
            languageCode: 'en',
            isDefault: true,
          ),
        ],
      );
      expect(skipped, isNull);
    });

    test('matchSeriesEpisodes returns unmodifiable resolved/skipped maps', () {
      const source = AudioTrackDescriptor(
        id: 'ep1-en',
        title: 'English',
        languageCode: 'en',
      );
      final result = SeriesAudioTrackMatcher.matchSeriesEpisodes(
        sourceTrack: source,
        targetEpisodes: const <SeriesAudioEpisodeCandidate>[
          SeriesAudioEpisodeCandidate(
            episodeId: 'ep2',
            tracks: <AudioTrackDescriptor>[
              AudioTrackDescriptor(id: 'ep2-a5', title: 'EN', languageCode: 'en'),
            ],
          ),
          SeriesAudioEpisodeCandidate(
            episodeId: 'ep3',
            tracks: <AudioTrackDescriptor>[
              AudioTrackDescriptor(
                id: 'ep3-a1',
                title: 'ZH',
                languageCode: 'zh',
                isDefault: true,
              ),
            ],
          ),
        ],
      );

      expect(result.resolvedTrackIdsByEpisode, <String, String>{'ep2': 'ep2-a5'});
      expect(result.skippedEpisodeIds, <String>['ep3']);
      expect(
        () => result.resolvedTrackIdsByEpisode['ep4'] = 'x',
        throwsUnsupportedError,
      );
      expect(() => result.skippedEpisodeIds.add('ep4'), throwsUnsupportedError);
    });
  });

  group('SkipIntroOutroRules', () {
    test('formats MM:SS without truncating minutes over 59', () {
      expect(SkipIntroOutroRules.formatMmSs(-1000), '00:00');
      expect(SkipIntroOutroRules.formatMmSs(0), '00:00');
      expect(SkipIntroOutroRules.formatMmSs(120000), '02:00');
      expect(SkipIntroOutroRules.formatMmSs(43 * 60 * 1000), '43:00');
      expect(SkipIntroOutroRules.formatMmSs((105 * 60 + 30) * 1000), '105:30');
    });

    test('parses valid MM:SS and rejects malformed input', () {
      expect(SkipIntroOutroRules.parseMmSs('00:00').valueOrNull, 0);
      expect(SkipIntroOutroRules.parseMmSs('02:00').valueOrNull, 120000);
      expect(SkipIntroOutroRules.parseMmSs('43:00').valueOrNull, 2580000);
      expect(SkipIntroOutroRules.parseMmSs('105:30').valueOrNull, 6330000);

      for (final bad in <String>[
        '',
        '01:60',
        '-1:00',
        'abc',
        ' 02:00',
        '02:00 ',
        '2:5',
        '00:00:00',
      ]) {
        final parsed = SkipIntroOutroRules.parseMmSs(bad);
        expect(parsed.isErr, isTrue, reason: 'Should reject "$bad"');
        expect(parsed.errorOrNull!.code, EchoErrorCode.invalidInput);
      }
    });

    test('computes intro/outro from current position and applies across episodes', () {
      expect(SkipIntroOutroRules.stepDurationMs(1000, -5000), 0);
      expect(SkipIntroOutroRules.stepDurationMs(5000, 10000, maxMs: 12000), 12000);
      expect(SkipIntroOutroRules.introFromCurrentPosition(-300), 0);
      expect(SkipIntroOutroRules.introFromCurrentPosition(90000), 90000);

      final ep1Outro = SkipIntroOutroRules.outroFromCurrentPosition(
        positionMs: 43 * 60 * 1000,
        totalDurationMs: 45 * 60 * 1000,
      );
      expect(ep1Outro, 2 * 60 * 1000);

      final cfg = SkipIntroOutroConfig(outroDurationMs: ep1Outro);
      expect(cfg.outroStartMsFor(50 * 60 * 1000), 48 * 60 * 1000);
    });

    test('formats full and compact summaries', () {
      expect(SkipIntroOutroRules.formatSummary(SkipIntroOutroConfig.disabled), '');
      expect(
        SkipIntroOutroRules.formatCompactSummary(SkipIntroOutroConfig.disabled),
        '',
      );

      final introOnly = SkipIntroOutroConfig(introDurationMs: 90000);
      expect(SkipIntroOutroRules.formatSummary(introOnly), '片头 01:30');
      expect(SkipIntroOutroRules.formatCompactSummary(introOnly), '01:30 · 00:00');

      final outroOnly = SkipIntroOutroConfig(outroDurationMs: 120000);
      expect(SkipIntroOutroRules.formatSummary(outroOnly), '片尾 02:00');
      expect(SkipIntroOutroRules.formatCompactSummary(outroOnly), '00:00 · 02:00');

      final both = SkipIntroOutroConfig(
        introDurationMs: 90000,
        outroDurationMs: 120000,
      );
      expect(SkipIntroOutroRules.formatSummary(both), '片头 01:30 · 片尾 02:00');
      expect(SkipIntroOutroRules.formatCompactSummary(both), '01:30 · 02:00');
    });
  });

  group('PlaybackSkipStateMachine', () {
    final ep1Config = SkipIntroOutroConfig(
      introDurationMs: 90000,
      outroDurationMs: 120000,
    );
    const ep1Duration = 45 * 60 * 1000;

    test('skips intro on fresh open, advances on outro, and skips next episode intro', () {
      final sm = PlaybackSkipStateMachine();

      final openAction = sm.onEpisodeOpened(
        episodeId: 'ep1',
        config: ep1Config,
        totalDurationMs: ep1Duration,
      );
      expect(openAction, const SkipAction.skipIntroTo(90000));
      expect(sm.activeEpisodeId, 'ep1');
      expect(sm.introHandled, isTrue);

      final outroAction = sm.onPositionTick(
        positionMs: 43 * 60 * 1000,
        totalDurationMs: ep1Duration,
        config: ep1Config,
        context: SkipPlaybackContext.normalContinuous,
        hasNextEpisode: true,
      );
      expect(outroAction, const SkipAction.advanceToNextEpisode());
      expect(sm.outroTriggered, isTrue);

      // Next episode with its own intro duration
      final ep2Config = SkipIntroOutroConfig(introDurationMs: 60000);
      final ep2Open = sm.onEpisodeOpened(
        episodeId: 'ep2',
        config: ep2Config,
        totalDurationMs: 40 * 60 * 1000,
        autoAdvanceFromPreviousOutro: true,
      );
      expect(ep2Open, const SkipAction.skipIntroTo(60000));

      // Episode without intro starts from 0
      final ep3Open = sm.onEpisodeOpened(
        episodeId: 'ep3',
        config: SkipIntroOutroConfig.disabled,
        totalDurationMs: 40 * 60 * 1000,
        autoAdvanceFromPreviousOutro: true,
      );
      expect(ep3Open, SkipAction.none);
    });

    test('stops at outro on final episode', () {
      final sm = PlaybackSkipStateMachine();
      sm.onEpisodeOpened(
        episodeId: 'ep-last',
        config: ep1Config,
        totalDurationMs: ep1Duration,
      );
      final action = sm.onPositionTick(
        positionMs: 43 * 60 * 1000 + 100,
        totalDurationMs: ep1Duration,
        config: ep1Config,
        context: SkipPlaybackContext.normalContinuous,
        hasNextEpisode: false,
      );
      expect(action, const SkipAction.stopAtOutro());
    });

    test('suppresses skipping during non-continuous contexts (D43)', () {
      final sm = PlaybackSkipStateMachine();
      sm.onEpisodeOpened(
        episodeId: 'ep1',
        config: ep1Config,
        totalDurationMs: ep1Duration,
        initialPositionMs: 10000,
      );

      for (final ctx in <SkipPlaybackContext>[
        SkipPlaybackContext.singleCueLoop,
        SkipPlaybackContext.abLoop,
        SkipPlaybackContext.shadowing,
        SkipPlaybackContext.clipPreview,
        SkipPlaybackContext.userSeeking,
      ]) {
        expect(
          sm.onPositionTick(
            positionMs: 5000,
            totalDurationMs: ep1Duration,
            config: ep1Config,
            context: ctx,
            hasNextEpisode: true,
          ),
          SkipAction.none,
          reason: 'Intro skip must be suppressed in $ctx',
        );
        expect(
          sm.onPositionTick(
            positionMs: 43 * 60 * 1000 + 500,
            totalDurationMs: ep1Duration,
            config: ep1Config,
            context: ctx,
            hasNextEpisode: true,
          ),
          SkipAction.none,
          reason: 'Outro skip must be suppressed in $ctx',
        );
      }
    });

    test('respects manual seek into intro/outro and re-arms outro on seek back', () {
      final sm = PlaybackSkipStateMachine();
      sm.onEpisodeOpened(
        episodeId: 'ep1',
        config: ep1Config,
        totalDurationMs: ep1Duration,
        initialPositionMs: 120000,
        isResume: true,
      );

      sm.onUserSeek(
        targetPositionMs: 10000,
        config: ep1Config,
        totalDurationMs: ep1Duration,
      );
      expect(sm.userEnteredIntroManually, isTrue);
      expect(
        sm.onPositionTick(
          positionMs: 15000,
          totalDurationMs: ep1Duration,
          config: ep1Config,
          context: SkipPlaybackContext.normalContinuous,
          hasNextEpisode: true,
        ),
        SkipAction.none,
      );

      sm.onUserSeek(
        targetPositionMs: 44 * 60 * 1000,
        config: ep1Config,
        totalDurationMs: ep1Duration,
      );
      expect(sm.userEnteredOutroManually, isTrue);
      expect(
        sm.onPositionTick(
          positionMs: 44 * 60 * 1000 + 1000,
          totalDurationMs: ep1Duration,
          config: ep1Config,
          context: SkipPlaybackContext.normalContinuous,
          hasNextEpisode: true,
        ),
        SkipAction.none,
      );

      // Drag back into main content -> re-arm outro skipping
      sm.onUserSeek(
        targetPositionMs: 20 * 60 * 1000,
        config: ep1Config,
        totalDurationMs: ep1Duration,
      );
      expect(sm.userEnteredOutroManually, isFalse);
      expect(sm.outroTriggered, isFalse);
      expect(
        sm.onPositionTick(
          positionMs: 43 * 60 * 1000,
          totalDurationMs: ep1Duration,
          config: ep1Config,
          context: SkipPlaybackContext.normalContinuous,
          hasNextEpisode: true,
        ),
        const SkipAction.advanceToNextEpisode(),
      );
    });

    test('resume inside intro keeps user position without skipping away', () {
      final sm = PlaybackSkipStateMachine();
      final action = sm.onEpisodeOpened(
        episodeId: 'ep1',
        config: ep1Config,
        totalDurationMs: ep1Duration,
        initialPositionMs: 30000,
        isResume: true,
      );
      expect(action, SkipAction.none);
      expect(sm.introHandled, isTrue);
      expect(
        sm.onPositionTick(
          positionMs: 35000,
          totalDurationMs: ep1Duration,
          config: ep1Config,
          context: SkipPlaybackContext.normalContinuous,
          hasNextEpisode: true,
        ),
        SkipAction.none,
      );
    });
  });

  group('AudioTrackSessionController', () {
    const t1 = AudioTrackDescriptor(
      id: 't1',
      title: 'English',
      languageCode: 'en',
      isDefault: true,
    );
    const t2 = AudioTrackDescriptor(
      id: 't2',
      title: 'Japanese',
      languageCode: 'ja',
    );

    late InMemoryTrackAndSkipPersistence persistence;
    late _SpyPlaybackTransport transport;
    late AudioTrackSessionController controller;

    setUp(() {
      persistence = InMemoryTrackAndSkipPersistence(
        seriesCandidatesByContainer: const <String, List<SeriesAudioEpisodeCandidate>>{
          'series-1': <SeriesAudioEpisodeCandidate>[
            SeriesAudioEpisodeCandidate(
              episodeId: 'ep2',
              tracks: <AudioTrackDescriptor>[
                AudioTrackDescriptor(
                  id: 'ep2-en',
                  title: 'EN',
                  languageCode: 'en',
                  isDefault: true,
                ),
                AudioTrackDescriptor(
                  id: 'ep2-ja',
                  title: 'JA',
                  languageCode: 'ja',
                ),
              ],
            ),
            SeriesAudioEpisodeCandidate(
              episodeId: 'ep3',
              tracks: <AudioTrackDescriptor>[
                AudioTrackDescriptor(
                  id: 'ep3-zh',
                  title: 'ZH',
                  languageCode: 'zh',
                  isDefault: true,
                ),
              ],
            ),
          ],
        },
        nowMs: () => 1700000000000,
      );
      transport = _SpyPlaybackTransport(
        tracks: const <PlaybackAudioTrack>[
          PlaybackAudioTrack(id: 't1', title: 'English', languageCode: 'en'),
          PlaybackAudioTrack(id: 't2', title: 'Japanese', languageCode: 'ja'),
        ],
        initialActiveTrackId: 't1',
      );
      controller = AudioTrackSessionController(
        mediaId: 'ep1',
        containerId: 'series-1',
        tracks: const <AudioTrackDescriptor>[t1, t2],
        persistence: persistence,
        transport: transport,
        initialActiveTrackId: 't1',
        nowMs: () => 1700000000000,
      );
    });

    tearDown(() async {
      await controller.dispose();
      await transport.dispose();
    });

    test('editing active track applies live with anti-clipping and persists', () async {
      final res = await controller.updateTrackAdjustment(
        trackId: 't1',
        delayMs: 523, // snaps to 500
        gainDb: 4,
      );
      expect(res.isOk, isTrue);
      expect(controller.state.configFor('t1').delayMs, 500);
      expect(controller.state.configFor('t1').gainDb, 4);
      expect(transport.applyCalls, hasLength(1));
      expect(transport.applyCalls.single.config.delayMs, 500);
      expect(transport.applyCalls.single.config.gainDb, 4);
      expect(transport.applyCalls.single.preventClipping, isTrue);
      expect(transport.selectCalls, isEmpty);

      final saved = await persistence.loadAudioTrackSettings('ep1');
      expect(saved.valueOrNull, hasLength(1));
      expect(saved.valueOrNull!.single.trackId, 't1');
      expect(saved.valueOrNull!.single.delayMs, 500);
      expect(saved.valueOrNull!.single.gainDb, 4);

      // Independent step and reset
      await controller.stepTrackDelay('t1', 2);
      expect(controller.state.configFor('t1').delayMs, 600);
      expect(controller.state.configFor('t1').gainDb, 4);

      await controller.stepTrackGain('t1', -1);
      expect(controller.state.configFor('t1').gainDb, 3);

      await controller.resetTrackDelay('t1');
      expect(controller.state.configFor('t1').delayMs, 0);
      expect(controller.state.configFor('t1').gainDb, 3);

      await controller.resetTrackGain('t1');
      expect(controller.state.configFor('t1').delayMs, 0);
      expect(controller.state.configFor('t1').gainDb, 0);
    });

    test('editing inactive track never touches transport until switched (D37)', () async {
      final editInactive = await controller.updateTrackAdjustment(
        trackId: 't2',
        delayMs: -250,
        gainDb: 7,
      );
      expect(editInactive.isOk, isTrue);
      expect(controller.state.activeTrackId, 't1');
      expect(transport.selectCalls, isEmpty);
      expect(transport.applyCalls, isEmpty);
      expect(controller.state.configFor('t2').delayMs, -250);
      expect(controller.state.configFor('t2').gainDb, 7);

      // Switching to t2 activates its previously saved delay & gain
      final switchRes = await controller.selectTrack('t2');
      expect(switchRes.isOk, isTrue);
      expect(controller.state.activeTrackId, 't2');
      expect(transport.selectCalls, hasLength(1));
      expect(transport.selectCalls.single.trackId, 't2');
      expect(transport.selectCalls.single.config?.delayMs, -250);
      expect(transport.selectCalls.single.config?.gainDb, 7);

      final selectedId = await persistence.loadSelectedAudioTrackId('ep1');
      expect(selectedId.valueOrNull, 't2');
    });

    test('load restores saved active track and applies its saved config', () async {
      await persistence.saveAudioTrackSetting(
        const MediaAudioTrackSettingRecord(
          mediaId: 'ep1',
          trackId: 't2',
          delayMs: 300,
          gainDb: -2,
          languageCode: 'ja',
          title: 'Japanese',
          updatedAt: 1700000000000,
        ),
        selectAsActive: true,
      );

      final loadRes = await controller.load();
      expect(loadRes.isOk, isTrue);
      expect(controller.state.activeTrackId, 't2');
      expect(controller.state.activeConfig?.delayMs, 300);
      expect(controller.state.activeConfig?.gainDb, -2);
      expect(transport.selectCalls, hasLength(1));
      expect(transport.selectCalls.single.trackId, 't2');
      expect(transport.selectCalls.single.config?.delayMs, 300);
      expect(transport.selectCalls.single.config?.gainDb, -2);
    });

    test('applyActiveTrackToSeries updates only matched episodes on explicit call', () async {
      await controller.selectTrack('t2');
      await controller.updateTrackAdjustment(
        trackId: 't2',
        delayMs: 450,
        gainDb: 3,
      );

      // Before confirmation call, other episodes are untouched
      expect((await persistence.loadSelectedAudioTrackId('ep2')).valueOrNull, isNull);
      expect((await persistence.loadAudioTrackSettings('ep2')).valueOrNull, isEmpty);

      final batchRes = await controller.applyActiveTrackToSeries();
      expect(batchRes.isOk, isTrue);
      expect(batchRes.valueOrNull!.updatedEpisodeCount, 1);
      expect(batchRes.valueOrNull!.skippedEpisodeCount, 1);

      expect((await persistence.loadSelectedAudioTrackId('ep2')).valueOrNull, 'ep2-ja');
      final ep2Settings = (await persistence.loadAudioTrackSettings('ep2')).valueOrNull!;
      expect(ep2Settings, hasLength(1));
      expect(ep2Settings.single.delayMs, 450);
      expect(ep2Settings.single.gainDb, 3);

      // ep3 has no Japanese track -> skipped
      expect((await persistence.loadSelectedAudioTrackId('ep3')).valueOrNull, isNull);
      expect((await persistence.loadAudioTrackSettings('ep3')).valueOrNull, isEmpty);
    });

    test('activeExtractionParams reflects active track only, leaving saved clip untouched', () async {
      final historicalClipSnapshot = AudioExtractionRequest(
        source: MediaSourceHandle(
          uri: 'file:///clip-1.m4a',
          scheme: MediaSourceScheme.local,
        ),
        startMs: 1000,
        endMs: 4000,
        audioTrackId: 't1',
        delayMs: 0,
        gainDb: 0,
      );

      await controller.updateTrackAdjustment(
        trackId: 't1',
        delayMs: 500,
        gainDb: 5,
      );

      final params = controller.activeExtractionParams();
      expect(params.audioTrackId, 't1');
      expect(params.delayMs, 500);
      expect(params.gainDb, 5);
      expect(params.preventClipping, isTrue);

      // Saved historical clip keeps its own immutable parameters
      expect(historicalClipSnapshot.delayMs, 0);
      expect(historicalClipSnapshot.gainDb, 0);
    });

    test('rapid consecutive adjustments coalesce so latest value always wins', () async {
      final f1 = controller.updateTrackAdjustment(trackId: 't1', delayMs: 100, gainDb: 1);
      final f2 = controller.updateTrackAdjustment(trackId: 't1', delayMs: 250, gainDb: 2);
      final f3 = controller.updateTrackAdjustment(trackId: 't1', delayMs: 500, gainDb: 5);
      await Future.wait(<Future<Result<void, EchoError>>>[f1, f2, f3]);

      expect(controller.state.configFor('t1').delayMs, 500);
      expect(controller.state.configFor('t1').gainDb, 5);
      final saved = (await persistence.loadAudioTrackSettings('ep1')).valueOrNull!;
      expect(saved.single.delayMs, 500);
      expect(saved.single.gainDb, 5);
      // Only latest value needs to hit transport & persistence.
      expect(transport.applyCalls, hasLength(1));
      expect(transport.applyCalls.single.config.delayMs, 500);
      expect(transport.applyCalls.single.config.gainDb, 5);
    });

    test('returns Err for unknown trackId and standalone series batch call', () async {
      final unknownSelect = await controller.selectTrack('missing');
      expect(unknownSelect.isErr, isTrue);
      expect(unknownSelect.errorOrNull!.code, EchoErrorCode.notFound);

      final unknownEdit = await controller.updateTrackAdjustment(
        trackId: 'missing',
        delayMs: 100,
      );
      expect(unknownEdit.isErr, isTrue);
      expect(unknownEdit.errorOrNull!.code, EchoErrorCode.notFound);

      final standalone = AudioTrackSessionController(
        mediaId: 'movie-1',
        tracks: const <AudioTrackDescriptor>[t1],
        persistence: persistence,
      );
      final batchRes = await standalone.applyActiveTrackToSeries();
      expect(batchRes.isErr, isTrue);
      expect(batchRes.errorOrNull!.code, EchoErrorCode.invalidInput);
      await standalone.dispose();
    });

    test('load before engine tracks arrive restores persisted track/DSP on updateTracks and preserves existing metadata', () async {
      await persistence.saveAudioTrackSetting(
        const MediaAudioTrackSettingRecord(
          mediaId: 'ep1',
          trackId: 't2',
          delayMs: 350,
          gainDb: -4,
          languageCode: 'ja',
          title: 'Japanese',
          updatedAt: 1700000000000,
        ),
        selectAsActive: true,
      );

      final lateTransport = _SpyPlaybackTransport(
        tracks: const <PlaybackAudioTrack>[
          PlaybackAudioTrack(id: 't1', title: 'English', languageCode: 'en'),
          PlaybackAudioTrack(id: 't2', title: 'Japanese', languageCode: 'ja'),
        ],
        initialActiveTrackId: 't1',
      );
      final lateController = AudioTrackSessionController(
        mediaId: 'ep1',
        containerId: 'series-1',
        tracks: const <AudioTrackDescriptor>[],
        persistence: persistence,
        transport: lateTransport,
      );
      addTearDown(() async {
        await lateController.dispose();
        await lateTransport.dispose();
      });

      final loadRes = await lateController.load();
      expect(loadRes.isOk, isTrue);
      expect(lateController.state.activeTrackId, isNull);

      // Engine emits probed tracks after load() already completed.
      lateController.updateTracks(
        const <AudioTrackDescriptor>[t1, t2],
        preferredActiveTrackId: 't1',
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(lateController.state.activeTrackId, 't2');
      expect(lateController.state.activeConfig?.delayMs, 350);
      expect(lateController.state.activeConfig?.gainDb, -4);
      expect(lateTransport.selectCalls, isNotEmpty);
      expect(lateTransport.selectCalls.last.trackId, 't2');
      expect(lateTransport.selectCalls.last.config?.delayMs, 350);
      expect(lateTransport.selectCalls.last.config?.gainDb, -4);

      // Both tracks now have persisted metadata, while t2 kept its saved DSP.
      final saved = (await persistence.loadAudioTrackSettings('ep1')).valueOrNull!;
      expect(saved.map((s) => s.trackId).toSet(), equals(<String>{'t1', 't2'}));
      final savedT2 = saved.firstWhere((s) => s.trackId == 't2');
      expect(savedT2.delayMs, 350);
      expect(savedT2.gainDb, -4);
    });
  });

  group('InMemoryTrackAndSkipPersistence', () {
    test('validates bounds and persists series skip config', () async {
      final persistence = InMemoryTrackAndSkipPersistence(
        seriesCandidatesByContainer: const <String, List<SeriesAudioEpisodeCandidate>>{
          's1': <SeriesAudioEpisodeCandidate>[
            SeriesAudioEpisodeCandidate(episodeId: 'ep1', tracks: <AudioTrackDescriptor>[]),
            SeriesAudioEpisodeCandidate(episodeId: 'ep2', tracks: <AudioTrackDescriptor>[]),
          ],
        },
      );

      final invalid = await persistence.saveAudioTrackSetting(
        const MediaAudioTrackSettingRecord(
          mediaId: 'ep1',
          trackId: 't1',
          delayMs: 12000,
          updatedAt: 1,
        ),
      );
      expect(invalid.isErr, isTrue);

      expect(
        (await persistence.loadSkipConfig('ep1')).valueOrNull,
        SkipIntroOutroConfig.disabled,
      );

      final skipCfg = SkipIntroOutroConfig(
        introDurationMs: 60000,
        outroDurationMs: 120000,
      );
      final batchCount = await persistence.applySeriesSkipConfig(
        containerId: 's1',
        config: skipCfg,
      );
      expect(batchCount.valueOrNull, 2);
      expect((await persistence.loadSkipConfig('ep1')).valueOrNull, skipCfg);
      expect((await persistence.loadSkipConfig('ep2')).valueOrNull, skipCfg);
    });
  });
}
