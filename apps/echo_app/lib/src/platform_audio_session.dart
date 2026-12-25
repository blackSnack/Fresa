import 'dart:async';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:flutter/services.dart';

/// Native `MethodChannel('app.echospeak/audio_session')` bridge talking to
/// iOS `AudioSessionPlugin.swift` and Windows `WasapiAudioPlugin`.
///
/// Zero fake fallbacks: unsupported platforms, missing plugins, null replies,
/// and native `PlatformException` failures always surface as explicit [Err].
final class MethodChannelAudioSessionBridge
    implements AudioSessionPlatformBridge {
  MethodChannelAudioSessionBridge({
    MethodChannel? channel,
    bool? supportsNativeOverride,
  })  : _channel = channel ?? const MethodChannel('app.echospeak/audio_session'),
        _supportsNative =
            supportsNativeOverride ?? (Platform.isIOS || Platform.isWindows) {
    if (_supportsNative) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  final MethodChannel _channel;
  final bool _supportsNative;
  final StreamController<AudioSessionEvent> _eventController =
      StreamController<AudioSessionEvent>.broadcast();

  @override
  Stream<AudioSessionEvent> get sessionEvents => _eventController.stream;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method != 'onAudioSessionEvent') return null;
    final raw = call.arguments;
    if (raw is! Map) return null;
    final map = <String, Object?>{
      for (final entry in raw.entries) entry.key.toString(): entry.value,
    };
    final kind = switch (map['kind'] as String?) {
      'interruptionBegan' => AudioSessionEventKind.interruptionBegan,
      'interruptionEnded' => AudioSessionEventKind.interruptionEnded,
      'routeChanged' => AudioSessionEventKind.routeChanged,
      'captureDeviceDisconnected' =>
        AudioSessionEventKind.captureDeviceDisconnected,
      _ => AudioSessionEventKind.nativeError,
    };
    final routeReason = switch (map['routeReason'] as String?) {
      'oldDeviceUnavailable' => AudioRouteChangeReason.oldDeviceUnavailable,
      'newDeviceAvailable' => AudioRouteChangeReason.newDeviceAvailable,
      'categoryChange' => AudioRouteChangeReason.categoryChange,
      'configurationChanged' => AudioRouteChangeReason.configurationChanged,
      _ => AudioRouteChangeReason.unknown,
    };
    final message = map['message'] as String?;
    final codeRaw = map['code'] as String?;
    final rawRoute = map['routeState'];
    final routeState = rawRoute is Map
        ? _decodeRoute(
            <String, Object?>{
              for (final entry in rawRoute.entries)
                entry.key.toString(): entry.value,
            },
          )
        : null;
    final error = (kind == AudioSessionEventKind.captureDeviceDisconnected ||
            kind == AudioSessionEventKind.nativeError ||
            codeRaw != null)
        ? EchoError(
            code: _mapNativeErrorCode(codeRaw, kind: kind),
            message: message ?? '音频会话异常',
            cause: codeRaw,
          )
        : null;
    if (!_eventController.isClosed) {
      _eventController.add(
        AudioSessionEvent(
          kind: kind,
          routeReason: routeReason,
          message: message,
          error: error,
          routeState: routeState,
        ),
      );
    }
    return null;
  }

  static EchoErrorCode _mapNativeErrorCode(
    String? code, {
    AudioSessionEventKind? kind,
  }) {
    return switch (code) {
      'DEVICE_NOT_FOUND' ||
      'NO_CAPTURE_DEVICE' ||
      'AUDIO_DEVICE_DISCONNECTED' =>
        EchoErrorCode.notFound,
      'PERMISSION_DENIED' => EchoErrorCode.permissionDenied,
      'ANTI_HFP_SESSION_ERROR' ||
      'AUDIO_SESSION_ERROR' ||
      'ENUM_DEVICES_FAILED' =>
        EchoErrorCode.resourceUnavailable,
      _ => kind == AudioSessionEventKind.captureDeviceDisconnected
          ? EchoErrorCode.notFound
          : EchoErrorCode.unknown,
    };
  }

  static EchoError _unsupportedError() {
    return const EchoError(
      code: EchoErrorCode.resourceUnavailable,
      message: '当前平台暂不支持原生音频会话控制',
    );
  }

  static EchoError _missingPluginError(String method, MissingPluginException e) {
    return EchoError(
      code: EchoErrorCode.resourceUnavailable,
      message: '原生音频会话通道不可用（$method）',
      cause: e,
    );
  }

  static EchoError _platformError(String method, PlatformException e) {
    final detail = (e.message ?? '').trim();
    return EchoError(
      code: _mapNativeErrorCode(e.code),
      message: detail.isNotEmpty ? detail : '原生音频会话调用失败（$method: ${e.code}）',
      cause: e,
    );
  }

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

  List<AudioDeviceInfo> _decodeDevices(List<dynamic> rawList) {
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
    if (!_supportsNative) {
      return Err<AudioRouteState, EchoError>(_unsupportedError());
    }
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'configurePlaybackA2dp',
      );
      if (raw == null) {
        return const Err<AudioRouteState, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: '原生音频会话未返回路由状态（configurePlaybackA2dp）',
          ),
        );
      }
      return Ok<AudioRouteState, EchoError>(_decodeRoute(raw));
    } on MissingPluginException catch (e) {
      return Err<AudioRouteState, EchoError>(
        _missingPluginError('configurePlaybackA2dp', e),
      );
    } on PlatformException catch (e) {
      return Err<AudioRouteState, EchoError>(
        _platformError('configurePlaybackA2dp', e),
      );
    }
  }

  @override
  Future<Result<AudioRouteState, EchoError>> enterShadowingAntiHfp({
    String? preferredInputId,
    String? preferredInputName,
    String? preferredOutputId,
    String? preferredOutputName,
  }) async {
    if (!_supportsNative) {
      return Err<AudioRouteState, EchoError>(_unsupportedError());
    }
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'enterShadowingAntiHfp',
        <String, Object?>{
          if (preferredInputId != null && preferredInputId.isNotEmpty)
            'inputDeviceId': preferredInputId,
          if (preferredInputName != null && preferredInputName.isNotEmpty)
            'inputDeviceName': preferredInputName,
          if (preferredOutputId != null && preferredOutputId.isNotEmpty)
            'outputDeviceId': preferredOutputId,
          if (preferredOutputName != null && preferredOutputName.isNotEmpty)
            'outputDeviceName': preferredOutputName,
        },
      );
      if (raw == null) {
        return const Err<AudioRouteState, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: '原生音频会话未返回路由状态（enterShadowingAntiHfp）',
          ),
        );
      }
      return Ok<AudioRouteState, EchoError>(_decodeRoute(raw));
    } on MissingPluginException catch (e) {
      return Err<AudioRouteState, EchoError>(
        _missingPluginError('enterShadowingAntiHfp', e),
      );
    } on PlatformException catch (e) {
      return Err<AudioRouteState, EchoError>(
        _platformError('enterShadowingAntiHfp', e),
      );
    }
  }

  @override
  Future<Result<AudioRouteState, EchoError>> exitShadowingToPlayback() async {
    if (!_supportsNative) {
      return Err<AudioRouteState, EchoError>(_unsupportedError());
    }
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'exitShadowingToPlayback',
      );
      if (raw == null) {
        return const Err<AudioRouteState, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: '原生音频会话未返回路由状态（exitShadowingToPlayback）',
          ),
        );
      }
      return Ok<AudioRouteState, EchoError>(_decodeRoute(raw));
    } on MissingPluginException catch (e) {
      return Err<AudioRouteState, EchoError>(
        _missingPluginError('exitShadowingToPlayback', e),
      );
    } on PlatformException catch (e) {
      return Err<AudioRouteState, EchoError>(
        _platformError('exitShadowingToPlayback', e),
      );
    }
  }

  @override
  Future<Result<bool, EchoError>> ensureMicrophonePermission() async {
    if (!_supportsNative) {
      return Err<bool, EchoError>(_unsupportedError());
    }
    try {
      final granted =
          await _channel.invokeMethod<bool>('ensureMicrophonePermission');
      if (granted == null) {
        return const Err<bool, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: '未能获取麦克风权限状态（原生返回空值）',
          ),
        );
      }
      return Ok<bool, EchoError>(granted);
    } on MissingPluginException catch (e) {
      return Err<bool, EchoError>(
        _missingPluginError('ensureMicrophonePermission', e),
      );
    } on PlatformException catch (e) {
      return Err<bool, EchoError>(
        _platformError('ensureMicrophonePermission', e),
      );
    }
  }

  @override
  Future<Result<List<AudioDeviceInfo>, EchoError>> listAudioDevices() async {
    if (!_supportsNative) {
      return Err<List<AudioDeviceInfo>, EchoError>(_unsupportedError());
    }
    try {
      final raw = await _channel.invokeListMethod<dynamic>('listAudioDevices');
      if (raw == null) {
        return const Err<List<AudioDeviceInfo>, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: '枚举音频设备失败（原生返回空值）',
          ),
        );
      }
      return Ok<List<AudioDeviceInfo>, EchoError>(_decodeDevices(raw));
    } on MissingPluginException catch (e) {
      return Err<List<AudioDeviceInfo>, EchoError>(
        _missingPluginError('listAudioDevices', e),
      );
    } on PlatformException catch (e) {
      return Err<List<AudioDeviceInfo>, EchoError>(
        _platformError('listAudioDevices', e),
      );
    }
  }

  @override
  Future<Result<AudioRouteState, EchoError>> selectWindowsDevices({
    String? inputDeviceId,
    String? inputDeviceName,
    String? outputDeviceId,
    String? outputDeviceName,
  }) async {
    if (!_supportsNative) {
      return Err<AudioRouteState, EchoError>(_unsupportedError());
    }
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'selectWindowsDevices',
        <String, Object?>{
          if (inputDeviceId != null && inputDeviceId.isNotEmpty)
            'inputDeviceId': inputDeviceId,
          if (inputDeviceName != null && inputDeviceName.isNotEmpty)
            'inputDeviceName': inputDeviceName,
          if (outputDeviceId != null && outputDeviceId.isNotEmpty)
            'outputDeviceId': outputDeviceId,
          if (outputDeviceName != null && outputDeviceName.isNotEmpty)
            'outputDeviceName': outputDeviceName,
        },
      );
      if (raw == null) {
        return const Err<AudioRouteState, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: '原生音频会话未返回路由状态（selectWindowsDevices）',
          ),
        );
      }
      return Ok<AudioRouteState, EchoError>(_decodeRoute(raw));
    } on MissingPluginException catch (e) {
      return Err<AudioRouteState, EchoError>(
        _missingPluginError('selectWindowsDevices', e),
      );
    } on PlatformException catch (e) {
      return Err<AudioRouteState, EchoError>(
        _platformError('selectWindowsDevices', e),
      );
    }
  }

  Future<void> dispose() async {
    if (_supportsNative) {
      _channel.setMethodCallHandler(null);
    }
    await _eventController.close();
  }
}
