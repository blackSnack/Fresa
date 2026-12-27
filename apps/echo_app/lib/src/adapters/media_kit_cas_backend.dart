import 'package:core_foundation/core_foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../cas_audio_player.dart';

/// Concrete `media_kit`-backed [CasAudioPlaybackBackend] confined to
/// `apps/echo_app/lib/src/adapters/` (ADR-0007 Rule #9).
final class MediaKitCasPlaybackBackend implements CasAudioPlaybackBackend {
  MediaKitCasPlaybackBackend(this._player);

  factory MediaKitCasPlaybackBackend.create() =>
      MediaKitCasPlaybackBackend(Player());

  final Player _player;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Future<void> setPitch(double pitch) => _player.setPitch(pitch);

  @override
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async {
    try {
      if ((deviceId == null || deviceId.isEmpty) &&
          (deviceName == null || deviceName.isEmpty)) {
        await _player.setAudioDevice(AudioDevice.auto());
        return const Ok<void, EchoError>(null);
      }
      final devices = _player.state.audioDevices;
      AudioDevice? match;
      if (deviceId != null && deviceId.isNotEmpty) {
        for (final d in devices) {
          if (d.name == deviceId || d.name.contains(deviceId)) {
            match = d;
            break;
          }
        }
      }
      if (match == null && deviceName != null && deviceName.isNotEmpty) {
        final lowerTarget = deviceName.toLowerCase();
        for (final d in devices) {
          final lowerDesc = d.description.toLowerCase();
          if (lowerDesc == lowerTarget ||
              lowerDesc.contains(lowerTarget) ||
              lowerTarget.contains(lowerDesc)) {
            match = d;
            break;
          }
        }
      }
      if (match == null) {
        return Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: 'CAS 回放输出设备不可用：${deviceName ?? deviceId}',
          ),
        );
      }
      await _player.setAudioDevice(match);
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '切换 CAS 回放输出设备失败：$e',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<void> openAndPlay(String filePath) =>
      _player.open(Media(filePath), play: true);

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() => _player.play();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}
