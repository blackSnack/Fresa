import 'package:core_foundation/core_foundation.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';

/// Immutable preset definition for the `kDebugMode`-only logical viewport
/// preview switcher (`设置 → 诊断`) and `--dart-define=ECHO_DEBUG_FORM_FACTOR`.
@immutable
final class DevicePreviewPreset {
  const DevicePreviewPreset({
    required this.id,
    required this.label,
    required this.formFactor,
    required this.orientation,
    required this.viewportSize,
  });

  final String id;
  final String label;
  final DeviceFormFactor formFactor;
  final ScreenOrientation orientation;
  final Size viewportSize;

  DevicePreviewOverride toOverride() => DevicePreviewOverride(
        presetId: id,
        formFactor: formFactor,
        orientation: orientation,
        viewportSize: viewportSize,
      );
}

/// The 4 canonical logical viewport presets defined by #126 §2.1 / #143.
const List<DevicePreviewPreset> kEchoDevicePreviewPresets =
    <DevicePreviewPreset>[
  DevicePreviewPreset(
    id: 'iphone_portrait',
    label: 'iPhone 竖 390×844',
    formFactor: DeviceFormFactor.phone,
    orientation: ScreenOrientation.portrait,
    viewportSize: Size(390, 844),
  ),
  DevicePreviewPreset(
    id: 'ipad_portrait',
    label: 'iPad 竖 768×1024',
    formFactor: DeviceFormFactor.tablet,
    orientation: ScreenOrientation.portrait,
    viewportSize: Size(768, 1024),
  ),
  DevicePreviewPreset(
    id: 'ipad_landscape',
    label: 'iPad 横 1024×768',
    formFactor: DeviceFormFactor.tablet,
    orientation: ScreenOrientation.landscape,
    viewportSize: Size(1024, 768),
  ),
  DevicePreviewPreset(
    id: 'ipad_slide_over',
    label: 'iPad Slide Over 375×1024',
    formFactor: DeviceFormFactor.tablet,
    orientation: ScreenOrientation.portrait,
    viewportSize: Size(375, 1024),
  ),
];

/// In-memory `kDebugMode` override replacing only the device-identity input
/// (and optional logical viewport frame) without adding production layout
/// branches (ADR-0005).
@immutable
final class DevicePreviewOverride {
  const DevicePreviewOverride({
    this.presetId,
    this.formFactor,
    this.orientation,
    this.viewportSize,
  });

  final String? presetId;
  final DeviceFormFactor? formFactor;
  final ScreenOrientation? orientation;
  final Size? viewportSize;

  DeviceClass applyTo(DeviceClass base) {
    return base.copyWith(
      formFactor: formFactor ?? base.formFactor,
      orientation: orientation ?? base.orientation,
    );
  }

  DevicePreviewOverride copyWith({
    String? presetId,
    bool clearPresetId = false,
    DeviceFormFactor? formFactor,
    bool clearFormFactor = false,
    ScreenOrientation? orientation,
    bool clearOrientation = false,
    Size? viewportSize,
    bool clearViewportSize = false,
  }) {
    return DevicePreviewOverride(
      presetId: clearPresetId ? null : (presetId ?? this.presetId),
      formFactor: clearFormFactor ? null : (formFactor ?? this.formFactor),
      orientation: clearOrientation ? null : (orientation ?? this.orientation),
      viewportSize: clearViewportSize ? null : (viewportSize ?? this.viewportSize),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DevicePreviewOverride &&
          runtimeType == other.runtimeType &&
          presetId == other.presetId &&
          formFactor == other.formFactor &&
          orientation == other.orientation &&
          viewportSize == other.viewportSize;

  @override
  int get hashCode => Object.hash(presetId, formFactor, orientation, viewportSize);
}

/// Parses `--dart-define=ECHO_DEBUG_FORM_FACTOR=...` into the same
/// [DevicePreviewOverride] used by the `设置 → 诊断` runtime switcher.
///
/// Always returns `null` outside [kDebugMode] or for empty/unknown values.
DevicePreviewOverride? parseEchoDebugFormFactor(String raw) {
  if (!kDebugMode) return null;
  final normalized = raw.trim().toLowerCase().replaceAll('-', '_');
  if (normalized.isEmpty) return null;

  for (final preset in kEchoDevicePreviewPresets) {
    if (normalized == preset.id) {
      return preset.toOverride();
    }
  }

  return switch (normalized) {
    'phone' || 'iphone' => const DevicePreviewOverride(
        formFactor: DeviceFormFactor.phone,
      ),
    'tablet' || 'ipad' => const DevicePreviewOverride(
        formFactor: DeviceFormFactor.tablet,
      ),
    'desktop' || 'pc' => const DevicePreviewOverride(
        formFactor: DeviceFormFactor.desktop,
      ),
    'slide_over' || 'tablet_slide_over' =>
      kEchoDevicePreviewPresets[3].toOverride(),
    'tablet_portrait' => kEchoDevicePreviewPresets[1].toOverride(),
    'tablet_landscape' => kEchoDevicePreviewPresets[2].toOverride(),
    _ => null,
  };
}

/// Inherited carrier exposing the single [DeviceClass] produced by the
/// composition root (`apps/echo_app`) or explicitly injected by tests
/// (ADR-0005).
///
/// Never falls back to window width. Missing scope throws an explicit
/// [FlutterError] so accidental width-based device assumptions fail fast.
final class EchoDeviceClassScope extends InheritedWidget {
  const EchoDeviceClassScope({
    super.key,
    required this.deviceClass,
    required super.child,
  });

  final DeviceClass deviceClass;

  static DeviceClass? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<EchoDeviceClassScope>()
        ?.deviceClass;
  }

  static DeviceClass of(BuildContext context) {
    final deviceClass = maybeOf(context);
    if (deviceClass == null) {
      throw FlutterError(
        'EchoDeviceClassScope not found in widget tree. '
        'Production apps must mount it at the composition root (apps/echo_app), '
        'and tests must inject a fake DeviceClass explicitly (ADR-0005).',
      );
    }
    return deviceClass;
  }

  @override
  bool updateShouldNotify(covariant EchoDeviceClassScope oldWidget) {
    return oldWidget.deviceClass != deviceClass;
  }
}
