import 'dart:io';

import 'package:yaml/yaml.dart';

import 'check_test_registry.dart';

/// Minimal deterministic local workflow guard:
/// 1) Validates YAML syntax and basic structure for all `.github/workflows/*.yml|*.yaml`.
/// 2) Enforces fail-closed PowerShell `$LASTEXITCODE` propagation parity on the
///    `Architecture dependency guard` step across both `ci.yml` and `release.yml`.
/// 3) Enforces fail-closed shell discipline on release.yml:
///    - every multi-command bash step runs under `set -euo pipefail`;
///    - every multi-command pwsh step sets `$ErrorActionPreference = 'Stop'`
///      and checks `$LASTEXITCODE` after native/external commands;
///    - every job declares an explicit `timeout-minutes`;
///    - release.yml declares a workflow-level `concurrency` block so that
///      different tags never cancel each other's publish runs.
///
/// Usage: `dart run tool/check_workflows.dart [repo-root]`
const List<String> _requiredArchGuardWorkflows = <String>[
  'ci.yml',
  'release.yml',
];

/// Workflows that must satisfy fail-closed shell/timeout discipline for every
/// job (not just the verify job).
const List<String> _requiredFailClosedWorkflows = <String>[
  'ci.yml',
  'release.yml',
];

const List<String> _requiredArchGuardCommands = <String>[
  'dart run tool/check_architecture.dart',
  'dart test tool/arch_guard_test.dart',
];

/// ci.yml `verify` must also run the workflow guard itself, fail-closed (#313).
const List<String> _requiredCiWorkflowGuardCommands = <String>[
  'dart run tool/check_workflows.dart',
  'dart test tool/check_workflows_test.dart',
];

/// The four required status checks of Ruleset 30492511 (#313). Each must stay
/// a job in ci.yml under exactly this id.
const List<String> _requiredCiStatusCheckJobs = <String>[
  'verify',
  'verify-backend',
  'build-windows',
  'build-ios',
];

/// Steps whose single `run:` body is a short command injected by the workflow
/// engine itself (e.g. `flutter pub get`); a failure of the sole command fails
/// the step, so no shell hardening is required.
const Set<String> _singleCommandTrustedPrefixes = <String>{
  'flutter pub get',
  'flutter gen-l10n',
  'flutter build',
  'npm ci',
  'npm run typecheck',
  'npm test',
  'dart run melos run analyze',
  'dart run melos run test:unit',
};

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
    final rawBytes = file.readAsBytesSync();
    if (rawBytes.contains(13)) {
      violations.add(
        '$name: contains CRLF (\\r) line endings; workflow YAML must use pure LF',
      );
    }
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

  // Validate optional GitHub Release notes config (.github/release.yml) if present.
  final releaseConfigFile = File(
    '${repoRoot.path}${Platform.pathSeparator}.github${Platform.pathSeparator}release.yml',
  );
  if (releaseConfigFile.existsSync()) {
    if (releaseConfigFile.readAsBytesSync().contains(13)) {
      violations.add(
        '.github/release.yml: contains CRLF (\\r) line endings; must use pure LF',
      );
    }
    try {
      final cfg = loadYaml(releaseConfigFile.readAsStringSync());
      if (cfg is! YamlMap || cfg['changelog'] is! YamlMap) {
        violations.add(
          '.github/release.yml: must be a YAML mapping containing "changelog"',
        );
      }
    } on YamlException catch (e) {
      violations.add('.github/release.yml: invalid YAML syntax: ${e.message}');
    }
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
  }

  final ciDoc = parsedByName['ci.yml'];
  if (ciDoc != null) {
    _checkCiTriggers(ciDoc, violations);
  }

  for (final wfName in _requiredFailClosedWorkflows) {
    final doc = parsedByName[wfName];
    if (doc == null) continue;
    _checkFailClosedWorkflow(wfName, doc, violations);
  }

  if (shouldAuditTestRegistry(repoRoot)) {
    checkTestRegistryContracts(repoRoot, parsedByName, violations);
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

  final requiredCommands = <String>[
    ..._requiredArchGuardCommands,
    if (wfName == 'ci.yml' || wfName == 'release.yml')
      ..._requiredCiWorkflowGuardCommands,
  ];
  for (final cmd in requiredCommands) {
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

void _checkFailClosedWorkflow(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  if (wfName == 'release.yml') {
    _checkReleaseTagConcurrency(wfName, doc, violations);
    _checkReleaseFullGate(wfName, doc, violations);
  }
  _checkBuildWindowsAggregation(wfName, doc, violations);
  _checkBuildIosAggregation(wfName, doc, violations);
  _checkIosE2eNoDuplicateSimBuildAndBounded(wfName, doc, violations);

  final jobs = doc['jobs'];
  if (jobs is! YamlMap) {
    return;
  }
  for (final entry in jobs.entries) {
    final jobName = entry.key.toString();
    final job = entry.value;
    if (job is! YamlMap) {
      violations.add('$wfName: job "$jobName" must be a mapping');
      continue;
    }
    // Enforce timeout/shell hardening on all jobs in guarded workflows.
    _checkJobTimeout(wfName, jobName, job, violations);
    final steps = job['steps'];
    if (steps is! YamlList) {
      violations.add('$wfName: job "$jobName".steps must be a list');
      continue;
    }
    for (final step in steps) {
      if (step is YamlMap && step['run'] != null) {
        _checkStepShellHardening(wfName, jobName, step, violations);
      }
    }
  }
}

void _checkBuildWindowsAggregation(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  if (wfName != 'ci.yml') return;
  final jobs = doc['jobs'];
  if (jobs is! YamlMap) return;
  final winWorkerJobs = jobs.keys
      .map((k) => k.toString())
      .where((k) => k.startsWith('windows-'))
      .toSet();
  if (winWorkerJobs.isEmpty) return;
  final agg = jobs['build-windows'];
  if (agg is! YamlMap) return;
  final ifCond = agg['if']?.toString().trim();
  if (ifCond != 'always()') {
    violations.add(
      '$wfName: build-windows aggregation job must declare "if: always()" (found ${ifCond ?? "none"})',
    );
  }
  final needs = agg['needs'];
  final needsList = needs is YamlList
      ? needs.map((e) => e.toString()).toSet()
      : needs is String
          ? <String>{needs}
          : <String>{};
  for (final w in winWorkerJobs) {
    if (!needsList.contains(w)) {
      violations.add('$wfName: build-windows aggregation job must need "$w"');
    }
  }
  final steps = agg['steps'];
  if (steps is! YamlList) return;
  final hasNeedsJson = steps.whereType<YamlMap>().any((step) {
    final env = step['env'];
    if (env is! YamlMap) return false;
    return (env['NEEDS_JSON']?.toString() ?? '').contains('toJson(needs)');
  });
  if (!hasNeedsJson) {
    violations.add(
      '$wfName: build-windows aggregation job must read needs via toJson(needs) (fail-closed)',
    );
  }
  final aggRun = steps
      .whereType<YamlMap>()
      .map((s) => s['run']?.toString() ?? '')
      .join('\n');
  if (!aggRun.contains('aggregate-windows') || !aggRun.contains('--expected-sha')) {
    violations.add(
      '$wfName: build-windows aggregation job must invoke aggregate-windows with --expected-sha (fail-closed)',
    );
  }
}

void _checkReleaseFullGate(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  if (wfName != 'release.yml') return;
  final jobs = doc['jobs'];
  if (jobs is! YamlMap) return;
  if (jobs['verify-ios-e2e'] is! YamlMap) return;
  final pub = jobs['publish-release'];
  if (pub is! YamlMap) return;
  final needs = pub['needs'];
  final needsList = needs is YamlList
      ? needs.map((e) => e.toString()).toSet()
      : needs is String
          ? <String>{needs}
          : <String>{};
  for (final req in <String>[
    'verify',
    'verify-backend',
    'package-windows',
    'package-ios',
    'verify-ios-e2e',
  ]) {
    if (!needsList.contains(req)) {
      violations.add(
        '$wfName: publish-release must need "$req" when full release verification is configured',
      );
    }
  }
  final steps = pub['steps'];
  if (steps is YamlList) {
    final pubRun = steps
        .whereType<YamlMap>()
        .map((s) => s['run']?.toString() ?? '')
        .join('\n');
    if (pubRun.contains('## 安装说明')) {
      violations.add(
        '$wfName: publish-release must not duplicate "## 安装说明" install tutorial '
        '(centralize installation guide in README.md and use tool/ci/release_notes.py)',
      );
    }
    if (!pubRun.contains('tool/ci/release_notes.py') ||
        !pubRun.contains('--expected-sha') ||
        !pubRun.contains('--ios-summary')) {
      violations.add(
        '$wfName: publish-release must invoke tool/ci/release_notes.py with '
        '--expected-sha and --ios-summary (fail-closed manifest & honest 4-value audio status)',
      );
    }
  }
}

void _checkBuildIosAggregation(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  if (wfName != 'ci.yml') return;
  final jobs = doc['jobs'];
  if (jobs is! YamlMap) return;
  for (final required in _requiredCiStatusCheckJobs) {
    if (jobs[required] is! YamlMap) {
      violations.add(
        '$wfName: missing required status-check job "$required" '
        '(Ruleset 30492511 requires exactly verify, verify-backend, '
        'build-windows, build-ios)',
      );
    }
  }
  // A skipped/cancelled/continue-on-error job must never turn a gate green.
  for (final entry in jobs.entries) {
    final job = entry.value;
    if (job is! YamlMap) continue;
    if (_isTruthy(job['continue-on-error'])) {
      violations.add(
        '$wfName: job "${entry.key}" must not set continue-on-error '
        '(fail-open)',
      );
    }
    final jobSteps = job['steps'];
    if (jobSteps is YamlList) {
      for (final step in jobSteps.whereType<YamlMap>()) {
        if (_isTruthy(step['continue-on-error'])) {
          violations.add(
            '$wfName: job "${entry.key}" step '
            '"${step['name'] ?? step['uses'] ?? '?'}" must not set '
            'continue-on-error (fail-open)',
          );
        }
      }
    }
  }
  final agg = jobs['build-ios'];
  if (agg is! YamlMap) {
    violations.add('$wfName: missing required aggregation job "build-ios"');
    return;
  }
  final ifCond = agg['if']?.toString().trim();
  if (ifCond != 'always()') {
    violations.add(
      '$wfName: build-ios aggregation job must declare "if: always()" (found ${ifCond ?? "none"})',
    );
  }
  final needs = agg['needs'];
  final needsList = needs is YamlList
      ? needs.map((e) => e.toString()).toSet()
      : needs is String
          ? <String>{needs}
          : <String>{};
  // Every split iOS job (ios-*) must be aggregated, so a future split cannot
  // silently fall outside the required build-ios check.
  final iosJobs =
      jobs.keys.map((k) => k.toString()).where((k) => k.startsWith('ios-')).toSet();
  if (!iosJobs.any((k) => k.startsWith('ios-e2e'))) {
    violations.add('$wfName: missing at least one ios-e2e* job');
  }
  final requiredNeeds = <String>{
    'ios-build-release',
    ...iosJobs,
  };
  for (final required in requiredNeeds) {
    if (!needsList.contains(required)) {
      violations.add(
        '$wfName: build-ios aggregation job must need "$required"',
      );
    }
  }
  final steps = agg['steps'];
  if (steps is! YamlList) return;
  final aggRun = steps
      .whereType<YamlMap>()
      .map((s) => s['run']?.toString() ?? '')
      .join('\n');
  final usesCentralAggregator = aggRun.contains('e2e_evidence.py aggregate-ios');
  final requiresSuccess =
      usesCentralAggregator || RegExp(r'''["']success["']''').hasMatch(aggRun);
  final failsNonZero = usesCentralAggregator ||
      aggRun.contains('sys.exit(1)') ||
      RegExp(r'\bexit 1\b').hasMatch(aggRun);
  if (!requiresSuccess || !failsNonZero) {
    violations.add(
      '$wfName: build-ios aggregation script must require every upstream '
      'result == "success" and exit non-zero otherwise (fail-closed)',
    );
  }
  final hasNeedsJson = steps.whereType<YamlMap>().any((step) {
    final env = step['env'];
    if (env is! YamlMap) return false;
    final v = env['NEEDS_JSON']?.toString() ?? '';
    return v.contains('toJson(needs)');
  });
  if (!hasNeedsJson) {
    violations.add(
      '$wfName: build-ios aggregation job must read needs via toJson(needs) (fail-closed)',
    );
  }
  final checksVerdictSha = usesCentralAggregator && aggRun.contains('--expected-sha') ||
      aggRun.contains('v.get("sha"') ||
      aggRun.contains("v.get('sha'") ||
      aggRun.contains('verdict_sha');
  if (!checksVerdictSha) {
    violations.add(
      '$wfName: build-ios aggregation script must verify verdict sha matches '
      'github.sha (fail-closed)',
    );
  }
}

/// Prevent regression back to Runs 52567574021 / 52596505722 / 52615772087:
/// 1) `flutter build ios --simulator` inside an `ios-e2e*` job that runs
///    `flutter test` duplicates Xcode compilation (`flutter test` lacks
///    `--use-application-binary` and always re-invokes `xcodebuild`).
/// 2) `flutter drive` inside an `ios-e2e*` job must pass
///    `--use-application-binary=` so it executes the prebuilt binary without
///    triggering a second `xcodebuild`.
/// 3) Every `flutter test`, `flutter drive`, and `flutter build ios --simulator`
///    inside an `ios-e2e*` job must be wrapped by `ci_e2e_run_bounded` (#307/#320)
///    and wired with `ci_e2e_init` + `ci_e2e_stage` so `[E2E_DIAG]` never logs
///    `last_stage=unknown`.
/// 4) `xcrun simctl bootstatus` must never block before `flutter build ios --simulator`.
/// 5) Hardcoded `removed_no_duplicate_build` outcomes are forbidden.
/// 6) Every `flutter drive` E2E step must configure `ECHO_DRIVER_DEVICE_LOG_PATH`,
///    `ECHO_DRIVER_LOG_STATS_PATH`, and `e2e_evidence.py verify-suite` so dropped
///    Dart `print()` markers never produce a false PASS.
void _checkIosE2eNoDuplicateSimBuildAndBounded(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  if (wfName != 'ci.yml') return;
  final jobs = doc['jobs'];
  if (jobs is! YamlMap) return;
  final e2eJobsBuildingSim = <String>[];
  for (final entry in jobs.entries) {
    final jobName = entry.key.toString();
    if (!jobName.startsWith('ios-e2e')) continue;
    final job = entry.value;
    if (job is! YamlMap) continue;
    final steps = job['steps'];
    if (steps is! YamlList) continue;
    final stepMaps = steps.whereType<YamlMap>().toList();
    final runs = stepMaps.map((s) => s['run']?.toString() ?? '').toList();
    final combined = runs
        .expand((r) => r.split(RegExp(r'\r?\n')))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .join('\n');
    final hasFlutterTest = combined.contains('flutter test');
    final hasFlutterDrive = combined.contains('flutter drive');
    final hasIosSimDriveHelper = combined.contains('ios_sim_drive.py');
    final hasSimPrebuild =
        RegExp(r'flutter\s+build\s+ios\s+--simulator\b').hasMatch(combined);
    if (hasSimPrebuild) {
      e2eJobsBuildingSim.add(jobName);
    }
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
    if ((hasFlutterTest ||
            hasFlutterDrive ||
            hasIosSimDriveHelper ||
            hasSimPrebuild) &&
        !combined.contains('ci_e2e_run_bounded')) {
      violations.add(
        '$wfName: job "$jobName" runs iOS E2E build/test without '
        '"ci_e2e_run_bounded" (must use tool/ci/ios_e2e_harness.sh '
        'for bounded process-group reaping and [E2E_DIAG] diagnostics)',
      );
    }
    if (combined.contains('ci_e2e_run_bounded') &&
        (!combined.contains('ci_e2e_init') || !combined.contains('ci_e2e_stage'))) {
      violations.add(
        '$wfName: job "$jobName" must call both "ci_e2e_init" and '
        '"ci_e2e_stage" so [E2E_DIAG] always reports a real last_stage',
      );
    }
    if (combined.contains('removed_no_duplicate_build')) {
      violations.add(
        '$wfName: job "$jobName" contains forbidden hardcoded outcome '
        '"removed_no_duplicate_build" (must record real phase outcomes)',
      );
    }
    if (combined.contains('cands.sort(reverse=True)')) {
      violations.add(
        '$wfName: job "$jobName" uses blind descending simulator selector '
        '"cands.sort(reverse=True)" (must use tool/ci/select_ios_sim.py '
        'matching the active Xcode SDK runtime)',
      );
    }
    if (combined.contains('simctl bootstatus') &&
        !combined.contains('select_ios_sim.py')) {
      violations.add(
        '$wfName: job "$jobName" boots a simulator without '
        '"tool/ci/select_ios_sim.py" (must select SDK-matched runtime)',
      );
    }
    final firstBuildStepIdx = stepMaps.indexWhere((s) =>
        RegExp(r'flutter\s+build\s+ios\s+--simulator\b')
            .hasMatch(s['run']?.toString() ?? ''));
    final firstBootStepIdx = stepMaps.indexWhere((s) =>
        RegExp(r'xcrun\s+simctl\s+boot\b').hasMatch(s['run']?.toString() ?? ''));
    if (firstBuildStepIdx >= 0 &&
        firstBootStepIdx >= 0 &&
        firstBootStepIdx < firstBuildStepIdx) {
      violations.add(
        '$wfName: job "$jobName" calls "xcrun simctl boot" in an earlier step '
        'than "flutter build ios --simulator" (pre-booting before cold compile '
        'thrashes macos-15-intel CPU/IO; boot only in Phase 2 after build)',
      );
    }
    for (final step in stepMaps) {
      final stepName = step['name']?.toString() ?? '?';
      final raw = step['run']?.toString() ?? '';
      if (raw.isEmpty) continue;
      final stepLines = raw
          .split(RegExp(r'\r?\n'))
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .join('\n');
      final buildMatch =
          RegExp(r'flutter\s+build\s+ios\s+--simulator\b').firstMatch(stepLines);
      final bootMatch =
          RegExp(r'xcrun\s+simctl\s+bootstatus\b').firstMatch(stepLines);
      if (buildMatch != null &&
          bootMatch != null &&
          bootMatch.start < buildMatch.start) {
        violations.add(
          '$wfName: job "$jobName" step "$stepName" calls '
          '"xcrun simctl bootstatus" before "flutter build ios --simulator" '
          '(bootstatus must run after compile to overlap boot with build)',
        );
      }
      if (stepLines.contains('flutter drive') ||
          stepLines.contains('ios_sim_drive.py')) {
        if (stepLines.contains('ios_sim_drive.py')) {
          if (!stepLines.contains('--app-path') ||
              !stepLines.contains('--total-budget') ||
              !stepLines.contains('--min-drive-budget') ||
              !stepLines.contains('--summary-json')) {
            violations.add(
              '$wfName: job "$jobName" step "$stepName" runs "ios_sim_drive.py" '
              'without --app-path / --total-budget / --min-drive-budget / --summary-json '
              '(shared monotonic budget and structured launch evidence required)',
            );
          }
        }
        if (!stepLines.contains('ECHO_DRIVER_DEVICE_LOG_PATH') ||
            !stepLines.contains('ECHO_DRIVER_LOG_STATS_PATH')) {
          violations.add(
            '$wfName: job "$jobName" step "$stepName" runs "flutter drive" '
            'without ECHO_DRIVER_DEVICE_LOG_PATH / ECHO_DRIVER_LOG_STATS_PATH '
            '(required to capture Dart print() markers over VM Service)',
          );
        }
        if (!RegExp(r'e2e_evidence\.py"?\s+verify-suite\b')
            .hasMatch(stepLines)) {
          violations.add(
            '$wfName: job "$jobName" step "$stepName" runs "flutter drive" '
            'without "e2e_evidence.py verify-suite" (fail-closed marker/artifact gate)',
          );
        }
      }
    }
  }
  if (e2eJobsBuildingSim.length > 1) {
    violations.add(
      '$wfName: multiple ios-e2e jobs redundantly invoke "flutter build ios --simulator" '
      '(${e2eJobsBuildingSim.join(", ")}); build ONCE in ios-sim-build and share bundle',
    );
  }
}

bool _isTruthy(Object? v) => v == true || v?.toString().trim() == 'true';

/// ci.yml must not run twin push+pull_request CI for the same SHA (#313):
/// pushes are limited to master; feature branches are covered by pull_request.
void _checkCiTriggers(YamlMap doc, List<String> violations) {
  final on = doc['on'] ?? doc[true];
  if (on is! YamlMap) {
    violations.add('ci.yml: "on" must be a mapping');
    return;
  }
  final push = on['push'];
  if (push is YamlMap) {
    final branches = push['branches'];
    final list = branches is YamlList
        ? branches.map((e) => e.toString()).toList()
        : <String>[];
    final isMasterOnly = list.length == 1 && list.first == 'master';
    final isCandidateIntegration = list.length == 2 &&
        list.contains('master') &&
        list.contains('feat/fresa-candidate-2026-12-29');
    if (!isMasterOnly && !isCandidateIntegration) {
      violations.add(
        'ci.yml: on.push.branches must be exactly [master] '
        '(or [master, feat/fresa-candidate-2026-12-29] for the isolated integration candidate; found $list)',
      );
    }
  } else if (on.containsKey('push')) {
    violations.add('ci.yml: on.push must restrict branches to [master]');
  }
}

void _checkReleaseTagConcurrency(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  final concurrency = doc['concurrency'];
  if (concurrency is! YamlMap) {
    violations.add(
      '$wfName: missing workflow-level "concurrency" mapping '
      '(tag publishes must never cancel each other)',
    );
    return;
  }
  final group = concurrency['group']?.toString() ?? '';
  if (!group.contains('ref_name') && !group.contains('github.ref')) {
    violations.add(
      '$wfName: concurrency.group must include the tag ref '
      '(github.ref_name) so different tags get independent slots',
    );
  }
  final cancel = concurrency['cancel-in-progress'];
  if (cancel is! bool || cancel) {
    violations.add(
      '$wfName: concurrency.cancel-in-progress must be false '
      '(a release publish must never be replaced mid-run)',
    );
  }
}

void _checkJobTimeout(
  String wfName,
  String jobName,
  YamlMap job,
  List<String> violations,
) {
  final timeout = job['timeout-minutes'];
  if (timeout is! int || timeout <= 0) {
    violations.add(
      '$wfName: job "$jobName" must declare a positive integer '
      '"timeout-minutes" (no job may fall back to the 6-hour runner default)',
    );
  }
}

void _checkStepShellHardening(
  String wfName,
  String jobName,
  YamlMap step,
  List<String> violations,
) {
  final stepName = step['name']?.toString() ?? step['uses']?.toString() ?? '?';
  final runRaw = step['run']?.toString() ?? '';
  final lines = runRaw
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .toList();
  if (lines.isEmpty) {
    return;
  }

  // A single command whose own exit code fails the step is fail-closed by
  // construction; shell hardening only matters for multi-command bodies or
  // single-line script fragments that can swallow a native failure.
  if (lines.length == 1) {
    final isTrustedSingleCommand =
        _singleCommandTrustedPrefixes.any(lines[0].startsWith);
    if (isTrustedSingleCommand) {
      return;
    }
  }

  final declaredShell = step['shell']?.toString().trim();
  // GitHub Actions default shells: pwsh on Windows runners, bash elsewhere.
  // The default-shell inference is derived from the runner image; workflows
  // in this repo must declare `shell:` explicitly for every script block so
  // the guard does not depend on runner defaults.
  final isPwsh = declaredShell == 'pwsh';
  final isBash = declaredShell == 'bash' ||
      declaredShell == 'sh' ||
      (declaredShell == null && _looksLikeBashBody(lines));

  if (!isPwsh && !isBash) {
    violations.add(
      '$wfName: job "$jobName" step "$stepName" declares shell '
      '"${declaredShell ?? "default"}" which the guard cannot verify; '
      'declare "shell: pwsh" or "shell: bash" explicitly',
    );
    return;
  }

  if (isBash) {
    if (lines.first != 'set -euo pipefail') {
      violations.add(
        '$wfName: job "$jobName" step "$stepName" is a multi-command bash step '
        'that must start with "set -euo pipefail" (fail-open first command: '
        '"${lines.first}")',
      );
    }
    return;
  }

  // pwsh multi-command step.
  if (!lines.contains(r"$ErrorActionPreference = 'Stop'")) {
    violations.add(
      '$wfName: job "$jobName" step "$stepName" is a multi-command pwsh step '
      "that must set \$ErrorActionPreference = 'Stop'",
    );
  }
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    // Native executables (git, dart, npm) fail the step silently unless their
    // exit code is checked explicitly; cmdlets throw under Stop. Lines
    // starting with `$var =` may assign the output of a native command.
    final nextLine = (i + 1 < lines.length) ? lines[i + 1] : '';
    final hasExitCheck = RegExp(
      r'^if\s*\(\s*\$LASTEXITCODE\s*-ne\s*0\s*\)\s*\{\s*exit\s+\$LASTEXITCODE\s*\}$',
    ).hasMatch(nextLine);
    final isNativeCommand = RegExp(
      r'^(git|dart|npm|node|flutter)\b',
    ).hasMatch(line);
    if (isNativeCommand && !hasExitCheck) {
      violations.add(
        '$wfName: job "$jobName" step "$stepName" runs native command "$line" '
        r'without a following "if ($LASTEXITCODE -ne 0) '
        r'{ exit $LASTEXITCODE }" check (fail-open)',
      );
    }
  }
}

/// Heuristic: a body whose commands use bash builtins/POSIX syntax
/// (`echo`, `test`, `mkdir -p`, `$(...)`, `if [`) is a bash step.
bool _looksLikeBashBody(List<String> lines) {
  final bashMarkers = RegExp(
    r'^(echo |test |mkdir |cp |rm |cd |printf |if \[|for |while |\w+=|gh )',
  );
  return lines.any(bashMarkers.hasMatch);
}

String _basename(String filePath) {
  final normalized = filePath.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash >= 0 ? normalized.substring(slash + 1) : normalized;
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
      'Workflow guard passed: 0 violations (YAML syntax + fail-closed shell '
      'discipline + job timeouts + release tag concurrency verified).',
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
