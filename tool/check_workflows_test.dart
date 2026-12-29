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

/// Valid minimal release.yml passing every guard rule (timeout, concurrency,
/// bash pipefail, pwsh Stop/$LASTEXITCODE, arch guard parity).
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
''';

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

    test('pwsh step running native command without \$LASTEXITCODE check '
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
        '          dart test tool/arch_guard_test.dart\n',
        '          dart test tool/arch_guard_test.dart\n'
        '          dart run tool/check_workflows.dart\n',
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
