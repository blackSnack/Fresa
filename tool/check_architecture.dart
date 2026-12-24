import 'dart:io';

import 'ast_arch_guard.dart';

/// Runs the strict zero-waiver AST architecture guard CLI.
///
/// Accepts zero flags and at most one optional `[repo-root]` positional path.
int runArchitectureGuardCli(
  List<String> args, {
  StringSink? out,
  StringSink? err,
}) {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;

  for (final arg in args) {
    if (arg.startsWith('-')) {
      stderrSink.writeln(
        'Error: unsupported option "$arg". '
        'The AST architecture guard runs strictly with zero waivers and accepts no flags.\n'
        'Usage: dart run tool/check_architecture.dart [repo-root]',
      );
      return 2;
    }
  }

  if (args.length > 1) {
    stderrSink.writeln(
      'Error: expected at most one positional argument [repo-root].\n'
      'Usage: dart run tool/check_architecture.dart [repo-root]',
    );
    return 2;
  }

  final root = args.isNotEmpty ? Directory(args.first) : Directory.current;
  if (!root.existsSync()) {
    stderrSink.writeln('Error: repository root does not exist: ${root.path}');
    return 2;
  }

  const guard = AstArchitectureGuard();
  final report = guard.checkWithStats(root);

  if (report.violations.isEmpty) {
    stdoutSink.writeln(
      'AST architecture guard passed: 0 violations '
      '(${report.enabledRuleCount} enabled rules, '
      '${report.pendingRuleCount} pending ratchet rules, '
      '${report.dartFileCount} Dart files, '
      '${report.pubspecCount} pubspecs scanned).',
    );
    return 0;
  }

  stderrSink.writeln(
    'AST architecture guard failed with ${report.violations.length} violation(s):',
  );
  for (final v in report.violations) {
    stderrSink.writeln('  - $v');
  }
  return 1;
}

void main(List<String> args) {
  exitCode = runArchitectureGuardCli(args);
}
