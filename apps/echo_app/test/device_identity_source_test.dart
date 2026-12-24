import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/device_identity_source.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceIdentitySource (ADR-0005)', () {
    test('desktop OS unconditionally resolves to desktop form factor', () async {
      expect(
        await resolveHostDeviceFormFactor(
          osOverride: HostOperatingSystem.windows,
        ),
        DeviceFormFactor.desktop,
      );
      expect(
        await resolveHostDeviceFormFactor(
          osOverride: HostOperatingSystem.macos,
        ),
        DeviceFormFactor.desktop,
      );
    });

    test('iOS queries native UIUserInterfaceIdiom channel and maps pad/phone/mac', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel(kDeviceIdentityChannelName);
      String? stubbed;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getUserInterfaceIdiom');
        return stubbed;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      stubbed = 'pad';
      expect(
        await resolveHostDeviceFormFactor(
          osOverride: HostOperatingSystem.ios,
          channel: channel,
        ),
        DeviceFormFactor.tablet,
      );

      stubbed = 'phone';
      expect(
        await resolveHostDeviceFormFactor(
          osOverride: HostOperatingSystem.ios,
          channel: channel,
        ),
        DeviceFormFactor.phone,
      );

      stubbed = 'mac';
      expect(
        await resolveHostDeviceFormFactor(
          osOverride: HostOperatingSystem.ios,
          channel: channel,
        ),
        DeviceFormFactor.desktop,
      );

      stubbed = 'unknown';
      expect(
        () => resolveHostDeviceFormFactor(
          osOverride: HostOperatingSystem.ios,
          channel: channel,
        ),
        throwsStateError,
      );
    });

    test('parseEchoDebugFormFactor supports all 4 presets and aliases', () {
      expect(kEchoDevicePreviewPresets, hasLength(4));
      final iphone = parseEchoDebugFormFactor('iphone_portrait');
      expect(iphone?.formFactor, DeviceFormFactor.phone);
      expect(iphone?.orientation, ScreenOrientation.portrait);
      expect(iphone?.viewportSize, const Size(390, 844));

      final ipadP = parseEchoDebugFormFactor('ipad-portrait');
      expect(ipadP?.formFactor, DeviceFormFactor.tablet);
      expect(ipadP?.orientation, ScreenOrientation.portrait);
      expect(ipadP?.viewportSize, const Size(768, 1024));

      final ipadL = parseEchoDebugFormFactor('ipad_landscape');
      expect(ipadL?.formFactor, DeviceFormFactor.tablet);
      expect(ipadL?.orientation, ScreenOrientation.landscape);
      expect(ipadL?.viewportSize, const Size(1024, 768));

      final slideOver = parseEchoDebugFormFactor('ipad_slide_over');
      expect(slideOver?.formFactor, DeviceFormFactor.tablet);
      expect(slideOver?.orientation, ScreenOrientation.portrait);
      expect(slideOver?.viewportSize, const Size(375, 1024));

      expect(parseEchoDebugFormFactor('desktop')?.formFactor,
          DeviceFormFactor.desktop);
      expect(parseEchoDebugFormFactor(''), isNull);
      expect(parseEchoDebugFormFactor('bogus'), isNull);
    });

    test('resolveEffectiveDeviceClass applies debug override while preserving real OS', () {
      final result = resolveEffectiveDeviceClass(
        os: HostOperatingSystem.windows,
        formFactor: DeviceFormFactor.desktop,
        orientation: ScreenOrientation.landscape,
        debugOverride: kEchoDevicePreviewPresets[3].toOverride(),
      );
      expect(result.os, HostOperatingSystem.windows);
      expect(result.formFactor, DeviceFormFactor.tablet);
      expect(result.orientation, ScreenOrientation.portrait);
    });
  });
}
