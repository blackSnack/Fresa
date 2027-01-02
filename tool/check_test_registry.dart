import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Auditable static contract checker for `tool/ci/test_registry.json`, reusing
/// the real `package:yaml` AST (`parsedByName`) already loaded by
/// `tool/check_workflows.dart`.
///
/// Explicit scope boundary:
/// - Verifies static registration, PR trigger coverage, enabled job/step
///   invocation wiring, and canonical `ci_suite_runner_test.dart` bindings.
/// - Does NOT prove arbitrary shell semantics or replace runtime execution
///   evidence (actual execution proof comes from each dedicated workflow's
///   runtime logs/artifacts/assertions and `e2e_evidence.py`).
const String testRegistryRelPath = 'tool/ci/test_registry.json';
const String canonicalUnifiedRunnerRelPath =
    'apps/echo_app/integration_test/ci_suite_runner_test.dart';

const Set<String> frozenLegacyIntegrationTests = <String>{
  'apps/echo_app/integration_test/stage257_followup_qa_test.dart',
  'apps/echo_app/integration_test/stage257_windows_live_qa_test.dart',
};

const Set<String> frozenLegacyOfflineTools = <String>{
  'tool/base_en_lexicon/build_base_en_lexicon.py',
};

const Set<String> _nonExecVerbs = <String>{
  'echo',
  'printf',
  'write-output',
  'write-host',
  'write-information',
  'cat',
  'true',
  'false',
  ':',
  'rem',
  'export',
  'set',
};

const Set<String> _pythonRunners = <String>{
  'python',
  'python3',
  'py',
  r'$smb_py',
  r'${smb_py}',
  r'$python',
  r'${python}',
  r'$rehearsal_python',
  r'${rehearsal_python}',
};

const Set<String> _shellRunners = <String>{
  'bash',
  'sh',
  'pwsh',
  'powershell',
};

final RegExp _disabledIfRe = RegExp(
  r'^\s*(?:\$\{\{\s*)?(?:false|0)(?:\s*&&.*?)?(?:\s*\}\})?\s*$',
  caseSensitive: false,
);

final RegExp _heredocRe = RegExp(r'''<<-?\s*(['"]?)([A-Za-z_][A-Za-z0-9_]*)\1''');

/// Returns true when the repository has a registry file or any governed
/// integration test / standalone tool Python script (so minimal 2-file workflow
/// fixtures in `check_workflows_test.dart` without those directories stay valid,
/// while deleting `test_registry.json` in a real repo still fails closed).
bool shouldAuditTestRegistry(Directory repoRoot) {
  if (File(_joinOs(repoRoot.path, testRegistryRelPath)).existsSync()) {
    return true;
  }
  final intDir = Directory(
    _joinOs(repoRoot.path, 'apps/echo_app/integration_test'),
  );
  if (intDir.existsSync() &&
      intDir
          .listSync(recursive: true)
          .whereType<File>()
          .any((f) => f.path.endsWith('.dart'))) {
    return true;
  }
  final pyRoots = _discoverPythonTestRoots(repoRoot);
  if (_discoverStandaloneToolPy(repoRoot, pyRoots).isNotEmpty) {
    return true;
  }
  return false;
}

/// Validates `tool/ci/test_registry.json` against disk files and the real
/// `package:yaml` workflow documents already parsed by `check_workflows.dart`.
void checkTestRegistryContracts(
  Directory repoRoot,
  Map<String, YamlMap> parsedWorkflowsByName,
  List<String> violations,
) {
  final regFile = File(_joinOs(repoRoot.path, testRegistryRelPath));
  if (!regFile.existsSync()) {
    violations.add('missing required registry file: $testRegistryRelPath');
    return;
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(regFile.readAsStringSync());
  } on Object catch (e) {
    violations.add('$testRegistryRelPath: invalid JSON: $e');
    return;
  }
  if (decoded is! Map<String, dynamic> || decoded['schema_version'] != 1) {
    violations.add('$testRegistryRelPath: invalid or unsupported schema_version');
    return;
  }

  final intRegRaw = decoded['integration_tests'];
  final pyRegRaw = decoded['tool_python_scripts'];
  final intReg = intRegRaw is Map<String, dynamic>
      ? intRegRaw
      : <String, dynamic>{};
  final pyReg = pyRegRaw is Map<String, dynamic>
      ? pyRegRaw
      : <String, dynamic>{};

  final pythonTestRoots = _discoverPythonTestRoots(repoRoot);
  final dartPkgRoots = _discoverDartPackageRoots(repoRoot);

  // 1. Audit apps/echo_app/integration_test/*.dart (disk vs registry).
  final diskInt = _discoverIntegrationTests(repoRoot);
  final regIntKeys = intReg.keys.map(_normRel).toSet();

  for (final stale in regIntKeys.difference(diskInt).toList()..sort()) {
    violations.add(
      '$stale: registered in $testRegistryRelPath but file missing on disk',
    );
  }

  for (final rel in diskInt.toList()..sort()) {
    final entry = intReg[rel];
    if (entry is! Map<String, dynamic>) {
      violations.add(
        '$rel: unregistered integration_test (must be explicitly registered in '
        '$testRegistryRelPath; auto-discovery bypass is forbidden)',
      );
      continue;
    }
    _checkIntegrationTestEntry(
      repoRoot,
      parsedWorkflowsByName,
      rel,
      entry,
      violations,
    );
  }

  // 2. Audit standalone tool/**/*.py outside discovered python_test_roots.
  final diskPy = _discoverStandaloneToolPy(repoRoot, pythonTestRoots);
  final regPyKeys = pyReg.keys.map(_normRel).toSet();

  for (final stale in regPyKeys.difference(diskPy).toList()..sort()) {
    violations.add(
      '$stale: registered in $testRegistryRelPath but file missing on disk',
    );
  }

  for (final rel in diskPy.toList()..sort()) {
    final entry = pyReg[rel];
    if (entry is! Map<String, dynamic>) {
      violations.add(
        '$rel: unregistered standalone tool/**/*.py (must be explicitly '
        'registered in $testRegistryRelPath with owner_module and verified '
        'invoked_by)',
      );
      continue;
    }
    _checkPythonScriptEntry(
      repoRoot,
      parsedWorkflowsByName,
      pythonTestRoots,
      dartPkgRoots,
      rel,
      entry,
      violations,
    );
  }
}

void _checkIntegrationTestEntry(
  Directory repoRoot,
  Map<String, YamlMap> parsedWorkflowsByName,
  String rel,
  Map<String, dynamic> entry,
  List<String> violations,
) {
  final kind = (entry['kind'] ?? '').toString().trim();
  switch (kind) {
    case 'ci_ios_unified_runner':
      if (rel != canonicalUnifiedRunnerRelPath) {
        violations.add(
          '$rel: ci_ios_unified_runner is restricted to canonical '
          '$canonicalUnifiedRunnerRelPath',
        );
      }
      return;
    case 'ci_ios_suite':
      final suite = (entry['suite'] ?? '').toString().trim();
      if (suite.isEmpty) {
        violations.add('$rel: ci_ios_suite entry missing non-empty "suite"');
        return;
      }
      _checkUnifiedRunnerSuiteWiring(repoRoot, rel, suite, violations);
      return;
    case 'legacy_manual_qa':
      if (!frozenLegacyIntegrationTests.contains(rel)) {
        violations.add(
          '$rel: legacy_manual_qa is frozen to pre-registry baseline; new '
          'integration tests cannot use it',
        );
      }
      return;
    case 'dedicated_workflow':
      final wfRel = _normRel((entry['workflow'] ?? '').toString());
      final jobId = (entry['job'] ?? '').toString().trim();
      if (wfRel.isEmpty) {
        violations.add('$rel: dedicated_workflow entry missing "workflow"');
        return;
      }
      final wfName = _workflowBasename(wfRel);
      final doc = wfName == null ? null : parsedWorkflowsByName[wfName];
      if (doc == null) {
        violations.add('$rel: declared workflow not found: $wfRel');
        return;
      }
      if (!_workflowTriggersPullRequestFor(doc, rel)) {
        violations.add(
          '$rel: declared workflow $wfRel does not trigger on pull_request '
          'for $rel',
        );
        return;
      }
      final jobs = doc['jobs'];
      if (jobs is! YamlMap) {
        violations.add('$rel: workflow $wfRel has no jobs mapping');
        return;
      }
      final candidateJobs = <MapEntry<String, YamlMap>>[];
      if (jobId.isNotEmpty) {
        final j = jobs[jobId];
        if (j is! YamlMap) {
          violations.add('$rel: declared job "$jobId" not found in $wfRel');
          return;
        }
        candidateJobs.add(MapEntry(jobId, j));
      } else {
        for (final kv in jobs.entries) {
          if (kv.value is YamlMap) {
            candidateJobs.add(MapEntry(kv.key.toString(), kv.value as YamlMap));
          }
        }
      }
      var disabledSeen = false;
      for (final kv in candidateJobs) {
        if (_isDisabledIf(kv.value['if'])) {
          disabledSeen = true;
          continue;
        }
        if (_jobExecutesIntegrationTest(kv.value, rel)) {
          return;
        }
      }
      if (disabledSeen && jobId.isNotEmpty) {
        violations.add('$rel: declared job "$jobId" in $wfRel is disabled');
      } else {
        violations.add(
          '$rel: no enabled executable job in $wfRel'
          '${jobId.isNotEmpty ? ' (job "$jobId")' : ''} actually executes $rel '
          '(comments/echo/build-only/wrong-working-dir do not count)',
        );
      }
      return;
    default:
      violations.add('$rel: unknown integration_tests kind "$kind"');
  }
}

void _checkUnifiedRunnerSuiteWiring(
  Directory repoRoot,
  String targetRel,
  String suite,
  List<String> violations,
) {
  final runnerFile = File(_joinOs(repoRoot.path, canonicalUnifiedRunnerRelPath));
  if (!runnerFile.existsSync()) {
    violations.add(
      '$targetRel: missing canonical runner $canonicalUnifiedRunnerRelPath',
    );
    return;
  }
  final lines = runnerFile.readAsLinesSync();
  final targetBasename = p.posix.basename(targetRel);

  // 1. Find non-comment `import '<basename>' as <alias>;`
  final importRe = RegExp(
    "^\\s*import\\s+['\"]${RegExp.escape(targetBasename)}['\"]\\s+as\\s+"
    r'([A-Za-z_][A-Za-z0-9_]*)\s*;',
  );
  String? alias;
  for (final raw in lines) {
    final trimmed = _stripLineComment(raw, '//');
    final m = importRe.firstMatch(trimmed);
    if (m != null) {
      alias = m.group(1);
      break;
    }
  }
  if (alias == null) {
    violations.add(
      '$targetRel: ci_ios_suite "$suite" is not imported by '
      '$canonicalUnifiedRunnerRelPath (expected import \'$targetBasename\' as <alias>;)',
    );
    return;
  }

  // 2. Verify `case '<suite>':` invokes `<alias>.main()` before next case/default.
  final caseRe = RegExp("^\\s*case\\s+['\"]${RegExp.escape(suite)}['\"]\\s*:");
  final nextBranchRe = RegExp(r'^\s*(?:case\s+|default\s*:|\})');
  final callRe = RegExp('\\b${RegExp.escape(alias)}\\.main\\s*\\(');
  var inSuiteCase = false;
  var sawCase = false;
  for (final raw in lines) {
    final line = _stripLineComment(raw, '//');
    if (caseRe.hasMatch(line)) {
      inSuiteCase = true;
      sawCase = true;
      if (callRe.hasMatch(line)) {
        return;
      }
      continue;
    }
    if (inSuiteCase) {
      if (callRe.hasMatch(line)) {
        return;
      }
      if (nextBranchRe.hasMatch(line)) {
        inSuiteCase = false;
      }
    }
  }
  if (!sawCase) {
    violations.add(
      '$targetRel: ci_ios_suite "$suite" has no case \'$suite\': in '
      '$canonicalUnifiedRunnerRelPath',
    );
  } else {
    violations.add(
      '$targetRel: case \'$suite\': in $canonicalUnifiedRunnerRelPath does not '
      'call $alias.main()',
    );
  }
}

void _checkPythonScriptEntry(
  Directory repoRoot,
  Map<String, YamlMap> parsedWorkflowsByName,
  Set<String> pythonTestRoots,
  Set<String> dartPkgRoots,
  String rel,
  Map<String, dynamic> entry,
  List<String> violations,
) {
  final kind = (entry['kind'] ?? '').toString().trim();
  final owner = (entry['owner_module'] ?? '').toString().trim();
  if (owner.isEmpty) {
    violations.add('$rel: registry entry missing non-empty owner_module');
  }
  if (kind == 'legacy_offline_tool') {
    if (!frozenLegacyOfflineTools.contains(rel)) {
      violations.add(
        '$rel: legacy_offline_tool is frozen to pre-registry baseline; new '
        'scripts cannot use it',
      );
    }
    return;
  }

  final inv = entry['invoked_by'];
  if (inv is! Map<String, dynamic> ||
      ((inv['workflow'] ?? '').toString().trim().isEmpty &&
          (inv['test_file'] ?? '').toString().trim().isEmpty)) {
    violations.add(
      '$rel: registry entry must declare invoked_by.workflow or '
      'invoked_by.test_file',
    );
    return;
  }

  final wfRel = _normRel((inv['workflow'] ?? '').toString());
  if (wfRel.isNotEmpty) {
    final jobId = (inv['job'] ?? '').toString().trim();
    final viaScript = _normRel((inv['script'] ?? '').toString());
    final wfName = _workflowBasename(wfRel);
    final doc = wfName == null ? null : parsedWorkflowsByName[wfName];
    if (doc == null) {
      violations.add('$rel: invoked_by.workflow not found: $wfRel');
    } else {
      final isRehearsal =
          wfRel == '.github/workflows/ci-integration-rehearsal.yml';
      if (!isRehearsal && !_workflowTriggersPullRequestFor(doc, rel)) {
        violations.add(
          '$rel: invoked_by.workflow $wfRel does not trigger on pull_request '
          'for $rel',
        );
      } else {
        final jobs = doc['jobs'];
        if (jobs is! YamlMap) {
          violations.add('$rel: invoked_by.workflow $wfRel has no jobs');
        } else {
          final candidateJobs = <YamlMap>[];
          if (jobId.isNotEmpty) {
            final j = jobs[jobId];
            if (j is! YamlMap) {
              violations.add('$rel: invoked_by.job "$jobId" not found in $wfRel');
            } else {
              candidateJobs.add(j);
            }
          } else {
            for (final v in jobs.values) {
              if (v is YamlMap) candidateJobs.add(v);
            }
          }
          if (viaScript.isNotEmpty) {
            final scriptFile = File(_joinOs(repoRoot.path, viaScript));
            if (!scriptFile.existsSync()) {
              violations.add('$rel: invoked_by.script not found: $viaScript');
            } else {
              final wfRunsScript = candidateJobs.any(
                (j) => !_isDisabledIf(j['if']) && _jobExecutesShellScript(j, viaScript),
              );
              if (!wfRunsScript) {
                violations.add(
                  '$rel: no enabled step in $wfRel actually executes $viaScript',
                );
              } else if (!_commandsExecutePythonScript(
                scriptFile.readAsStringSync(),
                '',
                rel,
              )) {
                violations.add('$rel: $viaScript does not actually execute $rel');
              }
            }
          } else if (candidateJobs.isNotEmpty) {
            final wfRunsPy = candidateJobs.any(
              (j) => !_isDisabledIf(j['if']) && _jobExecutesPythonScript(j, rel),
            );
            if (!wfRunsPy) {
              violations.add(
                '$rel: no enabled executable step in $wfRel actually runs $rel '
                '(comments/echo/py_compile-only/wrong-working-dir do not count)',
              );
            }
          }
        }
      }
    }
  }

  final tfRel = _normRel((inv['test_file'] ?? '').toString());
  if (tfRel.isNotEmpty) {
    final tfFile = File(_joinOs(repoRoot.path, tfRel));
    if (!tfFile.existsSync()) {
      violations.add('$rel: invoked_by.test_file not found: $tfRel');
    } else {
      final inPyRoot = pythonTestRoots.any(
        (r) => tfRel.startsWith('$r/tests/') && tfRel.endsWith('.py'),
      );
      final inDartPkg = dartPkgRoots.any(
        (r) => tfRel.startsWith('$r/test/') && tfRel.endsWith('_test.dart'),
      );
      if (!inPyRoot && !inDartPkg) {
        violations.add(
          '$rel: invoked_by.test_file $tfRel does not belong to an executable '
          'Python or Dart test suite',
        );
      } else {
        final base = p.posix.basename(rel);
        final stem = p.posix.basenameWithoutExtension(rel);
        final commentPrefix = tfRel.endsWith('.py') ? '#' : '//';
        final codeBody = tfFile
            .readAsLinesSync()
            .map((ln) => _stripLineComment(ln, commentPrefix))
            .join('\n');
        if (!codeBody.contains(base) && !codeBody.contains(stem)) {
          violations.add(
            '$rel: invoked_by.test_file $tfRel does not reference $base/$stem '
            'in non-comment code',
          );
        }
      }
    }
  }
}

bool _isDisabledIf(Object? expr) {
  if (expr == null) return false;
  if (expr is bool) return !expr;
  if (expr is num) return expr == 0;
  return _disabledIfRe.hasMatch(_unquote(expr.toString()));
}

bool _workflowTriggersPullRequestFor(YamlMap doc, String targetRel) {
  // In YAML 1.1 (`package:yaml`), unquoted `on:` parses as boolean `true`.
  final onVal = doc.containsKey('on') ? doc['on'] : doc[true];
  if (onVal == null) return false;
  final target = _normRel(targetRel);

  if (onVal is String) {
    return onVal.trim() == 'pull_request';
  }
  if (onVal is YamlList) {
    return onVal.any((e) => e?.toString().trim() == 'pull_request');
  }
  if (onVal is YamlMap) {
    if (!onVal.containsKey('pull_request')) return false;
    final prVal = onVal['pull_request'];
    if (prVal == null) return true;
    if (prVal is! YamlMap) return true;

    final ignoreRaw = prVal['paths-ignore'];
    if (ignoreRaw is YamlList) {
      for (final pat in ignoreRaw) {
        if (_matchGhPathGlob(target, pat.toString())) return false;
      }
    }
    final pathsRaw = prVal['paths'];
    if (pathsRaw == null) return true;
    if (pathsRaw is YamlList) {
      return pathsRaw.any((pat) => _matchGhPathGlob(target, pat.toString()));
    }
    return false;
  }
  return false;
}

bool _matchGhPathGlob(String relPath, String rawPattern) {
  final pat = _normRel(_unquote(rawPattern));
  if (pat.isEmpty || pat.startsWith('!')) return false;
  if (pat == relPath) return true;
  if (pat.endsWith('/**')) {
    final prefix = pat.substring(0, pat.length - 3);
    return relPath == prefix || relPath.startsWith('$prefix/');
  }
  final buf = StringBuffer('^');
  var i = 0;
  while (i < pat.length) {
    if (i + 1 < pat.length && pat[i] == '*' && pat[i + 1] == '*') {
      if (i + 2 < pat.length && pat[i + 2] == '/') {
        buf.write('(?:.*/)?');
        i += 3;
      } else {
        buf.write('.*');
        i += 2;
      }
    } else if (pat[i] == '*') {
      buf.write('[^/]*');
      i += 1;
    } else if (pat[i] == '?') {
      buf.write('[^/]');
      i += 1;
    } else {
      buf.write(RegExp.escape(pat[i]));
      i += 1;
    }
  }
  buf.write(r'$');
  return RegExp(buf.toString()).hasMatch(relPath);
}

String _jobDefaultWorkingDir(YamlMap job) {
  final defaults = job['defaults'];
  if (defaults is YamlMap) {
    final run = defaults['run'];
    if (run is YamlMap && run['working-directory'] != null) {
      return _normRel(run['working-directory'].toString());
    }
  }
  return '';
}

bool _jobExecutesIntegrationTest(YamlMap job, String targetRel) {
  final steps = job['steps'];
  if (steps is! YamlList) return false;
  final jobCwd = _jobDefaultWorkingDir(job);
  var sawBuildTarget = false;
  var sawRuntimeExec = false;
  for (final item in steps) {
    if (item is! YamlMap || _isDisabledIf(item['if'])) continue;
    final run = item['run']?.toString() ?? '';
    if (run.trim().isEmpty) continue;
    final stepCwd = item['working-directory'] != null
        ? _normRel(item['working-directory'].toString())
        : jobCwd;
    final action = _classifyRunIntegrationAction(run, stepCwd, targetRel);
    if (action == 'direct_run') return true;
    if (action == 'build_target') sawBuildTarget = true;
    if (_runHasRuntimeTestExecution(run)) sawRuntimeExec = true;
  }
  return sawBuildTarget && sawRuntimeExec;
}

bool _jobExecutesPythonScript(YamlMap job, String scriptRel) {
  final steps = job['steps'];
  if (steps is! YamlList) return false;
  final jobCwd = _jobDefaultWorkingDir(job);
  for (final item in steps) {
    if (item is! YamlMap || _isDisabledIf(item['if'])) continue;
    final run = item['run']?.toString() ?? '';
    if (run.trim().isEmpty) continue;
    final stepCwd = item['working-directory'] != null
        ? _normRel(item['working-directory'].toString())
        : jobCwd;
    if (_commandsExecutePythonScript(run, stepCwd, scriptRel)) return true;
  }
  return false;
}

bool _jobExecutesShellScript(YamlMap job, String scriptRel) {
  final steps = job['steps'];
  if (steps is! YamlList) return false;
  final jobCwd = _jobDefaultWorkingDir(job);
  final target = _normRel(scriptRel);
  for (final item in steps) {
    if (item is! YamlMap || _isDisabledIf(item['if'])) continue;
    final run = item['run']?.toString() ?? '';
    if (run.trim().isEmpty) continue;
    final stepCwd = item['working-directory'] != null
        ? _normRel(item['working-directory'].toString())
        : jobCwd;
    for (final cmd in _collapseShellCommands(run)) {
      final toks = _unwrapPrefix(cmd.tokens);
      if (toks.isEmpty) continue;
      final verb = p.posix.basename(toks.first.replaceAll('\\', '/')).toLowerCase();
      if (_nonExecVerbs.contains(verb)) continue;
      final effCwd = cmd.cwd.isNotEmpty ? _applyCd(stepCwd, cmd.cwd) : stepCwd;
      if (_shellRunners.contains(verb)) {
        final flags = toks.skip(1).take(2).toList();
        if (flags.contains('-n') || flags.contains('-c')) continue;
        for (final tok in toks.skip(1)) {
          if (tok.startsWith('-')) continue;
          if (_normalizeCmdPathToken(tok, effCwd) == target) return true;
          break;
        }
      } else if (_normalizeCmdPathToken(toks.first, effCwd) == target) {
        return true;
      }
    }
  }
  return false;
}

String? _classifyRunIntegrationAction(
  String runScript,
  String baseCwd,
  String targetRel,
) {
  final target = _normRel(targetRel);
  String? matchedKind;
  for (final cmd in _collapseShellCommands(runScript)) {
    final toks = _unwrapPrefix(cmd.tokens);
    if (toks.isEmpty) continue;
    final verb = p.posix.basename(toks.first.replaceAll('\\', '/')).toLowerCase();
    if (_nonExecVerbs.contains(verb)) continue;
    final effCwd = cmd.cwd.isNotEmpty ? _applyCd(baseCwd, cmd.cwd) : baseCwd;
    final subcmd = toks.length >= 2 ? toks[1].toLowerCase() : '';

    final isDirectFlutter =
        (verb == 'flutter' || verb == 'dart') &&
        (subcmd == 'test' || subcmd == 'drive');
    final isFlutterBuild = verb == 'flutter' && subcmd == 'build';
    final isPythonDriver =
        _pythonRunners.contains(verb) &&
        toks.skip(1).take(3).any((t) {
          final b = p.posix.basename(t.replaceAll('\\', '/')).toLowerCase();
          return b == 'ios_sim_drive.py' ||
              b == 'ios_sim_springboard_lifecycle.py';
        });
    if (!isDirectFlutter && !isFlutterBuild && !isPythonDriver) continue;

    for (var idx = 1; idx < toks.length; idx++) {
      final tok = toks[idx];
      var hit = _normalizeCmdPathToken(tok, effCwd) == target;
      if (!hit && isPythonDriver && idx >= 2 && toks[idx - 1] == '--target') {
        hit = _normalizeCmdPathToken(tok, 'apps/echo_app') == target;
      }
      if (!hit && isPythonDriver && tok.startsWith('--target=')) {
        hit = _normalizeCmdPathToken(tok, 'apps/echo_app') == target;
      }
      if (hit) {
        if (isDirectFlutter || isPythonDriver) return 'direct_run';
        matchedKind = 'build_target';
      }
    }
  }
  return matchedKind;
}

bool _runHasRuntimeTestExecution(String runScript) {
  for (final cmd in _collapseShellCommands(runScript)) {
    final toks = _unwrapPrefix(cmd.tokens);
    if (toks.isEmpty) continue;
    final verb = p.posix.basename(toks.first.replaceAll('\\', '/')).toLowerCase();
    if (_nonExecVerbs.contains(verb)) continue;
    final low = toks.map((t) => t.toLowerCase()).toList();
    if ((verb == 'flutter' || verb == 'dart') &&
        low.length >= 2 &&
        (low[1] == 'test' || low[1] == 'drive')) {
      return true;
    }
    if (_pythonRunners.contains(verb) &&
        toks.skip(1).take(3).any((t) {
          final b = p.posix.basename(t.replaceAll('\\', '/')).toLowerCase();
          return b == 'ios_sim_drive.py' ||
              b == 'ios_sim_springboard_lifecycle.py';
        })) {
      return true;
    }
    if (verb == 'xcodebuild' &&
        low.skip(1).any((t) => t == 'test' || t == 'test-without-building')) {
      return true;
    }
    if (verb == 'xcrun' &&
        low.length >= 3 &&
        low[1] == 'simctl' &&
        low[2] == 'launch') {
      return true;
    }
  }
  return false;
}

bool _commandsExecutePythonScript(
  String scriptText,
  String baseCwd,
  String scriptRel,
) {
  final target = _normRel(scriptRel);
  for (final cmd in _collapseShellCommands(scriptText)) {
    final toks = _unwrapPrefix(cmd.tokens);
    if (toks.isEmpty) continue;
    final verb = p.posix.basename(toks.first.replaceAll('\\', '/')).toLowerCase();
    if (_nonExecVerbs.contains(verb) || !_pythonRunners.contains(verb)) {
      continue;
    }
    final effCwd = cmd.cwd.isNotEmpty ? _applyCd(baseCwd, cmd.cwd) : baseCwd;
    for (final tok in toks.skip(1)) {
      if (tok == '-m' || tok == '-c') break;
      if (tok.startsWith('-')) continue;
      if (_normalizeCmdPathToken(tok, effCwd) == target) return true;
      break;
    }
  }
  return false;
}

List<String> _unwrapPrefix(List<String> tokens) {
  var toks = List<String>.from(tokens);
  while (toks.isNotEmpty && (toks.first == '(' || toks.first == '{')) {
    toks = toks.sublist(1);
  }
  // Strictly unwrap PowerShell call-operator prefixes (`& cmd` and `$var = & cmd`).
  // Quoted `'&'`, plain `$var = "..."`, `echo`, and `if ($false)` are NOT unwrapped.
  final pwshVarRe = RegExp(r'^\$[A-Za-z_][A-Za-z0-9_]*$');
  if (toks.length >= 4 &&
      pwshVarRe.hasMatch(toks[0]) &&
      toks[1] == '=' &&
      toks[2] == '&') {
    toks = toks.sublist(3);
  } else if (toks.length >= 2 && toks.first == '&') {
    toks = toks.sublist(1);
  }
  final envRe = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*=');
  while (toks.isNotEmpty && envRe.hasMatch(toks.first)) {
    toks = toks.sublist(1);
  }
  while (toks.isNotEmpty &&
      const <String>{'sudo', 'env', 'command', 'time'}.contains(
        toks.first.toLowerCase(),
      )) {
    toks = toks.sublist(1);
    while (toks.isNotEmpty && toks.first.startsWith('-')) {
      toks = toks.sublist(1);
    }
    while (toks.isNotEmpty && envRe.hasMatch(toks.first)) {
      toks = toks.sublist(1);
    }
  }
  final dashIdx = toks.indexOf('--');
  if (dashIdx >= 0 && dashIdx + 1 < toks.length) {
    final wrappedVerb = p.posix
        .basename(toks[dashIdx + 1].replaceAll('\\', '/'))
        .toLowerCase();
    if (wrappedVerb == 'flutter' ||
        wrappedVerb == 'dart' ||
        wrappedVerb == 'xcodebuild' ||
        wrappedVerb == 'xcrun' ||
        _pythonRunners.contains(wrappedVerb) ||
        _shellRunners.contains(wrappedVerb)) {
      toks = toks.sublist(dashIdx + 1);
    }
  }
  return toks;
}

class _ShellCmd {
  const _ShellCmd(this.cwd, this.tokens);
  final String cwd;
  final List<String> tokens;
}

List<_ShellCmd> _collapseShellCommands(String script) {
  final logicalLines = <String>[];
  var acc = '';
  String? heredocDelim;
  for (final raw in const LineSplitter().convert(script)) {
    if (heredocDelim != null) {
      if (raw.trim() == heredocDelim) heredocDelim = null;
      continue;
    }
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) {
      if (acc.isNotEmpty) {
        logicalLines.add(acc);
        acc = '';
      }
      continue;
    }
    var cleaned = _stripLineComment(raw, '#').trim();
    final hm = _heredocRe.firstMatch(cleaned);
    if (hm != null) {
      heredocDelim = hm.group(2);
      cleaned = cleaned.substring(0, hm.start).trimRight();
    }
    if (cleaned.endsWith(r'\') || cleaned.endsWith('`')) {
      acc += '${cleaned.substring(0, cleaned.length - 1)} ';
    } else {
      acc += cleaned;
      logicalLines.add(acc);
      acc = '';
    }
  }
  if (acc.isNotEmpty) logicalLines.add(acc);

  final out = <_ShellCmd>[];
  var cwd = '';
  final stack = <String>[];
  for (final line in logicalLines) {
    var skipAfterFalseAnd = false;
    for (final item in _splitShellChain(line)) {
      if (skipAfterFalseAnd) {
        skipAfterFalseAnd = item.nextOp == '&&';
        continue;
      }
      final s = item.seg.trim();
      if (s.isEmpty || s.startsWith('#')) continue;
      final toks = _tokenizeShell(s);
      if (toks.isEmpty) continue;
      final verb = toks.first.toLowerCase();
      if (toks.length == 1 &&
          (verb == 'false' || verb == r'$false') &&
          item.nextOp == '&&') {
        skipAfterFalseAnd = true;
        continue;
      }
      if ((verb == 'cd' || verb == 'set-location' || verb == 'sl') &&
          toks.length >= 2) {
        cwd = _applyCd(cwd, toks[1]);
        continue;
      }
      if ((verb == 'pushd' || verb == 'push-location') && toks.length >= 2) {
        stack.add(cwd);
        cwd = _applyCd(cwd, toks[1]);
        continue;
      }
      if (verb == 'popd' || verb == 'pop-location') {
        cwd = stack.isNotEmpty ? stack.removeLast() : '';
        continue;
      }
      out.add(_ShellCmd(cwd, toks));
    }
  }
  return out;
}

List<({String seg, String? nextOp})> _splitShellChain(String line) {
  final out = <({String seg, String? nextOp})>[];
  final buf = StringBuffer();
  var inSingle = false;
  var inDouble = false;
  var i = 0;
  while (i < line.length) {
    final ch = line[i];
    if (ch == "'" && !inDouble) {
      inSingle = !inSingle;
      buf.write(ch);
      i++;
    } else if (ch == '"' && !inSingle) {
      inDouble = !inDouble;
      buf.write(ch);
      i++;
    } else if (!inSingle && !inDouble) {
      final pair = i + 1 < line.length ? line.substring(i, i + 2) : '';
      if (pair == '&&' || pair == '||') {
        out.add((seg: buf.toString(), nextOp: pair));
        buf.clear();
        i += 2;
      } else if (ch == ';' || ch == '|') {
        out.add((seg: buf.toString(), nextOp: ch));
        buf.clear();
        i++;
      } else {
        buf.write(ch);
        i++;
      }
    } else {
      buf.write(ch);
      i++;
    }
  }
  if (buf.isNotEmpty) out.add((seg: buf.toString(), nextOp: null));
  return out;
}

List<String> _tokenizeShell(String seg) {
  final out = <String>[];
  final buf = StringBuffer();
  var inSingle = false;
  var inDouble = false;
  var hadQuotes = false;
  void flush() {
    if (buf.isNotEmpty) {
      final val = buf.toString();
      // Keep quoted '&' distinct from unquoted PowerShell call operator `&`.
      out.add(hadQuotes && val == '&' ? "'&'" : val);
      buf.clear();
      hadQuotes = false;
    }
  }

  for (var i = 0; i < seg.length; i++) {
    final ch = seg[i];
    if (ch == "'" && !inDouble) {
      inSingle = !inSingle;
      hadQuotes = true;
    } else if (ch == '"' && !inSingle) {
      inDouble = !inDouble;
      hadQuotes = true;
    } else if (!inSingle && !inDouble && (ch == ' ' || ch == '\t')) {
      flush();
    } else {
      buf.write(ch);
    }
  }
  flush();
  return out;
}

String _applyCd(String currentCwd, String rawTarget) {
  var t = _unquote(rawTarget).replaceAll('\\', '/');
  var base = currentCwd;
  for (final pref in const <String>[
    r'$GITHUB_WORKSPACE/',
    r'${GITHUB_WORKSPACE}/',
    r'$env:GITHUB_WORKSPACE/',
    r'$REPO_ROOT/',
    r'${REPO_ROOT}/',
  ]) {
    if (t.startsWith(pref)) {
      t = t.substring(pref.length);
      base = '';
      break;
    }
  }
  if (t.startsWith('/')) return '';
  final joined = p.posix.normalize(base.isEmpty ? t : p.posix.join(base, t));
  if (joined == '.' || joined.isEmpty) return '';
  return joined.replaceFirst(RegExp('^/+'), '');
}

String _normalizeCmdPathToken(String rawTok, String cwd) {
  var tok = _unquote(rawTok).replaceAll('\\', '/');
  if (tok.startsWith('--') && tok.contains('=')) {
    tok = tok.substring(tok.indexOf('=') + 1);
  }
  tok = _unquote(tok);
  for (final pref in const <String>[
    r'$GITHUB_WORKSPACE/',
    r'${GITHUB_WORKSPACE}/',
    r'$env:GITHUB_WORKSPACE/',
    r'$REPO_ROOT/',
    r'${REPO_ROOT}/',
  ]) {
    if (tok.startsWith(pref)) {
      return _normRel(tok.substring(pref.length));
    }
  }
  if (tok.startsWith('/') || (tok.length >= 2 && tok[1] == ':')) return '';
  final joined = p.posix.normalize(cwd.isEmpty ? tok : p.posix.join(cwd, tok));
  if (joined.startsWith('..')) return '';
  return _normRel(joined);
}

String _stripLineComment(String line, String marker) {
  var inSingle = false;
  var inDouble = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == "'" && !inDouble) {
      inSingle = !inSingle;
    } else if (ch == '"' && !inSingle) {
      inDouble = !inDouble;
    } else if (!inSingle && !inDouble && line.startsWith(marker, i)) {
      if (i == 0 || line[i - 1].trim().isEmpty || marker == '//') {
        return line.substring(0, i).trimRight();
      }
    }
  }
  return line.trimRight();
}

String _unquote(String raw) {
  final s = raw.trim();
  if (s.length >= 2 &&
      ((s.startsWith("'") && s.endsWith("'")) ||
          (s.startsWith('"') && s.endsWith('"')))) {
    return s.substring(1, s.length - 1);
  }
  return s;
}

String _normRel(String pathStr) {
  var s = pathStr.replaceAll('\\', '/').trim();
  while (s.startsWith('./')) {
    s = s.substring(2);
  }
  return s.replaceFirst(RegExp('^/+'), '');
}

String? _workflowBasename(String wfRel) {
  final n = _normRel(wfRel);
  const pref = '.github/workflows/';
  if (!n.startsWith(pref)) return null;
  final name = n.substring(pref.length);
  return name.contains('/') ? null : name;
}

String _joinOs(String base, String posixRel) =>
    p.joinAll(<String>[base, ...posixRel.split('/')]);

Set<String> _discoverIntegrationTests(Directory repoRoot) {
  final dir = Directory(_joinOs(repoRoot.path, 'apps/echo_app/integration_test'));
  if (!dir.existsSync()) return <String>{};
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .map((f) => _normRel(p.relative(f.path, from: repoRoot.path)))
      .toSet();
}

Set<String> _discoverPythonTestRoots(Directory repoRoot) {
  final toolDir = Directory(_joinOs(repoRoot.path, 'tool'));
  if (!toolDir.existsSync()) return <String>{};
  final roots = <String>{};
  for (final entity in toolDir.listSync(recursive: true)) {
    if (entity is! File) continue;
    final rel = _normRel(p.relative(entity.path, from: repoRoot.path));
    final dirRel = p.posix.dirname(rel);
    final base = p.posix.basename(rel);
    if (dirRel.endsWith('/tests') &&
        base.startsWith('test_') &&
        base.endsWith('.py')) {
      roots.add(p.posix.dirname(dirRel));
    }
  }
  return roots;
}

Set<String> _discoverStandaloneToolPy(
  Directory repoRoot,
  Set<String> pythonTestRoots,
) {
  final toolDir = Directory(_joinOs(repoRoot.path, 'tool'));
  if (!toolDir.existsSync()) return <String>{};
  final out = <String>{};
  for (final entity in toolDir.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.py')) continue;
    final rel = _normRel(p.relative(entity.path, from: repoRoot.path));
    if (rel.contains('/__pycache__/')) continue;
    final inTestRoot = pythonTestRoots.any(
      (r) => rel == r || rel.startsWith('$r/'),
    );
    if (!inTestRoot) out.add(rel);
  }
  return out;
}

Set<String> _discoverDartPackageRoots(Directory repoRoot) {
  final out = <String>{};
  for (final top in const <String>['apps', 'packages', 'third_party']) {
    final dir = Directory(_joinOs(repoRoot.path, top));
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is File && p.basename(entity.path) == 'pubspec.yaml') {
        final pkgDir = _normRel(
          p.relative(entity.parent.path, from: repoRoot.path),
        );
        if (pkgDir.isNotEmpty) out.add(pkgDir);
      }
    }
  }
  return out;
}
