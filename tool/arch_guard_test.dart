import 'dart:io';

import 'package:test/test.dart';

import 'arch_guard.dart';

void main() {
  group('ArchitectureGuard', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_arch_guard_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('passes clean modular monolith structure', () {
      _writeFile(
        tempRoot,
        'packages/engine_subtitle/pubspec.yaml',
        'name: engine_subtitle\ndependencies:\n  core_foundation:\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_subtitle/lib/parser.dart',
        "import 'package:core_foundation/core_foundation.dart';\nclass Parser {}\n",
      );
      _writeFile(
        tempRoot,
        'packages/feature_library/pubspec.yaml',
        'name: feature_library\ndependencies:\n  core_style:\n  engine_subtitle:\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_library/lib/view.dart',
        'const transparent = Colors.transparent;\n',
      );

      final violations = const ArchitectureGuard().check(tempRoot);
      expect(violations, isEmpty);
    });

    test('rejects engine importing material.dart, material_ui, or depending on feature', () {
      _writeFile(
        tempRoot,
        'packages/engine_media/pubspec.yaml',
        'name: engine_media\ndependencies:\n  feature_player:\n  material_ui:\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_media/lib/player.dart',
        "import 'package:flutter/material.dart';\n"
        "import 'package:material_ui/material_ui.dart';\n"
        'class Player {}\n',
      );

      final violations = const ArchitectureGuard().check(tempRoot);
      expect(violations.map((v) => v.rule), containsAll(<String>[
        'engine-dep-direction',
        'engine-no-ui-or-feature-import',
      ]));
      expect(
        violations.where((v) => v.rule == 'engine-no-ui-or-feature-import'),
        hasLength(2),
      );
    });

    test('rejects sibling feature imports, hardcoded colors, and styleId branches', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/pubspec.yaml',
        'name: feature_player\ndependencies:\n  feature_flashcards:\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/panel.dart',
        "import 'package:feature_flashcards/flashcards.dart';\n"
        'const c = Color(0xFF2563EB);\n'
        'const b = Colors.red;\n'
        "final x = styleId == 'washi';\n",
      );

      final violations = const ArchitectureGuard().check(tempRoot);
      expect(violations.map((v) => v.rule), containsAll(<String>[
        'feature-no-sibling-dep',
        'feature-no-sibling-import',
        'no-hardcoded-color',
        'no-style-id-branch',
      ]));
    });
  });
}

void _writeFile(Directory root, String relPath, String content) {
  final file = File('${root.path}${Platform.pathSeparator}$relPath');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}
