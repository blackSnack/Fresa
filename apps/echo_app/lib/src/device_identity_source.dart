import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Method channel handled by `apps/echo_app/ios/Runner/AppDelegate.swift` to
/// expose native `UIUserInterfaceIdiom` without guessing from window width.
const String kDeviceIdentityChannelName = 'app.echospeak/device_identity';

/// Compile-time debug override key shared with the `设置 → 诊断` runtime
/// switcher (ADR-0005).
const String kEchoDebugFormFactorDefine =
    String.fromEnvironment('ECHO_DEBUG_FORM_FACTOR');

/// Single allowed `dart:io` OS detector for device identity (ADR-0005).
HostOperatingSystem detectHostOperatingSystem() {
  if (Platform.isIOS) return HostOperatingSystem.ios;
  if (Platform.isMacOS) return HostOperatingSystem.macos;
  return HostOperatingSystem.windows;
}

/// Resolves the physical [DeviceFormFactor] from the real host OS and (on iOS)
/// native `UIUserInterfaceIdiom`.
///
/// Desktop operating systems unconditionally return [DeviceFormFactor.desktop].
/// Window width is NEVER consulted.
Future<DeviceFormFactor> resolveHostDeviceFormFactor({
  HostOperatingSystem? osOverride,
  MethodChannel? channel,
}) async {
  final os = osOverride ?? detectHostOperatingSystem();
  if (os != HostOperatingSystem.ios) {
    return DeviceFormFactor.desktop;
  }
  final effectiveChannel =
      channel ?? const MethodChannel(kDeviceIdentityChannelName);
  final rawIdiom =
      await effectiveChannel.invokeMethod<String>('getUserInterfaceIdiom');
  return mapIosUserInterfaceIdiom(rawIdiom);
}

/// Maps the native `UIUserInterfaceIdiom` string returned by iOS Runner.
DeviceFormFactor mapIosUserInterfaceIdiom(String? rawIdiom) {
  return switch (rawIdiom?.trim().toLowerCase()) {
    'pad' || 'ipad' => DeviceFormFactor.tablet,
    'mac' || 'desktop' => DeviceFormFactor.desktop,
    'phone' || 'iphone' => DeviceFormFactor.phone,
    _ => throw StateError(
        'Unexpected UIUserInterfaceIdiom value "$rawIdiom" from '
        '$kDeviceIdentityChannelName. Expected "phone", "pad", or "mac".',
      ),
  };
}

/// Resolves the effective [DeviceClass] from the host signal and an optional
/// `kDebugMode`-only override (ADR-0005). Outside [kDebugMode] overrides are
/// unconditionally ignored.
DeviceClass resolveEffectiveDeviceClass({
  required HostOperatingSystem os,
  required DeviceFormFactor formFactor,
  required ScreenOrientation orientation,
  DevicePreviewOverride? debugOverride,
}) {
  final base = DeviceClass(
    os: os,
    formFactor: formFactor,
    orientation: orientation,
  );
  if (!kDebugMode || debugOverride == null) return base;
  return debugOverride.applyTo(base);
}

/// Initial debug override parsed from `--dart-define=ECHO_DEBUG_FORM_FACTOR`.
/// Always returns `null` in Release builds.
DevicePreviewOverride? initialDebugDeviceOverrideFromEnvironment() {
  if (!kDebugMode) return null;
  return parseEchoDebugFormFactor(kEchoDebugFormFactorDefine);
}

/// Host operating system provider overridden once at startup in `main.dart`.
final hostOperatingSystemProvider = Provider<HostOperatingSystem>(
  (_) => detectHostOperatingSystem(),
);

/// Physical device form factor provider overridden once at startup in `main.dart`.
final hostDeviceFormFactorProvider = Provider<DeviceFormFactor>(
  (ref) {
    final os = ref.watch(hostOperatingSystemProvider);
    if (os != HostOperatingSystem.ios) {
      return DeviceFormFactor.desktop;
    }
    throw StateError(
      'hostDeviceFormFactorProvider must be resolved via '
      'resolveHostDeviceFormFactor() before runApp on iOS.',
    );
  },
);
