import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:flutter/services.dart';

/// Native `MethodChannel('app.echospeak/audio_session')` bridge talking to
/// iOS `AudioSessionPlugin.swift` and Windows `WasapiAudioPlugin` with graceful
/// fallback to [FakeAudioSessionBridge] in headless/test environments.
final class MethodChannelAudioSessionBridge
    implements AudioSessionPlatformBridge {
  MethodChannelAudioSessionBridge({
    MethodChannel? channel,
    AudioSessionPlatformBridge? fallback,
  })  : _channel = channel ?? const MethodChannel('app.echospeak/audio_session'),
        _fallback = fallback ?? FakeAudioSessionBridge();

  final MethodChannel _channel;
  final AudioSessionPlatformBridge _fallback;

  bool get _supportsNativeChannel => Platform.isIOS || Platform.isWindows;

  AudioRouteState _decodeRoute(Map<String, Object?>? map) {
    if (map == null) return AudioRouteState.defaultPlayback;
    final modeRaw = map['mode'] as String? ?? 'playbackA2dp';
    final mode = switch (modeRaw) {
      'shadowingAntiHfp' => AudioRouteMode.shadowingAntiHfp,
      'handsFreeCall' => AudioRouteMode.handsFreeCall,
      _ => AudioRouteMode.playbackA2dp,
    };
    return AudioRouteState(
      mode: mode,
      isHfpProtected: map['isHfpProtected'] as bool? ?? true,
      isBluetoothOutput: map['isBluetoothOutput'] as bool? ?? false,
      inputDeviceId: map['inputDeviceId'] as String?,
      inputDeviceName:
          map['inputDeviceName'] as String? ?? 'Built-in Microphone',
      outputDeviceId: map['outputDeviceId'] as String?,
      outputDeviceName:
          map['outputDeviceName'] as String? ?? 'System Output',
      hasHfpWarning: map['hasHfpWarning'] as bool? ?? false,
    );
  }

  List<AudioDeviceInfo> _decodeDevices(List<dynamic>? rawList) {
    if (rawList == null) return const <AudioDeviceInfo>[];
    final devices = <AudioDeviceInfo>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final name = item['name']?.toString() ?? 'Unknown Device';
      final isHfp =
          (item['isHandsFree'] as bool?) ?? isLikelyBluetoothHandsFree(name);
      devices.add(
        AudioDeviceInfo(
          id: item['id']?.toString() ?? name,
          name: name,
          isInput: item['isInput'] as bool? ?? true,
          isBluetooth: item['isBluetooth'] as bool? ?? false,
          isHandsFree: isHfp,
          isBuiltIn: item['isBuiltIn'] as bool? ?? false,
          isDefault: item['isDefault'] as bool? ?? false,
        ),
      );
    }
    return devices;
  }

  @override
  Future<Result<AudioRouteState, EchoError>> configurePlaybackA2dp() async {
    if (!_supportsNativeChannel) return _fallback.configurePlaybackA2dp();
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'configurePlaybackA2dp',
      );
      return Ok<AudioRouteState, EchoError>(_decodeRoute(raw));
    } on MissingPluginException {
      return _fallback.configurePlaybackA2dp();
    } on PlatformException {
      return _fallback.configurePlaybackA2dp();
    }
  }

  @override
  Future<Result<AudioRouteState, EchoError>> enterShadowingAntiHfp({
    String? preferredInputId,
    String? preferredOutputId,
  }) async {
    if (!_supportsNativeChannel) {
      return _fallback.enterShadowingAntiHfp(
        preferredInputId: preferredInputId,
        preferredOutputId: preferredOutputId,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'enterShadowingAntiHfp',
        <String, Object?>{
          if (preferredInputId != null) 'inputDeviceId': preferredInputId,
          if (preferredOutputId != null) 'outputDeviceId': preferredOutputId,
        },
      );
      return Ok<AudioRouteState, EchoError>(_decodeRoute(raw));
    } on MissingPluginException {
      return _fallback.enterShadowingAntiHfp(
        preferredInputId: preferredInputId,
        preferredOutputId: preferredOutputId,
      );
    } on PlatformException {
      return _fallback.enterShadowingAntiHfp(
        preferredInputId: preferredInputId,
        preferredOutputId: preferredOutputId,
      );
    }
  }

  @override
  Future<Result<AudioRouteState, EchoError>> exitShadowingToPlayback() async {
    if (!_supportsNativeChannel) return _fallback.exitShadowingToPlayback();
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'exitShadowingToPlayback',
      );
      return Ok<AudioRouteState, EchoError>(_decodeRoute(raw));
    } on MissingPluginException {
      return _fallback.exitShadowingToPlayback();
    } on PlatformException {
      return _fallback.exitShadowingToPlayback();
    }
  }

  @override
  Future<Result<bool, EchoError>> ensureMicrophonePermission() async {
    if (!_supportsNativeChannel) return _fallback.ensureMicrophonePermission();
    try {
      final granted =
          await _channel.invokeMethod<bool>('ensureMicrophonePermission');
      return Ok<bool, EchoError>(granted ?? true);
    } on MissingPluginException {
      return _fallback.ensureMicrophonePermission();
    } on PlatformException {
      return _fallback.ensureMicrophonePermission();
    }
  }

  @override
  Future<Result<List<AudioDeviceInfo>, EchoError>> listAudioDevices() async {
    if (!_supportsNativeChannel) return _fallback.listAudioDevices();
    try {
      final raw = await _channel.invokeListMethod<dynamic>('listAudioDevices');
      final decoded = _decodeDevices(raw);
      if (decoded.isEmpty) {
        return await _fallback.listAudioDevices();
      }
      return Ok<List<AudioDeviceInfo>, EchoError>(decoded);
    } on MissingPluginException {
      return _fallback.listAudioDevices();
    } on PlatformException {
      return _fallback.listAudioDevices();
    }
  }

  @override
  Future<Result<AudioRouteState, EchoError>> selectWindowsDevices({
    String? inputDeviceId,
    String? outputDeviceId,
  }) async {
    if (!_supportsNativeChannel) {
      return _fallback.selectWindowsDevices(
        inputDeviceId: inputDeviceId,
        outputDeviceId: outputDeviceId,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'selectWindowsDevices',
        <String, Object?>{
          if (inputDeviceId != null) 'inputDeviceId': inputDeviceId,
          if (outputDeviceId != null) 'outputDeviceId': outputDeviceId,
        },
      );
      return Ok<AudioRouteState, EchoError>(_decodeRoute(raw));
    } on MissingPluginException {
      return _fallback.selectWindowsDevices(
        inputDeviceId: inputDeviceId,
        outputDeviceId: outputDeviceId,
      );
    } on PlatformException {
      return _fallback.selectWindowsDevices(
        inputDeviceId: inputDeviceId,
        outputDeviceId: outputDeviceId,
      );
    }
  }
}
