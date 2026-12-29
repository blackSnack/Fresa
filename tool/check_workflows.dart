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
