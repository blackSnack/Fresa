import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Verifies every Flutter workspace package with a `test/` directory configures
/// `AutomatedTestWidgetsFlutterBinding.defaultTestTimeout = 30s` via
/// `test/flutter_test_config.dart` so `testWidgets` cannot silently fall back
/// to Flutter's 10-minute default (Ref #306).
void main() {
  test('root dart_test.yaml sets 30s timeout and expanded reporter', () {
    final file = File('dart_test.yaml');
    expect(file.existsSync(), isTrue, reason: 'Missing root dart_test.yaml');
    final doc = loadYaml(file.readAsStringSync());
    expect(doc, isA<YamlMap>());
    final map = doc as YamlMap;
    expect(map['timeout'], equals('30s'));
    expect(map['reporter'], equals('expanded'));
  });

  test('every Flutter workspace package with test/ enforces 30s defaultTestTimeout', () {
    final rootPubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
    final workspace = (rootPubspec['workspace'] as YamlList).cast<String>();
    final flutterWithTests = <String>[];
    final missingOrInvalid = <String>[];

    for (final relPath in workspace) {
      final pkgDir = Directory(relPath);
      final pubspecFile = File(p.join(pkgDir.path, 'pubspec.yaml'));
      final testDir = Directory(p.join(pkgDir.path, 'test'));
      if (!pubspecFile.existsSync() || !testDir.existsSync()) continue;

      final pubspec = loadYaml(pubspecFile.readAsStringSync()) as YamlMap;
      final deps = pubspec['dependencies'];
      final devDeps = pubspec['dev_dependencies'];
      final usesFlutter = (deps is YamlMap && deps.containsKey('flutter')) ||
          (devDeps is YamlMap && devDeps.containsKey('flutter_test'));
      if (!usesFlutter) continue;

      flutterWithTests.add(relPath);
      final configFile = File(p.join(testDir.path, 'flutter_test_config.dart'));
      if (!configFile.existsSync()) {
        missingOrInvalid.add('$relPath: missing test/flutter_test_config.dart');
        continue;
      }
      final src = configFile.readAsStringSync();
      final hasEntry = src.contains('Future<void> testExecutable(');
      final hasBinding = src.contains('AutomatedTestWidgetsFlutterBinding');
      final hasTimeout = src.contains(
        'defaultTestTimeout = const Timeout(Duration(seconds: 30));',
      );
      if (!hasEntry || !hasBinding || !hasTimeout) {
        missingOrInvalid.add(
          '$relPath: test/flutter_test_config.dart must set '
          'AutomatedTestWidgetsFlutterBinding.defaultTestTimeout to 30s',
        );
      }
    }

    expect(
      flutterWithTests,
      isNotEmpty,
      reason: 'Expected at least one Flutter workspace package with test/',
    );
    expect(
      missingOrInvalid,
      isEmpty,
      reason: missingOrInvalid.join('\n'),
    );
  });
}
