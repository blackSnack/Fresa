import 'dart:io';

import 'package:yaml/yaml.dart';

/// Minimal deterministic local workflow guard:
/// 1) Validates YAML syntax and basic structure for all `.github/workflows/*.yml|*.yaml`.
/// 2) Enforces fail-closed PowerShell `$LASTEXITCODE` propagation parity on the
///    `Architecture dependency guard` step across both `ci.yml` and `release.yml`.
///
/// Usage: `dart run tool/check_workflows.dart [repo-root]`
const List<String> _requiredArchGuardWorkflows = <String>[
  'ci.yml',
  'release.yml',
];

const List<String> _requiredArchGuardCommands = <String>[
  'dart run tool/check_architecture.dart',
  'dart test tool/arch_guard_test.dart',
];

List<String> checkWorkflowsDirectory(Directory repoRoot) {
  final violations = <String>[];
  final workflowsDir = Directory(
    '${repoRoot.path}${Platform.pathSeparator}.github${Platform.pathSeparator}workflows',
  );
  if (!workflowsDir.existsSync()) {
    return <String>['Missing workflows directory: ${workflowsDir.path}'];
  }

  final files = workflowsDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  if (files.isEmpty) {
    return <String>['No workflow YAML files found in ${workflowsDir.path}'];
  }

  final parsedByName = <String, YamlMap>{};
  for (final file in files) {
    final name = _basename(file.path);
    final content = file.readAsStringSync();
    final dynamic doc;
    try {
      doc = loadYaml(content);
    } on YamlException catch (e) {
      violations.add('$name: invalid YAML syntax: ${e.message}');
      continue;
    }
    if (doc is! YamlMap) {
      violations.add('$name: top-level YAML document must be a mapping');
      continue;
    }
    if (doc['jobs'] is! YamlMap || (doc['jobs'] as YamlMap).isEmpty) {
      violations.add('$name: missing non-empty top-level "jobs" mapping');
      continue;
    }
    if (!doc.containsKey('on') && !doc.containsKey(true)) {
      violations.add('$name: missing top-level "on" trigger mapping');
      continue;
    }
    parsedByName[name] = doc;
  }

  for (final wfName in _requiredArchGuardWorkflows) {
    final doc = parsedByName[wfName];
    if (doc == null) {
      if (!violations.any((v) => v.startsWith('$wfName:'))) {
        violations.add('$wfName: required workflow file is missing');
      }
      continue;
    }
    _checkArchGuardStep(wfName, doc, violations);
    if (wfName == 'ci.yml') {
      _checkIosE2eNoDuplicateSimBuildAndBounded(wfName, doc, violations);
      _checkBuildIosAggregatorVerdictSha(wfName, doc, violations);
    }
  }

  return violations;
}

void _checkArchGuardStep(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  final jobs = doc['jobs'] as YamlMap;
  final verifyJob = jobs['verify'];
  if (verifyJob is! YamlMap) {
    violations.add('$wfName: missing "verify" job');
    return;
  }
  final steps = verifyJob['steps'];
  if (steps is! YamlList) {
    violations.add('$wfName: verify.steps must be a list');
    return;
  }

  YamlMap? guardStep;
  for (final item in steps) {
    if (item is YamlMap && item['name'] == 'Architecture dependency guard') {
      guardStep = item;
      break;
    }
  }
  if (guardStep == null) {
    violations.add(
      '$wfName: verify job missing "Architecture dependency guard" step',
    );
    return;
  }

  final shell = guardStep['shell']?.toString().trim();
  if (shell != 'pwsh') {
    violations.add(
      '$wfName: Architecture dependency guard must declare "shell: pwsh" '
      '(found ${shell ?? "none"})',
    );
  }

  final runRaw = guardStep['run']?.toString() ?? '';
  final lines = runRaw
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .toList();

  if (!lines.contains(r"$ErrorActionPreference = 'Stop'")) {
    violations.add(
      '$wfName: Architecture dependency guard must set '
      r"$ErrorActionPreference = 'Stop'",
    );
  }

  for (final cmd in _requiredArchGuardCommands) {
    final idx = lines.indexOf(cmd);
    if (idx < 0) {
      violations.add(
        '$wfName: Architecture dependency guard missing command "$cmd"',
      );
      continue;
    }
    final nextLine = (idx + 1 < lines.length) ? lines[idx + 1] : '';
    final hasFailClosedExit = RegExp(
      r'^if\s*\(\s*\$LASTEXITCODE\s*-ne\s*0\s*\)\s*\{\s*exit\s+\$LASTEXITCODE\s*\}$',
    ).hasMatch(nextLine);
    if (!hasFailClosedExit) {
      violations.add(
        '$wfName: command "$cmd" is fail-open (must be immediately followed by '
        r'"if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }")',
      );
    }
  }
}

String _basename(String filePath) {
  final normalized = filePath.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash >= 0 ? normalized.substring(slash + 1) : normalized;
}

/// Prevent regression back to the Run 52567574021 / Run 52596505722 failure modes:
/// 1) `flutter build ios --simulator` inside an `ios-e2e*` job that runs
///    `flutter test` duplicates Xcode compilation (`flutter test` lacks
///    `--use-application-binary` and always re-invokes `xcodebuild`).
/// 2) `flutter drive` inside an `ios-e2e*` job must pass
///    `--use-application-binary=` so it executes the prebuilt binary without
///    triggering a second `xcodebuild`.
/// 3) Every `flutter test`, `flutter drive`, and `flutter build ios --simulator`
///    inside an `ios-e2e*` job must be wrapped by `ci_e2e_run_bounded` (#307/#320)
///    for process-group reaping and `[E2E_DIAG]` failure dumps.
void _checkIosE2eNoDuplicateSimBuildAndBounded(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  final jobs = doc['jobs'];
  if (jobs is! YamlMap) return;
  for (final entry in jobs.entries) {
    final jobName = entry.key.toString();
    if (!jobName.startsWith('ios-e2e')) continue;
    final job = entry.value;
    if (job is! YamlMap) continue;
    final steps = job['steps'];
    if (steps is! YamlList) continue;
    final runs = steps
        .whereType<YamlMap>()
        .map((s) => s['run']?.toString() ?? '')
        .toList();
    final combined = runs
        .expand((r) => r.split(RegExp(r'\r?\n')))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .join('\n');
    final hasFlutterTest = combined.contains('flutter test');
    final hasFlutterDrive = combined.contains('flutter drive');
    final hasSimPrebuild =
        RegExp(r'flutter\s+build\s+ios\s+--simulator\b').hasMatch(combined);
    if (hasFlutterTest && hasSimPrebuild) {
      violations.add(
        '$wfName: job "$jobName" must not run redundant '
        '"flutter build ios --simulator" alongside "flutter test" '
        '(flutter test lacks --use-application-binary and re-invokes xcodebuild)',
      );
    }
    if (hasFlutterDrive && !combined.contains('--use-application-binary=')) {
      violations.add(
        '$wfName: job "$jobName" runs "flutter drive" without '
        '"--use-application-binary=" (would trigger a redundant xcodebuild)',
      );
    }
    final lines = combined.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final isE2eCmd = line.contains('flutter test') ||
          line.contains('flutter drive') ||
          RegExp(r'flutter\s+build\s+ios\s+--simulator\b').hasMatch(line);
      if (!isE2eCmd) continue;
      final windowStart = i >= 3 ? i - 3 : 0;
      final window = lines.sublist(windowStart, i + 1).join('\n');
      if (!window.contains('ci_e2e_run_bounded')) {
        violations.add(
          '$wfName: job "$jobName" runs iOS E2E build/test without '
          '"ci_e2e_run_bounded" (must use tool/ci/ios_e2e_harness.sh '
          'for bounded process-group reaping and [E2E_DIAG] diagnostics)',
        );
      }
    }
  }
}

/// Fail closed if `build-ios` aggregator drops verdict SHA verification.
void _checkBuildIosAggregatorVerdictSha(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  final jobs = doc['jobs'];
  if (jobs is! YamlMap) return;
  final buildIos = jobs['build-ios'];
  if (buildIos is! YamlMap) return;
  final steps = buildIos['steps'];
  if (steps is! YamlList) return;
  final aggRun = steps
      .whereType<YamlMap>()
      .map((s) => s['run']?.toString() ?? '')
      .join('\n');
  final checksVerdictSha = aggRun.contains('ev.get("sha") != expected_sha') ||
      aggRun.contains("ev.get('sha') != expected_sha") ||
      aggRun.contains('v_sha != sha') ||
      aggRun.contains('verdict_sha');
  if (!checksVerdictSha) {
    violations.add(
      '$wfName: build-ios aggregation script must verify verdict sha matches '
      'expected commit SHA (fail-closed)',
    );
  }
}

int runWorkflowGuardCli(
  List<String> args, {
  StringSink? out,
  StringSink? err,
}) {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;
  if (args.length > 1 || (args.isNotEmpty && args.first.startsWith('-'))) {
    stderrSink.writeln('Usage: dart run tool/check_workflows.dart [repo-root]');
    return 2;
  }
  final root = args.isNotEmpty ? Directory(args.first) : Directory.current;
  if (!root.existsSync()) {
    stderrSink.writeln('Error: repository root does not exist: ${root.path}');
    return 2;
  }

  final violations = checkWorkflowsDirectory(root);
  if (violations.isEmpty) {
    stdoutSink.writeln(
      'Workflow guard passed: 0 violations (YAML syntax + ci.yml/release.yml '
      'Architecture dependency guard fail-closed parity verified).',
    );
    return 0;
  }

  stderrSink.writeln(
    'Workflow guard failed with ${violations.length} violation(s):',
  );
  for (final v in violations) {
    stderrSink.writeln('  - $v');
  }
  return 1;
}

void main(List<String> args) {
  exitCode = runWorkflowGuardCli(args);
}
