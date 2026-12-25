import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:test/test.dart';

void main() {
  group('AudioFocusCoordinator 5-channel arbitration & lifecycle (#151)', () {
    late List<String> calls;
    late FakeAudioSessionBridge bridge;
    late AudioFocusCoordinator coordinator;
    late List<AudioSessionEvent> emittedEvents;

    setUp(() {
      calls = <String>[];
      bridge = FakeAudioSessionBridge();
      emittedEvents = <AudioSessionEvent>[];
      coordinator = AudioFocusCoordinator(
        sessionBridge: bridge,
        onPauseMainPlayback: () async {
          calls.add('pause:main');
          return const Ok<void, EchoError>(null);
        },
        onStopCasPlayback: () async {
          calls.add('stop:cas');
          return const Ok<void, EchoError>(null);
        },
        onAbortShadowRecording: (reason, {error}) async {
          calls.add('abort:rec:$reason');
          return const Ok<void, EchoError>(null);
        },
        onStopDictationSfx: () async {
          calls.add('stop:sfx');
          return const Ok<void, EchoError>(null);
        },
        onStopDictionaryTts: () async {
          calls.add('stop:tts');
          return const Ok<void, EchoError>(null);
        },
      );
      coordinator.eventStream.listen(emittedEvents.add);
    });

    tearDown(() async {
      await coordinator.dispose();
    });

    test('enforces mutual exclusion across 5 channels while keeping dictation SFX coexistent with CAS playback', () async {
      expect(
        (await coordinator.requestMainPlayback()).isOk,
        isTrue,
      );
      expect(coordinator.activeChannels, <AudioFocusChannel>{
        AudioFocusChannel.mainPlayback,
      });

      // CAS playback pauses main playback, coexists with dictation SFX.
      calls.clear();
      expect((await coordinator.requestCasPlayback()).isOk, isTrue);
      expect(calls, contains('pause:main'));
      expect(coordinator.activeChannels, <AudioFocusChannel>{
        AudioFocusChannel.casPlayback,
      });

      calls.clear();
      expect((await coordinator.requestDictationSfx()).isOk, isTrue);
      expect(calls, isNot(contains('stop:cas')));
      expect(coordinator.activeChannels, <AudioFocusChannel>{
        AudioFocusChannel.casPlayback,
        AudioFocusChannel.dictationSfx,
      });

      // Dictionary TTS preempts CAS and SFX exclusively.
      calls.clear();
      expect((await coordinator.requestDictionaryTts()).isOk, isTrue);
      expect(calls, containsAll(<String>['stop:cas', 'stop:sfx']));
      expect(coordinator.activeChannels, <AudioFocusChannel>{
        AudioFocusChannel.dictionaryTts,
      });

      // Shadow recording preempts all other channels exclusively.
      calls.clear();
      final recRes = await coordinator.requestShadowRecording();
      expect(recRes.isOk, isTrue);
      expect(calls, contains('stop:tts'));
      expect(coordinator.activeChannels, <AudioFocusChannel>{
        AudioFocusChannel.shadowRecording,
      });
      expect(bridge.currentState.mode, AudioRouteMode.shadowingAntiHfp);

      // Releasing recording restores playback session cleanly.
      final relRes = await coordinator.releaseShadowRecording();
      expect(relRes.isOk, isTrue);
      expect(coordinator.activeChannels, isEmpty);
      expect(bridge.currentState.mode, AudioRouteMode.playbackA2dp);
    });

    test('pauses main playback, stops CAS/TTS/SFX, and aborts recording on navigation tab switch', () async {
      expect((await coordinator.requestShadowRecording()).isOk, isTrue);
      calls.clear();

      final res = await coordinator.handleNavigationTabChanged(
        previousTab: 'library',
        nextTab: 'dictation',
      );
      expect(res.isOk, isTrue);
      expect(
        calls,
        containsAll(<String>[
          'pause:main',
          'stop:cas',
          'stop:tts',
          'stop:sfx',
          'abort:rec:navigation_tab_changed',
        ]),
      );
      expect(coordinator.activeChannels, isEmpty);
      expect(bridge.currentState.mode, AudioRouteMode.playbackA2dp);

      // Same-tab no-op does not stop active playback.
      expect((await coordinator.requestMainPlayback()).isOk, isTrue);
      calls.clear();
      await coordinator.handleNavigationTabChanged(
        previousTab: 'library',
        nextTab: 'library',
      );
      expect(calls, isEmpty);
      expect(coordinator.activeChannels, <AudioFocusChannel>{
        AudioFocusChannel.mainPlayback,
      });
    });

    test('stops all channels and aborts recording in background only when background playback is off', () async {
      expect((await coordinator.requestMainPlayback()).isOk, isTrue);
      calls.clear();

      await coordinator.handleAppLifecycleChanged(
        isBackground: true,
        backgroundPlaybackEnabled: true,
      );
      expect(calls, isEmpty);
      expect(coordinator.activeChannels, <AudioFocusChannel>{
        AudioFocusChannel.mainPlayback,
      });

      await coordinator.handleAppLifecycleChanged(
        isBackground: true,
        backgroundPlaybackEnabled: false,
      );
      expect(
        calls,
        containsAll(<String>[
          'pause:main',
          'stop:cas',
          'stop:tts',
          'stop:sfx',
          'abort:rec:app_background',
        ]),
      );
      expect(coordinator.activeChannels, isEmpty);
    });

    test('rolls back session and returns explicit Err when mic permission or anti-HFP switch fails', () async {
      bridge.permissionGranted = false;
      final denied = await coordinator.requestShadowRecording();
      expect(denied.isErr, isTrue);
      expect(denied.errorOrNull!.code, EchoErrorCode.permissionDenied);
      expect(coordinator.activeChannels, isEmpty);

      bridge.permissionGranted = true;
      bridge.enterAntiHfpError = const EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'Anti-HFP route negotiation failed',
      );
      final hfpFail = await coordinator.requestShadowRecording();
      expect(hfpFail.isErr, isTrue);
      expect(hfpFail.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(coordinator.activeChannels, isEmpty);
      expect(bridge.exitCalls, greaterThanOrEqualTo(1));
      expect(bridge.currentState.mode, AudioRouteMode.playbackA2dp);
    });

    test('aborts recording and pauses playback on interruption, route unplug, and WASAPI disconnect without auto-resume', () async {
      expect((await coordinator.requestShadowRecording()).isOk, isTrue);
      calls.clear();

      bridge.emitSessionEvent(
        const AudioSessionEvent(
          kind: AudioSessionEventKind.interruptionBegan,
          message: 'Incoming call',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(calls, contains('pause:main'));
      expect(calls, contains('abort:rec:interruption_began'));
      expect(coordinator.activeChannels, isEmpty);
      expect(coordinator.isInterrupted, isTrue);

      calls.clear();
      bridge.emitSessionEvent(
        const AudioSessionEvent(
          kind: AudioSessionEventKind.interruptionEnded,
          message: 'Call ended',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(coordinator.isInterrupted, isFalse);
      expect(coordinator.activeChannels, isEmpty);

      // Route unplug (oldDeviceUnavailable)
      expect((await coordinator.requestMainPlayback()).isOk, isTrue);
      calls.clear();
      bridge.emitSessionEvent(
        const AudioSessionEvent(
          kind: AudioSessionEventKind.routeChanged,
          routeReason: AudioRouteChangeReason.oldDeviceUnavailable,
          message: 'Headphones unplugged',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(calls, contains('pause:main'));
      expect(calls, contains('stop:cas'));
      expect(coordinator.activeChannels, isEmpty);

      // WASAPI capture disconnect
      expect((await coordinator.requestShadowRecording()).isOk, isTrue);
      calls.clear();
      bridge.emitSessionEvent(
        const AudioSessionEvent(
          kind: AudioSessionEventKind.captureDeviceDisconnected,
          error: EchoError(
            code: EchoErrorCode.notFound,
            message: 'WASAPI capture endpoint disconnected',
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(calls, contains('abort:rec:capture_device_disconnected'));
      expect(coordinator.activeChannels, isEmpty);
      expect(
        emittedEvents.any(
          (e) =>
              e.kind == AudioSessionEventKind.captureDeviceDisconnected &&
              e.error?.code == EchoErrorCode.notFound,
        ),
        isTrue,
      );
    });

    test('integrates with ShadowingEngine to roll back anti-HFP failure, abort on recorder disconnect, and surface exit errors', () async {
      final recorder = SimulatedShadowAudioRecorder();
      final engine = ShadowingEngine(
        audioSessionBridge: bridge,
        recorder: recorder,
        audioFocusCoordinator: coordinator,
      );
      coordinator.bindHandlers(
        onAbortShadowRecording: (reason, {error}) =>
            engine.abortFromCoordinator(reason: reason, error: error),
      );
      addTearDown(() async {
        await engine.dispose();
        await recorder.dispose();
      });

      // 1. Anti-HFP failure returns Err and rolls back session cleanly.
      bridge.enterAntiHfpError = const EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'iOS AVAudioSession setCategory failed',
      );
      final failRes = await engine.startRecording(cueIndex: 0);
      expect(failRes.isErr, isTrue);
      expect(engine.state.isRecording, isFalse);
      expect(
        engine.state.lastErrorMessage,
        contains('setCategory failed'),
      );
      expect(bridge.exitCalls, greaterThanOrEqualTo(1));

      // 2. Normal start -> WASAPI disconnect via recorder.errorStream aborts & restores playback.
      bridge.enterAntiHfpError = null;
      expect((await engine.startRecording(cueIndex: 0)).isOk, isTrue);
      expect(engine.state.isRecording, isTrue);
      recorder.emitError(
        const EchoError(
          code: EchoErrorCode.notFound,
          message: 'Microphone endpoint unplugged',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(engine.state.isRecording, isFalse);
      expect(
        engine.state.lastErrorMessage,
        contains('Microphone endpoint unplugged'),
      );
      expect(bridge.currentState.mode, AudioRouteMode.playbackA2dp);

      // 3. stopRecording surfaces exitShadowingToPlayback failure instead of swallowing it.
      expect((await engine.startRecording(cueIndex: 0)).isOk, isTrue);
      bridge.exitError = const EchoError(
        code: EchoErrorCode.unknown,
        message: 'Failed to restore A2DP session',
      );
      final stopRes = await engine.stopRecording();
      expect(stopRes.isOk, isTrue);
      expect(
        engine.state.lastErrorMessage,
        contains('Failed to restore A2DP session'),
      );
    });

    test('surfaces handler errors and supports ID/name matching in selectWindowsDevices', () async {
      final errors = <EchoError>[];
      final sub = coordinator.errorStream.listen(errors.add);
      addTearDown(sub.cancel);

      coordinator.bindHandlers(
        onPauseMainPlayback: () async => const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.unknown, message: 'pause failed'),
        ),
      );
      final stopRes = await coordinator.stopAllChannels(reason: 'test');
      expect(stopRes.isErr, isTrue);
      expect(errors.any((e) => e.message == 'pause failed'), isTrue);

      final missingRes = await bridge.selectWindowsDevices(
        outputDeviceId: 'missing-id',
        outputDeviceName: 'Missing Headset',
      );
      expect(missingRes.isErr, isTrue);
      expect(missingRes.errorOrNull!.code, EchoErrorCode.notFound);

      final byNameRes = await bridge.selectWindowsDevices(
        outputDeviceId: 'stale-id',
        outputDeviceName: 'System Speakers',
      );
      expect(byNameRes.isOk, isTrue);
      expect(byNameRes.valueOrNull!.outputDeviceId, 'out_builtin_speaker');
    });

    test('preserves rollback error details on anti-HFP failure and passes explicit abort reason', () async {
      bridge.enterAntiHfpError = const EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: 'Anti-HFP failed',
      );
      bridge.exitError = const EchoError(
        code: EchoErrorCode.unknown,
        message: 'Rollback setActive failed',
      );
      final failRes = await coordinator.requestShadowRecording();
      expect(failRes.isErr, isTrue);
      expect(failRes.errorOrNull!.message, contains('Anti-HFP failed'));
      expect(failRes.errorOrNull!.message, contains('Rollback setActive failed'));

      bridge.enterAntiHfpError = null;
      bridge.exitError = null;
      expect((await coordinator.requestShadowRecording()).isOk, isTrue);
      calls.clear();
      final abortRes = await coordinator.abortActiveRecording(
        reason: 'user_cancelled_test',
      );
      expect(abortRes.isOk, isTrue);
      expect(calls, contains('abort:rec:user_cancelled_test'));
      expect(coordinator.activeChannels, isEmpty);
    });
  });
}
