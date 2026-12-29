import 'dart:async';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/cas_audio_player.dart';
import 'package:echo_app/src/dictation_sfx_player.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/platform_audio_session.dart';
import 'package:echo_app/src/platform_shadow_recorder.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/echo_app_test_bootstrap.dart';
import 'support/test_dictionary_port.dart';

final class _FakeCasBackend implements CasAudioPlaybackBackend {
  final StreamController<bool> _completed = StreamController<bool>.broadcast();
  final List<({String? deviceId, String? deviceName})> deviceCalls =
      <({String? deviceId, String? deviceName})>[];
  EchoError? setDeviceError;
  Object? throwOnSetDevice;
  List<String> availableIds = const <String>['wasapi/{spk-1}', 'wasapi/{hp-2}'];
  Map<String, String> namesById = const <String, String>{
    'wasapi/{spk-1}': 'Desk Speakers',
    'wasapi/{hp-2}': 'USB Headphones',
  };

  @override
  Stream<bool> get completedStream => _completed.stream;

  @override
  Future<void> setPitch(double pitch) async {}

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async {
    deviceCalls.add((deviceId: deviceId, deviceName: deviceName));
    if (throwOnSetDevice != null) {
      throw throwOnSetDevice!;
    }
    if (setDeviceError != null) {
      return Err<void, EchoError>(setDeviceError!);
    }
    if ((deviceId == null || deviceId.isEmpty) &&
        (deviceName == null || deviceName.isEmpty)) {
      return const Ok<void, EchoError>(null);
    }
    final byId = deviceId != null &&
        availableIds.any((id) => id == deviceId || id.contains(deviceId));
    final byName = deviceName != null &&
        namesById.values.any(
          (n) =>
              n.toLowerCase() == deviceName.toLowerCase() ||
              n.toLowerCase().contains(deviceName.toLowerCase()),
        );
    if (!byId && !byName) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message: 'Output device not found: ${deviceId ?? deviceName}',
        ),
      );
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<void> openAndPlay(String filePath) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _completed.close();
  }
}

final class _SpySfxBackend implements DictationSfxBackend {
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  bool playPcm16(Pcm16WavData wav, Uint8List scaledPcm) => true;

  @override
  void stop() {
    stopCalls++;
  }

  @override
  void dispose() {
    disposeCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MethodChannelAudioSessionBridge zero-fake contract (#151)', () {
    const channel = MethodChannel('app.echospeak/audio_session_test');
    late MethodChannelAudioSessionBridge bridge;

    setUp(() {
      bridge = MethodChannelAudioSessionBridge(
        channel: channel,
        supportsNativeOverride: true,
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await bridge.dispose();
    });

    test('returns Err on unsupported platform instead of falling back to FakeAudioSessionBridge', () async {
      final unsupported = MethodChannelAudioSessionBridge(
        channel: channel,
        supportsNativeOverride: false,
      );
      addTearDown(unsupported.dispose);

      expect((await unsupported.configurePlaybackA2dp()).isErr, isTrue);
      expect((await unsupported.enterShadowingAntiHfp()).isErr, isTrue);
      expect((await unsupported.exitShadowingToPlayback()).isErr, isTrue);
      expect((await unsupported.ensureMicrophonePermission()).isErr, isTrue);
      expect((await unsupported.listAudioDevices()).isErr, isTrue);
      expect(
        (await unsupported.selectWindowsDevices(outputDeviceId: 'x')).isErr,
        isTrue,
      );
    });

    test('propagates MissingPluginException and PlatformException as explicit Err', () async {
      // MissingPluginException (no handler registered)
      expect((await bridge.configurePlaybackA2dp()).isErr, isTrue);
      expect((await bridge.enterShadowingAntiHfp()).isErr, isTrue);
      expect((await bridge.exitShadowingToPlayback()).isErr, isTrue);
      expect((await bridge.ensureMicrophonePermission()).isErr, isTrue);
      expect((await bridge.listAudioDevices()).isErr, isTrue);
      expect((await bridge.selectWindowsDevices()).isErr, isTrue);

      // PlatformException with native error details
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: switch (call.method) {
            'enterShadowingAntiHfp' => 'ANTI_HFP_SESSION_ERROR',
            'selectWindowsDevices' => 'DEVICE_NOT_FOUND',
            _ => 'AUDIO_SESSION_ERROR',
          },
          message: 'Native failure in ${call.method}',
        );
      });

      final cfgErr = await bridge.configurePlaybackA2dp();
      expect(cfgErr.isErr, isTrue);
      expect(cfgErr.errorOrNull!.message, contains('configurePlaybackA2dp'));

      final antiHfpErr = await bridge.enterShadowingAntiHfp(
        preferredOutputId: 'out-1',
        preferredOutputName: 'Headphones',
      );
      expect(antiHfpErr.isErr, isTrue);
      expect(antiHfpErr.errorOrNull!.code, EchoErrorCode.resourceUnavailable);

      final permErr = await bridge.ensureMicrophonePermission();
      expect(permErr.isErr, isTrue);

      final listErr = await bridge.listAudioDevices();
      expect(listErr.isErr, isTrue);

      final selectErr = await bridge.selectWindowsDevices(
        outputDeviceId: 'missing-id',
        outputDeviceName: 'Missing Speaker',
      );
      expect(selectErr.isErr, isTrue);
      expect(selectErr.errorOrNull!.code, EchoErrorCode.notFound);
    });

    test('never fabricates permission=true on null or fake devices on empty list', () async {
      final recordedCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recordedCalls.add(call);
        if (call.method == 'ensureMicrophonePermission') return null;
        if (call.method == 'listAudioDevices') return <Object?>[];
        if (call.method == 'selectWindowsDevices') {
          return <String, Object?>{
            'mode': 'playbackA2dp',
            'isHfpProtected': true,
            'isBluetoothOutput': false,
            'inputDeviceId': 'in-1',
            'inputDeviceName': 'USB Mic',
            'outputDeviceId': 'out-1',
            'outputDeviceName': 'USB Headphones',
            'hasHfpWarning': false,
          };
        }
        return null;
      });

      final permRes = await bridge.ensureMicrophonePermission();
      expect(permRes.isErr, isTrue);

      final listRes = await bridge.listAudioDevices();
      expect(listRes.isOk, isTrue);
      expect(listRes.valueOrNull, isEmpty);

      final selRes = await bridge.selectWindowsDevices(
        inputDeviceId: 'in-1',
        inputDeviceName: 'USB Mic',
        outputDeviceId: 'out-1',
        outputDeviceName: 'USB Headphones',
      );
      expect(selRes.isOk, isTrue);
      final args = recordedCalls.last.arguments as Map<Object?, Object?>;
      expect(args['inputDeviceName'], 'USB Mic');
      expect(args['outputDeviceName'], 'USB Headphones');
    });

    test('decodes native onAudioSessionEvent notifications into typed sessionEvents', () async {
      final events = <AudioSessionEvent>[];
      final sub = bridge.sessionEvents.listen(events.add);
      addTearDown(sub.cancel);

      const codec = StandardMethodCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      Future<void> sendEvent(Map<String, Object?> payload) async {
        final completer = Completer<void>();
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(MethodCall('onAudioSessionEvent', payload)),
          (_) => completer.complete(),
        );
        await completer.future;
      }

      await sendEvent(<String, Object?>{
        'kind': 'interruptionBegan',
        'message': 'Phone call',
      });
      await sendEvent(<String, Object?>{
        'kind': 'routeChanged',
        'routeReason': 'oldDeviceUnavailable',
        'message': 'Headphones unplugged',
      });
      await sendEvent(<String, Object?>{
        'kind': 'captureDeviceDisconnected',
        'code': 'AUDIO_DEVICE_DISCONNECTED',
        'message': 'WASAPI disconnected',
      });
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(3));
      expect(events[0].kind, AudioSessionEventKind.interruptionBegan);
      expect(events[1].kind, AudioSessionEventKind.routeChanged);
      expect(
        events[1].routeReason,
        AudioRouteChangeReason.oldDeviceUnavailable,
      );
      expect(events[2].kind, AudioSessionEventKind.captureDeviceDisconnected);
      expect(events[2].error?.code, EchoErrorCode.notFound);
    });
  });

  group('PlatformShadowAudioRecorder disconnect handling (#151)', () {
    const channel = MethodChannel('app.echospeak/shadow_recorder_test');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('stops polling immediately and emits error when pollPcmCapture reports AUDIO_DEVICE_DISCONNECTED', () async {
      var pollCalls = 0;
      var stopCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'startPcmCapture') {
          return <String, Object?>{'sampleRateHz': 16000};
        }
        if (call.method == 'pollPcmCapture') {
          pollCalls++;
          throw PlatformException(
            code: 'AUDIO_DEVICE_DISCONNECTED',
            message: 'Microphone unplugged (AUDCLNT_E_DEVICE_INVALIDATED)',
          );
        }
        if (call.method == 'stopPcmCapture') {
          stopCalls++;
          return Uint8List(0);
        }
        return null;
      });

      final recorder = PlatformShadowAudioRecorder(
        channel: channel,
        pollInterval: const Duration(milliseconds: 15),
        isSupportedPlatformOverride: true,
      );
      addTearDown(recorder.dispose);

      final errors = <EchoError>[];
      final sub = recorder.errorStream.listen(errors.add);
      addTearDown(sub.cancel);

      expect((await recorder.startRecording()).isOk, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(recorder.isRecording, isFalse);
      expect(pollCalls, 1);
      expect(stopCalls, greaterThanOrEqualTo(1));
      expect(errors, isNotEmpty);
      expect(errors.first.code, EchoErrorCode.notFound);
      expect(errors.first.message, contains('断开'));
    });

    test('aborts capture on native captureDisconnected event and clears buffer', () async {
      var stopCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'startPcmCapture') {
          return <String, Object?>{'sampleRateHz': 16000};
        }
        if (call.method == 'pollPcmCapture') {
          return Uint8List(0);
        }
        if (call.method == 'stopPcmCapture') {
          stopCalls++;
          return Uint8List(0);
        }
        return null;
      });

      final recorder = PlatformShadowAudioRecorder(
        channel: channel,
        pollInterval: const Duration(milliseconds: 200),
        isSupportedPlatformOverride: true,
      );
      addTearDown(recorder.dispose);

      final errors = <EchoError>[];
      final sub = recorder.errorStream.listen(errors.add);
      addTearDown(sub.cancel);

      expect((await recorder.startRecording()).isOk, isTrue);

      const codec = StandardMethodCodec();
      final completer = Completer<void>();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(
          const MethodCall(
            'onRecorderEvent',
            <String, Object?>{
              'kind': 'captureDisconnected',
              'message': 'AVAudioEngine route changed',
            },
          ),
        ),
        (_) => completer.complete(),
      );
      await completer.future;
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(recorder.isRecording, isFalse);
      expect(stopCalls, greaterThanOrEqualTo(1));
      expect(errors, hasLength(1));
      expect(errors.first.code, EchoErrorCode.notFound);

      final abortRes = await recorder.abortRecording();
      expect(abortRes.isOk, isTrue);
    });
  });

  group('CasAudioBytesPlayer output routing & DictationSfxPlayer stop (#151)', () {
    test('returns Err when target output device is missing or backend throws', () async {
      final tempDir =
          Directory.systemTemp.createTempSync('cas_audio_routing_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final backend = _FakeCasBackend();
      final player = CasAudioBytesPlayer(
        storageRoot: tempDir,
        backendFactory: () => backend,
      );
      addTearDown(player.dispose);

      final missingRes = await player.setPreferredOutputDevice(
        'wasapi/{gone}',
        deviceName: 'Unplugged Headset',
      );
      expect(missingRes.isErr, isTrue);
      expect(missingRes.errorOrNull!.code, EchoErrorCode.notFound);

      final byNameRes = await player.setPreferredOutputDevice(
        'stale-id',
        deviceName: 'USB Headphones',
      );
      expect(byNameRes.isOk, isTrue);
      expect(backend.deviceCalls.last.deviceName, 'USB Headphones');

      backend.throwOnSetDevice = StateError('mpv ipc dead');
      final errRes = await player.setPreferredOutputDevice('wasapi/{spk-1}');
      expect(errRes.isErr, isTrue);
      expect(errRes.errorOrNull!.message, contains('mpv ipc dead'));
    });

    test('CasAudioBytesPlayer reports error and refuses playback when deferred device switch fails', () async {
      final tempDir =
          Directory.systemTemp.createTempSync('cas_audio_deferred_fail_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final backend = _FakeCasBackend();
      final errors = <EchoError>[];
      final player = CasAudioBytesPlayer(
        storageRoot: tempDir,
        backendFactory: () => backend,
        onError: errors.add,
      );
      addTearDown(player.dispose);

      // Force pending device switch that stays invalid during playBytes().
      final initialRes = await player.setPreferredOutputDevice(
        'wasapi/{gone}',
        deviceName: 'Unplugged DAC',
      );
      expect(initialRes.isErr, isTrue);

      await player.playBytes(Uint8List.fromList(<int>[1, 2, 3, 4]), 1.0);
      expect(errors, hasLength(1));
      expect(errors.single.code, EchoErrorCode.notFound);
      expect(player.playingListenable.value, isFalse);
    });

    test('DictationSfxPlayer.stop resets native backend and calls fallback stop without touching device routing', () async {
      final backend = _SpySfxBackend();
      var fallbackStops = 0;
      final sfx = DictationSfxPlayer(
        backend: backend,
        onStopFallback: () async {
          fallbackStops++;
        },
      );
      addTearDown(sfx.dispose);

      await sfx.stop();
      expect(backend.stopCalls, 1);
      expect(fallbackStops, 1);
    });
  });

  group('Zero-fake port placeholders & composition-root integration (#151)', () {
    test('audioSessionBridgeProvider and settingsAudioSessionBridgeProvider throw UnboundPortError when not overridden', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(audioSessionBridgeProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(settingsAudioSessionBridgeProvider),
        throwsA(isA<UnboundPortError>()),
      );
    });

    test('settingsApplyAudioDeviceSelectionProvider applies ID/name to both main PlaybackTransportPort and CAS playback and returns explicit Err when stale', () async {
      final db = EchoDatabase.inMemory();
      final tempDir =
          Directory.systemTemp.createTempSync('echo_audio_route_root_');
      final transport = InMemoryPlaybackTransportPort(
        availableOutputDevices: const <AudioOutputDeviceInfo>[
          AudioOutputDeviceInfo(id: 'wasapi/{spk-1}', description: 'Desk Speakers'),
          AudioOutputDeviceInfo(id: 'wasapi/{hp-2}', description: 'USB Headphones'),
        ],
      );
      final casBackend = _FakeCasBackend();
      final bridge = FakeAudioSessionBridge();
      final container = ProviderContainer(
        overrides: <Override>[
          ...buildRootProviderOverrides(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: db,
            storageRoot: tempDir,
            playbackTransport: transport,
            audioSessionBridge: bridge,
          ),
          casAudioBytesPlayerProvider.overrideWith((ref) {
            final p = CasAudioBytesPlayer(
              storageRoot: tempDir,
              backendFactory: () => casBackend,
            );
            ref.onDispose(() => unawaited(p.dispose()));
            return p;
          }),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await transport.dispose();
        await bridge.dispose();
        await db.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final apply = container.read(settingsApplyAudioDeviceSelectionProvider);
      expect(apply, isNotNull);

      final okRes = await apply!(
        outputId: 'wasapi/{hp-2}',
        outputName: 'USB Headphones',
      );
      expect(okRes.isOk, isTrue);
      expect(transport.currentState.preferredOutputDeviceId, 'wasapi/{hp-2}');
      expect(casBackend.deviceCalls.last.deviceId, 'wasapi/{hp-2}');
      expect(casBackend.deviceCalls.last.deviceName, 'USB Headphones');

      final byNameRes = await apply(
        outputId: 'wasapi/{stale-id}',
        outputName: 'USB Headphones',
      );
      expect(byNameRes.isOk, isTrue);
      expect(transport.currentState.preferredOutputDeviceId, 'wasapi/{hp-2}');
      expect(casBackend.deviceCalls.last.deviceName, 'USB Headphones');

      final failRes = await apply(
        outputId: 'wasapi/{missing}',
        outputName: 'Unplugged DAC',
      );
      expect(failRes.isErr, isTrue);
      expect(failRes.errorOrNull!.code, EchoErrorCode.notFound);
      expect(failRes.errorOrNull!.message, contains('主播放'));
      expect(failRes.errorOrNull!.message, contains('CAS 回放'));
    });

    testWidgets('EchoShell tab switch and background pause (when disabled) abort active recording and pause main playback', (tester) async {
      final db = EchoDatabase.inMemory();
      final tempDir =
          Directory.systemTemp.createTempSync('echo_shell_lifecycle_');
      final transport = InMemoryPlaybackTransportPort();
      final bridge = FakeAudioSessionBridge();
      final recorder = SimulatedShadowAudioRecorder();
      final bundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
      final container = ProviderContainer(
        overrides: buildEchoAppTestOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          database: db,
          storageBundle: bundle,
          initialActiveLibraryId: StudyLibraryId.en,
          storageRoot: tempDir,
          playbackTransport: transport,
          audioSessionBridge: bridge,
          shadowAudioRecorder: recorder,
          seedBundledDemo: false,
          animateDictationBreathing: false,
          initialStudyPlayback: const StudyPlaybackSettings(
            backgroundPlayback: false,
          ),
        ),
      );
      addTearDown(() async {
        container.dispose();
        await recorder.dispose();
        await transport.dispose();
        await bridge.dispose();
        await bundle.closeAll();
        await db.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EchoApp(),
        ),
      );
      await tester.pumpAndSettle();

      final engine = container.read(playerMediaEngineProvider);
      final shadow = container.read(shadowingEngineProvider);

      // Start main playback -> switch tab -> main playback paused cleanly.
      await engine.play();
      expect(engine.currentState.isPlaying, isTrue);
      container.read(activeTabProvider.notifier).state = EchoNavTab.dictation;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(engine.currentState.isPlaying, isFalse);

      // Start shadowing recording -> background with backgroundPlayback=false -> aborted.
      expect((await shadow.startRecording(cueIndex: 0)).isOk, isTrue);
      expect(shadow.state.isRecording, isTrue);
      expect(recorder.isRecording, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(shadow.state.isRecording, isFalse);
      expect(recorder.isRecording, isFalse);
      expect(bridge.currentState.mode, AudioRouteMode.playbackA2dp);
    });

    testWidgets('Settings mic self-test aborts cleanly on tab switch via AudioFocusCoordinator', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = EchoDatabase.inMemory();
      final tempDir =
          Directory.systemTemp.createTempSync('echo_settings_mic_abort_');
      final transport = InMemoryPlaybackTransportPort();
      final bridge = FakeAudioSessionBridge();
      final recorder = SimulatedShadowAudioRecorder();
      final bundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
      final container = ProviderContainer(
        overrides: buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          database: db,
          storageBundle: bundle,
          initialActiveLibraryId: StudyLibraryId.en,
          storageRoot: tempDir,
          playbackTransport: transport,
          audioSessionBridge: bridge,
          shadowAudioRecorder: recorder,
          hostOs: HostOperatingSystem.windows,
          hostFormFactor: DeviceFormFactor.desktop,
          seedBundledDemo: false,
          animateDictationBreathing: false,
        ),
      );
      addTearDown(() async {
        container.dispose();
        await recorder.dispose();
        await transport.dispose();
        await bridge.dispose();
        await bundle.closeAll();
        await db.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EchoApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Open Tab 5 -> Settings -> Audio
      container.read(profileOpenSettingsRequestProvider.notifier).state = true;
      container.read(activeTabProvider.notifier).state = EchoNavTab.profile;
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_audio_btn')),
      );
      await tester.pumpAndSettle();

      final micBtn = find.byKey(const ValueKey<String>('settings_test_mic_btn'));
      await tester.ensureVisible(micBtn);
      await tester.tap(micBtn);
      await tester.pump();
      expect(recorder.isRecording, isTrue);

      // Switching tabs aborts the Settings mic self-test and resets UI.
      container.read(activeTabProvider.notifier).state = EchoNavTab.library;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(recorder.isRecording, isFalse);
      expect(bridge.currentState.mode, AudioRouteMode.playbackA2dp);
    });
  });
}
