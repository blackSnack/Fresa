import 'dart:io';

import 'issue131_clip_save_e2e_test.dart' as suite_clip_save;
import 'issue296_ios_modal_keyboard_smb_e2e_test.dart' as suite_issue296;
import 'mobile_subtitle_layout_e2e_test.dart' as suite_subtitle_layout;
import 'playback_progress_e2e_test.dart' as suite_playback_progress;
import 'smb_align_and_proxy_e2e_test.dart' as suite_smb_align;

const String _compileTimeSuite = String.fromEnvironment('ECHO_CI_SUITE');

/// Unified selectable iOS Simulator `integration_test` entrypoint.
///
/// Allows CI to compile ONE content-hashed `Runner.app` for all Dart E2E suites
/// without modifying any product code or weakening any suite assertion.
///
/// Suite selection is strictly fail-closed:
/// 1. Runtime `Platform.environment['ECHO_CI_SUITE']` (passed via
///    `SIMCTL_CHILD_ECHO_CI_SUITE=<suite>` on `xcrun simctl launch`).
/// 2. Compile-time `--dart-define=ECHO_CI_SUITE=<suite>` fallback.
/// 3. Empty or unknown suite throws [ArgumentError] immediately (never silent
///    PASS and never falls back to a different suite).
void main() {
  final runtimeSuite = Platform.environment['ECHO_CI_SUITE']?.trim() ?? '';
  final selected =
      runtimeSuite.isNotEmpty ? runtimeSuite : _compileTimeSuite.trim();
  // ignore: avoid_print
  print(
    '[CI_SUITE_SELECTOR] selected=${selected.isEmpty ? '<empty>' : selected}',
  );
  switch (selected) {
    case 'smb_align':
      suite_smb_align.main();
    case 'playback_progress':
      suite_playback_progress.main();
    case 'issue296':
      suite_issue296.main();
    case 'subtitle_layout':
      suite_subtitle_layout.main();
    case 'clip_save':
      suite_clip_save.main();
    default:
      throw ArgumentError(
        'ECHO_CI_SUITE must be one of '
        '[smb_align, playback_progress, issue296, subtitle_layout, clip_save]; '
        'got "${selected.isEmpty ? '<empty>' : selected}".',
      );
  }
}
