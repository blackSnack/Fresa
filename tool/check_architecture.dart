import 'dart:io';

import 'arch_guard.dart';

void main(List<String> args) {
  final root = args.isNotEmpty ? Directory(args.first) : Directory.current;
  const guard = ArchitectureGuard();
  final violations = guard.check(root);

  if (violations.isEmpty) {
    stdout.writeln('Architecture guard passed: 0 violations.');
    return;
  }

  stderr.writeln(
    'Architecture guard failed with ${violations.length} violation(s):',
  );
  for (final v in violations) {
    stderr.writeln('  - $v');
  }
  exitCode = 1;
}
