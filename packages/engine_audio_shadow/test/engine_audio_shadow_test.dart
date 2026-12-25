import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:test/test.dart';

Int16List _makeSinePcm(int sampleCount, {int amplitude = 16000}) {
  final out = Int16List(sampleCount);
  for (var i = 0; i < sampleCount; i++) {
    out[i] = (math.sin(i * 0.25) * amplitude).round();
  }
  return out;
}

void main() {
  group('PcmWaveformMeter & LiveWaveformBuffer (#26)', () {
    test('computes zero levels for silence and accurate RMS/peak/envelope for active PCM', () {
      final silence = Int16List(512);
      expect(PcmWaveformMeter.computeRms(silence), 0.0);
      expect(PcmWaveformMeter.computePeak(silence), 0.0);
      expect(PcmWaveformMeter.toDbfs(0.0), -90.0);

      final wave = _makeSinePcm(1024, amplitude: 16384);
      final rms = PcmWaveformMeter.computeRms(wave);
      final peak = PcmWaveformMeter.computePeak(wave);
      expect(rms, greaterThan(0.25));
      expect(rms, lessThan(0.45));
      expect(peak, closeTo(0.5, 0.05));
      expect(PcmWaveformMeter.toDbfs(peak), greaterThan(-10.0));

      final envelope = PcmWaveformMeter.downsampleEnvelope(wave, barCount: 16);
      expect(envelope, hasLength(16));
      expect(envelope.every((v) => v > 0.2 && v <= 1.0), isTrue);

      final ring = LiveWaveformBuffer(capacity: 4);
      for (var i = 0; i < 6; i++) {
        ring.pushLevel(i * 0.1);
      }
      expect(ring.bars, hasLength(4));
      expect(ring.bars.first, closeTo(0.2, 1e-6));
      expect(ring.bars.last, closeTo(0.5, 1e-6));
    });
  });

  group('SilenceDetector & HFP heuristics (#26)', () {
    test('detects leading and inter-cue silence gaps >= minGapMs while ignoring short pauses', () {
      const cues = <({int startMs, int endMs})>[
        (startMs: 3000, endMs: 5000),
        (startMs: 5800, endMs: 7500),
        (startMs: 11000, endMs: 13000),
      ];

      final gaps = SilenceDetector.findInterCueGaps(cues, minGapMs: 1500);
      expect(gaps, hasLength(2));
      expect(gaps[0].startMs, 0);
      expect(gaps[0].endMs, 3000);
      expect(gaps[1].startMs, 7500);
      expect(gaps[1].endMs, 11000);

      expect(SilenceDetector.nextSkipTargetMs(100, cues), 2800);
      expect(SilenceDetector.nextSkipTargetMs(4000, cues), isNull);
      expect(SilenceDetector.nextSkipTargetMs(5200, cues), isNull);
      expect(SilenceDetector.nextSkipTargetMs(7600, cues), 10800);
    });

    test('identifies Bluetooth Hands-Free HFP endpoints accurately', () {
      expect(isLikelyBluetoothHandsFree('AirPods Pro Hands-Free AG Audio'), isTrue);
      expect(isLikelyBluetoothHandsFree('Sony WH-1000XM5 HFP'), isTrue);
      expect(isLikelyBluetoothHandsFree('Built-in Microphone'), isFalse);
      expect(isLikelyBluetoothHandsFree('Realtek HD Audio Mic'), isFalse);
    });
  });

  group('ShadowingEngine & Anti-HFP AudioSession (#26)', () {
    const spans = <ShadowingCueSpan>[
      ShadowingCueSpan(index: 0, startMs: 3000, endMs: 5000),
      ShadowingCueSpan(index: 1, startMs: 8000, endMs: 10000),
    ];

    test('handles single-sentence repeat N times and echo auto-pause sequencing', () async {
      final engine = ShadowingEngine(
        audioSessionBridge: FakeAudioSessionBridge(),
        recorder: SimulatedShadowAudioRecorder(),
        config: const ShadowingConfig(
          repeatCount: 2,
          echoAutoPause: true,
        ),
      );
      addTearDown(engine.dispose);

      engine.selectCue(0);

      // Pass 1 reaches cue end -> repeats pass 2 from cue start (3000ms).
      final d1 = engine.evaluatePositionTick(
        positionMs: 5050,
        cues: spans,
        activeCueIndex: 0,
        isPlaying: true,
      );
      expect(d1.kind, ShadowPlaybackDirectiveKind.seekAndPlay);
      expect(d1.targetPositionMs, 3000);
      expect(engine.state.currentCueRepeatIteration, 2);

      // While rewound back inside pass 2, ticks inside the cue do not trigger.
      final mid = engine.evaluatePositionTick(
        positionMs: 4200,
        cues: spans,
        activeCueIndex: 0,
        isPlaying: true,
      );
      expect(mid.kind, ShadowPlaybackDirectiveKind.none);

      // Pass 2 reaches cue end -> now triggers echo auto-pause instead of rewinding again.
      final d2 = engine.evaluatePositionTick(
        positionMs: 5050,
        cues: spans,
        activeCueIndex: 0,
        isPlaying: true,
      );
      expect(d2.kind, ShadowPlaybackDirectiveKind.pauseForEcho);
      expect(engine.state.isWaitingForEcho, isTrue);

      engine.resumeAfterEcho();
      expect(engine.state.isWaitingForEcho, isFalse);
      expect(engine.state.currentCueRepeatIteration, 1);
    });

    test('skipSilence jumps across long silent gaps while staying quiet inside active speech', () async {
      final engine = ShadowingEngine(
        audioSessionBridge: FakeAudioSessionBridge(),
        recorder: SimulatedShadowAudioRecorder(),
        config: const ShadowingConfig(skipSilence: true),
      );
      addTearDown(engine.dispose);

      final skipIntro = engine.evaluatePositionTick(
        positionMs: 100,
        cues: spans,
        activeCueIndex: 0,
        isPlaying: true,
      );
      expect(skipIntro.kind, ShadowPlaybackDirectiveKind.skipSilenceTo);
      expect(skipIntro.targetPositionMs, 2800);

      final insideSpeech = engine.evaluatePositionTick(
        positionMs: 3600,
        cues: spans,
        activeCueIndex: 0,
        isPlaying: true,
      );
      expect(insideSpeech.kind, ShadowPlaybackDirectiveKind.none);

      final skipGap = engine.evaluatePositionTick(
        positionMs: 5200,
        cues: spans,
        activeCueIndex: 0,
        isPlaying: true,
      );
      expect(skipGap.kind, ShadowPlaybackDirectiveKind.skipSilenceTo);
      expect(skipGap.targetPositionMs, 7800);
    });

    test('Anti-HFP recording flow checks mic permission, forces built-in mic, captures waveform, and restores A2DP playback', () async {
      final bridge = FakeAudioSessionBridge(permissionGranted: false);
      final recorder = SimulatedShadowAudioRecorder();
      final engine = ShadowingEngine(
        audioSessionBridge: bridge,
        recorder: recorder,
      );
      addTearDown(engine.dispose);

      final deniedRes = await engine.startRecording(cueIndex: 0);
      expect(deniedRes.errorOrNull?.code, EchoErrorCode.permissionDenied);
      expect(engine.state.hasPermissionError, isTrue);

      bridge.permissionGranted = true;
      final startRes = await engine.startRecording(cueIndex: 0);
      expect(startRes.isOk, isTrue);
      expect(engine.state.isRecording, isTrue);
      expect(engine.state.routeState.mode, AudioRouteMode.shadowingAntiHfp);
      expect(engine.state.routeState.isHfpProtected, isTrue);
      expect(engine.state.routeState.inputDeviceName, 'Built-in Microphone');

      recorder.pushTestPcmChunk(_makeSinePcm(512, amplitude: 20000));
      await Future<void>.delayed(Duration.zero);
      expect(engine.state.liveBars.any((b) => b > 0.1), isTrue);

      final stopRes = await engine.stopRecording();
      expect(stopRes.isOk, isTrue);
      expect(engine.state.isRecording, isFalse);
      expect(engine.state.recordedTakes[0], isNotNull);
      expect(engine.state.routeState.mode, AudioRouteMode.playbackA2dp);

      engine.playSelfRecording(0);
      expect(engine.state.comparisonTarget, ShadowComparisonTarget.selfRecording);
      engine.playOriginal(0);
      expect(engine.state.comparisonTarget, ShadowComparisonTarget.originalCue);
      engine.stopComparison();
      expect(engine.state.comparisonTarget, ShadowComparisonTarget.none);
    });

    test('PcmWaveformMeter.decodeInt16LittleEndian handles unaligned byte views and signed samples', () {
      final raw = Uint8List.fromList(<int>[
        0xAA, // odd offset byte to force unaligned sublistView
        0x00, 0x00, // 0
        0xFF, 0x7F, // 32767
        0x00, 0x80, // -32768
        0x34, 0x12, // 0x1234 = 4660
        0xFF, // trailing odd byte ignored safely
      ]);
      final sub = Uint8List.sublistView(raw, 1);
      final decoded = PcmWaveformMeter.decodeInt16LittleEndian(sub);
      expect(decoded, <int>[0, 32767, -32768, 4660]);
    });
  });

  group('PcmWavEncoder', () {
    test('writes a RIFF PCM16 mono header and little-endian samples', () {
      final wav = PcmWavEncoder.encodePcm16MonoWav(
        Int16List.fromList(<int>[0, 32767, -32768, 0x1234]),
        sampleRateHz: 16000,
      );

      expect(wav.length, 44 + 8);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(wav.sublist(12, 16)), 'fmt ');
      expect(wav[20], 1); // PCM format, little-endian uint16.
      expect(wav[21], 0);
      expect(wav[22], 1); // Mono.
      expect(wav[23], 0);
      expect(wav[24], 0x80); // 16000 Hz.
      expect(wav[25], 0x3e);
      expect(wav[26], 0);
      expect(wav[27], 0);
      expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
      expect(wav[40], 8);
      expect(wav[41], 0);
      expect(wav[42], 0);
      expect(wav[43], 0);
      expect(wav.sublist(44), <int>[
        0x00, 0x00,
        0xff, 0x7f,
        0x00, 0x80,
        0x34, 0x12,
      ]);
    });
  });
}
