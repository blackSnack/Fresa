import 'dart:io';

/// Single architectural rule violation detected by [ArchitectureGuard].
final class ArchitectureViolation {
  const ArchitectureViolation({
    required this.rule,
    required this.path,
    required this.detail,
  });

  final String rule;
  final String path;
  final String detail;

  @override
  String toString() => '[$rule] $path: $detail';
}

/// Static dependency and design-token boundary checker for Echo Speak.
final class ArchitectureGuard {
  const ArchitectureGuard();

  static final RegExp _engineForbiddenImport = RegExp(
    r'''import\s+['"]package:(flutter/(material|cupertino|widgets)\.dart|material_ui/|cupertino_ui/|core_style/|feature_)''',
  );
  static final RegExp _featureImport = RegExp(
    r'''import\s+['"]package:(feature_[a-z0-9_]+)/''',
  );
  static final RegExp _hardcodedHexColor = RegExp(
    r'\bColor\s*\(\s*0[xX][0-9a-fA-F]+\s*\)',
  );
  static final RegExp _materialNamedColor = RegExp(
    r'\bColors\.(?!transparent\b)[a-zA-Z_][a-zA-Z0-9_]*',
  );
  static final RegExp _styleIdBranch = RegExp(
    r'\bstyleId\s*[!=]=',
  );

  /// Scans [repoRoot] (`packages/` and `apps/`) and returns all violations.
  List<ArchitectureViolation> check(Directory repoRoot) {
    final violations = <ArchitectureViolation>[];
    final packagesDir = Directory(_join(repoRoot.path, 'packages'));
    if (packagesDir.existsSync()) {
      for (final entity in packagesDir.listSync()) {
        if (entity is! Directory) continue;
        final pkgName = _basename(entity.path);
        if (pkgName.startsWith('engine_')) {
          _checkEnginePackage(repoRoot, entity, pkgName, violations);
        } else if (pkgName.startsWith('feature_')) {
          _checkFeaturePackage(repoRoot, entity, pkgName, violations);
        }
      }
    }

    final appsDir = Directory(_join(repoRoot.path, 'apps'));
    if (appsDir.existsSync()) {
      for (final entity in appsDir.listSync()) {
        if (entity is! Directory) continue;
        final appName = _basename(entity.path);
        _checkPresentationTokens(
          repoRoot,
          Directory(_join(entity.path, 'lib')),
          appName,
          violations,
        );
      }
    }

    return violations;
  }

  void _checkEnginePackage(
    Directory repoRoot,
    Directory pkgDir,
    String pkgName,
    List<ArchitectureViolation> violations,
  ) {
    final pubspec = File(_join(pkgDir.path, 'pubspec.yaml'));
    if (pubspec.existsSync()) {
      final deps = _parsePubspecDeps(pubspec.readAsStringSync());
      for (final dep in deps) {
        if (dep.startsWith('feature_') ||
            dep == 'core_style' ||
            dep == 'flutter' ||
            dep == 'material_ui' ||
            dep == 'cupertino_ui') {
          violations.add(
            ArchitectureViolation(
              rule: 'engine-dep-direction',
              path: _rel(repoRoot, pubspec.path),
              detail: '$pkgName must not depend on "$dep"',
            ),
          );
        }
      }
    }

    final libDir = Directory(_join(pkgDir.path, 'lib'));
    for (final file in _dartFiles(libDir)) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (_engineForbiddenImport.hasMatch(line)) {
          violations.add(
            ArchitectureViolation(
              rule: 'engine-no-ui-or-feature-import',
              path: '${_rel(repoRoot, file.path)}:${i + 1}',
              detail: line.trim(),
            ),
          );
        }
      }
    }
  }

  void _checkFeaturePackage(
    Directory repoRoot,
    Directory pkgDir,
    String pkgName,
    List<ArchitectureViolation> violations,
  ) {
    final pubspec = File(_join(pkgDir.path, 'pubspec.yaml'));
    if (pubspec.existsSync()) {
      final deps = _parsePubspecDeps(pubspec.readAsStringSync());
      for (final dep in deps) {
        if (dep.startsWith('feature_') && dep != pkgName) {
          violations.add(
            ArchitectureViolation(
              rule: 'feature-no-sibling-dep',
              path: _rel(repoRoot, pubspec.path),
              detail: '$pkgName must not depend on sibling "$dep"',
            ),
          );
        }
      }
    }

    final libDir = Directory(_join(pkgDir.path, 'lib'));
    for (final file in _dartFiles(libDir)) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final match = _featureImport.firstMatch(lines[i]);
        if (match != null && match.group(1) != pkgName) {
          violations.add(
            ArchitectureViolation(
              rule: 'feature-no-sibling-import',
              path: '${_rel(repoRoot, file.path)}:${i + 1}',
              detail: lines[i].trim(),
            ),
          );
        }
      }
    }

    _checkPresentationTokens(repoRoot, libDir, pkgName, violations);
  }

  void _checkPresentationTokens(
    Directory repoRoot,
    Directory libDir,
    String pkgName,
    List<ArchitectureViolation> violations,
  ) {
    for (final file in _dartFiles(libDir)) {
      final relPath = _rel(repoRoot, file.path);
      // Skip generated l10n files
      if (relPath.contains('/l10n/')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final trimmed = line.trim();
        if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
        if (_hardcodedHexColor.hasMatch(line) ||
            _materialNamedColor.hasMatch(line)) {
          violations.add(
            ArchitectureViolation(
              rule: 'no-hardcoded-color',
              path: '$relPath:${i + 1}',
              detail: 'Use EchoStyleTokens instead of "$trimmed"',
            ),
          );
        }
        if (_styleIdBranch.hasMatch(line)) {
          violations.add(
            ArchitectureViolation(
              rule: 'no-style-id-branch',
              path: '$relPath:${i + 1}',
              detail: 'Forbidden styleId conditional in $pkgName: $trimmed',
            ),
          );
        }
      }
    }
  }

  Iterable<File> _dartFiles(Directory dir) sync* {
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        yield entity;
      }
    }
  }

  List<String> _parsePubspecDeps(String content) {
    final deps = <String>[];
    var inDeps = false;
    for (final raw in content.split('\n')) {
      final line = raw.replaceAll('\r', '');
      if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
      if (!line.startsWith(' ')) {
        inDeps = line.startsWith('dependencies:') ||
            line.startsWith('dev_dependencies:');
        continue;
      }
      if (inDeps && RegExp(r'^  [a-zA-Z0-9_]+:').hasMatch(line)) {
        deps.add(line.trim().split(':').first);
      }
    }
    return deps;
  }

  static String _join(String a, String b) {
    final sep = Platform.pathSeparator;
    return a.endsWith(sep) ? '$a$b' : '$a$sep$b';
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    return normalized.split('/').where((e) => e.isNotEmpty).last;
  }

  static String _rel(Directory root, String path) {
    final r = root.path.replaceAll('\\', '/');
    final p = path.replaceAll('\\', '/');
    if (p.startsWith('$r/')) return p.substring(r.length + 1);
    return p;
  }
}
