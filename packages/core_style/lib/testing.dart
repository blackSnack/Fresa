/// Shared widget-test harness helpers for Echo Speak packages.
///
/// Exported as a dedicated entrypoint (`package:core_style/testing.dart`) so
/// production code importing `package:core_style/core_style.dart` stays pure
/// while sub-package widget tests can share:
/// - [buildEchoTestTheme] / [EchoTestApp] / [wrapEchoTestApp] (`NoSplash`
///   theme + `EchoStyleTokens` + explicit fake `DeviceClass` scope).
/// - [loadEchoScreenshotFonts] / [discoverFlutterMaterialIconsFont] (portable
///   CJK, Latin UI, monospace, and `MaterialIcons` font loading with explicit
///   missing-font diagnostics).
library;

export 'src/testing/echo_screenshot_font_loader.dart';
export 'src/testing/echo_test_theme.dart';
