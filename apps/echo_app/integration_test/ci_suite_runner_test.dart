import 'dart:io';

import 'issue131_clip_save_e2e_test.dart' as clip_save;
import 'issue296_ios_modal_keyboard_smb_e2e_test.dart' as issue296;
import 'mobile_subtitle_layout_e2e_test.dart' as subtitle_layout;
import 'playback_progress_e2e_test.dart' as playback_progress;
import 'smb_align_and_proxy_e2e_test.dart' as smb_align;

/// Unified integration-test entrypoint for CI build-once / install-once runs.
///
/// Selects which canonical E2E suite to execute at launch time via the
/// `ECHO_E2E_SUITE` environment variable (forwarded into iOS Simulator by
/// `SIMCTL_CHILD_ECHO_E2E_SUITE`). Individual `integration_test/*_e2e_test.dart`
/// entrypoints remain untouched and directly runnable.
void main() {
  final suite = (Platform.environment['ECHO_E2E_SUITE'] ?? '').trim();
  switch (suite) {
    case 'smb_align':
      smb_align.main();
    case 'issue296':
      issue296.main();
    case 'subtitle_layout':
      subtitle_layout.main();
    case 'playback_progress':
      playback_progress.main();
    case 'clip_save':
      clip_save.main();
    default:
      throw StateError(
        'ci_suite_runner_test.dart requires ECHO_E2E_SUITE to be one of: '
        'smb_align, issue296, subtitle_layout, playback_progress, clip_save '
        '(got "$suite").',
      );
  }
}
