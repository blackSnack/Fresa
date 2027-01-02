import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'check_workflows.dart';

/// Bidirectional fixtures: every test builds inline YAML strings in a temp
/// repo root (`<tmp>/.github/workflows/`), never reading the repository's own
/// workflow files.
///
/// Positive fixtures: a valid minimal workflow pair passes with 0 violations.
/// Negative fixtures: each fail-open pattern is rejected with a specific
/// violation message.

Directory _makeTempRoot() {
  final root = Directory.systemTemp.createTempSync('check_workflows_test_');
  Directory(
    '${root.path}${Platform.pathSeparator}.github${Platform.pathSeparator}workflows',
  ).createSync(recursive: true);
  return root;
}

void _writeWorkflow(Directory root, String name, String yaml) {
  File(
    '${root.path}${Platform.pathSeparator}.github'
    '${Platform.pathSeparator}workflows${Platform.pathSeparator}$name',
  ).writeAsStringSync(yaml);
}

/// Valid minimal ci.yml passing every guard rule (timeout, shell discipline,
/// arch guard parity, build-ios aggregation fail-closed).
const String _validCiYml = '''
name: CI
on:
  push:
    branches: [master]
jobs:
  verify:
    runs-on: windows-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v4
      - name: Architecture dependency guard
        shell: pwsh
        run: |
          \$ErrorActionPreference = 'Stop'
          dart run tool/check_architecture.dart
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
          dart test tool/arch_guard_test.dart
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
          dart run tool/check_workflows.dart
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
          dart test tool/check_workflows_test.dart
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
  verify-backend:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@v4
      - name: Install backend dependencies
        working-directory: apps/echo_backend
        run: npm ci
  build-windows:
    needs: [verify-backend]
    runs-on: windows-latest
    timeout-minutes: 25
    steps:
      - uses: actions/checkout@v4
      - name: Bootstrap workspace
        run: flutter pub get
  ios-build-release:
    needs: [verify-backend]
    runs-on: macos-15-intel
    timeout-minutes: 40
    steps:
      - uses: actions/checkout@v4
      - name: Build
        run: |
          set -euo pipefail
          echo ok
  ios-e2e:
    needs: [verify-backend]
    runs-on: macos-15-intel
    timeout-minutes: 50
    steps:
      - uses: actions/checkout@v4
      - name: E2E
        shell: bash
        run: |
          set -euo pipefail
          SIM_UDID=\$(python3 tool/ci/select_ios_sim.py)
          ci_e2e_init "\$STATE" "\$OUT" "\$SIM_UDID"
          ci_e2e_stage "flutter_build_smb"
          ci_e2e_run_bounded 900 15 "ios_smb_build" -- flutter build ios --simulator --debug --no-pub --target=integration_test/foo.dart
          ci_e2e_stage "simctl_bootstatus_smb"
          xcrun simctl bootstatus "\$SIM_UDID" -b
          ci_e2e_stage "flutter_drive_smb"
          ECHO_DRIVER_DEVICE_LOG_PATH="\$OUT/device.log" ECHO_DRIVER_LOG_STATS_PATH="\$OUT/driver_log_stats.json" ci_e2e_run_bounded 300 15 "ios_smb_e2e" -- flutter drive --no-pub --use-application-binary=build/ios/iphonesimulator/Runner.app --driver=test_driver/integration_test.dart --target=integration_test/foo.dart
          python3 tool/ci/e2e_evidence.py verify-suite --suite smb_align --out-dir "\$OUT" --build-outcome success --bootstatus-outcome success --drive-outcome success
  build-ios:
    needs: [ios-build-release, ios-e2e]
    if: always()
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - name: Aggregate
        env:
          NEEDS_JSON: \${{ toJson(needs) }}
        run: |
          set -euo pipefail
          echo "v.get('sha')" >/dev/null
          echo "\$NEEDS_JSON" | grep -q '"result": "success"' || exit 1
''';

const String _aggregatorGuardLine =
    '          echo "\$NEEDS_JSON" | grep -q \'"result": "success"\' || exit 1\n';

String _validReleaseYml({
  String concurrencyBlock = '''
concurrency:
  group: \${{ github.event_name == 'push' && format('release-{0}-{1}', github.workflow, github.ref_name) || format('release-{0}-dispatch-{1}', github.workflow, github.run_id) }}
  cancel-in-progress: false
''',
  String verifyTimeout = '    timeout-minutes: 20\n',
  String backendTimeout = '    timeout-minutes: 10\n',
  String windowsTimeout = '    timeout-minutes: 40\n',
  String iosTimeout = '    timeout-minutes: 60\n',
  String publishTimeout = '    timeout-minutes: 15\n',
  String resolveMetadataPwsh = '''
      - name: Resolve release metadata
        shell: pwsh
        run: |
          \$ErrorActionPreference = 'Stop'
          \$tag = "x"
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
''',
  String archiveZipPwsh = '''
      - name: Archive Windows zip
        shell: pwsh
        run: |
          \$ErrorActionPreference = 'Stop'
          New-Item -ItemType Directory -Force -Path dist | Out-Null
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
          Compress-Archive -Path "a/*" -DestinationPath "d.zip" -Force
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
''',
  String resolveMetadataBash = '''
      - name: Resolve release metadata
        run: |
          set -euo pipefail
          tag="x"
          echo "RELEASE_TAG=\$tag" >> "\$GITHUB_ENV"
''',
  String publishBash = '''
      - name: Compute checksums and publish GitHub Release
        run: |
          set -euo pipefail
          tag="x"
          (cd dist && sha256sum EchoSpeak-* > SHA256SUMS.txt)
''',
}) {
  return '''
name: Release
on:
  push:
    tags: ['v*']
$concurrencyBlock
permissions:
  contents: write
jobs:
  verify:
$verifyTimeout    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4
      - name: Architecture dependency guard
        shell: pwsh
        run: |
          \$ErrorActionPreference = 'Stop'
          dart run tool/check_architecture.dart
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
          dart test tool/arch_guard_test.dart
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
          dart run tool/check_workflows.dart
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
          dart test tool/check_workflows_test.dart
          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
  verify-backend:
$backendTimeout    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
  package-windows:
    needs: [verify, verify-backend]
$windowsTimeout    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4
$resolveMetadataPwsh      - name: Bootstrap workspace
        run: flutter pub get
$archiveZipPwsh  package-ios:
    needs: [verify, verify-backend]
$iosTimeout    runs-on: macos-15-intel
    steps:
      - uses: actions/checkout@v4
$resolveMetadataBash      - name: Package unsigned IPA
        run: |
          set -euo pipefail
          mkdir -p dist
  publish-release:
    needs: [package-windows, package-ios]
$publishTimeout    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
$publishBash''';
}

List<String> _check(Directory root) => checkWorkflowsDirectory(root);

void main() {
  late Directory root;

  setUp(() {
    root = _makeTempRoot();
  });

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  group('positive fixtures (valid workflows pass)', () {
    test('valid ci.yml + release.yml pair yields 0 violations', () {
      _writeWorkflow(root, 'ci.yml', _validCiYml);
      _writeWorkflow(root, 'release.yml', _validReleaseYml());
      expect(_check(root), isEmpty);
    });
  });

  group('negative fixtures (fail-open patterns are rejected)', () {
    List<String> violationsWith(String releaseYml) {
      _writeWorkflow(root, 'ci.yml', _validCiYml);
      _writeWorkflow(root, 'release.yml', releaseYml);
      return _check(root);
    }

    test('bash multi-command step without set -euo pipefail is rejected', () {
      final yml = _validReleaseYml(
        resolveMetadataBash: '''
      - name: Resolve release metadata
        run: |
          tag="x"
          echo "RELEASE_TAG=\$tag" >> "\$GITHUB_ENV"
''',
      );
      final violations = violationsWith(yml);
      expect(
        violations.join('\n'),
        contains(
          'multi-command bash step that must start with "set -euo pipefail"',
        ),
      );
    });

    test('pwsh multi-command step without ErrorActionPreference is rejected',
        () {
      final yml = _validReleaseYml(
        resolveMetadataPwsh: '''
      - name: Resolve release metadata
        shell: pwsh
        run: |
          \$tag = "x"
''',
      );
      final violations = violationsWith(yml);
      expect(
        violations.join('\n'),
        contains('must set \$ErrorActionPreference = \'Stop\''),
      );
    });

    test(
        'pwsh step running native command without \$LASTEXITCODE check '
        'is rejected', () {
      final yml = _validReleaseYml(
        archiveZipPwsh: '''
      - name: Archive Windows zip
        shell: pwsh
        run: |
          \$ErrorActionPreference = 'Stop'
          git rev-parse HEAD
          New-Item -ItemType Directory -Force -Path dist | Out-Null
          Compress-Archive -Path "a/*" -DestinationPath "d.zip" -Force
''',
      );
      final violations = violationsWith(yml);
      expect(
        violations.join('\n'),
        contains('native command "git rev-parse HEAD"'),
      );
    });

    test('job without timeout-minutes is rejected', () {
      final yml = _validReleaseYml(iosTimeout: '');
      final violations = violationsWith(yml);
      expect(
        violations.join('\n'),
        contains(
          'job "package-ios" must declare a positive integer "timeout-minutes"',
        ),
      );
    });

    test('release.yml without concurrency block is rejected', () {
      final yml = _validReleaseYml(concurrencyBlock: '');
      final violations = violationsWith(yml);
      expect(
        violations.join('\n'),
        contains('missing workflow-level "concurrency" mapping'),
      );
    });

    test('concurrency group not keyed on the tag ref is rejected', () {
      final yml = _validReleaseYml(
        concurrencyBlock: '''
concurrency:
  group: release-fixed
  cancel-in-progress: false
''',
      );
      final violations = violationsWith(yml);
      expect(
        violations.join('\n'),
        contains('concurrency.group must include the tag ref'),
      );
    });

    test('cancel-in-progress: true on a release publish is rejected', () {
      final yml = _validReleaseYml(
        concurrencyBlock: '''
concurrency:
  group: \${{ github.event_name == 'push' && format('release-{0}-{1}', github.workflow, github.ref_name) }}
  cancel-in-progress: true
''',
      );
      final violations = violationsWith(yml);
      expect(
        violations.join('\n'),
        contains('concurrency.cancel-in-progress must be false'),
      );
    });

    test('missing arch guard fail-closed exit check is still rejected', () {
      final yml = _validReleaseYml().replaceFirst(
        '          dart test tool/arch_guard_test.dart\n'
            '          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }\n',
        '          dart test tool/arch_guard_test.dart\n',
      );
      final violations = violationsWith(yml);
      expect(violations, isNotEmpty);
      expect(
        violations.join('\n'),
        contains(
          'command "dart test tool/arch_guard_test.dart" is fail-open',
        ),
      );
    });

    test('release.yml verify missing workflow guard commands is rejected', () {
      final yml = _validReleaseYml().replaceFirst(
        '          dart run tool/check_workflows.dart\n'
            '          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }\n',
        '',
      );
      final violations = violationsWith(yml);
      expect(
        violations.join('\n'),
        contains(
          'Architecture dependency guard missing command '
          '"dart run tool/check_workflows.dart"',
        ),
      );
    });

    test('CRLF line endings in workflow YAML are rejected', () {
      final crlfRelease = _validReleaseYml().replaceAll('\n', '\r\n');
      final violations = violationsWith(crlfRelease);
      expect(
        violations.join('\n'),
        contains('contains CRLF (\\r) line endings; workflow YAML must use pure LF'),
      );
    });

    test('.github/release.yml valid config passes; invalid YAML or CRLF fails', () {
      _writeWorkflow(root, 'ci.yml', _validCiYml);
      _writeWorkflow(root, 'release.yml', _validReleaseYml());
      final relCfg = File(
        '${root.path}${Platform.pathSeparator}.github${Platform.pathSeparator}release.yml',
      );
      relCfg.writeAsStringSync('changelog:\n  categories:\n    - title: Fixes\n');
      expect(_check(root), isEmpty);

      relCfg.writeAsStringSync('changelog:\r\n  categories:\r\n    - title: Fixes\r\n');
      expect(
        _check(root).join('\n'),
        contains('.github/release.yml: contains CRLF'),
      );

      relCfg.writeAsStringSync('not_changelog: true\n');
      expect(
        _check(root).join('\n'),
        contains('.github/release.yml: must be a YAML mapping containing "changelog"'),
      );
    });

    test('pwsh -NoProfile fail-closed shim aborts before command 2 on exit 1', () {
      final pwshExe = Platform.isWindows ? 'pwsh' : 'pwsh';
      final probe = Process.runSync(pwshExe, <String>['-NoProfile', '-Command', 'exit 0']);
      if (probe.exitCode != 0) {
        return; // pwsh unavailable on host
      }
      final markerFile = File(
        '${root.path}${Platform.pathSeparator}cmd2_ran.txt',
      );
      final script = '''
\$ErrorActionPreference = 'Stop'
& { exit 1 }
if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }
Set-Content -Path '${markerFile.path}' -Value 'ran'
''';
      final res = Process.runSync(
        pwshExe,
        <String>['-NoProfile', '-Command', script],
      );
      expect(res.exitCode, isNonZero);
      expect(markerFile.existsSync(), isFalse);
    });
  });

  group('ci.yml #313 negative fixtures (fail-closed build-ios aggregation)',
      () {
    List<String> ciViolations(String ciYml) {
      _writeWorkflow(root, 'ci.yml', ciYml);
      _writeWorkflow(root, 'release.yml', _validReleaseYml());
      return _check(root).toList();
    }

    String mutate(String from, String to) {
      expect(_validCiYml, contains(from), reason: 'fixture drifted');
      return _validCiYml.replaceFirst(from, to);
    }

    test('feat/** push trigger (twin runs) is rejected', () {
      final v = ciViolations(
        mutate('branches: [master]', "branches: [master, 'feat/**']"),
      );
      expect(
          v.join('\n'), contains('on.push.branches must be exactly [master]'));
    });

    test('isolated candidate branch push trigger is accepted', () {
      final v = ciViolations(
        mutate(
          'branches: [master]',
          "branches: [master, 'feat/fresa-candidate-2026-12-29']",
        ),
      );
      expect(v, isEmpty);
    });

    test('unrelated feature branch push trigger is rejected', () {
      final v = ciViolations(
        mutate(
          'branches: [master]',
          "branches: [master, 'feat/unrelated-branch']",
        ),
      );
      expect(
          v.join('\n'), contains('on.push.branches must be exactly [master]'));
    });

    test('build-ios without if: always() is rejected', () {
      final v = ciViolations(mutate('    if: always()\n', ''));
      expect(v.join('\n'), contains('must declare "if: always()"'));
    });

    test('build-ios not needing every ios-* job is rejected', () {
      final v = ciViolations(
        mutate('needs: [ios-build-release, ios-e2e]', 'needs: [ios-e2e]'),
      );
      expect(
        v.join('\n'),
        contains('build-ios aggregation job must need "ios-build-release"'),
      );
    });

    test('an unaggregated extra ios-* job is rejected', () {
      final v = ciViolations(
        '$_validCiYml'
        '  ios-e2e-extra:\n'
        '    needs: [verify-backend]\n'
        '    runs-on: macos-15-intel\n'
        '    timeout-minutes: 30\n'
        '    steps:\n'
        '      - uses: actions/checkout@v4\n',
      );
      expect(
        v.join('\n'),
        contains('build-ios aggregation job must need "ios-e2e-extra"'),
      );
    });

    test('build-ios not reading toJson(needs) is rejected', () {
      final v = ciViolations(
        mutate('toJson(needs)', 'github.run_id'),
      );
      expect(v.join('\n'), contains('must read needs via toJson(needs)'));
    });

    test('aggregator that never fails non-success results is rejected', () {
      final v = ciViolations(
        mutate(_aggregatorGuardLine, '          echo done\n'),
      );
      expect(
        v.join('\n'),
        contains('must require every upstream result == "success"'),
      );
    });

    test('continue-on-error on a job is rejected', () {
      final v = ciViolations(
        mutate(
          '  ios-e2e:\n    needs: [verify-backend]\n',
          '  ios-e2e:\n    continue-on-error: true\n    needs: [verify-backend]\n',
        ),
      );
      expect(
        v.join('\n'),
        contains('job "ios-e2e" must not set continue-on-error'),
      );
    });

    test('continue-on-error on a step is rejected', () {
      final v = ciViolations(
        mutate(
          '      - name: E2E\n',
          '      - name: E2E\n        continue-on-error: true\n',
        ),
      );
      expect(
          v.join('\n'), contains('step "E2E" must not set continue-on-error'));
    });

    test('missing one of the 4 required status-check jobs is rejected', () {
      final v = ciViolations(
        mutate('  build-windows:\n', '  build-windows-renamed:\n'),
      );
      expect(
        v.join('\n'),
        contains('missing required status-check job "build-windows"'),
      );
    });

    test('verify not running the workflow guard is rejected', () {
      final v = ciViolations(
        mutate(
          '          dart test tool/check_workflows_test.dart\n'
              '          if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }\n',
          '',
        ),
      );
      expect(
        v.join('\n'),
        contains(
          'Architecture dependency guard missing command '
          '"dart test tool/check_workflows_test.dart"',
        ),
      );
    });

    test('ios job without timeout-minutes is rejected', () {
      final v = ciViolations(
        mutate('    timeout-minutes: 40\n', ''),
      );
      expect(
        v.join('\n'),
        contains(
          'job "ios-build-release" must declare a positive integer '
          '"timeout-minutes"',
        ),
      );
    });

    test('redundant flutter build ios --simulator in ios-e2e is rejected', () {
      final v = ciViolations(
        mutate(
          '          ECHO_DRIVER_DEVICE_LOG_PATH="\$OUT/device.log" ECHO_DRIVER_LOG_STATS_PATH="\$OUT/driver_log_stats.json" ci_e2e_run_bounded 300 15 "ios_smb_e2e" -- flutter drive --no-pub --use-application-binary=build/ios/iphonesimulator/Runner.app --driver=test_driver/integration_test.dart --target=integration_test/foo.dart\n',
          '          ci_e2e_run_bounded 300 15 "ios_smb_e2e" -- flutter test -r expanded --no-pub integration_test/foo.dart\n',
        ),
      );
      expect(
        v.join('\n'),
        contains('must not run redundant "flutter build ios --simulator"'),
      );
    });

    test('flutter drive without --use-application-binary is rejected', () {
      final v = ciViolations(
        mutate(
          '--use-application-binary=build/ios/iphonesimulator/Runner.app ',
          '',
        ),
      );
      expect(
        v.join('\n'),
        contains('runs "flutter drive" without "--use-application-binary="'),
      );
    });

    test('unbounded flutter test without ci_e2e_run_bounded is rejected', () {
      final v = ciViolations(
        mutate(
          '          ci_e2e_init "\$STATE" "\$OUT" "\$SIM_UDID"\n'
              '          ci_e2e_stage "flutter_build_smb"\n'
              '          ci_e2e_run_bounded 900 15 "ios_smb_build" -- flutter build ios --simulator --debug --no-pub --target=integration_test/foo.dart\n'
              '          ci_e2e_stage "simctl_bootstatus_smb"\n'
              '          xcrun simctl bootstatus "\$SIM_UDID" -b\n'
              '          ci_e2e_stage "flutter_drive_smb"\n'
              '          ECHO_DRIVER_DEVICE_LOG_PATH="\$OUT/device.log" ECHO_DRIVER_LOG_STATS_PATH="\$OUT/driver_log_stats.json" ci_e2e_run_bounded 300 15 "ios_smb_e2e" -- flutter drive --no-pub --use-application-binary=build/ios/iphonesimulator/Runner.app --driver=test_driver/integration_test.dart --target=integration_test/foo.dart\n'
              '          python3 tool/ci/e2e_evidence.py verify-suite --suite smb_align --out-dir "\$OUT" --build-outcome success --bootstatus-outcome success --drive-outcome success\n',
          '          flutter test -r expanded --no-pub integration_test/foo.dart\n',
        ),
      );
      expect(
        v.join('\n'),
        contains('runs iOS E2E build/test without "ci_e2e_run_bounded"'),
      );
    });

    test('bootstatus before flutter build ios --simulator is rejected', () {
      final v = ciViolations(
        mutate(
          '          ci_e2e_stage "flutter_build_smb"\n'
              '          ci_e2e_run_bounded 900 15 "ios_smb_build" -- flutter build ios --simulator --debug --no-pub --target=integration_test/foo.dart\n'
              '          ci_e2e_stage "simctl_bootstatus_smb"\n'
              '          xcrun simctl bootstatus "\$SIM_UDID" -b\n',
          '          ci_e2e_stage "simctl_bootstatus_smb"\n'
              '          xcrun simctl bootstatus "\$SIM_UDID" -b\n'
              '          ci_e2e_stage "flutter_build_smb"\n'
              '          ci_e2e_run_bounded 900 15 "ios_smb_build" -- flutter build ios --simulator --debug --no-pub --target=integration_test/foo.dart\n',
        ),
      );
      expect(
        v.join('\n'),
        contains('calls "xcrun simctl bootstatus" before "flutter build ios --simulator"'),
      );
    });

    test('simctl boot in an earlier step than cold build is rejected', () {
      final v = ciViolations(
        mutate(
          '      - name: E2E\n',
          '      - name: Pre-boot\n'
              '        shell: bash\n'
              '        run: |\n'
              '          set -euo pipefail\n'
              '          xcrun simctl boot "\$SIM_UDID" || true\n'
              '      - name: E2E\n',
        ),
      );
      expect(
        v.join('\n'),
        contains('calls "xcrun simctl boot" in an earlier step than "flutter build ios --simulator"'),
      );
    });

    test('hardcoded removed_no_duplicate_build outcome is rejected', () {
      final v = ciViolations(
        mutate(
          '          ci_e2e_stage "flutter_drive_smb"\n',
          '          OUTCOME_PREBUILD=removed_no_duplicate_build\n'
              '          ci_e2e_stage "flutter_drive_smb"\n',
        ),
      );
      expect(
        v.join('\n'),
        contains('forbidden hardcoded outcome "removed_no_duplicate_build"'),
      );
    });

    test('missing ci_e2e_init or ci_e2e_stage is rejected', () {
      final v = ciViolations(
        mutate('          ci_e2e_init "\$STATE" "\$OUT" "\$SIM_UDID"\n', ''),
      );
      expect(
        v.join('\n'),
        contains('must call both "ci_e2e_init" and "ci_e2e_stage"'),
      );
    });

    test('flutter drive without VM Service driver log env vars is rejected', () {
      final v = ciViolations(
        mutate(
          'ECHO_DRIVER_DEVICE_LOG_PATH="\$OUT/device.log" ECHO_DRIVER_LOG_STATS_PATH="\$OUT/driver_log_stats.json" ',
          '',
        ),
      );
      expect(
        v.join('\n'),
        contains('without ECHO_DRIVER_DEVICE_LOG_PATH / ECHO_DRIVER_LOG_STATS_PATH'),
      );
    });

    test('flutter drive without e2e_evidence.py verify-suite is rejected', () {
      final v = ciViolations(
        mutate(
          '          python3 tool/ci/e2e_evidence.py verify-suite --suite smb_align --out-dir "\$OUT" --build-outcome success --bootstatus-outcome success --drive-outcome success\n',
          '',
        ),
      );
      expect(
        v.join('\n'),
        contains('without "e2e_evidence.py verify-suite"'),
      );
    });

    test('ios_sim_drive.py with shared budget and evidence passes; missing budget fails', () {
      final ok = ciViolations(
        mutate(
          'flutter drive --no-pub --use-application-binary=build/ios/iphonesimulator/Runner.app --driver=test_driver/integration_test.dart --target=integration_test/foo.dart',
          'python3 "\$GITHUB_WORKSPACE/tool/ci/ios_sim_drive.py" --udid "\$SIM_UDID" --app-path build/ios/iphonesimulator/Runner.app --driver test_driver/integration_test.dart --target integration_test/foo.dart --total-budget 290 --min-drive-budget 90 --summary-json "\$OUT/launch_summary.json"',
        ),
      );
      expect(ok, isEmpty);

      final bad = ciViolations(
        mutate(
          'flutter drive --no-pub --use-application-binary=build/ios/iphonesimulator/Runner.app --driver=test_driver/integration_test.dart --target=integration_test/foo.dart',
          'python3 "\$GITHUB_WORKSPACE/tool/ci/ios_sim_drive.py" --udid "\$SIM_UDID" --target integration_test/foo.dart',
        ),
      );
      expect(
        bad.join('\n'),
        contains('without --app-path / --total-budget / --min-drive-budget / --summary-json'),
      );
    });

    test('blind descending simulator selector is rejected', () {
      final v = ciViolations(
        mutate(
          '          SIM_UDID=\$(python3 tool/ci/select_ios_sim.py)\n',
          '          cands.sort(reverse=True)\n',
        ),
      );
      expect(
        v.join('\n'),
        contains('blind descending simulator selector'),
      );
    });

    test('bootstatus without select_ios_sim.py is rejected', () {
      final v = ciViolations(
        mutate(
          '          SIM_UDID=\$(python3 tool/ci/select_ios_sim.py)\n',
          '',
        ),
      );
      expect(
        v.join('\n'),
        contains('boots a simulator without "tool/ci/select_ios_sim.py"'),
      );
    });

    test('build-ios aggregator without verdict sha check is rejected', () {
      final v = ciViolations(
        mutate(
          '          echo "v.get(\'sha\')" >/dev/null\n',
          '',
        ),
      );
      expect(
        v.join('\n'),
        contains('must verify verdict sha matches github.sha'),
      );
    });

    test('build-windows split without fail-closed aggregation is rejected', () {
      final v = ciViolations(
        mutate(
          '  build-windows:\n    needs: [verify-backend]\n    runs-on: windows-latest\n    timeout-minutes: 25\n    steps:\n      - uses: actions/checkout@v4\n      - name: Bootstrap workspace\n        run: flutter pub get\n',
          '  windows-build-test:\n    runs-on: windows-latest\n    timeout-minutes: 25\n    steps:\n      - uses: actions/checkout@v4\n  build-windows:\n    needs: [verify]\n    runs-on: ubuntu-latest\n    timeout-minutes: 5\n    steps:\n      - uses: actions/checkout@v4\n',
        ),
      );
      final joined = v.join('\n');
      expect(joined, contains('build-windows aggregation job must declare "if: always()"'));
      expect(joined, contains('build-windows aggregation job must need "windows-build-test"'));
      expect(joined, contains('build-windows aggregation job must read needs via toJson(needs)'));
      expect(joined, contains('build-windows aggregation job must invoke aggregate-windows with --expected-sha'));
    });

    test('release.yml with verify-ios-e2e must gate publish-release on it and use release_notes.py', () {
      final yml = _validReleaseYml(
        publishBash: '''
      - name: Compute checksums and publish GitHub Release
        run: |
          set -euo pipefail
          python3 tool/ci/release_notes.py generate --expected-sha a --ios-summary b
''',
      ).replaceFirst(
        '  publish-release:\n    needs: [package-windows, package-ios]\n',
        '  verify-ios-e2e:\n    runs-on: ubuntu-latest\n    timeout-minutes: 10\n    steps:\n      - uses: actions/checkout@v4\n  publish-release:\n    needs: [verify, verify-backend, package-windows, package-ios]\n',
      );
      _writeWorkflow(root, 'ci.yml', _validCiYml);
      _writeWorkflow(root, 'release.yml', yml);
      final v = _check(root);
      expect(v.join('\n'), contains('publish-release must need "verify-ios-e2e"'));

      final dupYml = _validReleaseYml(
        publishBash: '''
      - name: Compute checksums and publish GitHub Release
        run: |
          set -euo pipefail
          echo "## 安装说明" > release_notes.md
''',
      ).replaceFirst(
        '  publish-release:\n    needs: [package-windows, package-ios]\n',
        '  verify-ios-e2e:\n    runs-on: ubuntu-latest\n    timeout-minutes: 10\n    steps:\n      - uses: actions/checkout@v4\n  publish-release:\n    needs: [verify, verify-backend, package-windows, package-ios, verify-ios-e2e]\n',
      );
      _writeWorkflow(root, 'release.yml', dupYml);
      final v2 = _check(root).join('\n');
      expect(v2, contains('must not duplicate "## 安装说明"'));
      expect(v2, contains('must invoke tool/ci/release_notes.py'));
    });
  });

  group('test_registry.json package:yaml workflow & P2 contract guard', () {
    late Directory root;

    void writeRel(String posixRel, String content) {
      final f = File(
        '${root.path}${Platform.pathSeparator}'
        '${posixRel.replaceAll('/', Platform.pathSeparator)}',
      );
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(content);
    }

    void writeMinimalValidBase(Map<String, dynamic> registry) {
      _writeWorkflow(root, 'ci.yml', _validCiYml);
      _writeWorkflow(root, 'release.yml', _validReleaseYml());
      writeRel(
        'tool/ci/test_registry.json',
        '${const JsonEncoder.withIndent('  ').convert(registry)}\n',
      );
    }

    setUp(() {
      root = _makeTempRoot();
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('real repo passes checkWorkflowsDirectory including test_registry', () {
      final violations = checkWorkflowsDirectory(Directory.current);
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('all 9 adversarial workflow spoofs are rejected via real package:yaml', () {
      const target = 'apps/echo_app/integration_test/spoof_e2e_test.dart';
      final spoofs = <String, String>{
        'yaml_comment': '''
name: SpoofYamlComment
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      # flutter test -d windows integration_test/spoof_e2e_test.dart
      - run: echo hello
''',
        'shell_comment': '''
name: SpoofShellComment
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: |
          # flutter test -d windows integration_test/spoof_e2e_test.dart
          echo done
''',
        'echo_printf_write_output': '''
name: SpoofEcho
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: |
          echo "flutter test -d windows integration_test/spoof_e2e_test.dart"
          printf '%s\\n' 'flutter test integration_test/spoof_e2e_test.dart'
          Write-Output "flutter test integration_test/spoof_e2e_test.dart"
''',
        'disabled_job_bool_false': '''
name: SpoofDisabledJob
on:
  pull_request:
jobs:
  j:
    if: false
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: flutter test -d windows integration_test/spoof_e2e_test.dart
''',
        'disabled_step_expr': '''
name: SpoofDisabledStep
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - if: \${{ false && github.event_name == 'pull_request' }}
        working-directory: apps/echo_app
        run: flutter test -d windows integration_test/spoof_e2e_test.dart
''',
        'dispatch_only': '''
name: SpoofDispatchOnly
on:
  workflow_dispatch:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: flutter test -d windows integration_test/spoof_e2e_test.dart
''',
        'pr_paths_mismatch': '''
name: SpoofPathsMismatch
on:
  pull_request:
    paths:
      - 'packages/unrelated/**'
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: flutter test -d windows integration_test/spoof_e2e_test.dart
''',
        'pr_paths_ignore': '''
name: SpoofPathsIgnore
on:
  pull_request:
    paths-ignore:
      - 'apps/echo_app/integration_test/**'
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: flutter test -d windows integration_test/spoof_e2e_test.dart
''',
        'wrong_working_dir': '''
name: SpoofWrongDir
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: packages/other_pkg
        run: flutter test integration_test/spoof_e2e_test.dart
''',
        'build_only_no_runtime_exec': '''
name: SpoofBuildOnly
on:
  pull_request:
jobs:
  j:
    runs-on: macos-15
    steps:
      - working-directory: apps/echo_app
        run: flutter build ios --simulator --target=integration_test/spoof_e2e_test.dart
''',
      };

      for (final entry in spoofs.entries) {
        final caseRoot = _makeTempRoot();
        try {
          _writeWorkflow(caseRoot, 'ci.yml', _validCiYml);
          _writeWorkflow(caseRoot, 'release.yml', _validReleaseYml());
          _writeWorkflow(caseRoot, 'spoof.yml', entry.value);
          File(
            '${caseRoot.path}${Platform.pathSeparator}apps${Platform.pathSeparator}echo_app${Platform.pathSeparator}integration_test${Platform.pathSeparator}spoof_e2e_test.dart',
          )
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('void main() {}\n');
          File(
            '${caseRoot.path}${Platform.pathSeparator}tool${Platform.pathSeparator}ci${Platform.pathSeparator}test_registry.json',
          )
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(
              jsonEncode(<String, dynamic>{
                'schema_version': 1,
                'integration_tests': <String, dynamic>{
                  target: <String, dynamic>{
                    'kind': 'dedicated_workflow',
                    'workflow': '.github/workflows/spoof.yml',
                    'job': 'j',
                    'owner_module': 'feature_player',
                  },
                },
                'tool_python_scripts': <String, dynamic>{},
              }),
            );
          final violations = checkWorkflowsDirectory(caseRoot);
          expect(
            violations,
            isNotEmpty,
            reason: 'Spoof "${entry.key}" MUST be rejected',
          );
        } finally {
          caseRoot.deleteSync(recursive: true);
        }
      }
    });

    test('unregistered integration_test or standalone tool.py cannot bypass via auto-discovery', () {
      writeMinimalValidBase(<String, dynamic>{
        'schema_version': 1,
        'integration_tests': <String, dynamic>{},
        'tool_python_scripts': <String, dynamic>{},
      });
      writeRel('apps/echo_app/integration_test/unreg_e2e_test.dart', 'void main() {}\n');
      writeRel('tool/fixtures/unreg_gen.py', "print('hi')\n");
      _writeWorkflow(root, 'valid_but_unreg.yml', '''
name: ValidButUnregistered
on:
  pull_request:
jobs:
  run:
    runs-on: windows-latest
    steps:
      - run: python tool/fixtures/unreg_gen.py
      - working-directory: apps/echo_app
        run: flutter test -d windows integration_test/unreg_e2e_test.dart
''');
      final joined = checkWorkflowsDirectory(root).join('\n');
      expect(joined, contains('unreg_e2e_test.dart: unregistered integration_test'));
      expect(joined, contains('unreg_gen.py: unregistered standalone tool/**/*.py'));
    });

    test('P2 #1: ci_ios_suite requires real import + case invocation and ci_ios_unified_runner is canonical-only', () {
      writeRel(
        'apps/echo_app/integration_test/ci_suite_runner_test.dart',
        '''
import 'real_clip_e2e_test.dart' as suite_clip_save;
void main() {
  switch ('clip_save') {
    case 'clip_save':
      suite_clip_save.main();
  }
}
''',
      );
      writeRel('apps/echo_app/integration_test/real_clip_e2e_test.dart', 'void main() {}\n');
      writeRel('apps/echo_app/integration_test/fake_clip_e2e_test.dart', 'void main() {}\n');
      writeRel('apps/echo_app/integration_test/fake_runner_test.dart', 'void main() {}\n');
      writeMinimalValidBase(<String, dynamic>{
        'schema_version': 1,
        'integration_tests': <String, dynamic>{
          'apps/echo_app/integration_test/ci_suite_runner_test.dart': <String, dynamic>{
            'kind': 'ci_ios_unified_runner',
            'owner_module': 'apps/echo_app',
          },
          'apps/echo_app/integration_test/real_clip_e2e_test.dart': <String, dynamic>{
            'kind': 'ci_ios_suite',
            'suite': 'clip_save',
            'owner_module': 'feature_player',
          },
          'apps/echo_app/integration_test/fake_clip_e2e_test.dart': <String, dynamic>{
            'kind': 'ci_ios_suite',
            'suite': 'clip_save',
            'owner_module': 'feature_player',
          },
          'apps/echo_app/integration_test/fake_runner_test.dart': <String, dynamic>{
            'kind': 'ci_ios_unified_runner',
            'owner_module': 'apps/echo_app',
          },
        },
        'tool_python_scripts': <String, dynamic>{},
      });
      final joined = checkWorkflowsDirectory(root).join('\n');
      expect(joined, contains('fake_clip_e2e_test.dart: ci_ios_suite "clip_save" is not imported'));
      expect(joined, contains('fake_runner_test.dart: ci_ios_unified_runner is restricted to canonical'));
      expect(joined, isNot(contains('real_clip_e2e_test.dart')));
    });

    test('P2 #3: clean deletion passes; stale registry entry fails closed', () {
      // Stale entry with missing file on disk MUST fail.
      writeMinimalValidBase(<String, dynamic>{
        'schema_version': 1,
        'integration_tests': <String, dynamic>{},
        'tool_python_scripts': <String, dynamic>{
          'tool/fixtures/deleted_gen.py': <String, dynamic>{
            'kind': 'fixture_generator',
            'owner_module': 'feature_player',
            'invoked_by': <String, dynamic>{
              'test_file': 'tool/ci/tests/test_deleted.py',
            },
          },
        },
      });
      expect(
        checkWorkflowsDirectory(root).join('\n'),
        contains('tool/fixtures/deleted_gen.py: registered in tool/ci/test_registry.json but file missing on disk'),
      );

      // Removing the stale registry entry together with the file PASSES.
      writeMinimalValidBase(<String, dynamic>{
        'schema_version': 1,
        'integration_tests': <String, dynamic>{},
        'tool_python_scripts': <String, dynamic>{},
      });
      expect(checkWorkflowsDirectory(root), isEmpty);
    });

    test('positive control: Scheme A #356 dedicated Windows workflow + fixture script pass', () {
      const intRel = 'apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart';
      const pyRel = 'tool/fixtures/generate_issue356_marker_mkv.py';
      writeRel(intRel, 'void main() {}\n');
      writeRel(pyRel, "print('mkv')\n");
      _writeWorkflow(root, 'issue356-native-clip-dictation-windows.yml', '''
name: Issue 356 Native Clip Dictation Windows E2E
on:
  workflow_dispatch:
  pull_request:
    branches:
      - master
    paths:
      - 'apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart'
      - 'tool/fixtures/generate_issue356_marker_mkv.py'
      - '.github/workflows/issue356-native-clip-dictation-windows.yml'
jobs:
  issue356-windows-native-e2e:
    runs-on: windows-latest
    timeout-minutes: 25
    steps:
      - run: python tool/fixtures/generate_issue356_marker_mkv.py --out dist/marker.mkv
      - working-directory: apps/echo_app
        run: flutter test -d windows integration_test/issue356_native_clip_dictation_e2e_test.dart
''');
      writeMinimalValidBase(<String, dynamic>{
        'schema_version': 1,
        'integration_tests': <String, dynamic>{
          intRel: <String, dynamic>{
            'kind': 'dedicated_workflow',
            'workflow': '.github/workflows/issue356-native-clip-dictation-windows.yml',
            'job': 'issue356-windows-native-e2e',
            'owner_module': 'feature_player,feature_dictation',
          },
        },
        'tool_python_scripts': <String, dynamic>{
          pyRel: <String, dynamic>{
            'kind': 'fixture_generator',
            'owner_module': 'feature_player,feature_dictation',
            'compile_check': true,
            'invoked_by': <String, dynamic>{
              'workflow': '.github/workflows/issue356-native-clip-dictation-windows.yml',
              'job': 'issue356-windows-native-e2e',
            },
          },
        },
      });
      final v = checkWorkflowsDirectory(root);
      expect(v, isEmpty, reason: v.join('\n'));
    });

    test('python py_compile-only workflow and stray test_file are rejected', () {
      const pyRel = 'tool/fixtures/gen.py';
      writeRel(pyRel, "print('ok')\n");
      writeRel('tool/misc/not_a_suite.py', "gen = 'gen.py'\n");
      _writeWorkflow(root, 'gen.yml', '''
name: Gen
on:
  pull_request:
    paths:
      - 'tool/fixtures/gen.py'
jobs:
  g:
    runs-on: windows-latest
    steps:
      - run: python -m py_compile tool/fixtures/gen.py
''');
      writeMinimalValidBase(<String, dynamic>{
        'schema_version': 1,
        'integration_tests': <String, dynamic>{},
        'tool_python_scripts': <String, dynamic>{
          pyRel: <String, dynamic>{
            'kind': 'fixture_generator',
            'owner_module': 'feature_player',
            'invoked_by': <String, dynamic>{
              'workflow': '.github/workflows/gen.yml',
              'test_file': 'tool/misc/not_a_suite.py',
            },
          },
        },
      });
      final joined = checkWorkflowsDirectory(root).join('\n');
      expect(joined, contains('no enabled executable step in .github/workflows/gen.yml actually runs'));
      expect(joined, contains('does not belong to an executable Python or Dart test suite'));
    });

    test('joint fixture: real #362 pwsh (& / \$var = &) 3-file registration + real #358 2-file registration pass together', () {
      const int356 = 'apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart';
      const py356Gen = 'tool/fixtures/generate_issue356_marker_mkv.py';
      const py356Oracle = 'tool/fixtures/verify_issue356_oracle.py';
      const int357 = 'apps/echo_app/integration_test/issue357_ios_keyboard_space_e2e_test.dart';
      const py357Proj = 'tool/rehearsal/ios_uitest_issue357/build_issue357_uitest_proj.py';

      writeRel(int356, 'void main() {}\n');
      writeRel(py356Gen, "print('mkv')\n");
      writeRel(py356Oracle, "print('oracle')\n");
      writeRel(int357, 'void main() {}\n');
      writeRel(py357Proj, "print('pbxproj')\n");

      // Exact invocation shape from PR #362 (6e7b58b) issue356-windows-native-e2e.yml
      _writeWorkflow(root, 'issue356-windows-native-e2e.yml', r'''
name: Issue 356 Native Clip Dictation Windows E2E
on:
  workflow_dispatch:
  pull_request:
    branches:
      - master
    paths:
      - 'packages/feature_player/**'
      - 'packages/feature_dictation/**'
      - 'apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart'
      - 'tool/fixtures/generate_issue356_marker_mkv.py'
      - 'tool/fixtures/verify_issue356_oracle.py'
      - '.github/workflows/issue356-windows-native-e2e.yml'
jobs:
  issue356-windows-native-e2e:
    runs-on: windows-latest
    timeout-minutes: 25
    steps:
      - name: Generate reproducible dual-track marker MKV
        shell: pwsh
        run: |
          $ErrorActionPreference = 'Stop'
          $metaJson = & python tool/fixtures/generate_issue356_marker_mkv.py --output $mkv
          if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
      - name: Run #356 native Windows E2E and validate strict [E356_ORACLE] JSON
        shell: pwsh
        run: |
          $ErrorActionPreference = 'Stop'
          Push-Location apps/echo_app
          $testRc = 0
          try {
            & flutter test -d windows integration_test/issue356_native_clip_dictation_e2e_test.dart `
              --dart-define="ECHO_356_MKV=$env:ECHO_356_MKV" `
              --reporter expanded 2>&1 | Tee-Object -FilePath $logPath
            $testRc = $LASTEXITCODE
          } finally {
            Pop-Location
          }
          if ($testRc -ne 0) { exit $testRc }
          & python tool/fixtures/verify_issue356_oracle.py `
            --log $logPath `
            --out-json $oraclePath
          if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
''');

      // Exact invocation shape from PR #358 (882cb64) issue357-ios-keyboard-space.yml
      _writeWorkflow(root, 'issue357-ios-keyboard-space.yml', r'''
name: Issue 357 Real Keyboard Space iOS E2E
on:
  workflow_dispatch:
  pull_request:
    branches:
      - master
    paths:
      - 'packages/feature_dictation/lib/src/ui/dictation_view.dart'
      - 'apps/echo_app/integration_test/issue357_ios_keyboard_space_e2e_test.dart'
      - 'tool/rehearsal/ios_uitest_issue357/**'
      - '.github/workflows/issue357-ios-keyboard-space.yml'
jobs:
  issue357-ios-keyboard:
    runs-on: macos-15
    timeout-minutes: 30
    steps:
      - name: Build standalone #357 Runner.app and XCUITest bundle
        working-directory: apps/echo_app
        shell: bash
        run: |
          set -euo pipefail
          ci_e2e_run_bounded 720 15 "issue357_ios_sim_build" \
            -- flutter build ios --simulator --debug --no-pub \
              --target=integration_test/issue357_ios_keyboard_space_e2e_test.dart \
            2>&1 | tee "$OUT_DIR/build.log"
          python3 "$GITHUB_WORKSPACE/tool/rehearsal/ios_uitest_issue357/build_issue357_uitest_proj.py" "$UITEST_DIR"
      - name: Boot Simulator and run paired XCUITest
        shell: bash
        run: |
          set -euo pipefail
          xcrun simctl launch "$SIM_UDID" app.echospeak.echoApp
          xcodebuild test-without-building -xctestrun "$XCTESTRUN"
''');

      writeMinimalValidBase(<String, dynamic>{
        'schema_version': 1,
        'integration_tests': <String, dynamic>{
          int356: <String, dynamic>{
            'kind': 'dedicated_workflow',
            'workflow': '.github/workflows/issue356-windows-native-e2e.yml',
            'job': 'issue356-windows-native-e2e',
            'owner_module': 'feature_player,feature_dictation',
          },
          int357: <String, dynamic>{
            'kind': 'dedicated_workflow',
            'workflow': '.github/workflows/issue357-ios-keyboard-space.yml',
            'job': 'issue357-ios-keyboard',
            'owner_module': 'feature_dictation',
          },
        },
        'tool_python_scripts': <String, dynamic>{
          py356Gen: <String, dynamic>{
            'kind': 'fixture_generator',
            'owner_module': 'feature_player,feature_dictation',
            'compile_check': true,
            'invoked_by': <String, dynamic>{
              'workflow': '.github/workflows/issue356-windows-native-e2e.yml',
              'job': 'issue356-windows-native-e2e',
            },
          },
          py356Oracle: <String, dynamic>{
            'kind': 'oracle_parser',
            'owner_module': 'feature_player,feature_dictation',
            'compile_check': true,
            'invoked_by': <String, dynamic>{
              'workflow': '.github/workflows/issue356-windows-native-e2e.yml',
              'job': 'issue356-windows-native-e2e',
            },
          },
          py357Proj: <String, dynamic>{
            'kind': 'workflow_tool',
            'owner_module': 'feature_dictation',
            'compile_check': true,
            'invoked_by': <String, dynamic>{
              'workflow': '.github/workflows/issue357-ios-keyboard-space.yml',
              'job': 'issue357-ios-keyboard',
            },
          },
        },
      });

      final v = checkWorkflowsDirectory(root);
      expect(v, isEmpty, reason: v.join('\n'));
    });

    test('pwsh prefix negative controls reject strings, echo, quoted &, false/\$false chains, and if(\$false)', () {
      const targetInt = 'apps/echo_app/integration_test/spoof_pwsh_test.dart';
      const targetPy = 'tool/fixtures/spoof_pwsh.py';
      final pwshSpoofs = <String, String>{
        'echo_amp_flutter': r'''
name: Spoof
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: |
          echo "& flutter test -d windows integration_test/spoof_pwsh_test.dart"
          echo "& python tool/fixtures/spoof_pwsh.py"
''',
        'amp_echo_flutter': r'''
name: Spoof
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: |
          & echo "flutter test -d windows integration_test/spoof_pwsh_test.dart"
          $x = & echo "python tool/fixtures/spoof_pwsh.py"
''',
        'var_string_literal': r'''
name: Spoof
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: |
          $cmd1 = "& flutter test -d windows integration_test/spoof_pwsh_test.dart"
          $cmd2 = "& python tool/fixtures/spoof_pwsh.py"
''',
        'quoted_amp_token': r'''
name: Spoof
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: |
          '&' flutter test -d windows integration_test/spoof_pwsh_test.dart
          $x = '&' python tool/fixtures/spoof_pwsh.py
''',
        'false_and_chain': r'''
name: Spoof
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: |
          false && & flutter test -d windows integration_test/spoof_pwsh_test.dart
          $false && & python tool/fixtures/spoof_pwsh.py
''',
        'if_dollar_false_inline': r'''
name: Spoof
on:
  pull_request:
jobs:
  j:
    runs-on: windows-latest
    steps:
      - working-directory: apps/echo_app
        run: |
          if ($false) { & flutter test -d windows integration_test/spoof_pwsh_test.dart }
          if ($false) { $x = & python tool/fixtures/spoof_pwsh.py }
''',
      };

      for (final entry in pwshSpoofs.entries) {
        final caseRoot = _makeTempRoot();
        try {
          _writeWorkflow(caseRoot, 'ci.yml', _validCiYml);
          _writeWorkflow(caseRoot, 'release.yml', _validReleaseYml());
          _writeWorkflow(caseRoot, 'spoof.yml', entry.value);
          File(
            '${caseRoot.path}${Platform.pathSeparator}apps${Platform.pathSeparator}echo_app${Platform.pathSeparator}integration_test${Platform.pathSeparator}spoof_pwsh_test.dart',
          )
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('void main() {}\n');
          File(
            '${caseRoot.path}${Platform.pathSeparator}tool${Platform.pathSeparator}fixtures${Platform.pathSeparator}spoof_pwsh.py',
          )
            ..parent.createSync(recursive: true)
            ..writeAsStringSync("print('x')\n");
          File(
            '${caseRoot.path}${Platform.pathSeparator}tool${Platform.pathSeparator}ci${Platform.pathSeparator}test_registry.json',
          )
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(
              jsonEncode(<String, dynamic>{
                'schema_version': 1,
                'integration_tests': <String, dynamic>{
                  targetInt: <String, dynamic>{
                    'kind': 'dedicated_workflow',
                    'workflow': '.github/workflows/spoof.yml',
                    'job': 'j',
                    'owner_module': 'feature_player',
                  },
                },
                'tool_python_scripts': <String, dynamic>{
                  targetPy: <String, dynamic>{
                    'kind': 'fixture_generator',
                    'owner_module': 'feature_player',
                    'compile_check': true,
                    'invoked_by': <String, dynamic>{
                      'workflow': '.github/workflows/spoof.yml',
                      'job': 'j',
                    },
                  },
                },
              }),
            );
          final violations = checkWorkflowsDirectory(caseRoot);
          final joined = violations.join('\n');
          expect(
            joined,
            contains('spoof_pwsh_test.dart'),
            reason: 'pwsh spoof "${entry.key}" MUST reject integration test',
          );
          expect(
            joined,
            contains('spoof_pwsh.py'),
            reason: 'pwsh spoof "${entry.key}" MUST reject python script',
          );
        } finally {
          caseRoot.deleteSync(recursive: true);
        }
      }
    });
  });

  group('fixture sanity', () {
    test('all fixtures are parseable YAML mappings with jobs', () {
      final docs = <String, String>{
        'ci.yml': _validCiYml,
        'release.yml': _validReleaseYml(),
      };
      for (final entry in docs.entries) {
        final doc = loadYaml(entry.value);
        expect(doc, isA<YamlMap>(), reason: entry.key);
        expect((doc as YamlMap)['jobs'], isA<YamlMap>());
        expect(doc['on'], isNotNull, reason: entry.key);
      }
    });
  });
}
