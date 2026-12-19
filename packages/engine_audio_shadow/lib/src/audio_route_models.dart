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

/// Cross-platform audio session routing seam (iOS AVAudioSession & Windows WASAPI).
abstract interface class AudioSessionPlatformBridge {
  Future<Result<AudioRouteState, EchoError>> configurePlaybackA2dp();

  Future<Result<AudioRouteState, EchoError>> enterShadowingAntiHfp({
    String? preferredInputId,
    String? preferredOutputId,
  });

  Future<Result<AudioRouteState, EchoError>> exitShadowingToPlayback();

  Future<Result<bool, EchoError>> ensureMicrophonePermission();

  Future<Result<List<AudioDeviceInfo>, EchoError>> listAudioDevices();

  Future<Result<AudioRouteState, EchoError>> selectWindowsDevices({
    String? inputDeviceId,
    String? outputDeviceId,
  });
}

/// Deterministic in-memory [AudioSessionPlatformBridge] for pure-Dart/widget tests
/// and sandboxed runs where native channels are absent.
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

  bool permissionGranted;
  bool bluetoothOutputConnected;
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

  AudioRouteState get currentState => _state;

  AudioDeviceInfo _resolveDevice({
    required bool isInput,
    String? preferredId,
  }) {
    final candidates =
        _devices.where((d) => d.isInput == isInput).toList(growable: false);
    if (preferredId != null) {
      for (final d in candidates) {
        if (d.id == preferredId) return d;
      }
    }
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
    String? preferredOutputId,
  }) async {
    final requestedIn = preferredInputId ?? _selectedInputId;
    final out = _resolveDevice(
      isInput: false,
      preferredId: preferredOutputId ?? _selectedOutputId,
    );
    var inp = _resolveDevice(isInput: true, preferredId: requestedIn);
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
  Future<Result<AudioRouteState, EchoError>> exitShadowingToPlayback() {
    return configurePlaybackA2dp();
  }

  @override
  Future<Result<bool, EchoError>> ensureMicrophonePermission() async {
    return Ok<bool, EchoError>(permissionGranted);
  }

  @override
  Future<Result<List<AudioDeviceInfo>, EchoError>> listAudioDevices() async {
    return Ok<List<AudioDeviceInfo>, EchoError>(
      List<AudioDeviceInfo>.unmodifiable(_devices),
    );
  }

  @override
  Future<Result<AudioRouteState, EchoError>> selectWindowsDevices({
    String? inputDeviceId,
    String? outputDeviceId,
  }) async {
    _selectedInputId = inputDeviceId;
    _selectedOutputId = outputDeviceId;
    final inp = _resolveDevice(isInput: true, preferredId: inputDeviceId);
    final out = _resolveDevice(isInput: false, preferredId: outputDeviceId);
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
