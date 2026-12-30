import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'issue131_clip_save_e2e_test.dart' as suite_clip_save;
import 'issue296_ios_modal_keyboard_smb_e2e_test.dart' as suite_issue296;
import 'mobile_subtitle_layout_e2e_test.dart' as suite_subtitle_layout;
import 'playback_progress_e2e_test.dart' as suite_playback_progress;
import 'smb_align_and_proxy_e2e_test.dart' as suite_smb_align;

const String _compileTimeSuite = String.fromEnvironment('ECHO_CI_SUITE');

({String suite, String source}) _resolveSuiteSelection() {
  final tmpFile = File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}echo_ci_suite.txt',
  );
  if (tmpFile.existsSync()) {
    final val = tmpFile.readAsStringSync().trim();
    if (val.isNotEmpty) {
      return (suite: val, source: 'tmp_file');
    }
  }

  final docsFile = File(
    '${Directory.systemTemp.parent.path}${Platform.pathSeparator}'
    'Documents${Platform.pathSeparator}echo_ci_suite.txt',
  );
  if (docsFile.existsSync()) {
    final val = docsFile.readAsStringSync().trim();
    if (val.isNotEmpty) {
      return (suite: val, source: 'documents_file');
    }
  }

  final envVal = Platform.environment['ECHO_CI_SUITE']?.trim() ?? '';
  if (envVal.isNotEmpty) {
    return (suite: envVal, source: 'env');
  }

  final defineVal = _compileTimeSuite.trim();
  if (defineVal.isNotEmpty) {
    return (suite: defineVal, source: 'dart_define');
  }

  return (suite: '', source: 'none');
}

/// Unified selectable iOS Simulator `integration_test` entrypoint.
///
/// Allows CI to compile ONE content-hashed `Runner.app` for all Dart E2E suites
/// without modifying any product code or weakening any suite assertion.
///
/// Suite selection is strictly fail-closed:
/// 1. Sandbox data-container selector file written by `ios_sim_drive.py`
///    (`<data>/tmp/echo_ci_suite.txt` or `<data>/Documents/echo_ci_suite.txt`).
/// 2. Runtime `Platform.environment['ECHO_CI_SUITE']`.
/// 3. Compile-time `--dart-define=ECHO_CI_SUITE=<suite>` fallback.
/// 4. Empty or unknown suite registers a failing test immediately (fail-closed,
///    never silent PASS and never falls back to a different suite).
void main() {
  final resolved = _resolveSuiteSelection();
  final selected = resolved.suite;
  // ignore: avoid_print
  print(
    '[CI_SUITE_SELECTOR] selected=${selected.isEmpty ? '<empty>' : selected} '
    'source=${resolved.source}',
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
      IntegrationTestWidgetsFlutterBinding.ensureInitialized();
      testWidgets('ECHO_CI_SUITE selection fail-closed', (tester) async {
        fail(
          'ECHO_CI_SUITE must be one of '
          '[smb_align, playback_progress, issue296, subtitle_layout, clip_save]; '
          'got "${selected.isEmpty ? '<empty>' : selected}" '
          '(source=${resolved.source}, tmp=${Directory.systemTemp.path}).',
        );
      });
  }
}
