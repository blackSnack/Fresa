import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_library/engine_library.dart';
import 'package:riverpod/riverpod.dart';

import 'settings_providers.dart';
import 'settings_view_models.dart';

/// Pure-Dart audio routing & mic/speaker self-test controller isolating
/// `feature_settings/lib/src/ui/` from `engine_audio_shadow` (ADR-0007 Rule #1).
final class SettingsAudioController
    extends StateNotifier<SettingsAudioTestState> {
  SettingsAudioController(this._ref) : super(const SettingsAudioTestState());

  final Ref _ref;

  StreamSubscription<Int16List>? _micTestPcmSub;
  StreamSubscription<EchoError>? _micTestErrorSub;
  StreamSubscription<({String reason, EchoError? error})>? _micTestAbortSub;
  Timer? _micTestAutoStopTimer;
  ShadowAudioRecorder? _activeRecorder;
  AudioFocusCoordinator? _activeCoordinator;
  final List<int> _micTestSamples = <int>[];
  bool _disposed = false;

  bool isBluetoothHandsFreeName(String deviceName) =>
      isLikelyBluetoothHandsFree(deviceName);

  void _update(SettingsAudioTestState next) {
    if (!_disposed) {
      state = next;
    }
  }

  Future<void> cancelMicTestSilently() async {
    _micTestAutoStopTimer?.cancel();
    _micTestAutoStopTimer = null;
    await _micTestPcmSub?.cancel();
    _micTestPcmSub = null;
    await _micTestErrorSub?.cancel();
    _micTestErrorSub = null;
    await _micTestAbortSub?.cancel();
    _micTestAbortSub = null;

    if (state.isTestingMic) {
      final recorder = _activeRecorder;
      final coordinator = _activeCoordinator;
      _activeRecorder = null;
      _activeCoordinator = null;
      _update(state.copyWith(isTestingMic: false, micTestLevel: 0.0));
      if (recorder != null) {
        await recorder.abortRecording();
      }
      if (coordinator != null) {
        await coordinator.releaseShadowRecording();
      }
    }
  }

  Future<void> toggleMicTest(String? inputDeviceId) async {
    final playTest = _ref.read(settingsPlayTestAudioProvider);
    final recorder = _ref.read(settingsShadowAudioRecorderProvider);

    if (state.isTestingMic) {
      await _finishMicTestAndPlayback(recorder, playTest);
      return;
    }

    final coordinator = _ref.read(settingsAudioFocusCoordinatorProvider);
    final routeRes = await coordinator.requestShadowRecording(
      antiHfpEnabled: true,
      preferredInputId: inputDeviceId,
    );
    if (_disposed) return;
    if (routeRes.isErr) {
      _update(
        state.copyWith(
          micTestStatus: routeRes.errorOrNull!.message,
          micTestIsError: true,
        ),
      );
      return;
    }

    _activeRecorder = recorder;
    _activeCoordinator = coordinator;
    _micTestSamples.clear();
    await _micTestPcmSub?.cancel();
    await _micTestErrorSub?.cancel();
    await _micTestAbortSub?.cancel();

    _micTestPcmSub = recorder.pcmChunkStream.listen((chunk) {
      if (_disposed || !state.isTestingMic) return;
      _micTestSamples.addAll(chunk);
      final rms = PcmWaveformMeter.computeRms(chunk);
      final gated = rms < 0.025 ? 0.0 : ((rms - 0.025) / 0.25).clamp(0.0, 1.0);
      _update(state.copyWith(micTestLevel: gated));
    });
    _micTestErrorSub = recorder.errorStream.listen((err) {
      if (_disposed) return;
      _micTestAutoStopTimer?.cancel();
      _micTestAutoStopTimer = null;
      unawaited(_micTestPcmSub?.cancel());
      _micTestPcmSub = null;
      unawaited(_micTestAbortSub?.cancel());
      _micTestAbortSub = null;
      final activeCoord = _activeCoordinator;
      _activeRecorder = null;
      _activeCoordinator = null;
      if (activeCoord != null) {
        unawaited(activeCoord.releaseShadowRecording());
      }
      _update(
        state.copyWith(
          isTestingMic: false,
          micTestLevel: 0.0,
          micTestStatus: err.message,
          micTestIsError: true,
        ),
      );
    });
    _micTestAbortSub = coordinator.recordingAbortStream.listen((event) {
      if (_disposed || !state.isTestingMic) return;
      _micTestAutoStopTimer?.cancel();
      _micTestAutoStopTimer = null;
      unawaited(_micTestPcmSub?.cancel());
      _micTestPcmSub = null;
      unawaited(_micTestErrorSub?.cancel());
      _micTestErrorSub = null;
      unawaited(_micTestAbortSub?.cancel());
      _micTestAbortSub = null;
      final activeRec = _activeRecorder;
      _activeRecorder = null;
      _activeCoordinator = null;
      if (activeRec != null) {
        unawaited(activeRec.abortRecording());
      }
      _update(
        state.copyWith(
          isTestingMic: false,
          micTestLevel: 0.0,
          micTestStatus: event.error?.message ?? '麦克风测试已中止',
          micTestIsError: true,
        ),
      );
    });

    final startRes = await recorder.startRecording(inputDeviceId: inputDeviceId);
    if (_disposed) return;
    if (!coordinator.activeChannels.contains(AudioFocusChannel.shadowRecording)) {
      await _micTestPcmSub?.cancel();
      _micTestPcmSub = null;
      await _micTestErrorSub?.cancel();
      _micTestErrorSub = null;
      await _micTestAbortSub?.cancel();
      _micTestAbortSub = null;
      if (startRes.isOk) {
        await recorder.abortRecording();
      }
      _activeRecorder = null;
      _activeCoordinator = null;
      _update(
        state.copyWith(
          isTestingMic: false,
          micTestLevel: 0.0,
          micTestStatus: '麦克风测试已中止',
          micTestIsError: true,
        ),
      );
      return;
    }
    if (startRes.isErr) {
      await _micTestPcmSub?.cancel();
      _micTestPcmSub = null;
      await _micTestErrorSub?.cancel();
      _micTestErrorSub = null;
      await _micTestAbortSub?.cancel();
      _micTestAbortSub = null;
      await coordinator.releaseShadowRecording();
      _activeRecorder = null;
      _activeCoordinator = null;
      _update(
        state.copyWith(
          isTestingMic: false,
          micTestLevel: 0.0,
          micTestStatus: startRes.errorOrNull?.message ?? '启动麦克风测试失败',
          micTestIsError: true,
        ),
      );
      return;
    }

    _update(
      state.copyWith(
        isTestingMic: true,
        micTestLevel: 0.0,
        micTestStatus: '正在采集 4 秒，请对麦克风说一句话…',
        micTestIsError: false,
      ),
    );

    _micTestAutoStopTimer?.cancel();
    _micTestAutoStopTimer = Timer(const Duration(seconds: 4), () {
      if (!_disposed && state.isTestingMic) {
        unawaited(_finishMicTestAndPlayback(recorder, playTest));
      }
    });
  }

  Future<void> _finishMicTestAndPlayback(
    ShadowAudioRecorder recorder,
    Future<void> Function(Uint8List wavBytes)? playTest,
  ) async {
    _micTestAutoStopTimer?.cancel();
    _micTestAutoStopTimer = null;
    await _micTestPcmSub?.cancel();
    _micTestPcmSub = null;
    await _micTestErrorSub?.cancel();
    _micTestErrorSub = null;
    await _micTestAbortSub?.cancel();
    _micTestAbortSub = null;

    final stopRes = await recorder.stopRecording(cueIndex: -1);
    final coordinator = _activeCoordinator;
    _activeRecorder = null;
    _activeCoordinator = null;
    if (coordinator != null) {
      await coordinator.releaseShadowRecording();
    }
    if (_disposed) return;
    _update(state.copyWith(isTestingMic: false, micTestLevel: 0.0));

    final take = stopRes.valueOrNull;
    final rawPcm = (take != null && take.pcm16Samples.isNotEmpty)
        ? take.pcm16Samples
        : Int16List.fromList(_micTestSamples);
    final peak = PcmWaveformMeter.computePeak(rawPcm);
    if (rawPcm.isEmpty || peak < 0.003) {
      _update(
        state.copyWith(
          micTestStatus: '未检测到声音输入，请确认麦克风未静音或换一个输入设备',
          micTestIsError: true,
        ),
      );
      return;
    }

    final normalized = PcmLoudnessNormalizer.normalizeForPlayback(rawPcm);
    final dbPeak = (20.0 * (math.log(peak.clamp(0.0001, 1.0)) / math.ln10))
        .toStringAsFixed(1);
    final wav = PcmWavEncoder.encodePcm16MonoWav(
      normalized.samples,
      leadingSilenceMs: 120,
      trailingSilenceMs: 120,
    );
    if (playTest != null) {
      await playTest(wav);
    }
    if (_disposed) return;
    _update(
      state.copyWith(
        micTestStatus: '麦克风正常（峰值 $dbPeak dBFS），正在回放试音…',
        micTestIsError: false,
      ),
    );
  }

  Future<void> runSpeakerTest({
    String? outputDeviceId,
    String? outputDeviceName,
  }) async {
    final playTest = _ref.read(settingsPlayTestAudioProvider);
    if (playTest == null) {
      _update(
        state.copyWith(
          speakerTestStatus: '当前环境不支持扬声器试音',
          speakerTestIsError: true,
        ),
      );
      return;
    }
    _update(
      state.copyWith(
        isTestingSpeaker: true,
        speakerTestStatus: '正在播放双音提示声…',
        speakerTestIsError: false,
      ),
    );
    try {
      final selRes = await _ref
          .read(settingsAudioSessionBridgeProvider)
          .selectWindowsDevices(
            outputDeviceId: outputDeviceId,
            outputDeviceName: outputDeviceName,
          );
      if (selRes.isErr) {
        _update(
          state.copyWith(
            isTestingSpeaker: false,
            speakerTestStatus:
                '切换输出设备失败（${selRes.errorOrNull!.message}），请改选系统默认输出',
            speakerTestIsError: true,
          ),
        );
        return;
      }
      final chime = PcmWavEncoder.encodeTestChimeWav();
      await playTest(chime);
      final devLabel = (outputDeviceName == null || outputDeviceName.isEmpty)
          ? '系统默认输出'
          : outputDeviceName;
      _update(
        state.copyWith(
          isTestingSpeaker: false,
          speakerTestStatus: '已向「$devLabel」发送提示音，听到叮咚声即表示正常',
          speakerTestIsError: false,
        ),
      );
    } catch (e) {
      _update(
        state.copyWith(
          isTestingSpeaker: false,
          speakerTestStatus: '播放试音失败：$e',
          speakerTestIsError: true,
        ),
      );
    }
  }

  Future<void> applyDevicePrefs(
    SettingsAudioDevicePrefsVm next, {
    String? inputName,
    String? outputName,
  }) async {
    final selRes = await _ref
        .read(settingsAudioSessionBridgeProvider)
        .selectWindowsDevices(
          inputDeviceId: next.preferredInputDeviceId,
          inputDeviceName: inputName,
          outputDeviceId: next.preferredOutputDeviceId,
          outputDeviceName: outputName,
        );
    String? routingError = selRes.errorOrNull?.message;
    final applier = _ref.read(settingsApplyAudioDeviceSelectionProvider);
    if (applier != null) {
      final applyRes = await applier(
        inputId: next.preferredInputDeviceId,
        inputName: inputName,
        outputId: next.preferredOutputDeviceId,
        outputName: outputName,
      );
      if (applyRes.isErr) {
        routingError = routingError == null
            ? applyRes.errorOrNull!.message
            : '$routingError；${applyRes.errorOrNull!.message}';
      }
    } else if (routingError == null) {
      _ref.read(settingsOnAudioDevicesChangedProvider)?.call(
            next.preferredInputDeviceId,
            next.preferredOutputDeviceId,
          );
    }
    if (routingError == null) {
      final currentConfig = _ref.read(settingsShadowingConfigProvider);
      final nextConfig = ShadowingConfig(
        repeatCount: currentConfig.repeatCount,
        echoAutoPause: currentConfig.echoAutoPause,
        echoPauseDurationMs: currentConfig.echoPauseDurationMs,
        skipSilence: currentConfig.skipSilence,
        minSilenceGapMs: currentConfig.minSilenceGapMs,
        antiHfpEnabled: currentConfig.antiHfpEnabled,
        preferredInputDeviceId: next.preferredInputDeviceId,
        preferredOutputDeviceId: next.preferredOutputDeviceId,
      );
      _ref.read(settingsShadowingConfigProvider.notifier).state = nextConfig;
      _ref.read(settingsOnShadowingConfigChangedProvider)?.call(nextConfig);
      await _ref.read(settingsPortProvider).saveAudioDevicePrefs(
            AudioDevicePrefs(
              preferredInputDeviceId: next.preferredInputDeviceId,
              preferredOutputDeviceId: next.preferredOutputDeviceId,
            ),
          );
    }
    _update(
      state.copyWith(
        audioRoutingError: routingError,
        clearAudioRoutingError: routingError == null,
      ),
    );
    if (!_disposed) {
      _ref.read(settingsRefreshTickProvider.notifier).state++;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _micTestAutoStopTimer?.cancel();
    _micTestAutoStopTimer = null;
    unawaited(_micTestPcmSub?.cancel());
    _micTestPcmSub = null;
    unawaited(_micTestErrorSub?.cancel());
    _micTestErrorSub = null;
    unawaited(_micTestAbortSub?.cancel());
    _micTestAbortSub = null;
    final activeRecorder = _activeRecorder;
    final activeCoordinator = _activeCoordinator;
    _activeRecorder = null;
    _activeCoordinator = null;
    if (activeRecorder != null) {
      unawaited(activeRecorder.abortRecording());
    }
    if (activeCoordinator != null) {
      unawaited(activeCoordinator.releaseShadowRecording());
    }
    super.dispose();
  }
}

/// Application-layer controller backing Settings audio routing & self-tests.
final settingsAudioControllerProvider = StateNotifierProvider.autoDispose<
    SettingsAudioController, SettingsAudioTestState>(
  (ref) => SettingsAudioController(ref),
);
