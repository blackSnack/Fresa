import 'package:echo_app/src/platform_video_capabilities.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test.echospeak/macos_video_probe');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('non-macOS always keeps hardware acceleration without native call',
      () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return false;
    });

    final result = await resolveVideoHardwareAcceleration(
      channel: channel,
      isMacOSOverride: false,
    );

    expect(result, isTrue);
    expect(calls, 0);
  });

  test('macOS keeps hardware acceleration when native probe returns true',
      () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'supportsHardwareVideoTexture');
      return true;
    });

    final result = await resolveVideoHardwareAcceleration(
      channel: channel,
      isMacOSOverride: true,
    );

    expect(result, isTrue);
  });

  test('macOS falls back to software when native probe returns false',
      () async {
    messenger.setMockMethodCallHandler(channel, (call) async => false);

    final result = await resolveVideoHardwareAcceleration(
      channel: channel,
      isMacOSOverride: true,
    );

    expect(result, isFalse);
  });

  test('macOS fails safe to software on null reply', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);

    final result = await resolveVideoHardwareAcceleration(
      channel: channel,
      isMacOSOverride: true,
    );

    expect(result, isFalse);
  });

  test('macOS fails safe to software on MissingPluginException', () async {
    messenger.setMockMethodCallHandler(channel, null);

    final result = await resolveVideoHardwareAcceleration(
      channel: channel,
      isMacOSOverride: true,
    );

    expect(result, isFalse);
  });

  test('macOS fails safe to software on PlatformException', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'cgl_probe_failed', message: 'boom');
    });

    final result = await resolveVideoHardwareAcceleration(
      channel: channel,
      isMacOSOverride: true,
    );

    expect(result, isFalse);
  });

  test('macOS fails safe to software on probe timeout', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return true;
    });

    final result = await resolveVideoHardwareAcceleration(
      channel: channel,
      isMacOSOverride: true,
      timeout: const Duration(milliseconds: 20),
    );

    expect(result, isFalse);
  });
}
