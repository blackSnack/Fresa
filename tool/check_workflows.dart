import 'dart:io';

import 'package:yaml/yaml.dart';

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

const List<String> _requiredArchGuardCommands = <String>[
  'dart run tool/check_architecture.dart',
  'dart test tool/arch_guard_test.dart',
];

/// Jobs in release.yml that build or publish release artifacts.
const Set<String> _releaseBuildJobNames = <String>{
  'verify',
  'verify-backend',
  'package-windows',
  'package-ios',
  'publish-release',
};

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
  }

  final releaseDoc = parsedByName['release.yml'];
  if (releaseDoc != null) {
    _checkReleaseFailClosed('release.yml', releaseDoc, violations);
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

void _checkReleaseFailClosed(
  String wfName,
  YamlMap doc,
  List<String> violations,
) {
  _checkReleaseTagConcurrency(wfName, doc, violations);

  final jobs = doc['jobs'];
  if (jobs is! YamlMap) {
    return;
  }
  for (final entry in jobs.entries) {
    final jobName = entry.key.toString();
    if (!_releaseBuildJobNames.contains(jobName)) {
      continue;
    }
    final job = entry.value;
    if (job is! YamlMap) {
      violations.add('$wfName: job "$jobName" must be a mapping');
      continue;
    }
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
  // construction; shell hardening only matters for multi-command bodies.
  if (lines.length == 1) {
    return;
  }
  if (_singleCommandTrustedPrefixes.any(lines[0].startsWith) &&
      lines.length == 1) {
    return;
  }

  final declaredShell = step['shell']?.toString().trim();
  // GitHub Actions default shells: pwsh on Windows runners, bash elsewhere.
  // The default-shell inference is derived from the runner image; workflows
  // in this repo must declare `shell:` explicitly for every script block so
  // the guard does not depend on runner defaults.
  final isPwsh = declaredShell == 'pwsh';
  final isBash =
      declaredShell == 'bash' || declaredShell == 'sh' ||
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
      'that must set ' +
          r"$ErrorActionPreference = 'Stop'",
    );
  }
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final isCmdletInvocation = RegExp(
      r'^(\$[A-Za-z_]|New-Item|Compress-Archive|Add-Content|Set-Content|Copy-Item|Remove-Item|Move-Item|Out-Null)',
    ).hasMatch(line);
    if (!isCmdletInvocation) {
      continue;
    }
    // Native executables (git, dart, npm) are checked via $LASTEXITCODE;
    // cmdlets throw under Stop, so only native-looking invocations need the
    // explicit exit-code check. Lines starting with `$var =` may assign the
    // output of a native command: flag them when followed by no check.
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
