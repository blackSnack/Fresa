import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'ast_arch_guard.dart';
import 'check_architecture.dart';

const Set<String> _expectedEnabledRuleIds = <String>{
  'ui-layer-dep',
  'application-layer-dep',
  'engine-layer-dep',
  'engine-no-sibling-import',
  'adapter-layer-dep',
  'table-write-ownership',
  'cross-package-result-contract',
  'long-task-cancel-progress',
  'concrete-impl-location',
  'platform-identity-allowlist',
  'port-placeholder-must-throw',
  'no-hardcoded-color',
  'core-foundation-self-guard',
  'no-cross-engine-type-bypass',
  'no-width-as-device-identity',
  'no-style-id-branch',
  'f2-dual-channel-isolation',
  'feature-player-ui-no-legacy-lookup',
  'feature-dictation-no-legacy-lookup',
  'feature-player-ui-no-cefr-analyzer',
  'engine-vfs-no-sdk',
  'no-legacy-provider-gateway',
  'feature-player-no-media-kit',
  'feature-test-no-infra-import',
  'feature-test-no-surface-size-device-mock',
  'test-widgets-no-fake-async-deadlock',
  'test-echo-app-requires-device-class',
  'test-no-unisolated-rfc1918-ip',
  'composition-root-dispose-wiring',
  'no-nullable-enum-inequality',
  'feature-ui-no-direct-snackbar',
  'no-hardcoded-managed-local-ref-literal',
  'gesture-detector-empty-callback-semantics',
  'engine-dep-direction',
  'engine-no-ui-or-feature-import',
  'feature-no-sibling-dep',
  'feature-no-sibling-import',
};

void main() {
  group('AstArchitectureGuard ratchet registry', () {
    test('registers all 16 production rules, 2 test rules, and 4 legacy AST rules with unique IDs', () {
      final ids = architectureRuleRegistry.map((r) => r.id).toList();
      expect(ids.toSet(), hasLength(ids.length));

      final catalogIds =
          architectureRuleRegistry.map((r) => r.catalogId).toSet();
      for (var i = 1; i <= 21; i++) {
        expect(catalogIds, contains('#$i'), reason: 'Missing rule #$i');
      }
      expect(catalogIds, containsAll(<String>['T1', 'T2', 'T3', 'T4', 'T5', 'F2-01', 'F2-01A', 'F2-01B', 'F2-01C', 'F1-08', 'F1-09', 'F1-10']));
      expect(
        catalogIds,
        containsAll(<String>[
          'legacy-engine-dep',
          'legacy-engine-import',
          'legacy-feature-dep',
          'legacy-feature-import',
        ]),
      );
    });

    test('enables all 37 AST rules with zero pending ratchet rules and requires evaluators on every rule', () {
      final enabledIds = architectureRuleRegistry
          .where((r) => r.status == ArchRuleStatus.enabled)
          .map((r) => r.id)
          .toSet();
      final pending = architectureRuleRegistry
          .where((r) => r.status == ArchRuleStatus.pending)
          .toList();

      expect(pending, isEmpty);
      expect(enabledIds, equals(_expectedEnabledRuleIds));

      for (final rule in architectureRuleRegistry) {
        expect(
          rule.evaluator,
          isNotNull,
          reason: 'Enabled rule ${rule.id} must provide an AST evaluator',
        );
      }
    });
  });

  group('AstArchitectureGuard bidirectional rule fixtures', () {
    late Directory tempRoot;
    const guard = AstArchitectureGuard();

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_ast_arch_guard_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('rule #13 core-foundation-self-guard positive passes', () {
      _writeFile(
        tempRoot,
        'packages/core_foundation/pubspec.yaml',
        '''
name: core_foundation
dependencies:
  meta: ^1.15.0
dev_dependencies:
  lints: ^6.0.0
  test: ^1.25.0
''',
      );
      _writeFile(
        tempRoot,
        'packages/core_foundation/lib/core_foundation.dart',
        "export 'src/model.dart';\n",
      );
      _writeFile(
        tempRoot,
        'packages/core_foundation/lib/src/model.dart',
        '''
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

@immutable
final class ContractValue {
  const ContractValue(this.name);
  final String name;
  String get sep => Platform.pathSeparator;
  Future<List<int>> encode() async => utf8.encode(name);
}
''',
      );

      expect(guard.check(tempRoot), isEmpty);
    });

    test('rule #13 core-foundation-self-guard negative catches deps, dev_deps allowlist, overrides, YAML rename, percent-encoded escapes, and forbidden directives', () {
      _writeFile(
        tempRoot,
        'packages/core_foundation/pubspec.yaml',
        '''
name: disguised_contract
dependencies:
  meta: ^1.15.0
  drift: ^2.26.0
  engine_media:
    path: ../engine_media
dev_dependencies:
  drift_dev: ^2.26.0
  flutter_test:
    sdk: flutter
dependency_overrides:
  http: ^1.2.0
''',
      );
      _writeFile(
        tempRoot,
        'packages/core_foundation/lib/src/bad.dart',
        '''
import 'dart:ui';
import 'dart:ffi';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' if (dart.library.io) 'package:engine_media/engine_media.dart';
import '../../engine_vfs/lib/engine_vfs.dart';
import 'package:core_foundation/../feature_library/lib/library.dart';
import 'package:core_foundation/src/%2e%2e/%2e%2e/engine_media/lib/x.dart';
export 'package:core_database/core_database.dart';
''',
      );

      final violations = guard.check(tempRoot);
      expect(
        violations.every((v) => v.ruleId == 'core-foundation-self-guard'),
        isTrue,
        reason: 'Unexpected rules: $violations',
      );
      expect(
        violations
            .where((v) => v.path == 'packages/core_foundation/pubspec.yaml')
            .map((v) => v.line),
        equals(<int>[4, 5, 8, 9, 12]),
      );
      expect(
        violations
            .where((v) => v.path == 'packages/core_foundation/lib/src/bad.dart')
            .map((v) => v.line),
        equals(<int>[1, 2, 3, 4, 4, 5, 6, 7, 8]),
      );
    });

    test('rule #14 no-cross-engine-type-bypass positive passes', () {
      _writeFile(
        tempRoot,
        'packages/core_foundation/lib/src/shared.dart',
        'final class StudyLanguageCode { const StudyLanguageCode(this.code); final String code; }\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_alpha/pubspec.yaml',
        'name: engine_alpha\ndependencies:\n  core_foundation:\n    path: ../core_foundation\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_alpha/lib/engine_alpha.dart',
        '''
import 'package:core_foundation/core_foundation.dart';

final class AlphaPayload {}
final class LocalEntry {}
class _PrivateHelper {}

StudyLanguageCode convertAlpha(AlphaPayload input, _PrivateHelper h) =>
    const StudyLanguageCode('en');
''',
      );
      _writeFile(
        tempRoot,
        'packages/engine_beta/pubspec.yaml',
        '''
name: engine_beta
dependencies:
  core_foundation:
    path: ../core_foundation
  http: ^1.2.0
''',
      );
      _writeFile(
        tempRoot,
        'packages/engine_beta/lib/engine_beta.dart',
        '''
import 'package:core_foundation/core_foundation.dart';
import 'package:http/http.dart' as http;

final class LocalEntry {}
final class BetaService {
  StudyLanguageCode run(LocalEntry entry, http.Client client) =>
      const StudyLanguageCode('en');
}
''',
      );

      expect(
        guard
            .check(tempRoot)
            .where((v) => v.ruleId == 'no-cross-engine-type-bypass'),
        isEmpty,
      );
    });

    test('rule #14 no-cross-engine-type-bypass negative catches direct, conditional, relative, pubspec, override, show, alias, and inferred type leakage', () {
      _writeFile(
        tempRoot,
        'packages/engine_alpha/pubspec.yaml',
        'name: engine_alpha\ndependencies:\n  core_foundation:\n    path: ../core_foundation\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_alpha/lib/engine_alpha.dart',
        '''
final class AlphaToken {}
enum AlphaMode { fast, slow }
typedef AlphaCallback = void Function(AlphaToken token);
''',
      );
      _writeFile(
        tempRoot,
        'packages/engine_beta/pubspec.yaml',
        '''
name: engine_beta
dependencies:
  engine_alpha:
    path: ../engine_alpha
dependency_overrides:
  engine_alpha:
    path: ../engine_alpha
''',
      );
      _writeFile(
        tempRoot,
        'packages/engine_beta/lib/engine_beta.dart',
        '''
import 'package:engine_alpha/engine_alpha.dart';
import 'dart:async' if (dart.library.io) 'package:engine_alpha/src/extra.dart';
import '../../engine_alpha/lib/internal.dart';
export 'package:bridge/bridge.dart' show AlphaToken;

abstract interface class BetaPort {
  AlphaMode resolve(AlphaCallback cb);
}
''',
      );
      _writeFile(
        tempRoot,
        'packages/engine_gamma/pubspec.yaml',
        'name: engine_gamma\ndependencies:\n  core_foundation:\n    path: ../core_foundation\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_gamma/lib/engine_gamma.dart',
        '''
import 'package:core_database/reexport.dart';

final class GammaBridge {
  AlphaToken? lastToken;
  final inferred = AlphaToken();
  void accept(List<AlphaMode> modes) {}
}
class GammaAlias = Object with AlphaMode;
createAlpha() => AlphaToken();
''',
      );

      final violations = guard.check(tempRoot);
      final r14 = violations
          .where((v) => v.ruleId == 'no-cross-engine-type-bypass')
          .toList();
      expect(
        r14
            .where((v) => v.path == 'packages/engine_beta/pubspec.yaml')
            .map((v) => v.line),
        equals(<int>[3, 6]),
      );
      expect(
        r14
            .where((v) => v.path == 'packages/engine_beta/lib/engine_beta.dart')
            .map((v) => v.line),
        containsAll(<int>[1, 2, 3, 4, 7]),
      );
      expect(
        r14
            .where((v) => v.path == 'packages/engine_gamma/lib/engine_gamma.dart')
            .map((v) => v.line),
        containsAll(<int>[4, 5, 6, 8, 9]),
      );
    });

    test('rule #12 no-hardcoded-color positive ignores transparent, comments, strings, core_style, and l10n', () {
      _writeFile(
        tempRoot,
        'packages/core_style/lib/tokens.dart',
        'const surface = Color(0xFFFFFFFF);\nconst ink = Colors.black;\n',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/l10n/app_localizations.dart',
        'const badInGenerated = Color(0xFF000000);\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_library/lib/view.dart',
        '''
// Color(0xFF123456) and Colors.red in comments are ignored
const transparent = Colors.transparent;
const docText = 'Color(0xFF123456) Colors.red Color.fromARGB(255, 0, 0, 0)';
''',
      );

      expect(guard.check(tempRoot), isEmpty);
    });

    test('rule #12 no-hardcoded-color negative catches hex, decimal, parenthesized, factories, const, multi-line, prefixed Color and Colors.*', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/panel.dart',
        '''
import 'dart:ui' as ui;
import 'package:flutter/material.dart' as material;

final a = Color(0xFF2563EB);
const b = const Color(0xFF111111);
final c = ui.Color(
  0xFF222222,
);
final d = Colors.red;
final e = material.Colors.blue;
final f = Color.fromARGB(255, 1, 2, 3);
final g = ui.Color.fromRGBO(1, 2, 3, 1);
final h = Color((4294901760));
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/theme_leak.dart',
        'final i = Color(0xABCDEF01);\n',
      );

      final violations = guard.check(tempRoot);
      expect(
        violations.every((v) => v.ruleId == 'no-hardcoded-color'),
        isTrue,
      );
      expect(
        violations
            .where((v) => v.path == 'packages/feature_player/lib/panel.dart')
            .map((v) => v.line),
        equals(<int>[4, 5, 6, 9, 10, 11, 12, 13]),
      );
      expect(
        violations
            .where((v) => v.path == 'apps/echo_app/lib/theme_leak.dart')
            .map((v) => v.line),
        equals(<int>[1]),
      );
    });

    test('rule #16 no-style-id-branch positive ignores non-branch identifiers, named args, comments, and strings', () {
      _writeFile(
        tempRoot,
        'packages/feature_settings/lib/settings.dart',
        '''
// if (styleId == 'washi')
const label = "styleId != 'ink'";
String? savedStyleId;
bool hasStyle() => savedStyleId != null && savedStyleId!.isNotEmpty;
const String styleId = 'washi';
void apply({required String styleId}) {}
void call() => apply(styleId: styleId);
''',
      );

      expect(guard.check(tempRoot), isEmpty);
    });

    test('rule #16 no-style-id-branch negative catches equality, parens, bang, switch, if-case, and object patterns', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/player.dart',
        '''
String pick(String styleId, dynamic cfg) {
  if (styleId == 'washi') return 'a';
  if ('ink' != (styleId)) return 'b';
  if (cfg.styleId! == 'paper') return 'c';
  switch (styleId) {
    case 'dusk':
      return 'd';
  }
  if (styleId case 'night') return 'e';
  if (cfg case _Cfg(styleId: 'mist')) return 'f';
  return switch (cfg.styleId) {
    _ => 'g',
  };
}
class _Cfg { const _Cfg(this.styleId); final String styleId; }
''',
      );

      final violations = guard.check(tempRoot);
      expect(
        violations.every((v) => v.ruleId == 'no-style-id-branch'),
        isTrue,
      );
      expect(
        violations.map((v) => v.line),
        equals(<int>[2, 3, 4, 5, 9, 10, 11]),
      );
    });

    test('legacy AST rules engine-dep-direction and engine-no-ui-or-feature-import work bidirectionally', () {
      _writeFile(
        tempRoot,
        'packages/engine_ok/pubspec.yaml',
        'name: engine_ok\ndependencies:\n  core_foundation:\n    path: ../core_foundation\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_ok/lib/ok.dart',
        '''
// import 'package:flutter/material.dart';
import 'package:core_foundation/core_foundation.dart';
const sample = "import 'package:feature_player/player.dart';";
''',
      );
      expect(guard.check(tempRoot), isEmpty);

      _writeFile(
        tempRoot,
        'packages/engine_bad/pubspec.yaml',
        '''
name: engine_bad
dependencies:
  feature_player:
    path: ../feature_player
  core_style:
    path: ../core_style
  flutter:
    sdk: flutter
  material_ui: ^1.1.0
  cupertino_ui: ^1.1.0
''',
      );
      _writeFile(
        tempRoot,
        'packages/engine_bad/lib/bad.dart',
        '''
import 'package:flutter/material.dart';
export 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:core_style/core_style.dart';
import 'dart:core' if (dart.library.io) 'package:feature_player/player.dart';
import '../../feature_library/lib/library.dart';
''',
      );

      final violations = guard.check(tempRoot);
      expect(
        violations
            .where((v) => v.ruleId == 'engine-dep-direction')
            .map((v) => v.line),
        equals(<int>[3, 5, 7, 9, 10]),
      );
      expect(
        violations
            .where((v) => v.ruleId == 'engine-no-ui-or-feature-import')
            .map((v) => v.line),
        equals(<int>[1, 2, 3, 4, 5, 6, 7]),
      );
    });

    test('legacy AST rules feature-no-sibling-dep and feature-no-sibling-import work bidirectionally', () {
      _writeFile(
        tempRoot,
        'packages/feature_alpha/pubspec.yaml',
        'name: feature_alpha\ndependencies:\n  core_style:\n    path: ../core_style\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_alpha/lib/alpha.dart',
        '''
import 'package:feature_alpha/src/application/local.dart';
// import 'package:feature_beta/beta.dart';
const note = "import 'package:feature_beta/beta.dart';";
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_alpha/lib/src/application/local.dart',
        'class Local {}\n',
      );
      expect(guard.check(tempRoot), isEmpty);

      _writeFile(
        tempRoot,
        'packages/feature_beta/pubspec.yaml',
        '''
name: feature_beta
dependencies:
  feature_alpha:
    path: ../feature_alpha
dependency_overrides:
  feature_gamma:
    path: ../feature_gamma
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_beta/lib/beta.dart',
        '''
import 'package:feature_alpha/alpha.dart';
export 'package:feature_gamma/gamma.dart';
import '../../feature_delta/lib/delta.dart';
import 'dart:core' if (dart.library.io) 'package:feature_alpha/other.dart';
''',
      );

      final violations = guard.check(tempRoot);
      expect(
        violations
            .where((v) => v.ruleId == 'feature-no-sibling-dep')
            .map((v) => v.line),
        equals(<int>[3, 6]),
      );
      expect(
        violations
            .where((v) => v.ruleId == 'feature-no-sibling-import')
            .map((v) => v.line),
        equals(<int>[1, 2, 3, 4]),
      );
    });

    test('scans packages/*/lib/, apps/*/lib/, tool/, and packages/feature_*/test/ and fails on syntax errors', () {
      _writeFile(tempRoot, 'packages/core_foundation/lib/broken.dart', 'class {\n');
      _writeFile(tempRoot, 'apps/echo_app/lib/broken.dart', 'void f( {\n');
      _writeFile(tempRoot, 'tool/broken.dart', 'final x = ;\n');
      _writeFile(tempRoot, 'packages/feature_library/test/broken_test.dart', 'int (\n');
      _writeFile(tempRoot, 'packages/engine_bad/pubspec.yaml', 'not: [valid: yaml\n');

      final violations = guard.check(tempRoot);
      expect(
        violations
            .where((v) => v.ruleId == 'ast-parse-error')
            .map((v) => v.path)
            .toSet(),
        equals(<String>{
          'packages/core_foundation/lib/broken.dart',
          'apps/echo_app/lib/broken.dart',
          'tool/broken.dart',
          'packages/feature_library/test/broken_test.dart',
        }),
      );
      expect(
        violations
            .where((v) => v.ruleId == 'pubspec-parse-error')
            .map((v) => v.path)
            .toList(),
        equals(<String>['packages/engine_bad/pubspec.yaml']),
      );
    });

    test('still scans repository when repo root itself lives inside a build/ directory', () {
      final nestedBuildRoot = Directory('${tempRoot.path}${Platform.pathSeparator}build${Platform.pathSeparator}repo');
      _writeFile(
        nestedBuildRoot,
        'packages/feature_library/lib/leak.dart',
        'final c = Color(0xFF112233);\n',
      );
      final violations = guard.check(nestedBuildRoot);
      expect(violations, hasLength(1));
      expect(violations.single.ruleId, 'no-hardcoded-color');
      expect(violations.single.path, 'packages/feature_library/lib/leak.dart');
      expect(violations.single.line, 1);
    });

    test('enforces zero waivers: ignore comments and baseline files never suppress violations', () {
      _writeFile(
        tempRoot,
        'arch_baseline.json',
        '{"waivers": ["packages/feature_player/lib/panel.dart"]}\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/panel.dart',
        '''
// arch-ignore
// arch-ignore: no-hardcoded-color
// ignore: no-hardcoded-color
const c = Color(0xFF2563EB);
''',
      );

      final violations = guard.check(tempRoot);
      expect(violations, hasLength(1));
      expect(violations.single.ruleId, 'no-hardcoded-color');
      expect(violations.single.line, 4);
    });

    test('previously pending F1-17 rules are now strictly enforced with zero waivers', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/ui/view.dart',
        "import 'package:core_database/core_database.dart';\n",
      );
      _writeFile(
        tempRoot,
        'packages/feature_player/test/view_test.dart',
        "import 'package:core_database/core_database.dart';\n",
      );

      final ids = guard.check(tempRoot).map((v) => v.ruleId).toSet();
      expect(ids, containsAll(<String>['ui-layer-dep', 'feature-test-no-infra-import']));
    });
  });

  group('check_architecture CLI', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_arch_cli_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('rejects waiver, baseline, ignore, and unknown flags with exit code 2', () {
      for (final flag in <String>[
        '--allow-waivers',
        '--baseline=arch_baseline.json',
        '--ignore=no-hardcoded-color',
        '--enable-pending',
        '--unknown',
      ]) {
        final err = StringBuffer();
        final code = runArchitectureGuardCli(<String>[flag], err: err);
        expect(code, 2, reason: 'Flag $flag must exit 2');
        expect(err.toString(), contains('zero waivers'));
      }
    });

    test('fails cleanly for missing directory and extra positional args', () {
      final missingErr = StringBuffer();
      expect(
        runArchitectureGuardCli(
          <String>['${tempRoot.path}/does_not_exist'],
          err: missingErr,
        ),
        2,
      );
      expect(missingErr.toString(), contains('does not exist'));

      final extraErr = StringBuffer();
      expect(
        runArchitectureGuardCli(
          <String>[tempRoot.path, tempRoot.path],
          err: extraErr,
        ),
        2,
      );
      expect(extraErr.toString(), contains('at most one positional argument'));
    });

    test('exits 0 on clean repo and exits 1 with rule ID, file, and line on violation', () {
      final out = StringBuffer();
      final err = StringBuffer();
      expect(
        runArchitectureGuardCli(<String>[tempRoot.path], out: out, err: err),
        0,
      );
      expect(out.toString(), contains('AST architecture guard passed'));

      _writeFile(
        tempRoot,
        'packages/feature_library/lib/bad.dart',
        'const c = Color(0xFF001122);\n',
      );
      final failOut = StringBuffer();
      final failErr = StringBuffer();
      expect(
        runArchitectureGuardCli(
          <String>[tempRoot.path],
          out: failOut,
          err: failErr,
        ),
        1,
      );
      expect(
        failErr.toString(),
        contains('[no-hardcoded-color] packages/feature_library/lib/bad.dart:1:'),
      );
    });

    test('dart run subprocess smoke test exits non-zero on violation', () {
      _writeFile(
        tempRoot,
        'packages/feature_library/lib/bad.dart',
        'const c = Color(0xFF001122);\n',
      );
      final result = Process.runSync(
        Platform.resolvedExecutable,
        <String>['run', 'tool/check_architecture.dart', tempRoot.path],
      );
      expect(result.exitCode, 1);
      expect(
        result.stderr.toString(),
        contains('[no-hardcoded-color] packages/feature_library/lib/bad.dart:1:'),
      );
    });
  });

  group('ADR-0005 bidirectional rule fixtures', () {
    late Directory tempRoot;
    const guard = AstArchitectureGuard();

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_adr0005_guard_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('rule #10 platform-identity-allowlist positive allows platform_*.dart and device_identity_source.dart', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/device_identity_source.dart',
        "import 'dart:io';\nbool isWin() => Platform.isWindows;\n",
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/platform_audio_session.dart',
        "import 'dart:io';\nimport 'package:flutter/foundation.dart';\n"
        'bool ok() => Platform.isIOS || defaultTargetPlatform == TargetPlatform.iOS;\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_vfs/lib/src/path_helper.dart',
        "import 'dart:io';\nString sep() => Platform.pathSeparator;\n",
      );

      expect(guard.check(tempRoot), isEmpty);
    });

    test('rule #10 platform-identity-allowlist negative catches Platform.is*, io alias, and defaultTargetPlatform', () {
      _writeFile(
        tempRoot,
        'packages/engine_vfs/lib/src/bad_vfs.dart',
        "import 'dart:io' as io;\n"
        'bool a() => io.Platform.isWindows;\n'
        'String b() => io.Platform.operatingSystem;\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_settings/lib/src/bad_settings.dart',
        "import 'package:flutter/foundation.dart' as f;\n"
        'bool a() => defaultTargetPlatform == f.TargetPlatform.macOS;\n'
        'Object b() => f.defaultTargetPlatform;\n'
        'final c = defaultTargetPlatform;\n',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/echo_shell.dart',
        "import 'dart:io';\n"
        'bool c() => Platform.isIOS;\n',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'platform-identity-allowlist')
          .toList();
      expect(
        violations.map((v) => '${v.path}:${v.line}').toList(),
        equals(<String>[
          'apps/echo_app/lib/src/echo_shell.dart:2',
          'packages/engine_vfs/lib/src/bad_vfs.dart:2',
          'packages/engine_vfs/lib/src/bad_vfs.dart:3',
          'packages/feature_settings/lib/src/bad_settings.dart:2',
          'packages/feature_settings/lib/src/bad_settings.dart:3',
          'packages/feature_settings/lib/src/bad_settings.dart:4',
        ]),
      );
    });

    test('rule #15 no-width-as-device-identity positive allows presentation refinements and showEchoModal', () {
      _writeFile(
        tempRoot,
        'packages/core_style/lib/src/echo_modal.dart',
        'void open() { showModalBottomSheet(); }\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_library/lib/src/ui/grid.dart',
        'int buildCols(double maxWidth) {\n'
        '  final columns = maxWidth > 1024 ? 4 : 2;\n'
        '  final searchWidth = maxWidth >= 600 ? 192.0 : 144.0;\n'
        '  final compactRail = maxWidth < 960;\n'
        '  return compactRail ? columns : searchWidth.toInt();\n'
        '}\n',
      );

      expect(guard.check(tempRoot), isEmpty);
    });

    test('rule #15 no-width-as-device-identity negative catches width-derived identity flags, breakpoints, named args, and direct bottom sheets', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/bad_player.dart',
        'const double desktopBreakpoint = 1024.0;\n'
        'void build(dynamic constraints, dynamic size) {\n'
        '  final isPhone = size.width < 600;\n'
        '  final isWideDesktop = constraints.maxWidth > desktopBreakpoint;\n'
        '  render(desktop: constraints.maxWidth >= 1024);\n'
        '  showModalBottomSheet();\n'
        '  showCupertinoModalPopup();\n'
        '  final isPhonePortraitLayout = size.width < 600;\n'
        '  if (isPhone || isWideDesktop || isPhonePortraitLayout) {}\n'
        '}\n',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'no-width-as-device-identity')
          .toList();
      expect(
        violations.map((v) => v.line).toList(),
        equals(<int>[1, 3, 4, 5, 6, 7, 8]),
      );
    });

    test('rule T2 feature-test-no-surface-size-device-mock positive allows setSurfaceSize paired with EchoDeviceClassScope', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/test/ok_test.dart',
        'Widget harness() => EchoDeviceClassScope(deviceClass: d, child: child);\n'
        'void main() {\n'
        "  testWidgets('desktop narrow', (tester) async {\n"
        '    await tester.binding.setSurfaceSize(const Size(640, 480));\n'
        '    addTearDown(() => tester.binding.setSurfaceSize(null));\n'
        '    await tester.pumpWidget(harness());\n'
        '  });\n'
        '  Future<void> pumpScoped(WidgetTester tester) async {\n'
        '    await tester.binding.setSurfaceSize(const Size(900, 700));\n'
        '    await tester.pumpWidget(EchoDeviceClassScope(deviceClass: d, child: child));\n'
        '  }\n'
        "  testWidgets('uses scoped helper', (tester) async {\n"
        '    await pumpScoped(tester);\n'
        '  });\n'
        '}\n',
      );

      expect(guard.check(tempRoot), isEmpty);
    });

    test('rule T2 feature-test-no-surface-size-device-mock negative rejects bare setSurfaceSize without fake DeviceClass', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/test/bad_test.dart',
        'void main() {\n'
        "  testWidgets('pretends to be phone', (tester) async {\n"
        '    await tester.binding.setSurfaceSize(const Size(390, 844));\n'
        '    addTearDown(() => tester.binding.setSurfaceSize(null));\n'
        '  });\n'
        '  Future<void> pumpBare(WidgetTester tester) async {\n'
        '    await tester.binding.setSurfaceSize(const Size(390, 844));\n'
        '  }\n'
        '}\n',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'feature-test-no-surface-size-device-mock')
          .toList();
      expect(
        violations.map((v) => '${v.path}:${v.line}').toList(),
        equals(<String>[
          'packages/feature_player/test/bad_test.dart:3',
          'packages/feature_player/test/bad_test.dart:7',
        ]),
      );
    });
  });

  group('ADR-0009 F2 dual-channel physical isolation fixtures', () {
    late Directory tempRoot;
    const guard = AstArchitectureGuard();

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_f2_dual_guard_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('f2-dual-channel-isolation positive allows isolated channels, barrel exports, and composition root wiring', () {
      _writeFile(
        tempRoot,
        'packages/engine_language/lib/engine_language.dart',
        "export 'src/dictionary_port.dart';\n"
        "export 'src/context_gloss_ports.dart';\n"
        "export 'src/blind_gloss_pipeline.dart';\n",
      );
      _writeFile(
        tempRoot,
        'packages/engine_language/lib/src/dictionary_port.dart',
        "import 'package:core_foundation/core_foundation.dart';\n"
        'abstract interface class DictionaryPort {}\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_language/lib/src/context_gloss_ports.dart',
        "import 'package:core_foundation/core_foundation.dart';\n"
        'abstract interface class ContextGlossPort {}\n'
        'abstract interface class ContextSenseResolverPort {}\n'
        'abstract interface class BasicLexiconGlossPort {}\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_language/lib/src/blind_gloss_pipeline.dart',
        "import 'context_gloss_ports.dart';\n"
        'final class BlindGlossPipeline implements ContextGlossPort {\n'
        '  BlindGlossPipeline(this.basicPort);\n'
        '  final BasicLexiconGlossPort? basicPort;\n'
        '}\n',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/adapters/dictionary_basic_gloss_adapter.dart',
        "import 'package:engine_language/engine_language.dart';\n"
        'final class DictionaryBasicGlossAdapter implements BasicLexiconGlossPort {\n'
        '  DictionaryBasicGlossAdapter(this.dict);\n'
        '  final DictionaryPort dict;\n'
        '}\n',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/providers.dart',
        "import 'package:engine_language/engine_language.dart';\n"
        'void wire() { final a = dictionaryPortProvider; final b = contextGlossPortProvider; }\n',
      );

      expect(guard.check(tempRoot), isEmpty);
    });

    test('f2-dual-channel-isolation negative blocks enhanced resolver->BasicLexiconGlossPort and blind->dictionary/legacy and dictionary->blind references', () {
      _writeFile(
        tempRoot,
        'packages/engine_language/lib/src/blind_bad_impl.dart',
        "import 'core_en_dictionary.dart';\n"
        "import 'dictionary_port.dart' as d;\n"
        "import 'package:core_database/core_database.dart';\n"
        "import 'package:engine_language/engine_language.dart';\n"
        'final class BadPipeline implements ContextGlossPort {\n'
        '  d.DictionaryPort? fallback;\n'
        '  final provider = dictionaryPortProvider;\n'
        '  final legacy = CoreEnDictionary();\n'
        '}\n',
      );
      _writeFile(
        tempRoot,
        'packages/adapter_f3/lib/src/bad_gloss_adapter.dart',
        "import 'package:engine_language/src/context_gloss_ports.dart';\n"
        'final class BadGlossAdapter implements ContextGlossPort {\n'
        '  void f(DictionaryPort p) { CefrAnalyzer(); }\n'
        '}\n',
      );
      _writeFile(
        tempRoot,
        'packages/adapter_f3/lib/src/bad_enhanced_resolver.dart',
        "import 'package:engine_language/src/context_gloss_ports.dart';\n"
        'final class BadEnhancedResolver implements ContextSenseResolverPort {\n'
        '  BasicLexiconGlossPort? forbiddenBasic;\n'
        '}\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_language/lib/src/dictionary_bad.dart',
        "import 'context_gloss_ports.dart';\n"
        'final class BadDict implements DictionaryPort {\n'
        '  ContextGlossPort? blind;\n'
        '  BasicLexiconGlossPort? basic;\n'
        '}\n',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'f2-dual-channel-isolation')
          .toList();

      expect(
        violations.any((v) =>
            v.path == 'packages/adapter_f3/lib/src/bad_enhanced_resolver.dart' &&
            v.detail.contains('BasicLexiconGlossPort')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/dictionary_bad.dart' &&
            v.detail.contains('BasicLexiconGlossPort')),
        isTrue,
      );

      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/blind_bad_impl.dart' &&
            v.detail.contains('core_en_dictionary.dart')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/blind_bad_impl.dart' &&
            v.detail.contains('dictionary_port.dart')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/blind_bad_impl.dart' &&
            v.detail.contains('core_database')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/blind_bad_impl.dart' &&
            v.detail.contains('engine_language.dart')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/blind_bad_impl.dart' &&
            v.detail.contains('DictionaryPort')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/blind_bad_impl.dart' &&
            v.detail.contains('dictionaryPortProvider')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/blind_bad_impl.dart' &&
            v.detail.contains('CoreEnDictionary')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/adapter_f3/lib/src/bad_gloss_adapter.dart' &&
            v.detail.contains('DictionaryPort')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/adapter_f3/lib/src/bad_gloss_adapter.dart' &&
            v.detail.contains('CefrAnalyzer')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/dictionary_bad.dart' &&
            v.detail.contains('context_gloss_ports.dart')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_language/lib/src/dictionary_bad.dart' &&
            v.detail.contains('ContextGlossPort')),
        isTrue,
      );
    });
  });

  group('F1-08 engine-vfs-no-sdk bidirectional rule fixtures', () {
    late Directory tempRoot;
    const guard = AstArchitectureGuard();

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_vfs_guard_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('positive allows pure core_foundation/riverpod/meta and dart stdlib', () {
      _writeFile(
        tempRoot,
        'packages/engine_vfs/pubspec.yaml',
        '''
name: engine_vfs
dependencies:
  core_foundation:
    path: ../core_foundation
  meta: ^1.15.0
dev_dependencies:
  lints: ^6.0.0
  test: ^1.25.0
''',
      );
      _writeFile(
        tempRoot,
        'packages/engine_vfs/lib/engine_vfs.dart',
        "export 'src/port.dart';\n",
      );
      _writeFile(
        tempRoot,
        'packages/engine_vfs/lib/src/port.dart',
        '''
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

@immutable
final class PurePortValue {
  const PurePortValue(this.bytes, this.file);
  final Uint8List bytes;
  final File file;
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'engine-vfs-no-sdk')
          .toList();
      expect(violations, isEmpty);
    });

    test(
      'negative catches smb_connect, http, xml, core_database, drift, overrides, dart:ui/ffi, and escaped relative imports',
      () {
        _writeFile(
          tempRoot,
          'packages/engine_vfs/pubspec.yaml',
          '''
name: engine_vfs
dependencies:
  core_foundation:
    path: ../core_foundation
  smb_connect: ^0.0.9
  http: ^1.2.0
  xml: ^7.0.0
  core_database:
    path: ../core_database
  drift: ^2.26.0
dev_dependencies:
  flutter_test:
    sdk: flutter
dependency_overrides:
  sqlite3: ^2.0.0
''',
        );
        _writeFile(
          tempRoot,
          'packages/engine_vfs/lib/src/bad_vfs.dart',
          '''
import 'dart:ui';
import 'dart:ffi';

import 'package:smb_connect/smb_connect.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';
import 'package:core_database/core_database.dart';
import 'package:engine_vfs/../adapter_sources/lib/adapter_sources.dart';
import '../../../adapter_sources/lib/adapter_sources.dart';
''',
        );

        final violations = guard
            .check(tempRoot)
            .where((v) => v.ruleId == 'engine-vfs-no-sdk')
            .toList();
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/pubspec.yaml' &&
              v.detail.contains('smb_connect')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/pubspec.yaml' &&
              v.detail.contains('http')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/pubspec.yaml' &&
              v.detail.contains('xml')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/pubspec.yaml' &&
              v.detail.contains('core_database')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/pubspec.yaml' &&
              v.detail.contains('drift')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/pubspec.yaml' &&
              v.detail.contains('flutter_test')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/pubspec.yaml' &&
              v.detail.contains('sqlite3')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/lib/src/bad_vfs.dart' &&
              v.detail.contains('dart:ui')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/lib/src/bad_vfs.dart' &&
              v.detail.contains('dart:ffi')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/lib/src/bad_vfs.dart' &&
              v.detail.contains('smb_connect')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/lib/src/bad_vfs.dart' &&
              v.detail.contains('adapter_sources') &&
              v.detail.contains('../../../adapter_sources/lib/adapter_sources.dart')),
          isTrue,
        );
        expect(
          violations.any((v) =>
              v.path == 'packages/engine_vfs/lib/src/bad_vfs.dart' &&
              v.detail.contains('escape its package boundary')),
          isTrue,
        );
      },
    );
  });

  group('Rule F1-10 feature-player-no-media-kit', () {
    late Directory tempRoot;
    const guard = AstArchitectureGuard();

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_player_guard_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('positive allows engine_playback opaque VideoRenderSurface without media_kit', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/pubspec.yaml',
        '''
name: feature_player
dependencies:
  core_foundation:
    path: ../core_foundation
  engine_media:
    path: ../engine_media
  engine_playback:
    path: ../engine_playback
dev_dependencies:
  flutter_test:
    sdk: flutter
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/feature_player.dart',
        '''
import 'package:engine_playback/engine_playback.dart';

VideoRenderSurface? pickSurface(PlaybackTransportPort port) => port.renderSurface;
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_player/test/sample_test.dart',
        '''
import 'package:engine_playback/engine_playback.dart';

void main() {
  final surface = FakeVideoRenderSurface();
  assert(surface.surfaceId.isNotEmpty);
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'feature-player-no-media-kit')
          .toList();
      expect(violations, isEmpty);
    });

    test('negative catches media_kit/adapter_media deps, directives, escapes, and concrete symbols', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/pubspec.yaml',
        '''
name: feature_player
dependencies:
  media_kit: ^1.2.5
  media_kit_video: ^2.0.1
  media_kit_libs_video: ^1.0.7
dev_dependencies:
  adapter_media:
    path: ../adapter_media
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/bad_player.dart',
        '''
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:feature_player/../adapter_media/lib/adapter_media.dart';
import '../../../adapter_media/lib/adapter_media.dart';

void bad(MediaKitEngineAdapter a, VideoController c, VideoState s) {}
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_player/test/bad_player_test.dart',
        '''
import 'package:media_kit/media_kit.dart';
void main() {}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'feature-player-no-media-kit')
          .toList();
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/pubspec.yaml' &&
            v.detail.contains('media_kit')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/pubspec.yaml' &&
            v.detail.contains('adapter_media')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/lib/src/bad_player.dart' &&
            v.detail.contains('media_kit_video')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/lib/src/bad_player.dart' &&
            v.detail.contains('MediaKitEngineAdapter')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/lib/src/bad_player.dart' &&
            v.detail.contains('VideoController')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/lib/src/bad_player.dart' &&
            v.detail.contains('VideoState')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/lib/src/bad_player.dart' &&
            v.detail.contains('escape its boundary')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/lib/src/bad_player.dart' &&
            v.detail.contains('forbidden package "adapter_media"')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/feature_player/test/bad_player_test.dart' &&
            v.detail.contains('media_kit')),
        isTrue,
      );
    });
  });

  group('rule F1-09 no-legacy-provider-gateway', () {
    late Directory tempRoot;
    const guard = AstArchitectureGuard();

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_guard_f109_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('positive allows pure contracts and adapter_providers http usage', () {
      _writeFile(
        tempRoot,
        'packages/engine_subtitle/pubspec.yaml',
        'name: engine_subtitle\ndependencies:\n  core_foundation:\n    path: ../core_foundation\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_subtitle/lib/engine_subtitle.dart',
        'final class InMemorySubtitleSearchProvider {}\n',
      );
      _writeFile(
        tempRoot,
        'packages/adapter_providers/pubspec.yaml',
        'name: adapter_providers\ndependencies:\n  http: ^1.2.0\n  engine_subtitle:\n    path: ../engine_subtitle\n',
      );
      _writeFile(
        tempRoot,
        'packages/adapter_providers/lib/adapter_providers.dart',
        "import 'package:http/http.dart' as http;\nhttp.Client makeClient() => http.Client();\n",
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'no-legacy-provider-gateway')
          .toList();
      expect(violations, isEmpty);
    });

    test('negative catches legacy symbols, http in engine/feature, and adapter_providers import outside apps', () {
      _writeFile(
        tempRoot,
        'packages/engine_subtitle/pubspec.yaml',
        'name: engine_subtitle\ndependencies:\n  http: ^1.2.0\n  adapter_providers:\n    path: ../adapter_providers\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_subtitle/lib/src/bad.dart',
        '''
import 'package:http/http.dart' as http;
import 'package:adapter_providers/adapter_providers.dart';
void bad(HttpSubtitleGatewayClient g, WyzieSubtitleProvider w, CoverScraperSource s) {
  final t = ProviderTypeIds.wyzieSubs;
  print(t);
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'no-legacy-provider-gateway')
          .toList();
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_subtitle/pubspec.yaml' &&
            v.detail.contains('"http"')),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'packages/engine_subtitle/pubspec.yaml' &&
            v.detail.contains('"adapter_providers"')),
        isTrue,
      );
      for (final sym in const <String>[
        'HttpSubtitleGatewayClient',
        'WyzieSubtitleProvider',
        'CoverScraperSource',
        'wyzieSubs',
      ]) {
        expect(
          violations.any((v) => v.detail.contains(sym)),
          isTrue,
          reason: 'Expected violation for $sym, got $violations',
        );
      }
    });
  });

  group('F1-17 zero-waiver ratchet rule fixtures (#1-#9, #11, T1)', () {
    late Directory tempRoot;
    const guard = AstArchitectureGuard();

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_f117_guard_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('#1 ui-layer-dep positive & negative (including flat lib/src file)', () {
      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/ui/ok_view.dart',
        "import 'package:core_foundation/core_foundation.dart';\n"
        "import 'package:core_style/core_style.dart';\n"
        "import '../application/ok_facade.dart';\n"
        'class OkView {}\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/application/ok_facade.dart',
        "import 'package:core_foundation/core_foundation.dart';\n"
        'class OkFacade {}\n',
      );
      expect(
        guard.check(tempRoot).where((v) => v.ruleId == 'ui-layer-dep'),
        isEmpty,
      );

      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/flat_legacy.dart',
        'class Flat {}\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/ui/bad_view.dart',
        "import 'dart:io';\n"
        "import 'package:engine_subtitle/engine_subtitle.dart';\n"
        "import 'package:core_database/core_database.dart';\n"
        'class BadView {}\n',
      );
      final bad = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'ui-layer-dep')
          .toList();
      expect(bad.any((v) => v.path.endsWith('flat_legacy.dart')), isTrue);
      expect(bad.any((v) => v.path.endsWith('bad_view.dart') && v.line == 1), isTrue);
      expect(bad.any((v) => v.path.endsWith('bad_view.dart') && v.line == 2), isTrue);
      expect(bad.any((v) => v.path.endsWith('bad_view.dart') && v.line == 3), isTrue);
    });

    test('#2 application-layer-dep positive & negative (blocks Flutter, UI, and engine re-export)', () {
      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/application/good_app.dart',
        "import 'package:core_foundation/core_foundation.dart';\n"
        "import 'package:engine_subtitle/engine_subtitle.dart';\n"
        'class GoodApp {}\n',
      );
      expect(
        guard.check(tempRoot).where((v) => v.ruleId == 'application-layer-dep'),
        isEmpty,
      );

      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/application/bad_app.dart',
        "import 'dart:ui';\n"
        "import 'package:flutter/widgets.dart';\n"
        "export 'package:engine_subtitle/engine_subtitle.dart';\n"
        "import '../ui/some_view.dart';\n"
        'class BadApp {}\n',
      );
      final bad = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'application-layer-dep')
          .toList();
      expect(bad.map((v) => v.line), containsAll(<int>[1, 2, 3, 4]));
    });

    test('#3 engine-layer-dep, #4 engine-no-sibling-import & #5 adapter-layer-dep', () {
      _writeFile(
        tempRoot,
        'packages/engine_alpha/pubspec.yaml',
        'name: engine_alpha\ndependencies:\n  core_foundation:\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_alpha/lib/src/good_a.dart',
        "import 'package:core_foundation/core_foundation.dart';\n"
        'class GoodA {}\n',
      );
      _writeFile(
        tempRoot,
        'packages/adapter_one/pubspec.yaml',
        'name: adapter_one\ndependencies:\n  core_foundation:\n  engine_alpha:\n',
      );
      _writeFile(
        tempRoot,
        'packages/adapter_one/lib/src/good_o.dart',
        "import 'package:core_foundation/core_foundation.dart';\n"
        "import 'package:engine_alpha/engine_alpha.dart';\n"
        'class GoodO {}\n',
      );
      final clean = guard.check(tempRoot);
      expect(clean.where((v) => v.ruleId == 'engine-layer-dep'), isEmpty);
      expect(clean.where((v) => v.ruleId == 'engine-no-sibling-import'), isEmpty);
      expect(clean.where((v) => v.ruleId == 'adapter-layer-dep'), isEmpty);

      _writeFile(
        tempRoot,
        'packages/engine_alpha/pubspec.yaml',
        'name: engine_alpha\ndependencies:\n  core_database:\n  engine_beta:\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_alpha/lib/src/a.dart',
        "import 'dart:ui';\n"
        "import 'package:engine_beta/engine_beta.dart';\n"
        "import 'package:drift/drift.dart';\n",
      );
      _writeFile(
        tempRoot,
        'packages/adapter_one/pubspec.yaml',
        'name: adapter_one\ndependencies:\n  adapter_two:\n  feature_demo:\n',
      );
      _writeFile(
        tempRoot,
        'packages/adapter_one/lib/src/o.dart',
        "import 'package:adapter_two/adapter_two.dart';\n"
        "import 'package:feature_demo/feature_demo.dart';\n",
      );

      final all = guard.check(tempRoot);
      expect(
        all
            .where((v) => v.ruleId == 'engine-layer-dep' && v.path.endsWith('a.dart'))
            .map((v) => v.line),
        containsAll(<int>[1, 3]),
      );
      expect(
        all
            .where((v) =>
                v.ruleId == 'engine-no-sibling-import' && v.path.endsWith('a.dart'))
            .map((v) => v.line),
        <int>[2],
      );
      expect(
        all
            .where((v) =>
                v.ruleId == 'adapter-layer-dep' && v.path.endsWith('o.dart'))
            .map((v) => v.line),
        containsAll(<int>[1, 2]),
      );
      expect(all.where((v) => v.ruleId == 'adapter-layer-dep'), hasLength(4));
    });

    test('#6 table-write-ownership avoids List/File/port false positives and catches real DB writes & DML', () {
      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/application/safe.dart',
        '''
void ok(List<int> items, dynamic file, dynamic settingsPort) {
  items.insert(0, 1);
  file.delete();
  settingsPort.setSetting('k', 'v');
}
''',
      );
      _writeFile(
        tempRoot,
        'packages/core_database/lib/src/schema.dart',
        '''
class Schema {
  Future<void> migrate() async {
    await customStatement(
      'CREATE INDEX idx_ok '
      'ON media_items(id);',
    );
  }
}
''',
      );
      expect(
        guard.check(tempRoot).where((v) => v.ruleId == 'table-write-ownership'),
        isEmpty,
      );

      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/application/bad_write.dart',
        '''
Future<void> bad(dynamic db) async {
  await db.into(db.clips).insert(null);
  await db.setSetting('a', 'b');
}
''',
      );
      _writeFile(
        tempRoot,
        'packages/core_database/lib/src/bad_dml.dart',
        '''
class BadDml {
  Future<void> run() async {
    await customStatement('DELETE FROM media_items;');
  }
}
''',
      );
      final bad = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'table-write-ownership')
          .toList();
      expect(bad.any((v) => v.path.endsWith('bad_write.dart') && v.line == 2), isTrue);
      expect(bad.any((v) => v.path.endsWith('bad_write.dart') && v.line == 3), isTrue);
      expect(bad.any((v) => v.path.endsWith('bad_dml.dart') && v.line == 3), isTrue);
    });

    test('#7 cross-package-result-contract & #8 long-task-cancel-progress', () {
      _writeFile(
        tempRoot,
        'packages/engine_alpha/lib/src/ports.dart',
        '''
abstract interface class GoodPort {
  Future<Result<String, EchoError>> extractClip({
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  });
  Future<void> dispose();
}
abstract interface class BadPort {
  Future<String?> readRaw();
  Future<void> writePayload(String hash, String json);
  Future<Result<String, EchoError>> hashFile(String path);
}
''',
      );
      final all = guard.check(tempRoot);
      expect(
        all
            .where((v) => v.ruleId == 'cross-package-result-contract')
            .map((v) => v.line),
        containsAll(<int>[9, 10]),
      );
      expect(
        all.where((v) => v.ruleId == 'long-task-cancel-progress' && v.line == 11),
        hasLength(1),
      );
    });

    test('#9 concrete-impl-location, #11 port-placeholder-must-throw & T1 feature-test-no-infra-import', () {
      _writeFile(
        tempRoot,
        'packages/engine_alpha/lib/src/good_p.dart',
        '''
final goodPortProvider = Provider<Object>((ref) => requirePortOverride('g'));
final goodFamilyProvider = Provider.family<Object, String>((ref, _) => throw StateError('x'));
''',
      );
      _writeFile(
        tempRoot,
        'packages/adapter_one/lib/src/impl.dart',
        'void ok(EchoDatabase db) {}\n',
      );
      _writeFile(
        tempRoot,
        'packages/feature_demo/test/good_test.dart',
        "import 'package:core_foundation/core_foundation.dart';\n"
        'void main() {}\n',
      );
      final clean = guard.check(tempRoot);
      expect(clean.where((v) => v.ruleId == 'concrete-impl-location'), isEmpty);
      expect(clean.where((v) => v.ruleId == 'port-placeholder-must-throw'), isEmpty);
      expect(clean.where((v) => v.ruleId == 'feature-test-no-infra-import'), isEmpty);

      _writeFile(
        tempRoot,
        'packages/engine_alpha/lib/src/p.dart',
        '''
final goodPortProvider = Provider<Object>((ref) => requirePortOverride('g'));
final badPortProvider = Provider<Object>((ref) => Object());
final badCommentPortProvider = Provider<Object>((ref) {
  // throw StateError('not real')
  return Object();
});
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_demo/lib/src/application/bad.dart',
        '''
void f(EchoDatabase db) {}
final speakerProvider = Provider<Object>((ref) => FakePronunciationSpeaker());
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_demo/test/bad_test.dart',
        "import 'package:core_database/core_database.dart';\n"
        "import 'package:adapter_storage/adapter_storage.dart';\n",
      );
      final all = guard.check(tempRoot);
      expect(
        all.where((v) => v.ruleId == 'port-placeholder-must-throw' && v.path.endsWith('p.dart') && v.line == 2),
        hasLength(1),
      );
      expect(
        all.where((v) => v.ruleId == 'port-placeholder-must-throw' && v.path.endsWith('bad.dart') && v.line == 2),
        hasLength(1),
      );
      expect(
        all.where((v) => v.ruleId == 'concrete-impl-location' && v.path.endsWith('bad.dart') && v.line == 1),
        hasLength(1),
      );
      expect(
        all.where((v) => v.ruleId == 'feature-test-no-infra-import'),
        hasLength(2),
      );
    });

    test('rule F2-01A feature-player-ui-no-legacy-lookup allows analyzeCue/manualWordLookupProvider and blocks lookup/lemmatize/CoreEnDictionary/DictEntry', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/ui/good_view.dart',
        '''
class GoodView {
  void build(dynamic ref) {
    final analyzer = ref.watch(cefrAnalyzerProvider);
    final tokens = analyzer.analyzeCue('hello');
    final manual = ref.watch(manualWordLookupProvider((surfaceWord: 'hi', isMismatch: false)));
    final cache = <String, String>{};
    final hit = cache['hi'];
    print(tokens);
    print(manual);
    print(hit);
  }
}
''',
      );
      expect(
        guard
            .check(tempRoot)
            .where((v) => v.ruleId == 'feature-player-ui-no-legacy-lookup'),
        isEmpty,
      );

      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/ui/bad_view.dart',
        '''
class BadView {
  final CefrAnalyzer _fieldAnalyzer;
  BadView(this._fieldAnalyzer);

  void build(dynamic ref, CefrAnalyzer injected) {
    final analyzer = ref.watch(cefrAnalyzerProvider);
    final alias = analyzer;
    final a = analyzer.lookup('book');
    final b = ref.read(cefrAnalyzerProvider).lemmatize('books');
    final c = injected.lookup('run');
    final d = ref.watch(coreEnDictionaryProvider);
    final e = DictEntry(lemma: 'a');
    CoreEnDictionary? f;
    final g = alias..lookup('map');
    final h = analyzer.lookup;
    final i = this._fieldAnalyzer.lemmatize('maps');
    print([a, b, c, d, e, f, g, h, i]);
  }
}
''',
      );
      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'feature-player-ui-no-legacy-lookup')
          .toList();
      expect(
        violations.map((v) => v.line),
        containsAll(<int>[8, 9, 10, 11, 12, 13, 14, 15, 16]),
      );
      expect(violations, hasLength(9));
    });

    test('rule F2-01B feature-dictation-no-legacy-lookup allows DictionaryPort and blocks dictationCoreDictionaryProvider/CoreEnDictionary/CefrAnalyzer/DictEntry', () {
      _writeFile(
        tempRoot,
        'packages/feature_dictation/lib/src/application/good_dictation.dart',
        '''
class GoodDictation {
  final DictionaryPort? port;
  GoodDictation(this.port);
}
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/providers.dart',
        '''
void wire(dynamic ref) {
  final core = ref.watch(coreEnDictionaryProvider);
  final d = ref.watch(dictationDictionaryPortProvider);
  print([core, d]);
}
''',
      );
      expect(
        guard
            .check(tempRoot)
            .where((v) => v.ruleId == 'feature-dictation-no-legacy-lookup'),
        isEmpty,
      );

      _writeFile(
        tempRoot,
        'packages/feature_dictation/lib/src/application/bad_dictation.dart',
        '''
class BadDictation {
  CoreEnDictionary? d;
  DictEntry? e;
  CefrAnalyzer? a;
  void wire(dynamic ref) {
    final p = ref.watch(dictationCoreDictionaryProvider);
    final c = ref.watch(coreEnDictionaryProvider);
    final z = ref.watch(cefrAnalyzerProvider);
    print([p, c, z]);
  }
}
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/providers.dart',
        '''
void badWire(dynamic ref) {
  final x = ref.watch(dictationCoreDictionaryProvider);
  print(x);
}
''',
      );
      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'feature-dictation-no-legacy-lookup')
          .toList();
      final dictLines = violations
          .where((v) => v.path.endsWith('bad_dictation.dart'))
          .map((v) => v.line)
          .toList();
      expect(dictLines, containsAll(<int>[2, 3, 4, 6, 7, 8]));
      expect(dictLines, hasLength(6));
      expect(
        violations.where(
          (v) => v.path.endsWith('providers.dart') && v.line == 2,
        ),
        hasLength(1),
      );
    });

    test('rule F2-01C feature-player-ui-no-cefr-analyzer allows playerCueAnalysisProvider and blocks cefrAnalyzerProvider/CefrAnalyzer/analyzeCue', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/ui/good_cue_view.dart',
        '''
class GoodCueView {
  void build(dynamic ref) {
    final view = ref.watch(playerCueAnalysisProvider((text: 'hola', cueIndex: null, subtitleRevision: null, isPrimaryLanguageMismatch: false, studyLanguage: StudyLibraryId.es)));
    print(view);
  }
}
''',
      );
      expect(
        guard
            .check(tempRoot)
            .where((v) => v.ruleId == 'feature-player-ui-no-cefr-analyzer'),
        isEmpty,
      );

      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/ui/bad_cue_view.dart',
        '''
class BadCueView {
  void build(dynamic ref, CefrAnalyzer analyzer) {
    final a = ref.watch(cefrAnalyzerProvider);
    final b = a.analyzeCue('hello');
    final c = a.analyzeCue;
    print([analyzer, b, c]);
  }
}
''',
      );
      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'feature-player-ui-no-cefr-analyzer')
          .toList();
      expect(violations.map((v) => v.line), containsAll(<int>[2, 3, 4, 5]));
      expect(violations, hasLength(4));
    });
  });

  group('Issue #308 zero-waiver AST guard rule fixtures (T3-T5, #17-#21)', () {
    late Directory tempRoot;
    const guard = AstArchitectureGuard();

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('echo_issue308_guard_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('scans apps/*/integration_test/, apps/*/test/, and packages/*/test/ and fails on syntax errors', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/integration_test/broken_e2e_test.dart',
        'void main( {\n',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/test/broken_app_test.dart',
        'final x = ;\n',
      );
      _writeFile(
        tempRoot,
        'packages/engine_vfs/test/broken_pkg_test.dart',
        'class {\n',
      );

      final parsePaths = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'ast-parse-error')
          .map((v) => v.path)
          .toSet();
      expect(
        parsePaths,
        equals(<String>{
          'apps/echo_app/integration_test/broken_e2e_test.dart',
          'apps/echo_app/test/broken_app_test.dart',
          'packages/engine_vfs/test/broken_pkg_test.dart',
        }),
      );
    });

    test('rule T3 test-widgets-no-fake-async-deadlock positive allows addTearDown, sync IO, tester.runAsync, and regular test()', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/test/good_fake_async_test.dart',
        '''
import 'dart:io';

void main() {
  test('regular async test can await cancel and IO', () async {
    final dir = await Directory.systemTemp.createTemp('ok_');
    final sub = stream.listen((_) {});
    await sub.cancel();
    await dir.delete(recursive: true);
  });

  testWidgets('safe FakeAsync widget test', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ok_');
    final file = File('\${dir.path}/a.txt')..writeAsStringSync('hi');
    final sub = stream.listen((_) {});
    addTearDown(() async {
      await sub.cancel();
      await dir.delete(recursive: true);
    });
    await tester.runAsync(() async {
      await file.readAsString();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      await server.close();
    });
  });
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'test-widgets-no-fake-async-deadlock')
          .toList();
      expect(violations, isEmpty);
    });

    test('rule T3 test-widgets-no-fake-async-deadlock negative catches inline await cancel and unguarded async dart:io in testWidgets', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/test/bad_fake_async_test.dart',
        '''
import 'dart:io';

void main() {
  testWidgets('deadlocking FakeAsync widget test', (tester) async {
    final dir = await Directory.systemTemp.createTemp('bad_');
    final file = File('\${dir.path}/a.txt');
    await file.writeAsString('boom');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sub = stream.listen((_) {});
    await sub.cancel();
    await server.close();
  });
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'test-widgets-no-fake-async-deadlock')
          .toList();
      expect(violations.map((v) => v.line), containsAll(<int>[5, 7, 8, 10]));
      final err = StringBuffer();
      expect(runArchitectureGuardCli(<String>[tempRoot.path], err: err), 1);
      expect(err.toString(), contains('[test-widgets-no-fake-async-deadlock]'));
    });

    test('rule T4 test-echo-app-requires-device-class positive allows explicit hostOs+hostFormFactor and shared helper', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/integration_test/good_bootstrap_e2e_test.dart',
        '''
void main() {
  testWidgets('explicit device class', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildRootProviderOverrides(
          hostOs: HostOperatingSystem.ios,
          hostFormFactor: DeviceFormFactor.phone,
        ),
        child: const EchoApp(),
      ),
    );
  });
}
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/test/good_helper_test.dart',
        '''
void main() {
  testWidgets('uses shared helper', (tester) async {
    await tester.pumpWidget(
      buildEchoAppTestWidget(),
    );
    const app = EchoApp();
    print(app);
  });
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'test-echo-app-requires-device-class')
          .toList();
      expect(violations, isEmpty);
    });

    test('rule T4 test-echo-app-requires-device-class negative rejects missing hostOs/hostFormFactor in integration_test and app test', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/integration_test/bad_bootstrap_e2e_test.dart',
        '''
void main() {
  testWidgets('missing hostOs and hostFormFactor', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: buildRootProviderOverrides(
          onboardingCompleted: true,
        ),
        child: const EchoApp(),
      ),
    );
  });
}
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/test/bare_echo_app_test.dart',
        '''
void main() {
  testWidgets('bare EchoApp mount', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: EchoApp()));
  });
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'test-echo-app-requires-device-class')
          .toList();
      expect(
        violations.any((v) =>
            v.path == 'apps/echo_app/integration_test/bad_bootstrap_e2e_test.dart' &&
            v.line == 5),
        isTrue,
      );
      expect(
        violations.any((v) =>
            v.path == 'apps/echo_app/test/bare_echo_app_test.dart' &&
            v.line == 3),
        isTrue,
      );
      final err = StringBuffer();
      expect(runArchitectureGuardCli(<String>[tempRoot.path], err: err), 1);
      expect(err.toString(), contains('[test-echo-app-requires-device-class]'));
    });

    test('rule T5 test-no-unisolated-rfc1918-ip positive allows synthetic SmbTransport/VfsAdapter and pure unit tests', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/integration_test/good_smb_e2e_test.dart',
        '''
final class _FakeVfs implements VfsAdapter {}
void main() {
  testWidgets('synthetic transport', (tester) async {
    final transport = InMemorySmbTransport();
    const uri = 'smb://192.168.1.42/Share/ep1.mkv';
    print([transport, uri, _FakeVfs()]);
  });
}
''',
      );
      _writeFile(
        tempRoot,
        'packages/core_foundation/test/good_ssrf_unit_test.dart',
        '''
void main() {
  test('classifies private IP string', () {
    expect(isPrivate('http://10.0.0.5/test'), isTrue);
  });
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'test-no-unisolated-rfc1918-ip')
          .toList();
      expect(violations, isEmpty);
    });

    test('rule T5 test-no-unisolated-rfc1918-ip negative rejects hardcoded RFC1918 IPs without synthetic transport', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/integration_test/bad_lan_probe_e2e_test.dart',
        '''
void main() {
  testWidgets('real LAN IP without transport injection', (tester) async {
    const lanA = 'smb://192.168.1.50/TV/ep1.mkv';
    const lanB = 'http://10.20.30.40:8080/dav';
    const lanC = 'smb://172.16.5.9/Media';
    print([lanA, lanB, lanC]);
  });
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'test-no-unisolated-rfc1918-ip')
          .toList();
      expect(violations.map((v) => v.line), equals(<int>[3, 4, 5]));
      final err = StringBuffer();
      expect(runArchitectureGuardCli(<String>[tempRoot.path], err: err), 1);
      expect(err.toString(), contains('[test-no-unisolated-rfc1918-ip]'));
    });

    test('rule #17 composition-root-dispose-wiring positive allows providers registering ref.onDispose and non-disposable services', () {
      _writeFile(
        tempRoot,
        'packages/adapter_media/lib/src/sample_adapter.dart',
        '''
final class SampleDisposableAdapter {
  Future<void> dispose() async {}
}
final class PureStatelessAdapter {}
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/providers.dart',
        '''
final okDisposableProvider = Provider<SampleDisposableAdapter>((ref) {
  final adapter = SampleDisposableAdapter();
  ref.onDispose(() {
    adapter.dispose();
  });
  return adapter;
});

final okStatelessProvider = Provider<PureStatelessAdapter>((ref) {
  return PureStatelessAdapter();
});

final okBorrowedWrapperProvider = Provider<HttpStreamUrlValidator>((ref) {
  return HttpStreamUrlValidator(httpClient: ref.watch(vfsHttpClientProvider));
});
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'composition-root-dispose-wiring')
          .toList();
      expect(violations, isEmpty);
    });

    test('rule #17 composition-root-dispose-wiring negative catches missing ref.onDispose on disposable singletons in composition root', () {
      _writeFile(
        tempRoot,
        'packages/adapter_media/lib/src/sample_adapter.dart',
        '''
final class SampleDisposableAdapter {
  Future<void> dispose() async {}
}
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/providers.dart',
        '''
final leakedProvider = Provider<SampleDisposableAdapter>((ref) {
  return SampleDisposableAdapter();
});
List<Object> overrides() => <Object>[
  playbackTransportPortProvider.overrideWith((ref) {
    return MediaKitEngineAdapter();
  }),
];
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/composition_root.dart',
        '''
List<Object> rootOverrides() => <Object>[
  vfsAdapterFactoryProvider.overrideWith((ref) {
    final transport = CompositeSmbTransport();
    return (_, __) => transport;
  }),
];
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'composition-root-dispose-wiring')
          .toList();
      expect(
        violations
            .where((v) => v.path == 'apps/echo_app/lib/src/providers.dart')
            .map((v) => v.line),
        equals(<int>[1, 5]),
      );
      expect(
        violations
            .where((v) => v.path == 'apps/echo_app/lib/src/composition_root.dart')
            .map((v) => v.line),
        equals(<int>[2]),
      );
      final err = StringBuffer();
      expect(runArchitectureGuardCli(<String>[tempRoot.path], err: err), 1);
      expect(err.toString(), contains('[composition-root-dispose-wiring]'));
    });

    test('rule #18 no-nullable-enum-inequality positive allows explicit null handling, ==, and != null', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/application/safe_enum.dart',
        '''
enum ShadowPhase { none, recording, comparing }
final class Holder { const Holder(this.phase); final ShadowPhase phase; }

bool checkSafe(Holder? h) {
  final a = h != null && h.phase != ShadowPhase.none;
  final b = (h?.phase ?? ShadowPhase.none) != ShadowPhase.none;
  final c = h?.phase == ShadowPhase.comparing;
  final d = h?.phase != null;
  return a || b || c || d;
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'no-nullable-enum-inequality')
          .toList();
      expect(violations, isEmpty);
    });

    test('rule #18 no-nullable-enum-inequality negative catches nullable-chain enum != on both sides', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/application/bad_enum.dart',
        '''
enum ShadowPhase { none, recording }
final class Holder { const Holder(this.phase); final ShadowPhase phase; }

bool checkBad(Holder? h) {
  if (h?.phase != ShadowPhase.none) return true;
  if (ShadowPhase.none != h?.phase) return true;
  return false;
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'no-nullable-enum-inequality')
          .toList();
      expect(violations.map((v) => v.line), equals(<int>[5, 6]));
      final err = StringBuffer();
      expect(runArchitectureGuardCli(<String>[tempRoot.path], err: err), 1);
      expect(err.toString(), contains('[no-nullable-enum-inequality]'));
    });

    test('rule #19 feature-ui-no-direct-snackbar positive allows showEchoToast in feature_* and SnackBar fallback in core_style', () {
      _writeFile(
        tempRoot,
        'packages/core_style/lib/src/echo_toast.dart',
        '''
void fallbackToast(dynamic context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: msg));
}
''',
      );
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/ui/good_toast.dart',
        '''
// Never call ScaffoldMessenger or SnackBar here.
void notify(dynamic context) {
  showEchoToast(context, 'Saved');
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'feature-ui-no-direct-snackbar')
          .toList();
      expect(violations, isEmpty);
    });

    test('rule #19 feature-ui-no-direct-snackbar negative catches ScaffoldMessenger and SnackBar in feature_*', () {
      _writeFile(
        tempRoot,
        'packages/feature_import/lib/src/ui/bad_toast.dart',
        '''
void notify(dynamic context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: 'Imported'),
  );
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'feature-ui-no-direct-snackbar')
          .toList();
      expect(violations.map((v) => v.line), containsAll(<int>[2, 3]));
      final err = StringBuffer();
      expect(runArchitectureGuardCli(<String>[tempRoot.path], err: err), 1);
      expect(err.toString(), contains('[feature-ui-no-direct-snackbar]'));
    });

    test('rule #20 no-hardcoded-managed-local-ref-literal positive allows MediaSourceHandle definitions and doc comments', () {
      _writeFile(
        tempRoot,
        'packages/core_foundation/lib/src/media_source_handle.dart',
        '''
final class MediaSourceHandle {
  static const String localBookmarkSchemePrefix = 'local-bookmark://';
  static const String photoAssetSchemePrefix = 'phasset://';
}
''',
      );
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/resolver.dart',
        '''
/// Handles `local-bookmark://` and `phasset://` via MediaSourceHandle.
bool isManaged(String uri) => MediaSourceHandle.isManagedLocalReference(uri);
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'no-hardcoded-managed-local-ref-literal')
          .toList();
      expect(violations, isEmpty);
    });

    test('rule #20 no-hardcoded-managed-local-ref-literal negative catches hardcoded local-bookmark:// and phasset:// outside MediaSourceHandle', () {
      _writeFile(
        tempRoot,
        'apps/echo_app/lib/src/bad_resolver.dart',
        '''
bool isManaged(String uri) {
  return uri.startsWith('local-bookmark://') || uri.startsWith('phasset://');
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'no-hardcoded-managed-local-ref-literal')
          .toList();
      expect(violations, hasLength(2));
      expect(violations.every((v) => v.line == 2), isTrue);
      final err = StringBuffer();
      expect(runArchitectureGuardCli(<String>[tempRoot.path], err: err), 1);
      expect(
        err.toString(),
        contains('[no-hardcoded-managed-local-ref-literal]'),
      );
    });

    test('rule #21 gesture-detector-empty-callback-semantics positive allows excludeFromSemantics: true, non-empty callbacks, and non-interactive children', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/ui/good_bar.dart',
        '''
Object buildBar() {
  final a = GestureDetector(
    excludeFromSemantics: true,
    onTap: () {},
    child: Row(children: <Object>[InkWell(onTap: () {}), IconButton(onPressed: () {})]),
  );
  final b = GestureDetector(
    onTap: () { print('real'); },
    child: Row(children: <Object>[InkWell(onTap: () {})]),
  );
  final c = GestureDetector(
    onTap: () {},
    child: Semantics(button: false, child: Opacity(child: DecoratedBox())),
  );
  return <Object>[a, b, c];
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'gesture-detector-empty-callback-semantics')
          .toList();
      expect(violations, isEmpty);
    });

    test('rule #21 gesture-detector-empty-callback-semantics negative catches empty-callback GestureDetector wrapping interactive children without excludeFromSemantics: true', () {
      _writeFile(
        tempRoot,
        'packages/feature_player/lib/src/ui/bad_bar.dart',
        '''
Object buildBar() {
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {},
    child: Row(
      children: <Object>[
        InkWell(onTap: () {}),
        IconButton(onPressed: () {}),
      ],
    ),
  );
}
''',
      );

      final violations = guard
          .check(tempRoot)
          .where((v) => v.ruleId == 'gesture-detector-empty-callback-semantics')
          .toList();
      expect(violations, hasLength(1));
      expect(violations.single.line, 2);
      final err = StringBuffer();
      expect(runArchitectureGuardCli(<String>[tempRoot.path], err: err), 1);
      expect(
        err.toString(),
        contains('[gesture-detector-empty-callback-semantics]'),
      );
    });
  });

  group('Flutter testWidgets 30s defaultTestTimeout invariant (#306)', () {
    List<String> findTimeoutConfigViolations(Directory root) {
      final violations = <String>[];
      final dartTestFile = File(p.join(root.path, 'dart_test.yaml'));
      if (!dartTestFile.existsSync()) {
        violations.add('missing root dart_test.yaml');
      } else {
        final cfg = loadYaml(dartTestFile.readAsStringSync());
        if (cfg is! YamlMap ||
            cfg['timeout'] != '30s' ||
            cfg['reporter'] != 'expanded') {
          violations.add(
            'dart_test.yaml must set timeout: 30s and reporter: expanded',
          );
        }
      }

      final rootPubspec =
          loadYaml(File(p.join(root.path, 'pubspec.yaml')).readAsStringSync())
              as YamlMap;
      final workspace = (rootPubspec['workspace'] as YamlList).cast<String>();
      for (final relPath in workspace) {
        final pubspecFile = File(p.join(root.path, relPath, 'pubspec.yaml'));
        final testDir = Directory(p.join(root.path, relPath, 'test'));
        if (!pubspecFile.existsSync() || !testDir.existsSync()) continue;

        final pubspec = loadYaml(pubspecFile.readAsStringSync()) as YamlMap;
        final deps = pubspec['dependencies'];
        final devDeps = pubspec['dev_dependencies'];
        final usesFlutter = (deps is YamlMap && deps.containsKey('flutter')) ||
            (devDeps is YamlMap && devDeps.containsKey('flutter_test'));
        if (!usesFlutter) continue;

        final configFile =
            File(p.join(testDir.path, 'flutter_test_config.dart'));
        if (!configFile.existsSync()) {
          violations.add('$relPath: missing test/flutter_test_config.dart');
          continue;
        }
        final src = configFile.readAsStringSync();
        if (!src.contains('Future<void> testExecutable(') ||
            !src.contains('AutomatedTestWidgetsFlutterBinding') ||
            !src.contains(
              'defaultTestTimeout = const Timeout(Duration(seconds: 30));',
            )) {
          violations.add(
            '$relPath: test/flutter_test_config.dart must set '
            'AutomatedTestWidgetsFlutterBinding.defaultTestTimeout to 30s',
          );
        }
      }
      return violations;
    }

    test('real workspace enforces 30s dart_test.yaml and testWidgets timeout across all Flutter packages', () {
      final violations = findTimeoutConfigViolations(Directory.current);
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('negative fixture rejects a new Flutter package missing test/flutter_test_config.dart', () async {
      final tempRoot =
          await Directory.systemTemp.createTemp('echo_timeout_guard_neg_');
      addTearDown(() async {
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });
      _writeFile(
        tempRoot,
        'dart_test.yaml',
        'timeout: 30s\nreporter: expanded\n',
      );
      _writeFile(
        tempRoot,
        'pubspec.yaml',
        'name: ws\nworkspace:\n  - packages/new_flutter_pkg\n',
      );
      _writeFile(
        tempRoot,
        'packages/new_flutter_pkg/pubspec.yaml',
        'name: new_flutter_pkg\ndev_dependencies:\n  flutter_test:\n    sdk: flutter\n',
      );
      _writeFile(
        tempRoot,
        'packages/new_flutter_pkg/test/sample_test.dart',
        'void main() {}\n',
      );

      final violations = findTimeoutConfigViolations(tempRoot);
      expect(
        violations,
        equals(<String>[
          'packages/new_flutter_pkg: missing test/flutter_test_config.dart',
        ]),
      );
    });
  });
}

void _writeFile(Directory root, String relPath, String content) {
  final file = File('${root.path}${Platform.pathSeparator}$relPath');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}
