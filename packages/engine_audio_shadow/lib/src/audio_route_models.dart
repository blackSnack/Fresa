import 'dart:async';

import 'package:core_foundation/core_foundation.dart';

/// Active Bluetooth / microphone audio routing profile.
enum AudioRouteMode {
  playbackA2dp('A2DP 高音质立体声'),
  shadowingAntiHfp('防降质跟读（A2DP + 内置麦）'),
  handsFreeCall('蓝牙通话模式 (HFP)');

  const AudioRouteMode(this.label);
  final String label;
}

/// Hardware audio endpoint metadata surfaced on iOS AVAudioSession & Windows WASAPI.
final class AudioDeviceInfo {
  const AudioDeviceInfo({
    required this.id,
    required this.name,
    required this.isInput,
    this.isBluetooth = false,
    this.isHandsFree = false,
    this.isBuiltIn = false,
    this.isDefault = false,
  });

  final String id;
  final String name;
  final bool isInput;
  final bool isBluetooth;
  final bool isHandsFree;
  final bool isBuiltIn;
  final bool isDefault;
}

/// Snapshot of current input/output devices and Anti-HFP protection status.
final class AudioRouteState {
  const AudioRouteState({
    required this.mode,
    required this.isHfpProtected,
    required this.isBluetoothOutput,
    required this.inputDeviceName,
    required this.outputDeviceName,
    this.inputDeviceId,
    this.outputDeviceId,
    this.hasHfpWarning = false,
  });

  static const AudioRouteState defaultPlayback = AudioRouteState(
    mode: AudioRouteMode.playbackA2dp,
    isHfpProtected: true,
    isBluetoothOutput: false,
    inputDeviceName: 'Built-in Microphone',
    outputDeviceName: 'System Default Output',
  );

  final AudioRouteMode mode;
  final bool isHfpProtected;
  final bool isBluetoothOutput;
  final String inputDeviceName;
  final String outputDeviceName;
  final String? inputDeviceId;
  final String? outputDeviceId;
  final bool hasHfpWarning;

  AudioRouteState copyWith({
    AudioRouteMode? mode,
    bool? isHfpProtected,
    bool? isBluetoothOutput,
    String? inputDeviceName,
    String? outputDeviceName,
    String? inputDeviceId,
    String? outputDeviceId,
    bool? hasHfpWarning,
  }) {
    return AudioRouteState(
      mode: mode ?? this.mode,
      isHfpProtected: isHfpProtected ?? this.isHfpProtected,
      isBluetoothOutput: isBluetoothOutput ?? this.isBluetoothOutput,
      inputDeviceName: inputDeviceName ?? this.inputDeviceName,
      outputDeviceName: outputDeviceName ?? this.outputDeviceName,
      inputDeviceId: inputDeviceId ?? this.inputDeviceId,
      outputDeviceId: outputDeviceId ?? this.outputDeviceId,
      hasHfpWarning: hasHfpWarning ?? this.hasHfpWarning,
    );
  }
}

/// Heuristic detecting Bluetooth Hands-Free Profile (HFP / SCO 8kHz mono) endpoints
/// that cause severe stereo quality downgrade when opened as capture inputs.
bool isLikelyBluetoothHandsFree(String deviceName) {
  final lower = deviceName.toLowerCase();
  return lower.contains('hands-free') ||
      lower.contains('handsfree') ||
      lower.contains('ag audio') ||
      RegExp(r'\bhfp\b').hasMatch(lower) ||
      RegExp(r'\bsco\b').hasMatch(lower) ||
      lower.contains('headset ag');
}

/// External audio session interruption, route change, or capture disconnect
/// event surfaced by native iOS `AVAudioSession` / `AVAudioEngine` and Windows
/// WASAPI adapters.
enum AudioSessionEventKind {
  interruptionBegan,
  interruptionEnded,
  routeChanged,
  captureDeviceDisconnected,
  nativeError,
}

/// Normalized route change cause aligned with iOS `AVAudioSessionRouteChangeReason`
/// and Windows MMDevice notifications.
enum AudioRouteChangeReason {
  unknown,
  oldDeviceUnavailable,
  newDeviceAvailable,
  categoryChange,
  configurationChanged,
}

/// Typed event payload emitted on [AudioSessionPlatformBridge.sessionEvents].
final class AudioSessionEvent {
  const AudioSessionEvent({
    required this.kind,
    this.routeReason = AudioRouteChangeReason.unknown,
    this.message,
    this.error,
    this.routeState,
  });

  final AudioSessionEventKind kind;
  final AudioRouteChangeReason routeReason;
  final String? message;
  final EchoError? error;
  final AudioRouteState? routeState;
}

/// Cross-platform audio session routing seam (iOS AVAudioSession & Windows WASAPI).
abstract interface class AudioSessionPlatformBridge {
  /// Broadcast stream of native interruption, route-change, disconnect, and
  /// session error events.
  Stream<AudioSessionEvent> get sessionEvents;

  Future<Result<AudioRouteState, EchoError>> configurePlaybackA2dp();

  Future<Result<AudioRouteState, EchoError>> enterShadowingAntiHfp({
    String? preferredInputId,
    String? preferredInputName,
    String? preferredOutputId,
    String? preferredOutputName,
  });

  Future<Result<AudioRouteState, EchoError>> exitShadowingToPlayback();

  Future<Result<bool, EchoError>> ensureMicrophonePermission();

  Future<Result<List<AudioDeviceInfo>, EchoError>> listAudioDevices();

  Future<Result<AudioRouteState, EchoError>> selectWindowsDevices({
    String? inputDeviceId,
    String? inputDeviceName,
    String? outputDeviceId,
    String? outputDeviceName,
  });
}

/// Deterministic in-memory [AudioSessionPlatformBridge] strictly for pure-Dart
/// and widget tests. Never use as a production fallback.
final class FakeAudioSessionBridge implements AudioSessionPlatformBridge {
  FakeAudioSessionBridge({
    this.permissionGranted = true,
    this.bluetoothOutputConnected = true,
    List<AudioDeviceInfo>? devices,
  }) : _devices = devices ?? _defaultDevices;

  static const List<AudioDeviceInfo> _defaultDevices = <AudioDeviceInfo>[
    AudioDeviceInfo(
      id: 'in_builtin_mic',
      name: 'Built-in Microphone',
      isInput: true,
      isBuiltIn: true,
      isDefault: true,
    ),
    AudioDeviceInfo(
      id: 'in_airpods_hfp',
      name: 'AirPods Hands-Free AG Audio',
      isInput: true,
      isBluetooth: true,
      isHandsFree: true,
    ),
    AudioDeviceInfo(
      id: 'out_airpods_a2dp',
      name: 'AirPods Stereo (A2DP)',
      isInput: false,
      isBluetooth: true,
      isDefault: true,
    ),
    AudioDeviceInfo(
      id: 'out_builtin_speaker',
      name: 'System Speakers',
      isInput: false,
      isBuiltIn: true,
    ),
  ];

  final StreamController<AudioSessionEvent> _eventController =
      StreamController<AudioSessionEvent>.broadcast();

  bool permissionGranted;
  bool bluetoothOutputConnected;
  EchoError? configureError;
  EchoError? enterAntiHfpError;
  EchoError? exitError;
  EchoError? permissionError;
  EchoError? listDevicesError;
  EchoError? selectDevicesError;
  int configureCalls = 0;
  int enterAntiHfpCalls = 0;
  int exitCalls = 0;
  final List<AudioDeviceInfo> _devices;

  String? _selectedInputId;
  String? _selectedOutputId;
  AudioRouteState _state = const AudioRouteState(
    mode: AudioRouteMode.playbackA2dp,
    isHfpProtected: true,
    isBluetoothOutput: true,
    inputDeviceId: 'in_builtin_mic',
    inputDeviceName: 'Built-in Microphone',
    outputDeviceId: 'out_airpods_a2dp',
    outputDeviceName: 'AirPods Stereo (A2DP)',
  );

  @override
  Stream<AudioSessionEvent> get sessionEvents => _eventController.stream;

  AudioRouteState get currentState => _state;

  void emitSessionEvent(AudioSessionEvent event) {
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  Future<void> dispose() async {
    await _eventController.close();
  }

  AudioDeviceInfo? _findDevice({
    required bool isInput,
    String? preferredId,
    String? preferredName,
  }) {
    final candidates =
        _devices.where((d) => d.isInput == isInput).toList(growable: false);
    if (preferredId != null && preferredId.isNotEmpty) {
      for (final d in candidates) {
        if (d.id == preferredId) return d;
      }
    }
    if (preferredName != null && preferredName.isNotEmpty) {
      final lower = preferredName.toLowerCase();
      for (final d in candidates) {
        if (d.name.toLowerCase() == lower ||
            d.name.toLowerCase().contains(lower) ||
            lower.contains(d.name.toLowerCase())) {
          return d;
        }
      }
    }
    return null;
  }

  AudioDeviceInfo _resolveDevice({
    required bool isInput,
    String? preferredId,
    String? preferredName,
  }) {
    final matched = _findDevice(
      isInput: isInput,
      preferredId: preferredId,
      preferredName: preferredName,
    );
    if (matched != null) return matched;
    final candidates =
        _devices.where((d) => d.isInput == isInput).toList(growable: false);
    for (final d in candidates) {
      if (d.isBuiltIn && isInput) return d;
    }
    for (final d in candidates) {
      if (d.isDefault) return d;
    }
    if (candidates.isNotEmpty) return candidates.first;
    return AudioDeviceInfo(
      id: isInput ? 'default_in' : 'default_out',
      name: isInput ? 'Built-in Microphone' : 'System Speakers',
      isInput: isInput,
      isBuiltIn: true,
      isDefault: true,
    );
  }

  @override
  Future<Result<AudioRouteState, EchoError>> configurePlaybackA2dp() async {
    configureCalls++;
    if (configureError != null) {
      return Err<AudioRouteState, EchoError>(configureError!);
    }
    final out = _resolveDevice(isInput: false, preferredId: _selectedOutputId);
    final inp = _resolveDevice(isInput: true, preferredId: _selectedInputId);
    final hfp = inp.isHandsFree || isLikelyBluetoothHandsFree(inp.name);
    _state = AudioRouteState(
      mode: AudioRouteMode.playbackA2dp,
      isHfpProtected: !hfp,
      isBluetoothOutput: bluetoothOutputConnected || out.isBluetooth,
      inputDeviceId: inp.id,
      inputDeviceName: inp.name,
      outputDeviceId: out.id,
      outputDeviceName: out.name,
      hasHfpWarning: hfp,
    );
    return Ok<AudioRouteState, EchoError>(_state);
  }

  @override
  Future<Result<AudioRouteState, EchoError>> enterShadowingAntiHfp({
    String? preferredInputId,
    String? preferredInputName,
    String? preferredOutputId,
    String? preferredOutputName,
  }) async {
    enterAntiHfpCalls++;
    if (enterAntiHfpError != null) {
      return Err<AudioRouteState, EchoError>(enterAntiHfpError!);
    }
    final requestedIn = preferredInputId ?? _selectedInputId;
    final out = _resolveDevice(
      isInput: false,
      preferredId: preferredOutputId ?? _selectedOutputId,
      preferredName: preferredOutputName,
    );
    var inp = _resolveDevice(
      isInput: true,
      preferredId: requestedIn,
      preferredName: preferredInputName,
    );
    if (requestedIn == null &&
        (inp.isHandsFree || isLikelyBluetoothHandsFree(inp.name))) {
      for (final d in _devices) {
        if (d.isInput && !d.isHandsFree && !isLikelyBluetoothHandsFree(d.name)) {
          inp = d;
          break;
        }
      }
    }
    final isHfp = inp.isHandsFree || isLikelyBluetoothHandsFree(inp.name);
    _state = AudioRouteState(
      mode: isHfp ? AudioRouteMode.handsFreeCall : AudioRouteMode.shadowingAntiHfp,
      isHfpProtected: !isHfp,
      isBluetoothOutput: bluetoothOutputConnected || out.isBluetooth,
      inputDeviceId: inp.id,
      inputDeviceName: inp.name,
      outputDeviceId: out.id,
      outputDeviceName: out.name,
      hasHfpWarning: isHfp,
    );
    return Ok<AudioRouteState, EchoError>(_state);
  }

  @override
  Future<Result<AudioRouteState, EchoError>> exitShadowingToPlayback() async {
    exitCalls++;
    if (exitError != null) {
      return Err<AudioRouteState, EchoError>(exitError!);
    }
    return configurePlaybackA2dp();
  }

  @override
  Future<Result<bool, EchoError>> ensureMicrophonePermission() async {
    if (permissionError != null) {
      return Err<bool, EchoError>(permissionError!);
    }
    return Ok<bool, EchoError>(permissionGranted);
  }

  @override
  Future<Result<List<AudioDeviceInfo>, EchoError>> listAudioDevices() async {
    if (listDevicesError != null) {
      return Err<List<AudioDeviceInfo>, EchoError>(listDevicesError!);
    }
    return Ok<List<AudioDeviceInfo>, EchoError>(
      List<AudioDeviceInfo>.unmodifiable(_devices),
    );
  }

  @override
  Future<Result<AudioRouteState, EchoError>> selectWindowsDevices({
    String? inputDeviceId,
    String? inputDeviceName,
    String? outputDeviceId,
    String? outputDeviceName,
  }) async {
    if (selectDevicesError != null) {
      return Err<AudioRouteState, EchoError>(selectDevicesError!);
    }
    final hasInReq = (inputDeviceId != null && inputDeviceId.isNotEmpty) ||
        (inputDeviceName != null && inputDeviceName.isNotEmpty);
    final hasOutReq = (outputDeviceId != null && outputDeviceId.isNotEmpty) ||
        (outputDeviceName != null && outputDeviceName.isNotEmpty);
    final matchedIn = hasInReq
        ? _findDevice(
            isInput: true,
            preferredId: inputDeviceId,
            preferredName: inputDeviceName,
          )
        : null;
    if (hasInReq && matchedIn == null) {
      return Err<AudioRouteState, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message:
              'Audio input device not found: ${inputDeviceId ?? inputDeviceName}',
        ),
      );
    }
    final matchedOut = hasOutReq
        ? _findDevice(
            isInput: false,
            preferredId: outputDeviceId,
            preferredName: outputDeviceName,
          )
        : null;
    if (hasOutReq && matchedOut == null) {
      return Err<AudioRouteState, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message:
              'Audio output device not found: ${outputDeviceId ?? outputDeviceName}',
        ),
      );
    }
    _selectedInputId = matchedIn?.id;
    _selectedOutputId = matchedOut?.id;
    final inp = matchedIn ?? _resolveDevice(isInput: true);
    final out = matchedOut ?? _resolveDevice(isInput: false);
    final isHfp = inp.isHandsFree || isLikelyBluetoothHandsFree(inp.name);
    _state = _state.copyWith(
      mode: isHfp ? AudioRouteMode.handsFreeCall : _state.mode,
      isHfpProtected: !isHfp,
      isBluetoothOutput: out.isBluetooth || bluetoothOutputConnected,
      inputDeviceId: inp.id,
      inputDeviceName: inp.name,
      outputDeviceId: out.id,
      outputDeviceName: out.name,
      hasHfpWarning: isHfp,
    );
    return Ok<AudioRouteState, EchoError>(_state);
  }
}
