import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/services.dart';

/// Native `MethodChannel('app.echospeak/device_media_control')` bridge talking
/// to iOS `DeviceMediaControlPlugin.swift` (ADR-0005, ADR-0007, ADR-0013 / #366).
///
/// Zero fake fallbacks: platforms without native volume/brightness control
/// declare `supportsVolumeControl = false` / `supportsBrightnessControl = false`
/// and return explicit `Err(EchoErrorCode.resourceUnavailable)`.
final class MethodChannelDeviceMediaControlPort
    implements DeviceMediaControlPort {
  MethodChannelDeviceMediaControlPort({
    MethodChannel? channel,
    bool? supportsVolumeOverride,
    bool? supportsBrightnessOverride,
  })  : _channel =
            channel ?? const MethodChannel('app.echospeak/device_media_control'),
        _supportsVolume = supportsVolumeOverride ?? Platform.isIOS,
        _supportsBrightness = supportsBrightnessOverride ?? Platform.isIOS;

  final MethodChannel _channel;
  final bool _supportsVolume;
  final bool _supportsBrightness;

  @override
  bool get supportsVolumeControl => _supportsVolume;

  @override
  bool get supportsBrightnessControl => _supportsBrightness;

  static EchoError _unsupported(String label) {
    return EchoError(
      code: EchoErrorCode.resourceUnavailable,
      message: '当前平台暂不支持$label调节',
    );
  }

  static EchoError _missingPlugin(String method, MissingPluginException e) {
    return EchoError(
      code: EchoErrorCode.resourceUnavailable,
      message: '原生设备控制通道不可用（$method）',
      cause: e,
    );
  }

  static EchoError _platformFailure(String method, PlatformException e) {
    final detail = (e.message ?? '').trim();
    return EchoError(
      code: EchoErrorCode.resourceUnavailable,
      message: detail.isNotEmpty ? detail : '原生设备控制调用失败（$method: ${e.code}）',
      cause: e,
    );
  }

  @override
  Future<Result<double, EchoError>> getVolume() async {
    if (!_supportsVolume) {
      return Err<double, EchoError>(_unsupported('系统音量'));
    }
    try {
      final raw = await _channel.invokeMethod<num>('getVolume');
      if (raw == null || !raw.toDouble().isFinite) {
        return const Err<double, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: '原生设备控制未返回有效音量值（getVolume）',
          ),
        );
      }
      return Ok<double, EchoError>(
        raw.toDouble().clamp(
              DeviceMediaControlPort.minVolume,
              DeviceMediaControlPort.maxVolume,
            ),
      );
    } on MissingPluginException catch (e) {
      return Err<double, EchoError>(_missingPlugin('getVolume', e));
    } on PlatformException catch (e) {
      return Err<double, EchoError>(_platformFailure('getVolume', e));
    }
  }

  @override
  Future<Result<double, EchoError>> setVolume(double volume) async {
    if (!_supportsVolume) {
      return Err<double, EchoError>(_unsupported('系统音量'));
    }
    if (!volume.isFinite) {
      return const Err<double, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Volume must be a finite number',
        ),
      );
    }
    final clamped = volume.clamp(
      DeviceMediaControlPort.minVolume,
      DeviceMediaControlPort.maxVolume,
    );
    try {
      final raw = await _channel.invokeMethod<num>(
        'setVolume',
        <String, Object?>{'volume': clamped},
      );
      final applied = (raw?.toDouble() ?? clamped).clamp(
        DeviceMediaControlPort.minVolume,
        DeviceMediaControlPort.maxVolume,
      );
      return Ok<double, EchoError>(applied);
    } on MissingPluginException catch (e) {
      return Err<double, EchoError>(_missingPlugin('setVolume', e));
    } on PlatformException catch (e) {
      return Err<double, EchoError>(_platformFailure('setVolume', e));
    }
  }

  @override
  Future<Result<double, EchoError>> getBrightness() async {
    if (!_supportsBrightness) {
      return Err<double, EchoError>(_unsupported('屏幕亮度'));
    }
    try {
      final raw = await _channel.invokeMethod<num>('getBrightness');
      if (raw == null || !raw.toDouble().isFinite) {
        return const Err<double, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: '原生设备控制未返回有效亮度值（getBrightness）',
          ),
        );
      }
      return Ok<double, EchoError>(
        raw.toDouble().clamp(
              DeviceMediaControlPort.minBrightness,
              DeviceMediaControlPort.maxBrightness,
            ),
      );
    } on MissingPluginException catch (e) {
      return Err<double, EchoError>(_missingPlugin('getBrightness', e));
    } on PlatformException catch (e) {
      return Err<double, EchoError>(_platformFailure('getBrightness', e));
    }
  }

  @override
  Future<Result<double, EchoError>> setBrightness(double brightness) async {
    if (!_supportsBrightness) {
      return Err<double, EchoError>(_unsupported('屏幕亮度'));
    }
    if (!brightness.isFinite) {
      return const Err<double, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Brightness must be a finite number',
        ),
      );
    }
    final clamped = brightness.clamp(
      DeviceMediaControlPort.minBrightness,
      DeviceMediaControlPort.maxBrightness,
    );
    try {
      final raw = await _channel.invokeMethod<num>(
        'setBrightness',
        <String, Object?>{'brightness': clamped},
      );
      final applied = (raw?.toDouble() ?? clamped).clamp(
        DeviceMediaControlPort.minBrightness,
        DeviceMediaControlPort.maxBrightness,
      );
      return Ok<double, EchoError>(applied);
    } on MissingPluginException catch (e) {
      return Err<double, EchoError>(_missingPlugin('setBrightness', e));
    } on PlatformException catch (e) {
      return Err<double, EchoError>(_platformFailure('setBrightness', e));
    }
  }
}
