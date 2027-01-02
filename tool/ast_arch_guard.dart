import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Ratchet gate status for an architecture rule.
enum ArchRuleStatus { enabled, pending }

/// Repository scopes parsed by the unified AST architecture guard framework.
enum ArchScope {
  packagesLib,
  appsLib,
  tool,
  featureTest,
  packageTest,
  appTest,
  appIntegrationTest,
}

/// `pubspec.yaml` dependency section checked by architecture rules.
enum PubspecDepSection { dependencies, devDependencies, dependencyOverrides }

/// Dart directive kind captured from the AST.
enum DirectiveKind { importDirective, exportDirective, partDirective, partOfDirective }

/// Single violation emitted by [AstArchitectureGuard].
final class ArchViolation {
  const ArchViolation({
    required this.ruleId,
    required this.path,
    required this.line,
    required this.detail,
  });

  final String ruleId;
  final String path;
  final int line;
  final String detail;

  @override
  String toString() => '[$ruleId] $path:$line: $detail';
}

/// Summary returned by [AstArchitectureGuard.checkWithStats].
final class ArchScanReport {
  const ArchScanReport({
    required this.violations,
    required this.enabledRuleCount,
    required this.pendingRuleCount,
    required this.dartFileCount,
    required this.pubspecCount,
  });

  final List<ArchViolation> violations;
  final int enabledRuleCount;
  final int pendingRuleCount;
  final int dartFileCount;
  final int pubspecCount;
}

typedef ArchRuleEvaluator = List<ArchViolation> Function(RepoSnapshot snapshot);

/// Metadata and optional evaluator for one rule in the ratchet registry.
final class ArchRuleSpec {
  const ArchRuleSpec({
    required this.catalogId,
    required this.id,
    required this.status,
    required this.targetTicket,
    required this.description,
    this.evaluator,
  });

  final String catalogId;
  final String id;
  final ArchRuleStatus status;
  final String targetTicket;
  final String description;
  final ArchRuleEvaluator? evaluator;
}

/// Parsed dependency entry from a `pubspec.yaml` map with its 1-based line.
final class PubspecDepEntry {
  const PubspecDepEntry({
    required this.name,
    required this.section,
    required this.line,
  });

  final String name;
  final PubspecDepSection section;
  final int line;
}

/// Parsed `pubspec.yaml` metadata for a workspace package or app.
final class ParsedPubspec {
  const ParsedPubspec({
    required this.dirName,
    required this.packageName,
    required this.relPath,
    required this.isApp,
    required this.dependencies,
    required this.devDependencies,
    required this.dependencyOverrides,
    this.parseError,
  });

  final String dirName;
  final String packageName;
  final String relPath;
  final bool isApp;
  final List<PubspecDepEntry> dependencies;
  final List<PubspecDepEntry> devDependencies;
  final List<PubspecDepEntry> dependencyOverrides;
  final ({int line, String message})? parseError;

  Iterable<PubspecDepEntry> get allDependencies sync* {
    yield* dependencies;
    yield* devDependencies;
    yield* dependencyOverrides;
  }
}

/// Extracted directive URI target from an `import`, `export`, `part`, or `part of`.
final class DirectiveRef {
  const DirectiveRef({
    required this.kind,
    required this.uri,
    required this.line,
    this.prefix,
    this.shownNames = const <String>[],
  });

  final DirectiveKind kind;
  final String uri;
  final int line;
  final String? prefix;
  final List<String> shownNames;

  String get kindLabel => switch (kind) {
        DirectiveKind.importDirective => 'import',
        DirectiveKind.exportDirective => 'export',
        DirectiveKind.partDirective => 'part',
        DirectiveKind.partOfDirective => 'part of',
      };
}

/// Normalized target classification for a [DirectiveRef].
final class ResolvedDirective {
  const ResolvedDirective({
    this.dartLibrary,
    this.packageName,
    this.resolvedRelPath,
    this.escapedPackageBoundary = false,
  });

  final String? dartLibrary;
  final String? packageName;
  final String? resolvedRelPath;
  final bool escapedPackageBoundary;
}

/// Parsed Dart source file within the repository snapshot.
final class ParsedDartFile {
  const ParsedDartFile({
    required this.scope,
    required this.packageName,
    required this.relPath,
    required this.isL10n,
    required this.content,
    required this.unit,
    required this.lineInfo,
    required this.directives,
    required this.parseErrors,
  });

  final ArchScope scope;
  final String packageName;
  final String relPath;
  final bool isL10n;
  final String content;
  final CompilationUnit unit;
  final LineInfo lineInfo;
  final List<DirectiveRef> directives;
  final List<({int line, String message})> parseErrors;

  int lineOf(int offset) => lineInfo.getLocation(offset).lineNumber;
}

/// Pre-parsed repository snapshot shared across all AST rules.
final class RepoSnapshot {
  const RepoSnapshot({
    required this.repoRoot,
    required this.dartFiles,
    required this.pubspecs,
    required this.workspacePackages,
  });

  final Directory repoRoot;
  final List<ParsedDartFile> dartFiles;
  final List<ParsedPubspec> pubspecs;
  final Set<String> workspacePackages;

  Iterable<ParsedDartFile> packageLibFiles(String dirName) => dartFiles.where(
        (f) => f.scope == ArchScope.packagesLib && f.packageName == dirName,
      );

  Iterable<ParsedDartFile> get engineLibFiles => dartFiles.where(
        (f) =>
            f.scope == ArchScope.packagesLib &&
            f.packageName.startsWith('engine_'),
      );

  Iterable<ParsedDartFile> get featureLibFiles => dartFiles.where(
        (f) =>
            f.scope == ArchScope.packagesLib &&
            f.packageName.startsWith('feature_'),
      );

  Iterable<ParsedDartFile> get presentationFiles => dartFiles.where(
        (f) =>
            !f.isL10n &&
            ((f.scope == ArchScope.packagesLib &&
                    f.packageName.startsWith('feature_')) ||
                f.scope == ArchScope.appsLib),
      );
}

/// Unified ratchet registry covering 16 production rules, 2 test guards, and
/// 4 legacy AST-upgraded rules. Pending rules remain inactive until the PR
/// that clears their violations flips [ArchRuleSpec.status] to enabled.
const List<ArchRuleSpec> architectureRuleRegistry = <ArchRuleSpec>[
  ArchRuleSpec(
    catalogId: '#1',
    id: 'ui-layer-dep',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-17',
    description:
        'feature_*/lib/src/ui/ may depend only on own application/, core_foundation, and core_style.',
    evaluator: _checkUiLayerDep,
  ),
  ArchRuleSpec(
    catalogId: '#2',
    id: 'application-layer-dep',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-17',
    description:
        'feature_*/lib/src/application/ must remain pure Dart without Flutter, dart:ui, Drift, adapter_*, or sibling feature_*.',
    evaluator: _checkApplicationLayerDep,
  ),
  ArchRuleSpec(
    catalogId: '#3',
    id: 'engine-layer-dep',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-17',
    description:
        'engine_* may depend only on core_foundation, Dart-only riverpod, and pure Dart utilities.',
    evaluator: _checkEngineLayerDep,
  ),
  ArchRuleSpec(
    catalogId: '#4',
    id: 'engine-no-sibling-import',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-17',
    description: 'engine_* packages must not import other engine_* packages.',
    evaluator: _checkEngineNoSiblingImport,
  ),
  ArchRuleSpec(
    catalogId: '#5',
    id: 'adapter-layer-dep',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-17',
    description:
        'adapter_* must not depend on other adapter_*, feature_*, or apps/echo_app.',
    evaluator: _checkAdapterLayerDep,
  ),
  ArchRuleSpec(
    catalogId: '#6',
    id: 'table-write-ownership',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-04',
    description: 'Only adapter_storage may perform database table writes.',
    evaluator: _checkTableWriteOwnership,
  ),
  ArchRuleSpec(
    catalogId: '#7',
    id: 'cross-package-result-contract',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-17',
    description: 'Cross-package APIs must return Result<T, EchoError>.',
    evaluator: _checkCrossPackageResultContract,
  ),
  ArchRuleSpec(
    catalogId: '#8',
    id: 'long-task-cancel-progress',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-17',
    description:
        'Long-running tasks must accept CancelToken and emit Stream<TaskProgress>.',
    evaluator: _checkLongTaskCancelProgress,
  ),
  ArchRuleSpec(
    catalogId: '#9',
    id: 'concrete-impl-location',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-10',
    description:
        'Concrete implementations (EchoDatabase, MediaKit*, Smb*Adapter, Platform*) belong only in adapter_*, app platform glue, or composition root.',
    evaluator: _checkConcreteImplLocation,
  ),
  ArchRuleSpec(
    catalogId: '#10',
    id: 'platform-identity-allowlist',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-03',
    description:
        'Platform.is* and defaultTargetPlatform are allowed only in platform_*.dart adapters and the single DeviceClass signal source.',
    evaluator: _checkPlatformIdentityAllowlist,
  ),
  ArchRuleSpec(
    catalogId: '#11',
    id: 'port-placeholder-must-throw',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-05',
    description:
        'Port Provider placeholders must throw explicitly when not overridden.',
    evaluator: _checkPortPlaceholderMustThrow,
  ),
  ArchRuleSpec(
    catalogId: '#12',
    id: 'no-hardcoded-color',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-02',
    description:
        'feature_*/lib/ and apps/*/lib/ (excluding /l10n/) must use EchoStyleTokens instead of Color(...), Color.from*, or Colors.* (except Colors.transparent).',
    evaluator: _checkNoHardcodedColor,
  ),
  ArchRuleSpec(
    catalogId: '#13',
    id: 'core-foundation-self-guard',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-02',
    description:
        'core_foundation may depend only on meta (and pure Dart dev lint/test tooling) and pure Dart stdlib, forbidding Flutter, dart:ui, dart:ffi, Drift, SDKs, overrides, and reverse dependencies.',
    evaluator: _checkCoreFoundationSelfGuard,
  ),
  ArchRuleSpec(
    catalogId: '#14',
    id: 'no-cross-engine-type-bypass',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-02',
    description:
        'engine_* packages must not expose or reference another engine_* package or its public types directly or transitively.',
    evaluator: _checkNoCrossEngineTypeBypass,
  ),
  ArchRuleSpec(
    catalogId: '#15',
    id: 'no-width-as-device-identity',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-03',
    description:
        'Window width breakpoints must never masquerade as device identity (ADR-0005).',
    evaluator: _checkNoWidthAsDeviceIdentity,
  ),
  ArchRuleSpec(
    catalogId: '#16',
    id: 'no-style-id-branch',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-02',
    description:
        'feature_*/lib/ and apps/*/lib/ (excluding /l10n/) must not branch on styleId (equality, switch, or Dart 3 pattern matching).',
    evaluator: _checkNoStyleIdBranch,
  ),
  ArchRuleSpec(
    catalogId: 'F2-01',
    id: 'f2-dual-channel-isolation',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F2-01',
    description:
        'Blind-gloss channel (ContextGlossPort / blind_* / context_gloss_*) must never reference DictionaryPort or legacy dictionary/storage layers; enhanced sense resolvers (ContextSenseResolverPort / semantic_pack_*) must never reference BasicLexiconGlossPort; and DictionaryPort implementations must never reference the blind-gloss channel (ADR-0009, ADR-0010).',
    evaluator: _checkF2DualChannelIsolation,
  ),
  ArchRuleSpec(
    catalogId: 'F2-01A',
    id: 'feature-player-ui-no-legacy-lookup',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F2-01A',
    description:
        'packages/feature_player/lib/src/ui/ must not call CefrAnalyzer.lookup/lemmatize or reference coreEnDictionaryProvider/CoreEnDictionary/DictEntry (use manualWordLookupProvider / DictionaryPort; analyzeCue stays out of scope for #217).',
    evaluator: _checkFeaturePlayerUiNoLegacyLookup,
  ),
  ArchRuleSpec(
    catalogId: 'F2-01B',
    id: 'feature-dictation-no-legacy-lookup',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F2-01B',
    description:
        'packages/feature_dictation/lib/ must not reference dictationCoreDictionaryProvider/CoreEnDictionary/CefrAnalyzer/cefrAnalyzerProvider/DictEntry, and apps/echo_app/lib/ must not wire dictationCoreDictionaryProvider (use DictionaryPort via dictationDictionaryPortProvider, #220).',
    evaluator: _checkFeatureDictationNoLegacyLookup,
  ),
  ArchRuleSpec(
    catalogId: 'F2-01C',
    id: 'feature-player-ui-no-cefr-analyzer',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F2-01C',
    description:
        'packages/feature_player/lib/ must not reference cefrAnalyzerProvider/CefrAnalyzer or call .analyzeCue(...) (route cue analysis exclusively through universal CueGlossSnapshot / playerCueAnalysisProvider, #222, ADR-0010).',
    evaluator: _checkFeaturePlayerUiNoCefrAnalyzer,
  ),
  ArchRuleSpec(
    catalogId: 'F1-08',
    id: 'engine-vfs-no-sdk',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-08',
    description:
        'engine_vfs must remain a pure Dart port package with zero third-party SDKs, database drivers, Flutter/dart:ui/dart:ffi, or adapter dependencies (ADR-0007, #148).',
    evaluator: _checkEngineVfsNoSdk,
  ),
  ArchRuleSpec(
    catalogId: 'F1-09',
    id: 'no-legacy-provider-gateway',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-09',
    description:
        'Forbids legacy HttpSubtitleGatewayClient, WyzieSubtitleProvider, wyzieSubs, CoverScraperSource symbols, package:http in engine_subtitle/engine_media/feature_player/feature_settings, and adapter_providers imports outside apps/ (ADR-0007, #149).',
    evaluator: _checkNoLegacyProviderGateway,
  ),
  ArchRuleSpec(
    catalogId: 'F1-10',
    id: 'feature-player-no-media-kit',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-10',
    description:
        'feature_player must have zero media_kit or adapter_media dependencies, directives, or concrete video SDK references (VideoController/VideoState/MediaKitEngineAdapter) (ADR-0007, #150).',
    evaluator: _checkFeaturePlayerNoMediaKit,
  ),
  ArchRuleSpec(
    catalogId: 'T1',
    id: 'feature-test-no-infra-import',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-17',
    description:
        'packages/feature_*/test/ must not import core_database, drift, or adapter_*.',
    evaluator: _checkFeatureTestNoInfraImport,
  ),
  ArchRuleSpec(
    catalogId: 'T2',
    id: 'feature-test-no-surface-size-device-mock',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-03',
    description:
        'packages/feature_*/test/ skeleton tests must inject fake DeviceClass rather than relying on setSurfaceSize.',
    evaluator: _checkFeatureTestNoSurfaceSizeDeviceMock,
  ),
  ArchRuleSpec(
    catalogId: 'T3',
    id: 'test-widgets-no-fake-async-deadlock',
    status: ArchRuleStatus.enabled,
    targetTicket: '#308',
    description:
        'testWidgets bodies (FakeAsync) must not directly await *.cancel() (use addTearDown) or invoke unguarded async dart:io calls outside tester.runAsync(...).',
    evaluator: _checkTestWidgetsNoFakeAsyncDeadlock,
  ),
  ArchRuleSpec(
    catalogId: 'T4',
    id: 'test-echo-app-requires-device-class',
    status: ArchRuleStatus.enabled,
    targetTicket: '#308',
    description:
        'Tests and integration_test/ files mounting EchoApp must explicitly initialize DeviceClass (hostOs + hostFormFactor) or use the shared EchoApp test bootstrap helper (ADR-0005).',
    evaluator: _checkTestEchoAppRequiresDeviceClass,
  ),
  ArchRuleSpec(
    catalogId: 'T5',
    id: 'test-no-unisolated-rfc1918-ip',
    status: ArchRuleStatus.enabled,
    targetTicket: '#308',
    description:
        'Tests must not embed RFC1918 private IPv4 literals (10.*, 192.168.*, 172.16-31.*) without an explicitly injected synthetic transport or network fake.',
    evaluator: _checkTestNoUnisolatedRfc1918Ip,
  ),
  ArchRuleSpec(
    catalogId: '#17',
    id: 'composition-root-dispose-wiring',
    status: ArchRuleStatus.enabled,
    targetTicket: '#308',
    description:
        'Composition-root providers constructing disposable adapter singletons must register ref.onDispose(...) (#279).',
    evaluator: _checkCompositionRootDisposeWiring,
  ),
  ArchRuleSpec(
    catalogId: '#18',
    id: 'no-nullable-enum-inequality',
    status: ArchRuleStatus.enabled,
    targetTicket: '#308',
    description:
        'Forbid nullable-chain enum inequality (?.field != EnumType.value) without explicit null handling (#275, #282).',
    evaluator: _checkNoNullableEnumInequality,
  ),
  ArchRuleSpec(
    catalogId: '#19',
    id: 'feature-ui-no-direct-snackbar',
    status: ArchRuleStatus.enabled,
    targetTicket: '#308',
    description:
        'feature_*/lib/ must use unified top Toast (showEchoToast in core_style) instead of direct ScaffoldMessenger / SnackBar calls (#273).',
    evaluator: _checkFeatureUiNoDirectSnackBar,
  ),
  ArchRuleSpec(
    catalogId: '#20',
    id: 'no-hardcoded-managed-local-ref-literal',
    status: ArchRuleStatus.enabled,
    targetTicket: '#308',
    description:
        'Forbid hardcoded local-bookmark:// and phasset:// scheme literals outside MediaSourceHandle (#261).',
    evaluator: _checkNoHardcodedManagedLocalRefLiteral,
  ),
  ArchRuleSpec(
    catalogId: '#21',
    id: 'gesture-detector-empty-callback-semantics',
    status: ArchRuleStatus.enabled,
    targetTicket: '#308',
    description:
        'Empty-callback GestureDetector wrapping interactive children must set excludeFromSemantics: true so XCUITest / accessibility semantics are not swallowed (#297).',
    evaluator: _checkGestureDetectorEmptyCallbackSemantics,
  ),
  ArchRuleSpec(
    catalogId: '#22',
    id: 'adr-id-unique-and-consistent',
    status: ArchRuleStatus.enabled,
    targetTicket: '#318',
    description:
        'docs/adr/ must enforce strictly unique four-digit ADR prefixes, matching H1 "# ADR-NNNN:" headings, and valid relative links in docs/adr/INDEX.md (#318).',
    evaluator: _checkAdrIdUniqueAndConsistent,
  ),
  ArchRuleSpec(
    catalogId: 'legacy-engine-dep',
    id: 'engine-dep-direction',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-02',
    description:
        'engine_* pubspec.yaml must not depend on feature_*, core_style, flutter, material_ui, or cupertino_ui.',
    evaluator: _checkEngineDepDirection,
  ),
  ArchRuleSpec(
    catalogId: 'legacy-engine-import',
    id: 'engine-no-ui-or-feature-import',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-02',
    description:
        'engine_*/lib/ must not import/export Flutter UI, material_ui, cupertino_ui, core_style, or feature_*.',
    evaluator: _checkEngineNoUiOrFeatureImport,
  ),
  ArchRuleSpec(
    catalogId: 'legacy-feature-dep',
    id: 'feature-no-sibling-dep',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-02',
    description: 'feature_* pubspec.yaml must not depend on sibling feature_*.',
    evaluator: _checkFeatureNoSiblingDep,
  ),
  ArchRuleSpec(
    catalogId: 'legacy-feature-import',
    id: 'feature-no-sibling-import',
    status: ArchRuleStatus.enabled,
    targetTicket: 'F1-02',
    description: 'feature_*/lib/ must not import/export sibling feature_*.',
    evaluator: _checkFeatureNoSiblingImport,
  ),
];

/// Pure `package:analyzer` AST zero-waiver architecture guard engine.
final class AstArchitectureGuard {
  const AstArchitectureGuard();

  /// Scans [repoRoot] and returns violations from all enabled rules.
  List<ArchViolation> check(Directory repoRoot) =>
      checkWithStats(repoRoot).violations;

  /// Scans [repoRoot] and returns violations along with rule/file counts.
  ArchScanReport checkWithStats(Directory repoRoot) {
    final canonicalRoot = Directory(p.normalize(repoRoot.absolute.path));
    final snapshot = _buildSnapshot(canonicalRoot);
    final violations = <ArchViolation>[];

    for (final pubspec in snapshot.pubspecs) {
      final err = pubspec.parseError;
      if (err != null) {
        violations.add(
          ArchViolation(
            ruleId: 'pubspec-parse-error',
            path: pubspec.relPath,
            line: err.line,
            detail: err.message,
          ),
        );
      }
    }

    for (final file in snapshot.dartFiles) {
      for (final err in file.parseErrors) {
        violations.add(
          ArchViolation(
            ruleId: 'ast-parse-error',
            path: file.relPath,
            line: err.line,
            detail: err.message,
          ),
        );
      }
    }

    var enabledCount = 0;
    var pendingCount = 0;
    for (final rule in architectureRuleRegistry) {
      if (rule.status == ArchRuleStatus.enabled) {
        enabledCount++;
        final evaluator = rule.evaluator;
        if (evaluator == null) {
          throw StateError('Enabled rule "${rule.id}" has no evaluator.');
        }
        violations.addAll(evaluator(snapshot));
      } else {
        pendingCount++;
      }
    }

    violations.sort((a, b) {
      final byPath = a.path.compareTo(b.path);
      if (byPath != 0) return byPath;
      final byLine = a.line.compareTo(b.line);
      if (byLine != 0) return byLine;
      return a.ruleId.compareTo(b.ruleId);
    });

    return ArchScanReport(
      violations: violations,
      enabledRuleCount: enabledCount,
      pendingRuleCount: pendingCount,
      dartFileCount: snapshot.dartFiles.length,
      pubspecCount: snapshot.pubspecs.length,
    );
  }
}

// ---------------------------------------------------------------------------
// Snapshot & directive parsing
// ---------------------------------------------------------------------------

RepoSnapshot _buildSnapshot(Directory repoRoot) {
  final dartFiles = <ParsedDartFile>[];
  final pubspecs = <ParsedPubspec>[];
  final workspacePackages = <String>{};

  void scanContainer(String containerName, {required bool isApp}) {
    final containerDir = Directory(p.join(repoRoot.path, containerName));
    if (!containerDir.existsSync()) return;
    final subDirs = containerDir.listSync().whereType<Directory>().toList()
      ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    for (final subDir in subDirs) {
      final dirName = p.basename(subDir.path);
      workspacePackages.add(dirName);
      final pubspecFile = File(p.join(subDir.path, 'pubspec.yaml'));
      if (pubspecFile.existsSync()) {
        pubspecs.add(_parsePubspec(repoRoot, pubspecFile, dirName, isApp: isApp));
      }
      final libScope = isApp ? ArchScope.appsLib : ArchScope.packagesLib;
      for (final file in _sortedDartFiles(Directory(p.join(subDir.path, 'lib')))) {
        dartFiles.add(_parseDartFile(repoRoot, file, libScope, dirName));
      }
      if (!isApp) {
        final testScope = dirName.startsWith('feature_')
            ? ArchScope.featureTest
            : ArchScope.packageTest;
        for (final file in _sortedDartFiles(Directory(p.join(subDir.path, 'test')))) {
          dartFiles.add(_parseDartFile(repoRoot, file, testScope, dirName));
        }
      } else {
        for (final file in _sortedDartFiles(Directory(p.join(subDir.path, 'test')))) {
          dartFiles.add(
            _parseDartFile(repoRoot, file, ArchScope.appTest, dirName),
          );
        }
        for (final file in _sortedDartFiles(
          Directory(p.join(subDir.path, 'integration_test')),
        )) {
          dartFiles.add(
            _parseDartFile(
              repoRoot,
              file,
              ArchScope.appIntegrationTest,
              dirName,
            ),
          );
        }
      }
    }
  }

  scanContainer('packages', isApp: false);
  scanContainer('apps', isApp: true);

  for (final file in _sortedDartFiles(Directory(p.join(repoRoot.path, 'tool')))) {
    dartFiles.add(_parseDartFile(repoRoot, file, ArchScope.tool, 'tool'));
  }

  return RepoSnapshot(
    repoRoot: repoRoot,
    dartFiles: dartFiles,
    pubspecs: pubspecs,
    workspacePackages: workspacePackages,
  );
}

List<File> _sortedDartFiles(Directory dir) {
  if (!dir.existsSync()) return const <File>[];
  final files = <File>[];
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final relSegments = p.posix
        .normalize(p.relative(entity.path, from: dir.path).replaceAll('\\', '/'))
        .split('/');
    if (relSegments.contains('.dart_tool') || relSegments.contains('build')) {
      continue;
    }
    files.add(entity);
  }
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

ParsedDartFile _parseDartFile(
  Directory repoRoot,
  File file,
  ArchScope scope,
  String packageName,
) {
  final content = file.readAsStringSync();
  final relPath = _relPosix(repoRoot, file.path);
  final parsed = parseString(
    content: content,
    path: file.path,
    featureSet: FeatureSet.latestLanguageVersion(),
    throwIfDiagnostics: false,
  );
  final collector = _DirectiveCollector(parsed.lineInfo);
  parsed.unit.accept(collector);
  final errors = parsed.errors
      .map(
        (e) => (
          line: parsed.lineInfo.getLocation(e.offset).lineNumber,
          message: e.message,
        ),
      )
      .toList();
  return ParsedDartFile(
    scope: scope,
    packageName: packageName,
    relPath: relPath,
    isL10n: relPath.contains('/l10n/'),
    content: content,
    unit: parsed.unit,
    lineInfo: parsed.lineInfo,
    directives: collector.directives,
    parseErrors: errors,
  );
}

ParsedPubspec _parsePubspec(
  Directory repoRoot,
  File file,
  String dirName, {
  required bool isApp,
}) {
  final relPath = _relPosix(repoRoot, file.path);
  final YamlNode doc;
  try {
    doc = loadYamlNode(file.readAsStringSync(), sourceUrl: file.uri);
  } on YamlException catch (e) {
    return ParsedPubspec(
      dirName: dirName,
      packageName: dirName,
      relPath: relPath,
      isApp: isApp,
      dependencies: const <PubspecDepEntry>[],
      devDependencies: const <PubspecDepEntry>[],
      dependencyOverrides: const <PubspecDepEntry>[],
      parseError: (
        line: (e.span?.start.line ?? 0) + 1,
        message: 'Invalid pubspec.yaml: ${e.message}',
      ),
    );
  }
  if (doc is! YamlMap) {
    return ParsedPubspec(
      dirName: dirName,
      packageName: dirName,
      relPath: relPath,
      isApp: isApp,
      dependencies: const <PubspecDepEntry>[],
      devDependencies: const <PubspecDepEntry>[],
      dependencyOverrides: const <PubspecDepEntry>[],
      parseError: (line: 1, message: 'pubspec.yaml root must be a YAML map.'),
    );
  }
  final nameValue = doc['name'];
  final pkgName =
      nameValue is String && nameValue.isNotEmpty ? nameValue : dirName;
  return ParsedPubspec(
    dirName: dirName,
    packageName: pkgName,
    relPath: relPath,
    isApp: isApp,
    dependencies:
        _extractYamlDeps(doc, 'dependencies', PubspecDepSection.dependencies),
    devDependencies: _extractYamlDeps(
      doc,
      'dev_dependencies',
      PubspecDepSection.devDependencies,
    ),
    dependencyOverrides: _extractYamlDeps(
      doc,
      'dependency_overrides',
      PubspecDepSection.dependencyOverrides,
    ),
  );
}

List<PubspecDepEntry> _extractYamlDeps(
  YamlMap doc,
  String key,
  PubspecDepSection section,
) {
  final node = doc.nodes[key];
  if (node is! YamlMap) return const <PubspecDepEntry>[];
  final entries = <PubspecDepEntry>[];
  for (final entry in node.nodes.entries) {
    final keyNode = entry.key;
    if (keyNode is! YamlNode) continue;
    final depName = keyNode.value?.toString();
    if (depName == null || depName.isEmpty) continue;
    entries.add(
      PubspecDepEntry(
        name: depName,
        section: section,
        line: keyNode.span.start.line + 1,
      ),
    );
  }
  return entries;
}

String _relPosix(Directory root, String fullPath) {
  return p.posix.normalize(
    p.relative(p.normalize(fullPath), from: p.normalize(root.path))
        .replaceAll('\\', '/'),
  );
}

final class _DirectiveCollector extends GeneralizingAstVisitor<void> {
  _DirectiveCollector(this.lineInfo);

  final LineInfo lineInfo;
  final List<DirectiveRef> directives = <DirectiveRef>[];

  @override
  void visitImportDirective(ImportDirective node) {
    _addNamespaceDirective(
      DirectiveKind.importDirective,
      node,
      prefix: node.prefix?.name,
    );
  }

  @override
  void visitExportDirective(ExportDirective node) {
    _addNamespaceDirective(DirectiveKind.exportDirective, node);
  }

  @override
  void visitPartDirective(PartDirective node) {
    final uri = node.uri.stringValue;
    if (uri != null) {
      directives.add(
        DirectiveRef(
          kind: DirectiveKind.partDirective,
          uri: uri,
          line: lineInfo.getLocation(node.uri.offset).lineNumber,
        ),
      );
    }
  }

  @override
  void visitPartOfDirective(PartOfDirective node) {
    final uri = node.uri?.stringValue;
    if (uri != null) {
      directives.add(
        DirectiveRef(
          kind: DirectiveKind.partOfDirective,
          uri: uri,
          line: lineInfo.getLocation(node.uri!.offset).lineNumber,
        ),
      );
    }
  }

  void _addNamespaceDirective(
    DirectiveKind kind,
    NamespaceDirective node, {
    String? prefix,
  }) {
    final shown = <String>[
      for (final combinator in node.combinators)
        if (combinator is ShowCombinator)
          for (final id in combinator.shownNames) id.name,
    ];
    final primaryUri = node.uri.stringValue;
    if (primaryUri != null) {
      directives.add(
        DirectiveRef(
          kind: kind,
          uri: primaryUri,
          line: lineInfo.getLocation(node.uri.offset).lineNumber,
          prefix: prefix,
          shownNames: shown,
        ),
      );
    }
    for (final config in node.configurations) {
      final configUri = config.uri.stringValue;
      if (configUri != null) {
        directives.add(
          DirectiveRef(
            kind: kind,
            uri: configUri,
            line: lineInfo.getLocation(config.uri.offset).lineNumber,
            prefix: prefix,
            shownNames: shown,
          ),
        );
      }
    }
  }
}

String _decodeUriPath(String raw) {
  try {
    return Uri.decodeFull(raw);
  } on FormatException {
    return raw;
  }
}

ResolvedDirective _resolveDirective(String fileRelPath, String uri) {
  if (uri.startsWith('dart:')) {
    return ResolvedDirective(dartLibrary: uri);
  }
  if (uri.startsWith('package:')) {
    final remainder = _decodeUriPath(uri.substring('package:'.length));
    final slash = remainder.indexOf('/');
    if (slash < 0) {
      return ResolvedDirective(packageName: remainder);
    }
    final pkgName = remainder.substring(0, slash);
    final subPath = remainder.substring(slash + 1);
    final normalizedSub = p.posix.normalize(subPath);
    if (normalizedSub == '..' || normalizedSub.startsWith('../')) {
      final resolved = p.posix.normalize('packages/$pkgName/lib/$subPath');
      return ResolvedDirective(
        packageName: _extractPackageFromRel(resolved) ?? pkgName,
        resolvedRelPath: resolved,
        escapedPackageBoundary: true,
      );
    }
    return ResolvedDirective(
      packageName: pkgName,
      resolvedRelPath: 'packages/$pkgName/lib/$normalizedSub',
    );
  }

  final fileDir = p.posix.dirname(fileRelPath);
  final resolved =
      p.posix.normalize(p.posix.join(fileDir, _decodeUriPath(uri)));
  return ResolvedDirective(
    packageName: _extractPackageFromRel(resolved),
    resolvedRelPath: resolved,
  );
}

String? _extractPackageFromRel(String relPath) {
  final parts = relPath.split('/');
  if (parts.length >= 2 && parts[0] == 'packages') {
    return parts[1];
  }
  return null;
}

List<ArchViolation> _checkPackagePubspecDeps(
  RepoSnapshot snapshot, {
  required String ruleId,
  required bool Function(ParsedPubspec pubspec) matchesPackage,
  required String? Function(ParsedPubspec pubspec, PubspecDepEntry dep)
      violationDetail,
}) {
  final violations = <ArchViolation>[];
  for (final pubspec in snapshot.pubspecs) {
    if (pubspec.isApp || !matchesPackage(pubspec)) continue;
    for (final dep in pubspec.allDependencies) {
      final detail = violationDetail(pubspec, dep);
      if (detail != null) {
        violations.add(
          ArchViolation(
            ruleId: ruleId,
            path: pubspec.relPath,
            line: dep.line,
            detail: detail,
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Enabled rule evaluators
// ---------------------------------------------------------------------------

const Set<String> _coreFoundationForbiddenDartLibs = <String>{
  'dart:ui',
  'dart:ui_web',
  'dart:ffi',
  'dart:html',
  'dart:js',
  'dart:js_interop',
  'dart:js_interop_unsafe',
  'dart:js_util',
};

const Set<String> _coreFoundationAllowedDevDeps = <String>{
  'checks',
  'coverage',
  'lints',
  'meta',
  'test',
};

List<ArchViolation> _checkCoreFoundationSelfGuard(RepoSnapshot snapshot) {
  final violations = _checkPackagePubspecDeps(
    snapshot,
    ruleId: 'core-foundation-self-guard',
    matchesPackage: (p) => p.dirName == 'core_foundation',
    violationDetail: (_, dep) {
      switch (dep.section) {
        case PubspecDepSection.dependencies:
          if (dep.name != 'meta') {
            return 'core_foundation dependencies may contain only "meta" (found "${dep.name}").';
          }
          return null;
        case PubspecDepSection.devDependencies:
          if (!_coreFoundationAllowedDevDeps.contains(dep.name)) {
            return 'core_foundation dev_dependencies may contain only pure-Dart lint/test packages (found "${dep.name}").';
          }
          return null;
        case PubspecDepSection.dependencyOverrides:
          return 'core_foundation must not declare dependency_overrides ("${dep.name}").';
      }
    },
  );

  for (final file in snapshot.packageLibFiles('core_foundation')) {
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      if (resolved.dartLibrary != null) {
        if (_coreFoundationForbiddenDartLibs.contains(resolved.dartLibrary)) {
          violations.add(
            ArchViolation(
              ruleId: 'core-foundation-self-guard',
              path: file.relPath,
              line: ref.line,
              detail:
                  'core_foundation must not ${ref.kindLabel} "${ref.uri}".',
            ),
          );
        }
        continue;
      }
      if (ref.uri.startsWith('package:')) {
        final allowedPkg = resolved.packageName == 'core_foundation' ||
            resolved.packageName == 'meta';
        if (!allowedPkg || resolved.escapedPackageBoundary) {
          violations.add(
            ArchViolation(
              ruleId: 'core-foundation-self-guard',
              path: file.relPath,
              line: ref.line,
              detail:
                  'core_foundation must not ${ref.kindLabel} "${ref.uri}".',
            ),
          );
        }
        continue;
      }
      final relTarget = resolved.resolvedRelPath ?? '';
      if (!relTarget.startsWith('packages/core_foundation/lib/')) {
        violations.add(
          ArchViolation(
            ruleId: 'core-foundation-self-guard',
            path: file.relPath,
            line: ref.line,
            detail:
                'core_foundation relative ${ref.kindLabel} escapes lib/: "${ref.uri}".',
          ),
        );
      }
    }
  }

  return violations;
}

List<ArchViolation> _checkNoCrossEngineTypeBypass(RepoSnapshot snapshot) {
  final violations = _checkPackagePubspecDeps(
    snapshot,
    ruleId: 'no-cross-engine-type-bypass',
    matchesPackage: (p) => p.dirName.startsWith('engine_'),
    violationDetail: (p, dep) {
      if (dep.name.startsWith('engine_') && dep.name != p.dirName) {
        return '${p.dirName} must not depend on sibling engine "${dep.name}".';
      }
      return null;
    },
  );

  final coreFoundationTypes = <String>{};
  for (final file in snapshot.packageLibFiles('core_foundation')) {
    coreFoundationTypes.addAll(_collectPublicTypeDeclarations(file.unit));
  }

  final engineTypes = <String, Set<String>>{};
  for (final file in snapshot.engineLibFiles) {
    engineTypes
        .putIfAbsent(file.packageName, () => <String>{})
        .addAll(_collectPublicTypeDeclarations(file.unit));
  }

  final typeOwners = <String, Set<String>>{};
  for (final entry in engineTypes.entries) {
    for (final typeName in entry.value) {
      typeOwners.putIfAbsent(typeName, () => <String>{}).add(entry.key);
    }
  }

  for (final file in snapshot.engineLibFiles) {
    final selfPkg = file.packageName;
    final selfTypes = engineTypes[selfPkg] ?? const <String>{};
    final prefixTargets = <String, List<ResolvedDirective>>{};

    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      if (ref.prefix != null) {
        prefixTargets
            .putIfAbsent(ref.prefix!, () => <ResolvedDirective>[])
            .add(resolved);
      }

      final targetPkg = resolved.packageName;
      if (targetPkg != null &&
          targetPkg.startsWith('engine_') &&
          targetPkg != selfPkg) {
        violations.add(
          ArchViolation(
            ruleId: 'no-cross-engine-type-bypass',
            path: file.relPath,
            line: ref.line,
            detail:
                '$selfPkg must not ${ref.kindLabel} another engine package via "${ref.uri}".',
          ),
        );
        continue;
      }

      if (resolved.dartLibrary != null ||
          targetPkg == 'core_foundation' ||
          targetPkg == selfPkg) {
        continue;
      }

      for (final shown in ref.shownNames) {
        if (selfTypes.contains(shown) || coreFoundationTypes.contains(shown)) {
          continue;
        }
        final owners = typeOwners[shown];
        if (owners != null && owners.isNotEmpty) {
          final sortedOwners = owners.toList()..sort();
          violations.add(
            ArchViolation(
              ruleId: 'no-cross-engine-type-bypass',
              path: file.relPath,
              line: ref.line,
              detail:
                  '$selfPkg ${ref.kindLabel}s foreign engine type "$shown" (from ${sortedOwners.join(', ')}) via "${ref.uri}".',
            ),
          );
        }
      }
    }

    final visitor = _CrossEngineTypeSignatureVisitor(
      file: file,
      selfPkg: selfPkg,
      selfTypes: selfTypes,
      coreFoundationTypes: coreFoundationTypes,
      typeOwners: typeOwners,
      prefixTargets: prefixTargets,
      workspacePackages: snapshot.workspacePackages,
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }

  return violations;
}

Set<String> _collectPublicTypeDeclarations(CompilationUnit unit) {
  final names = <String>{};
  for (final decl in unit.declarations) {
    final name = switch (decl) {
      ClassDeclaration() => decl.namePart.typeName.lexeme,
      ClassTypeAlias() => decl.name.lexeme,
      EnumDeclaration() => decl.namePart.typeName.lexeme,
      MixinDeclaration() => decl.name.lexeme,
      ExtensionTypeDeclaration() => decl.namePart.typeName.lexeme,
      GenericTypeAlias() => decl.name.lexeme,
      FunctionTypeAlias() => decl.name.lexeme,
      _ => null,
    };
    if (name != null && name.isNotEmpty && !name.startsWith('_')) {
      names.add(name);
    }
  }
  return names;
}

final class _CrossEngineTypeSignatureVisitor extends RecursiveAstVisitor<void> {
  _CrossEngineTypeSignatureVisitor({
    required this.file,
    required this.selfPkg,
    required this.selfTypes,
    required this.coreFoundationTypes,
    required this.typeOwners,
    required this.prefixTargets,
    required this.workspacePackages,
  });

  final ParsedDartFile file;
  final String selfPkg;
  final Set<String> selfTypes;
  final Set<String> coreFoundationTypes;
  final Map<String, Set<String>> typeOwners;
  final Map<String, List<ResolvedDirective>> prefixTargets;
  final Set<String> workspacePackages;

  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reportedLineAndType = <String>{};
  final List<Set<String>> _typeParamScopes = <Set<String>>[];

  bool _isTypeParamInScope(String name) =>
      _typeParamScopes.any((scope) => scope.contains(name));

  void _withTypeParams(TypeParameterList? list, void Function() body) {
    if (list == null || list.typeParameters.isEmpty) {
      body();
      return;
    }
    _typeParamScopes.add(list.typeParameters.map((p) => p.name.lexeme).toSet());
    try {
      body();
    } finally {
      _typeParamScopes.removeLast();
    }
  }

  void _checkTypeAnnotation(TypeAnnotation? annotation) {
    annotation?.accept(_TypeReferenceCollector(_handleNamedType));
  }

  void _checkTypeParametersBounds(TypeParameterList? list) {
    if (list == null) return;
    for (final param in list.typeParameters) {
      _checkTypeAnnotation(param.bound);
    }
  }

  void _checkParameters(FormalParameterList? params) {
    if (params == null) return;
    for (final param in params.parameters) {
      final suffix = param.functionTypedSuffix;
      if (suffix != null) {
        _withTypeParams(suffix.typeParameters, () {
          _checkTypeAnnotation(param.type);
          _checkTypeParametersBounds(suffix.typeParameters);
          _checkParameters(suffix.formalParameters);
        });
      } else {
        _checkTypeAnnotation(param.type);
      }
    }
  }

  void _checkInferredInitializer(Expression? expr) {
    if (expr == null) return;
    final inner = _unwrapExpression(expr);
    if (inner is InstanceCreationExpression) {
      _handleNamedType(inner.constructorName.type);
    } else if (inner is MethodInvocation) {
      final name = inner.methodName.name;
      if (name.isNotEmpty && name[0].toUpperCase() == name[0]) {
        final target = inner.target;
        final prefix = target is SimpleIdentifier ? target.name : null;
        if (target == null || prefix != null) {
          _checkTypeSymbol(name, prefix, inner.offset);
        }
      }
    }
  }

  void _checkVariables(VariableDeclarationList list) {
    final publicVars =
        list.variables.where((v) => !v.name.lexeme.startsWith('_')).toList();
    if (publicVars.isEmpty) return;
    if (list.type != null) {
      _checkTypeAnnotation(list.type);
      return;
    }
    for (final variable in publicVars) {
      _checkInferredInitializer(variable.initializer);
    }
  }

  void _checkMembers(Iterable<ClassMember> members) {
    for (final member in members) {
      if (member is FieldDeclaration) {
        _checkVariables(member.fields);
      } else if (member is MethodDeclaration) {
        if (member.name.lexeme.startsWith('_')) continue;
        _withTypeParams(member.typeParameters, () {
          _checkTypeAnnotation(member.returnType);
          _checkTypeParametersBounds(member.typeParameters);
          _checkParameters(member.parameters);
          if (member.returnType == null && member.body is ExpressionFunctionBody) {
            _checkInferredInitializer(
              (member.body as ExpressionFunctionBody).expression,
            );
          }
        });
      } else if (member is ConstructorDeclaration) {
        final ctorName = member.name?.lexeme;
        if (ctorName != null && ctorName.startsWith('_')) continue;
        _checkParameters(member.parameters);
      }
    }
  }

  void _checkNamePart(ClassNamePart namePart) {
    _checkTypeParametersBounds(namePart.typeParameters);
    if (namePart is PrimaryConstructorDeclaration) {
      _checkParameters(namePart.formalParameters);
    }
  }

  void _handleNamedType(NamedType node) {
    _checkTypeSymbol(
      node.name.lexeme,
      node.importPrefix?.name.lexeme,
      node.offset,
    );
  }

  void _checkTypeSymbol(String name, String? prefixName, int offset) {
    if (name.startsWith('_') ||
        selfTypes.contains(name) ||
        coreFoundationTypes.contains(name) ||
        _isTypeParamInScope(name)) {
      return;
    }

    if (prefixName != null) {
      final targets = prefixTargets[prefixName];
      if (targets != null && targets.isNotEmpty) {
        final allNonWorkspaceExternal = targets.every((t) {
          if (t.dartLibrary != null) return true;
          final pkg = t.packageName;
          if (pkg == null) return false;
          if (pkg == 'core_foundation' || pkg == selfPkg) return true;
          return !workspacePackages.contains(pkg) && !pkg.startsWith('engine_');
        });
        if (allNonWorkspaceExternal) return;
      }
    }

    final owners = typeOwners[name];
    if (owners == null || owners.isEmpty) return;
    final foreignOwners = owners.where((o) => o != selfPkg).toList()..sort();
    if (foreignOwners.isEmpty) return;

    final line = file.lineOf(offset);
    if (!_reportedLineAndType.add('$line:$name')) return;

    violations.add(
      ArchViolation(
        ruleId: 'no-cross-engine-type-bypass',
        path: file.relPath,
        line: line,
        detail:
            '$selfPkg public signature references foreign engine type "$name" (declared in ${foreignOwners.join(', ')}).',
      ),
    );
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    if (node.namePart.typeName.lexeme.startsWith('_')) return;
    _withTypeParams(node.namePart.typeParameters, () {
      _checkNamePart(node.namePart);
      _checkTypeAnnotation(node.extendsClause?.superclass);
      node.withClause?.mixinTypes.forEach(_checkTypeAnnotation);
      node.implementsClause?.interfaces.forEach(_checkTypeAnnotation);
      _checkMembers(node.body.members);
    });
  }

  @override
  void visitClassTypeAlias(ClassTypeAlias node) {
    if (node.name.lexeme.startsWith('_')) return;
    _withTypeParams(node.typeParameters, () {
      _checkTypeParametersBounds(node.typeParameters);
      _checkTypeAnnotation(node.superclass);
      node.withClause.mixinTypes.forEach(_checkTypeAnnotation);
      node.implementsClause?.interfaces.forEach(_checkTypeAnnotation);
    });
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    if (node.name.lexeme.startsWith('_')) return;
    _withTypeParams(node.typeParameters, () {
      _checkTypeParametersBounds(node.typeParameters);
      node.onClause?.superclassConstraints.forEach(_checkTypeAnnotation);
      node.implementsClause?.interfaces.forEach(_checkTypeAnnotation);
      _checkMembers(node.body.members);
    });
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) {
    if (node.namePart.typeName.lexeme.startsWith('_')) return;
    _withTypeParams(node.namePart.typeParameters, () {
      _checkNamePart(node.namePart);
      node.withClause?.mixinTypes.forEach(_checkTypeAnnotation);
      node.implementsClause?.interfaces.forEach(_checkTypeAnnotation);
      _checkMembers(node.body.members);
    });
  }

  @override
  void visitExtensionTypeDeclaration(ExtensionTypeDeclaration node) {
    if (node.namePart.typeName.lexeme.startsWith('_')) return;
    _withTypeParams(node.namePart.typeParameters, () {
      _checkNamePart(node.namePart);
      node.implementsClause?.interfaces.forEach(_checkTypeAnnotation);
      _checkMembers(node.body.members);
    });
  }

  @override
  void visitExtensionDeclaration(ExtensionDeclaration node) {
    final extName = node.name?.lexeme;
    if (extName == null || extName.startsWith('_')) return;
    _withTypeParams(node.typeParameters, () {
      _checkTypeParametersBounds(node.typeParameters);
      _checkTypeAnnotation(node.onClause?.extendedType);
      _checkMembers(node.body.members);
    });
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (node.name.lexeme.startsWith('_')) return;
    final fn = node.functionExpression;
    _withTypeParams(fn.typeParameters, () {
      _checkTypeAnnotation(node.returnType);
      _checkTypeParametersBounds(fn.typeParameters);
      _checkParameters(fn.parameters);
      if (node.returnType == null && fn.body is ExpressionFunctionBody) {
        _checkInferredInitializer(
          (fn.body as ExpressionFunctionBody).expression,
        );
      }
    });
  }

  @override
  void visitTopLevelVariableDeclaration(TopLevelVariableDeclaration node) {
    _checkVariables(node.variables);
  }

  @override
  void visitGenericTypeAlias(GenericTypeAlias node) {
    if (node.name.lexeme.startsWith('_')) return;
    _withTypeParams(node.typeParameters, () {
      _checkTypeParametersBounds(node.typeParameters);
      _checkTypeAnnotation(node.type);
    });
  }

  @override
  void visitFunctionTypeAlias(FunctionTypeAlias node) {
    if (node.name.lexeme.startsWith('_')) return;
    _withTypeParams(node.typeParameters, () {
      _checkTypeAnnotation(node.returnType);
      _checkTypeParametersBounds(node.typeParameters);
      _checkParameters(node.parameters);
    });
  }
}

final class _TypeReferenceCollector extends RecursiveAstVisitor<void> {
  _TypeReferenceCollector(this.onNamedType);

  final void Function(NamedType node) onNamedType;

  @override
  void visitNamedType(NamedType node) {
    onNamedType(node);
    super.visitNamedType(node);
  }
}

Expression _unwrapExpression(Expression expr) {
  var current = expr;
  while (true) {
    if (current is ParenthesizedExpression) {
      current = current.expression;
    } else if (current is PostfixExpression &&
        current.operator.lexeme == '!') {
      current = current.operand;
    } else {
      return current;
    }
  }
}

List<ArchViolation> _checkNoHardcodedColor(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.presentationFiles) {
    final visitor = _HardcodedColorVisitor(file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _HardcodedColorVisitor extends RecursiveAstVisitor<void> {
  _HardcodedColorVisitor(this.file);

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];

  static const Set<String> _namedColorFactories = <String>{
    'fromARGB',
    'fromRGBO',
    'from',
  };

  static bool _isColorValueArg(ArgumentList args) {
    if (args.arguments.isEmpty) return false;
    final firstArg = args.arguments.first;
    if (firstArg is! Expression) return false;
    final first = _unwrapExpression(firstArg);
    return first is IntegerLiteral;
  }

  void _reportColor(int offset, String detail) {
    violations.add(
      ArchViolation(
        ruleId: 'no-hardcoded-color',
        path: file.relPath,
        line: file.lineOf(offset),
        detail: detail,
      ),
    );
  }

  void _checkColorsMember(int offset, String memberName) {
    if (memberName != 'transparent') {
      _reportColor(
        offset,
        'Use EchoStyleTokens instead of Colors.$memberName.',
      );
    }
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final ctor = node.constructorName;
    if (ctor.type.name.lexeme == 'Color') {
      final ctorName = ctor.name?.name;
      if ((ctorName == null && _isColorValueArg(node.argumentList)) ||
          (ctorName != null && _namedColorFactories.contains(ctorName))) {
        _reportColor(
          node.offset,
          ctorName == null
              ? 'Use EchoStyleTokens instead of hardcoded Color(...).'
              : 'Use EchoStyleTokens instead of hardcoded Color.$ctorName(...).',
        );
      }
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    final methodName = node.methodName.name;
    final isBareOrPrefixedColor =
        (target == null || target is SimpleIdentifier) &&
            methodName == 'Color' &&
            _isColorValueArg(node.argumentList);
    final isColorFactory = _namedColorFactories.contains(methodName) &&
        ((target is SimpleIdentifier && target.name == 'Color') ||
            (target is PrefixedIdentifier && target.identifier.name == 'Color'));
    if (isBareOrPrefixedColor || isColorFactory) {
      _reportColor(
        node.offset,
        isColorFactory
            ? 'Use EchoStyleTokens instead of hardcoded Color.$methodName(...).'
            : 'Use EchoStyleTokens instead of hardcoded Color(...).',
      );
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (node.prefix.name == 'Colors') {
      _checkColorsMember(node.offset, node.identifier.name);
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final target = node.target;
    final isColorsTarget =
        (target is SimpleIdentifier && target.name == 'Colors') ||
            (target is PrefixedIdentifier && target.identifier.name == 'Colors');
    if (isColorsTarget) {
      _checkColorsMember(node.offset, node.propertyName.name);
    }
    super.visitPropertyAccess(node);
  }
}

List<ArchViolation> _checkNoStyleIdBranch(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.presentationFiles) {
    final visitor = _StyleIdBranchVisitor(file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _StyleIdBranchVisitor extends RecursiveAstVisitor<void> {
  _StyleIdBranchVisitor(this.file);

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];

  static bool _isStyleIdExpr(Expression expr) {
    final inner = _unwrapExpression(expr);
    if (inner is SimpleIdentifier) return inner.name == 'styleId';
    if (inner is PrefixedIdentifier) return inner.identifier.name == 'styleId';
    if (inner is PropertyAccess) return inner.propertyName.name == 'styleId';
    return false;
  }

  void _report(int offset, String detail) {
    violations.add(
      ArchViolation(
        ruleId: 'no-style-id-branch',
        path: file.relPath,
        line: file.lineOf(offset),
        detail: detail,
      ),
    );
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final op = node.operator.lexeme;
    if ((op == '==' || op == '!=') &&
        (_isStyleIdExpr(node.leftOperand) ||
            _isStyleIdExpr(node.rightOperand))) {
      _report(
        node.offset,
        'Forbidden styleId conditional branch in ${file.packageName}.',
      );
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    if (_isStyleIdExpr(node.expression)) {
      _report(node.offset, 'Forbidden switch on styleId in ${file.packageName}.');
    }
    super.visitSwitchStatement(node);
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    if (_isStyleIdExpr(node.expression)) {
      _report(
        node.offset,
        'Forbidden switch expression on styleId in ${file.packageName}.',
      );
    }
    super.visitSwitchExpression(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    if (node.caseClause != null && _isStyleIdExpr(node.expression)) {
      _report(
        node.offset,
        'Forbidden if-case branch on styleId in ${file.packageName}.',
      );
    }
    super.visitIfStatement(node);
  }

  @override
  void visitIfElement(IfElement node) {
    if (node.caseClause != null && _isStyleIdExpr(node.expression)) {
      _report(
        node.offset,
        'Forbidden if-case element on styleId in ${file.packageName}.',
      );
    }
    super.visitIfElement(node);
  }

  @override
  void visitPatternField(PatternField node) {
    if (node.name?.name?.lexeme == 'styleId') {
      _report(
        node.offset,
        'Forbidden pattern match on styleId in ${file.packageName}.',
      );
    }
    super.visitPatternField(node);
  }
}

List<ArchViolation> _checkEngineDepDirection(RepoSnapshot snapshot) {
  return _checkPackagePubspecDeps(
    snapshot,
    ruleId: 'engine-dep-direction',
    matchesPackage: (p) => p.dirName.startsWith('engine_'),
    violationDetail: (p, dep) {
      if (dep.name.startsWith('feature_') ||
          dep.name == 'core_style' ||
          dep.name == 'flutter' ||
          dep.name == 'material_ui' ||
          dep.name == 'cupertino_ui') {
        return '${p.dirName} must not depend on "${dep.name}".';
      }
      return null;
    },
  );
}

List<ArchViolation> _checkEngineNoUiOrFeatureImport(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.engineLibFiles) {
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      final isForbiddenFlutter = ref.uri == 'package:flutter/material.dart' ||
          ref.uri == 'package:flutter/cupertino.dart' ||
          ref.uri == 'package:flutter/widgets.dart';
      final pkg = resolved.packageName;
      final isForbiddenPkg = pkg == 'material_ui' ||
          pkg == 'cupertino_ui' ||
          pkg == 'core_style' ||
          (pkg != null && pkg.startsWith('feature_'));
      if (isForbiddenFlutter || isForbiddenPkg) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-no-ui-or-feature-import',
            path: file.relPath,
            line: ref.line,
            detail:
                '${file.packageName} must not ${ref.kindLabel} "${ref.uri}".',
          ),
        );
      }
    }
  }
  return violations;
}

List<ArchViolation> _checkFeatureNoSiblingDep(RepoSnapshot snapshot) {
  return _checkPackagePubspecDeps(
    snapshot,
    ruleId: 'feature-no-sibling-dep',
    matchesPackage: (p) => p.dirName.startsWith('feature_'),
    violationDetail: (p, dep) {
      if (dep.name.startsWith('feature_') && dep.name != p.dirName) {
        return '${p.dirName} must not depend on sibling "${dep.name}".';
      }
      return null;
    },
  );
}

List<ArchViolation> _checkFeatureNoSiblingImport(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.featureLibFiles) {
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      final pkg = resolved.packageName;
      if (pkg != null &&
          pkg.startsWith('feature_') &&
          pkg != file.packageName) {
        violations.add(
          ArchViolation(
            ruleId: 'feature-no-sibling-import',
            path: file.relPath,
            line: ref.line,
            detail:
                '${file.packageName} must not ${ref.kindLabel} sibling "${ref.uri}".',
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule #10: platform-identity-allowlist (ADR-0005)
// ---------------------------------------------------------------------------

final RegExp _platformAdapterAllowlistPattern =
    RegExp(r'^apps/echo_app/lib/src/platform_[^/]+\.dart$');
const String _deviceIdentitySourcePath =
    'apps/echo_app/lib/src/device_identity_source.dart';
const Set<String> _forbiddenPlatformMembers = <String>{
  'isWindows',
  'isMacOS',
  'isIOS',
  'isLinux',
  'isAndroid',
  'isFuchsia',
  'operatingSystem',
  'operatingSystemVersion',
};

bool _isPlatformIdentityAllowedPath(String relPath) =>
    relPath == _deviceIdentitySourcePath ||
    _platformAdapterAllowlistPattern.hasMatch(relPath);

List<ArchViolation> _checkPlatformIdentityAllowlist(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib && file.scope != ArchScope.appsLib) {
      continue;
    }
    if (_isPlatformIdentityAllowedPath(file.relPath)) continue;

    final ioPrefixes = <String>{
      for (final ref in file.directives)
        if (ref.kind == DirectiveKind.importDirective &&
            ref.uri == 'dart:io' &&
            ref.prefix != null)
          ref.prefix!,
    };
    final visitor = _PlatformIdentityVisitor(
      file: file,
      ioPrefixes: ioPrefixes,
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _PlatformIdentityVisitor extends RecursiveAstVisitor<void> {
  _PlatformIdentityVisitor({
    required this.file,
    required this.ioPrefixes,
  });

  final ParsedDartFile file;
  final Set<String> ioPrefixes;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<int> _reportedOffsets = <int>{};

  void _report(int offset, String detail) {
    if (!_reportedOffsets.add(offset)) return;
    violations.add(
      ArchViolation(
        ruleId: 'platform-identity-allowlist',
        path: file.relPath,
        line: file.lineOf(offset),
        detail: detail,
      ),
    );
  }

  bool _isPlatformTarget(AstNode? target) {
    if (target is SimpleIdentifier) return target.name == 'Platform';
    if (target is PrefixedIdentifier) {
      return ioPrefixes.contains(target.prefix.name) &&
          target.identifier.name == 'Platform';
    }
    return false;
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (node.prefix.name == 'Platform' &&
        _forbiddenPlatformMembers.contains(node.identifier.name)) {
      _report(
        node.offset,
        'Platform.${node.identifier.name} is forbidden outside platform_*.dart and device_identity_source.dart.',
      );
    } else if (node.identifier.name == 'defaultTargetPlatform') {
      _report(
        node.offset,
        'defaultTargetPlatform is forbidden outside platform_*.dart and device_identity_source.dart.',
      );
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final target = node.target;
    final member = node.propertyName.name;
    if (_isPlatformTarget(target) &&
        _forbiddenPlatformMembers.contains(member)) {
      _report(
        node.offset,
        'Platform.$member is forbidden outside platform_*.dart and device_identity_source.dart.',
      );
    } else if (member == 'defaultTargetPlatform') {
      _report(
        node.offset,
        'defaultTargetPlatform is forbidden outside platform_*.dart and device_identity_source.dart.',
      );
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name != 'defaultTargetPlatform') return;
    final parent = node.parent;
    if (parent is PrefixedIdentifier ||
        parent is PropertyAccess ||
        parent is FormalParameter ||
        parent is Label ||
        parent is ShowCombinator ||
        parent is HideCombinator) {
      return;
    }
    _report(
      node.offset,
      'defaultTargetPlatform is forbidden outside platform_*.dart and device_identity_source.dart.',
    );
  }
}

// ---------------------------------------------------------------------------
// Rule #15: no-width-as-device-identity (ADR-0005)
// ---------------------------------------------------------------------------

final RegExp _deviceIdentityNamePattern = RegExp(
  r'^(?:k|_?is|_?use)?(?:(?:wide|narrow|small|compact)?'
  r'(?:phone|mobile|tablet|desktop|ipad|iphone|handset)'
  r'(?:portrait|landscape|mode|layout|screen|device|platform|wide|narrow|os|ui|view)*'
  r'|(?:compact|small)(?:screen|nav|layout))$',
  caseSensitive: false,
);

const Set<String> _exactDeviceIdentityNames = <String>{
  'formFactor',
  'deviceClass',
  'deviceType',
};

const Set<String> _forbiddenDeviceBreakpointNames = <String>{
  'desktopBreakpoint',
  'mobileBreakpoint',
  'phoneBreakpoint',
  'tabletBreakpoint',
  'kEchoModalSheetBreakpoint',
  'kDesktopBreakpoint',
  'kPhoneBreakpoint',
  'kTabletBreakpoint',
  'kMobileBreakpoint',
};

const Set<String> _comparisonOperators = <String>{'<', '<=', '>', '>='};

bool _isDeviceIdentityName(String name) =>
    _exactDeviceIdentityNames.contains(name) ||
    _deviceIdentityNamePattern.hasMatch(name);

List<ArchViolation> _checkNoWidthAsDeviceIdentity(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.isL10n) continue;
    if (file.scope != ArchScope.packagesLib && file.scope != ArchScope.appsLib) {
      continue;
    }
    final visitor = _WidthAsDeviceIdentityVisitor(file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _WidthAsDeviceIdentityVisitor extends RecursiveAstVisitor<void> {
  _WidthAsDeviceIdentityVisitor(this.file);

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];

  bool _isModalHelperFile() =>
      file.relPath == 'packages/core_style/lib/src/echo_modal.dart';

  void _report(int offset, String detail) {
    violations.add(
      ArchViolation(
        ruleId: 'no-width-as-device-identity',
        path: file.relPath,
        line: file.lineOf(offset),
        detail: detail,
      ),
    );
  }

  bool _containsWidthComparison(AstNode? node) {
    if (node == null) return false;
    final finder = _WidthComparisonFinder();
    node.accept(finder);
    return finder.found;
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final name = node.name.lexeme;
    if (_forbiddenDeviceBreakpointNames.contains(name)) {
      _report(
        node.offset,
        'Device-identity breakpoint constant "$name" is forbidden (ADR-0005).',
      );
    } else if (_isDeviceIdentityName(name) &&
        _containsWidthComparison(node.initializer)) {
      _report(
        node.offset,
        'Variable "$name" must not derive device identity from a width comparison (ADR-0005).',
      );
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final lhs = node.leftHandSide;
    final name = switch (lhs) {
      SimpleIdentifier() => lhs.name,
      PrefixedIdentifier() => lhs.identifier.name,
      PropertyAccess() => lhs.propertyName.name,
      _ => null,
    };
    if (name != null &&
        _isDeviceIdentityName(name) &&
        _containsWidthComparison(node.rightHandSide)) {
      _report(
        node.offset,
        'Assignment to "$name" must not derive device identity from a width comparison (ADR-0005).',
      );
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitNamedArgument(NamedArgument node) {
    final name = node.name.lexeme;
    if (_isDeviceIdentityName(name) &&
        _containsWidthComparison(node.argumentExpression)) {
      _report(
        node.offset,
        'Named argument "$name:" must not derive device identity from a width comparison (ADR-0005).',
      );
    }
    super.visitNamedArgument(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    final name = node.name.lexeme;
    if (_isDeviceIdentityName(name) && _containsWidthComparison(node.body)) {
      _report(
        node.offset,
        'Member "$name" must not derive device identity from a width comparison (ADR-0005).',
      );
    }
    super.visitMethodDeclaration(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    final name = node.name.lexeme;
    if (_isDeviceIdentityName(name) &&
        _containsWidthComparison(node.functionExpression.body)) {
      _report(
        node.offset,
        'Function "$name" must not derive device identity from a width comparison (ADR-0005).',
      );
    }
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final callName = node.methodName.name;
    if ((callName == 'showModalBottomSheet' ||
            callName == 'showCupertinoModalPopup') &&
        !_isModalHelperFile()) {
      _report(
        node.offset,
        'Direct $callName call is forbidden; use showEchoModal driven by DeviceClass (ADR-0005).',
      );
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (_forbiddenDeviceBreakpointNames.contains(node.identifier.name)) {
      _report(
        node.offset,
        'Reference to forbidden device-identity breakpoint "${node.identifier.name}" (ADR-0005).',
      );
    }
    super.visitPrefixedIdentifier(node);
  }
}

final class _WidthComparisonFinder extends RecursiveAstVisitor<void> {
  bool found = false;

  bool _containsWidthToken(AstNode node) {
    final detector = _WidthTokenDetector();
    node.accept(detector);
    return detector.found;
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    if (found) return;
    if (_comparisonOperators.contains(node.operator.lexeme) &&
        (_containsWidthToken(node.leftOperand) ||
            _containsWidthToken(node.rightOperand))) {
      found = true;
      return;
    }
    super.visitBinaryExpression(node);
  }
}

final class _WidthTokenDetector extends RecursiveAstVisitor<void> {
  bool found = false;

  static const Set<String> _widthNames = <String>{
    'width',
    'maxWidth',
    'minWidth',
    'shortestSide',
    'screenWidth',
    'viewportWidth',
  };

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (found) return;
    if (_widthNames.contains(node.name)) {
      found = true;
    }
  }
}

// ---------------------------------------------------------------------------
// Rule T2: feature-test-no-surface-size-device-mock (ADR-0005)
// ---------------------------------------------------------------------------

List<ArchViolation> _checkFeatureTestNoSurfaceSizeDeviceMock(
  RepoSnapshot snapshot,
) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.featureTest) continue;
    final helperNames = _collectDeviceClassHelperNames(file.unit);
    final visitor = _FeatureTestSurfaceSizeVisitor(
      file: file,
      deviceClassHelpers: helperNames,
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

Set<String> _collectDeviceClassHelperNames(CompilationUnit unit) {
  final direct = <String>{};
  final callGraph = <String, Set<String>>{};

  void record(String name, AstNode body) {
    final scanner = _DeviceClassSignalScanner();
    body.accept(scanner);
    if (scanner.usesDeviceClass) {
      direct.add(name);
    }
    callGraph[name] = scanner.invokedNames;
  }

  for (final decl in unit.declarations) {
    if (decl is FunctionDeclaration) {
      record(decl.name.lexeme, decl.functionExpression.body);
    }
  }

  final mainDecl = unit.declarations
      .whereType<FunctionDeclaration>()
      .where((d) => d.name.lexeme == 'main');
  for (final mainFn in mainDecl) {
    final localCollector = _LocalFunctionCollector();
    mainFn.functionExpression.body.accept(localCollector);
    for (final entry in localCollector.locals.entries) {
      record(entry.key, entry.value);
    }
  }

  var changed = true;
  while (changed) {
    changed = false;
    for (final entry in callGraph.entries) {
      if (direct.contains(entry.key)) continue;
      if (entry.value.any(direct.contains)) {
        direct.add(entry.key);
        changed = true;
      }
    }
  }
  return direct;
}

final class _LocalFunctionCollector extends RecursiveAstVisitor<void> {
  final Map<String, AstNode> locals = <String, AstNode>{};

  @override
  void visitFunctionDeclarationStatement(FunctionDeclarationStatement node) {
    locals[node.functionDeclaration.name.lexeme] =
        node.functionDeclaration.functionExpression.body;
    super.visitFunctionDeclarationStatement(node);
  }
}

final class _DeviceClassSignalScanner extends RecursiveAstVisitor<void> {
  bool usesDeviceClass = false;
  final Set<String> invokedNames = <String>{};

  static const Set<String> _deviceTokens = <String>{
    'EchoDeviceClassScope',
    'DeviceClass',
    'DeviceFormFactor',
  };

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_deviceTokens.contains(node.name)) {
      usesDeviceClass = true;
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    invokedNames.add(node.methodName.name);
    super.visitMethodInvocation(node);
  }
}

final class _FeatureTestSurfaceSizeVisitor extends RecursiveAstVisitor<void> {
  _FeatureTestSurfaceSizeVisitor({
    required this.file,
    required this.deviceClassHelpers,
  });

  final ParsedDartFile file;
  final Set<String> deviceClassHelpers;
  final List<ArchViolation> violations = <ArchViolation>[];
  final List<bool> _hasDeviceClassInScope = <bool>[];

  bool _scopeHasDeviceClass(AstNode node) {
    final scanner = _DeviceClassSignalScanner();
    node.accept(scanner);
    return scanner.usesDeviceClass ||
        scanner.invokedNames.any(deviceClassHelpers.contains);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    final body = node.functionExpression.body;
    final hasDeviceClass = node.name.lexeme != 'main' &&
        _scopeHasDeviceClass(body);
    if (hasDeviceClass) {
      _hasDeviceClassInScope.add(true);
      try {
        body.accept(this);
      } finally {
        _hasDeviceClassInScope.removeLast();
      }
      return;
    }
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (name == 'testWidgets' && node.argumentList.arguments.length >= 2) {
      final callback = node.argumentList.arguments[1];
      _hasDeviceClassInScope.add(_scopeHasDeviceClass(callback));
      try {
        callback.accept(this);
      } finally {
        _hasDeviceClassInScope.removeLast();
      }
      return;
    }

    if (name == 'setSurfaceSize' && node.argumentList.arguments.isNotEmpty) {
      final rawFirst = node.argumentList.arguments.first;
      final firstArg = _unwrapExpression(
        rawFirst is Expression ? rawFirst : rawFirst.argumentExpression,
      );
      if (firstArg is! NullLiteral) {
        final ok = _hasDeviceClassInScope.isNotEmpty &&
            _hasDeviceClassInScope.last;
        if (!ok) {
          violations.add(
            ArchViolation(
              ruleId: 'feature-test-no-surface-size-device-mock',
              path: file.relPath,
              line: file.lineOf(node.offset),
              detail:
                  'setSurfaceSize must be paired with explicit fake DeviceClass injection (EchoDeviceClassScope) in feature_*/test/ (ADR-0005).',
            ),
          );
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

// ---------------------------------------------------------------------------
// Rule F2-01: f2-dual-channel-isolation (ADR-0009)
// ---------------------------------------------------------------------------

const Set<String> _blindChannelPortTypes = <String>{
  'ContextGlossPort',
  'LemmaDifficultyPort',
  'LanguageResourcePackPort',
  'ContextSenseResolverPort',
  'BasicLexiconGlossPort',
};

const Set<String> _enhancedSenseResolverPortTypes = <String>{
  'ContextSenseResolverPort',
};

const Set<String> _manualChannelPortTypes = <String>{
  'DictionaryPort',
};

const Set<String> _blindForbiddenSymbols = <String>{
  'DictionaryPort',
  'DictionaryEntryDetail',
  'dictionaryPortProvider',
  'CoreEnDictionary',
  'CefrAnalyzer',
  'LanguageProfileService',
  'DictEntry',
};

const Set<String> _enhancedResolverForbiddenBasicSymbols = <String>{
  'BasicLexiconGlossPort',
  'BasicLexiconGlossEntry',
  'basicLexiconGlossPortProvider',
};

const Set<String> _manualForbiddenSymbols = <String>{
  'ContextGlossPort',
  'LemmaDifficultyPort',
  'LanguageResourcePackPort',
  'ContextSenseResolverPort',
  'BasicLexiconGlossPort',
  'BlindGlossPipeline',
  'BlindTokenFilter',
  'contextGlossPortProvider',
  'lemmaDifficultyPortProvider',
  'languageResourcePackPortProvider',
  'contextSenseResolverPortProvider',
  'basicLexiconGlossPortProvider',
};

const Set<String> _blindForbiddenBasenames = <String>{
  'core_en_dictionary.dart',
  'cefr_analyzer.dart',
  'language_profile_service.dart',
  'language_models.dart',
  'dictionary_port.dart',
  'dictionary_port_providers.dart',
};

const Set<String> _blindForbiddenPackages = <String>{
  'core_database',
  'drift',
  'sqlite3',
};

const Set<String> _manualForbiddenBasenames = <String>{
  'context_gloss_ports.dart',
  'context_gloss_port_providers.dart',
  'blind_gloss_pipeline.dart',
  'blind_token_filter.dart',
};

List<ArchViolation> _checkF2DualChannelIsolation(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib) continue;

    final isBlindFile =
        file.relPath.startsWith('packages/engine_language/lib/src/context_gloss_') ||
            file.relPath.startsWith('packages/engine_language/lib/src/blind_') ||
            _implementsAnyType(file.unit, _blindChannelPortTypes);
    final isEnhancedResolverFile =
        _implementsAnyType(file.unit, _enhancedSenseResolverPortTypes);
    final isManualFile =
        file.relPath.startsWith('packages/engine_language/lib/src/dictionary_') ||
            _implementsAnyType(file.unit, _manualChannelPortTypes);

    if (isBlindFile) {
      violations.addAll(
        _scanChannelIsolation(
          file: file,
          channelLabel: 'Blind-gloss channel',
          forbiddenBasenames: _blindForbiddenBasenames,
          forbiddenPackages: _blindForbiddenPackages,
          forbidEngineLanguageBarrel: true,
          forbiddenSymbols: _blindForbiddenSymbols,
        ),
      );
    }

    if (isEnhancedResolverFile) {
      violations.addAll(
        _scanChannelIsolation(
          file: file,
          channelLabel: 'Enhanced sense resolver',
          forbiddenBasenames: const <String>{},
          forbiddenPackages: const <String>{},
          forbidEngineLanguageBarrel: false,
          forbiddenSymbols: _enhancedResolverForbiddenBasicSymbols,
        ),
      );
    }

    if (isManualFile) {
      violations.addAll(
        _scanChannelIsolation(
          file: file,
          channelLabel: 'Manual dictionary channel',
          forbiddenBasenames: _manualForbiddenBasenames,
          forbiddenPackages: const <String>{},
          forbidEngineLanguageBarrel: false,
          forbiddenSymbols: _manualForbiddenSymbols,
        ),
      );
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule F2-01A: feature-player-ui-no-legacy-lookup (ADR-0007, ADR-0009, #217)
// ---------------------------------------------------------------------------

const Set<String> _featurePlayerUiForbiddenLegacyLookupSymbols = <String>{
  'coreEnDictionaryProvider',
  'CoreEnDictionary',
  'DictEntry',
};

const Set<String> _featurePlayerUiForbiddenAnalyzerMethods = <String>{
  'lookup',
  'lemmatize',
};

List<ArchViolation> _checkFeaturePlayerUiNoLegacyLookup(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib) continue;
    if (file.packageName != 'feature_player') continue;
    if (!file.relPath.startsWith('packages/feature_player/lib/src/ui/')) {
      continue;
    }

    final analyzerVars = <String>{};
    file.unit.accept(_CefrAnalyzerVarCollector(analyzerVars));

    final visitor = _FeaturePlayerUiLegacyLookupVisitor(
      file: file,
      analyzerVars: analyzerVars,
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _CefrAnalyzerVarCollector extends RecursiveAstVisitor<void> {
  _CefrAnalyzerVarCollector(this.vars);

  final Set<String> vars;

  static bool _isAnalyzerType(TypeAnnotation? type) =>
      type is NamedType && type.name.lexeme == 'CefrAnalyzer';

  bool _isAnalyzerExpr(Expression? expr) {
    if (expr == null) return false;
    final unwrapped = expr is ParenthesizedExpression ? expr.expression : expr;
    if (unwrapped is ThisExpression) return false;
    if (unwrapped is SimpleIdentifier && vars.contains(unwrapped.name)) {
      return true;
    }
    if (unwrapped is PropertyAccess &&
        unwrapped.target is ThisExpression &&
        vars.contains(unwrapped.propertyName.name)) {
      return true;
    }
    return unwrapped.toSource().contains('cefrAnalyzerProvider');
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final init = node.initializer;
    final parent = node.parent;
    final declaredType = parent is VariableDeclarationList ? parent.type : null;
    if (_isAnalyzerType(declaredType) || _isAnalyzerExpr(init)) {
      vars.add(node.name.lexeme);
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitFieldDeclaration(FieldDeclaration node) {
    final declaredType = node.fields.type;
    for (final variable in node.fields.variables) {
      if (_isAnalyzerType(declaredType) ||
          _isAnalyzerExpr(variable.initializer)) {
        vars.add(variable.name.lexeme);
      }
    }
    super.visitFieldDeclaration(node);
  }

  @override
  void visitFormalParameterList(FormalParameterList node) {
    for (final param in node.parameters) {
      if (_isAnalyzerType(param.type)) {
        final paramName = param.name?.lexeme;
        if (paramName != null) vars.add(paramName);
      }
    }
    super.visitFormalParameterList(node);
  }
}

final class _FeaturePlayerUiLegacyLookupVisitor
    extends RecursiveAstVisitor<void> {
  _FeaturePlayerUiLegacyLookupVisitor({
    required this.file,
    required this.analyzerVars,
  });

  final ParsedDartFile file;
  final Set<String> analyzerVars;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _report(int offset, String key, String detail) {
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$key')) return;
    violations.add(
      ArchViolation(
        ruleId: 'feature-player-ui-no-legacy-lookup',
        path: file.relPath,
        line: line,
        detail: detail,
      ),
    );
  }

  bool _isAnalyzerTarget(Expression? target) {
    if (target == null) return false;
    final unwrapped =
        target is ParenthesizedExpression ? target.expression : target;
    if (unwrapped.toSource().contains('cefrAnalyzerProvider')) return true;
    if (unwrapped is SimpleIdentifier && analyzerVars.contains(unwrapped.name)) {
      return true;
    }
    if (unwrapped is PropertyAccess &&
        unwrapped.target is ThisExpression &&
        analyzerVars.contains(unwrapped.propertyName.name)) {
      return true;
    }
    if (unwrapped is PrefixedIdentifier &&
        analyzerVars.contains(unwrapped.identifier.name)) {
      return true;
    }
    return false;
  }

  @override
  void visitNamedType(NamedType node) {
    final name = node.name.lexeme;
    if (_featurePlayerUiForbiddenLegacyLookupSymbols.contains(name)) {
      _report(
        node.offset,
        name,
        'feature_player UI must not reference "$name" directly; route manual lookups through manualWordLookupProvider / DictionaryPort (#217).',
      );
    }
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final name = node.name;
    if (_featurePlayerUiForbiddenLegacyLookupSymbols.contains(name)) {
      _report(
        node.offset,
        name,
        'feature_player UI must not reference "$name" directly; route manual lookups through manualWordLookupProvider / DictionaryPort (#217).',
      );
    }
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    if (_featurePlayerUiForbiddenAnalyzerMethods.contains(methodName)) {
      if (_isAnalyzerTarget(node.realTarget)) {
        _report(
          node.offset,
          'analyzer.$methodName',
          'feature_player UI must not call CefrAnalyzer.$methodName(...) directly; use manualWordLookupProvider / manualLemmaNormalizerProvider (#217).',
        );
      }
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final propName = node.propertyName.name;
    if (_featurePlayerUiForbiddenAnalyzerMethods.contains(propName) &&
        _isAnalyzerTarget(node.realTarget)) {
      _report(
        node.offset,
        'analyzer.$propName',
        'feature_player UI must not reference CefrAnalyzer.$propName tear-off directly; use manualWordLookupProvider / manualLemmaNormalizerProvider (#217).',
      );
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    final propName = node.identifier.name;
    if (_featurePlayerUiForbiddenAnalyzerMethods.contains(propName) &&
        _isAnalyzerTarget(node.prefix)) {
      _report(
        node.offset,
        'analyzer.$propName',
        'feature_player UI must not reference CefrAnalyzer.$propName tear-off directly; use manualWordLookupProvider / manualLemmaNormalizerProvider (#217).',
      );
    }
    super.visitPrefixedIdentifier(node);
  }
}

// ---------------------------------------------------------------------------
// Rule F2-01B: feature-dictation-no-legacy-lookup (ADR-0007, ADR-0009, #220)
// ---------------------------------------------------------------------------

const Set<String> _featureDictationForbiddenLegacyLookupSymbols = <String>{
  'dictationCoreDictionaryProvider',
  'coreEnDictionaryProvider',
  'CoreEnDictionary',
  'CefrAnalyzer',
  'cefrAnalyzerProvider',
  'DictEntry',
};

List<ArchViolation> _checkFeatureDictationNoLegacyLookup(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    final isDictationLib = file.scope == ArchScope.packagesLib &&
        file.packageName == 'feature_dictation';
    final isAppLib = file.scope == ArchScope.appsLib &&
        file.relPath.startsWith('apps/echo_app/lib/');
    if (!isDictationLib && !isAppLib) continue;

    final forbidden = isDictationLib
        ? _featureDictationForbiddenLegacyLookupSymbols
        : const <String>{'dictationCoreDictionaryProvider'};
    final visitor = _FeatureDictationLegacyLookupVisitor(
      file: file,
      forbidden: forbidden,
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _FeatureDictationLegacyLookupVisitor
    extends RecursiveAstVisitor<void> {
  _FeatureDictationLegacyLookupVisitor({
    required this.file,
    required this.forbidden,
  });

  final ParsedDartFile file;
  final Set<String> forbidden;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _report(int offset, String name) {
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$name')) return;
    violations.add(
      ArchViolation(
        ruleId: 'feature-dictation-no-legacy-lookup',
        path: file.relPath,
        line: line,
        detail:
            'Dictation must not reference "$name"; route missed-word lookups through DictionaryPort / dictationDictionaryPortProvider (#220).',
      ),
    );
  }

  @override
  void visitNamedType(NamedType node) {
    final name = node.name.lexeme;
    if (forbidden.contains(name)) _report(node.offset, name);
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final name = node.name;
    if (forbidden.contains(name)) _report(node.offset, name);
    super.visitSimpleIdentifier(node);
  }
}

// ---------------------------------------------------------------------------
// Rule F2-01C: feature-player-ui-no-cefr-analyzer (ADR-0007, ADR-0009, #222)
// ---------------------------------------------------------------------------

const Set<String> _featurePlayerUiForbiddenCefrSymbols = <String>{
  'cefrAnalyzerProvider',
  'CefrAnalyzer',
};

List<ArchViolation> _checkFeaturePlayerUiNoCefrAnalyzer(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib) continue;
    if (file.packageName != 'feature_player') continue;
    final visitor = _FeaturePlayerUiCefrAnalyzerVisitor(file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _FeaturePlayerUiCefrAnalyzerVisitor
    extends RecursiveAstVisitor<void> {
  _FeaturePlayerUiCefrAnalyzerVisitor(this.file);

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _report(int offset, String name) {
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$name')) return;
    violations.add(
      ArchViolation(
        ruleId: 'feature-player-ui-no-cefr-analyzer',
        path: file.relPath,
        line: line,
        detail:
            'feature_player UI must not reference "$name" directly; use language-gated playerCueAnalysisProvider (#222).',
      ),
    );
  }

  @override
  void visitNamedType(NamedType node) {
    final name = node.name.lexeme;
    if (_featurePlayerUiForbiddenCefrSymbols.contains(name)) {
      _report(node.offset, name);
    }
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final name = node.name;
    if (_featurePlayerUiForbiddenCefrSymbols.contains(name)) {
      _report(node.offset, name);
    }
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'analyzeCue') {
      _report(node.methodName.offset, 'analyzeCue');
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (node.propertyName.name == 'analyzeCue') {
      _report(node.propertyName.offset, 'analyzeCue');
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (node.identifier.name == 'analyzeCue') {
      _report(node.identifier.offset, 'analyzeCue');
    }
    super.visitPrefixedIdentifier(node);
  }
}

bool _implementsAnyType(CompilationUnit unit, Set<String> targetTypes) {
  bool matches(TypeAnnotation? annotation) {
    if (annotation is NamedType) {
      return targetTypes.contains(annotation.name.lexeme);
    }
    return false;
  }

  for (final decl in unit.declarations) {
    if (decl is ClassDeclaration) {
      if (matches(decl.extendsClause?.superclass)) return true;
      if (decl.withClause?.mixinTypes.any(matches) == true) return true;
      if (decl.implementsClause?.interfaces.any(matches) == true) return true;
    } else if (decl is ClassTypeAlias) {
      if (matches(decl.superclass)) return true;
      if (decl.withClause.mixinTypes.any(matches)) return true;
      if (decl.implementsClause?.interfaces.any(matches) == true) return true;
    } else if (decl is MixinDeclaration) {
      if (decl.onClause?.superclassConstraints.any(matches) == true) {
        return true;
      }
      if (decl.implementsClause?.interfaces.any(matches) == true) return true;
    }
  }
  return false;
}

List<ArchViolation> _scanChannelIsolation({
  required ParsedDartFile file,
  required String channelLabel,
  required Set<String> forbiddenBasenames,
  required Set<String> forbiddenPackages,
  required bool forbidEngineLanguageBarrel,
  required Set<String> forbiddenSymbols,
}) {
  final violations = <ArchViolation>[];

  for (final ref in file.directives) {
    final resolved = _resolveDirective(file.relPath, ref.uri);
    final pkg = resolved.packageName;
    if (pkg != null && forbiddenPackages.contains(pkg)) {
      violations.add(
        ArchViolation(
          ruleId: 'f2-dual-channel-isolation',
          path: file.relPath,
          line: ref.line,
          detail:
              '$channelLabel must not ${ref.kindLabel} forbidden package "$pkg" via "${ref.uri}" (ADR-0009).',
        ),
      );
      continue;
    }

    final targetPath = resolved.resolvedRelPath ?? ref.uri;
    final normalizedTarget = targetPath.replaceAll('\\', '/');
    if (forbidEngineLanguageBarrel &&
        (normalizedTarget ==
                'packages/engine_language/lib/engine_language.dart' ||
            ref.uri == 'package:engine_language/engine_language.dart')) {
      violations.add(
        ArchViolation(
          ruleId: 'f2-dual-channel-isolation',
          path: file.relPath,
          line: ref.line,
          detail:
              '$channelLabel must not ${ref.kindLabel} "package:engine_language/engine_language.dart" because it exposes legacy dictionary and DictionaryPort (ADR-0009).',
        ),
      );
      continue;
    }

    final base = p.posix.basename(normalizedTarget);
    if (forbiddenBasenames.contains(base)) {
      violations.add(
        ArchViolation(
          ruleId: 'f2-dual-channel-isolation',
          path: file.relPath,
          line: ref.line,
          detail:
              '$channelLabel must not ${ref.kindLabel} "$base" via "${ref.uri}" (ADR-0009).',
        ),
      );
    }
  }

  final visitor = _ForbiddenSymbolVisitor(
    file: file,
    channelLabel: channelLabel,
    forbiddenSymbols: forbiddenSymbols,
  );
  file.unit.accept(visitor);
  violations.addAll(visitor.violations);
  return violations;
}

final class _ForbiddenSymbolVisitor extends RecursiveAstVisitor<void> {
  _ForbiddenSymbolVisitor({
    required this.file,
    required this.channelLabel,
    required this.forbiddenSymbols,
  });

  final ParsedDartFile file;
  final String channelLabel;
  final Set<String> forbiddenSymbols;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _reportIfForbidden(String name, int offset) {
    if (!forbiddenSymbols.contains(name)) return;
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$name')) return;
    violations.add(
      ArchViolation(
        ruleId: 'f2-dual-channel-isolation',
        path: file.relPath,
        line: line,
        detail:
            '$channelLabel must not reference forbidden symbol "$name" (ADR-0009).',
      ),
    );
  }

  @override
  void visitNamedType(NamedType node) {
    _reportIfForbidden(node.name.lexeme, node.offset);
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    _reportIfForbidden(node.name, node.offset);
    super.visitSimpleIdentifier(node);
  }
}

// ---------------------------------------------------------------------------
// Rule F1-08: engine-vfs-no-sdk (ADR-0007, #148)
// ---------------------------------------------------------------------------

const Set<String> _engineVfsAllowedDeps = <String>{
  'core_foundation',
  'riverpod',
  'meta',
};

const Set<String> _engineVfsAllowedDevDeps = <String>{
  'lints',
  'test',
  'meta',
};

const Set<String> _engineVfsForbiddenDartLibs = <String>{
  'dart:ui',
  'dart:ffi',
};

List<ArchViolation> _checkEngineVfsNoSdk(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];

  for (final pubspec in snapshot.pubspecs) {
    if (pubspec.dirName != 'engine_vfs' &&
        pubspec.packageName != 'engine_vfs') {
      continue;
    }
    for (final dep in pubspec.dependencies) {
      if (!_engineVfsAllowedDeps.contains(dep.name)) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-vfs-no-sdk',
            path: pubspec.relPath,
            line: dep.line,
            detail:
                'engine_vfs may depend only on $_engineVfsAllowedDeps, found forbidden dependency "${dep.name}" (ADR-0007, #148).',
          ),
        );
      }
    }
    for (final dep in pubspec.devDependencies) {
      if (!_engineVfsAllowedDevDeps.contains(dep.name)) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-vfs-no-sdk',
            path: pubspec.relPath,
            line: dep.line,
            detail:
                'engine_vfs dev_dependencies may contain only $_engineVfsAllowedDevDeps, found "${dep.name}" (ADR-0007, #148).',
          ),
        );
      }
    }
    for (final dep in pubspec.dependencyOverrides) {
      violations.add(
        ArchViolation(
          ruleId: 'engine-vfs-no-sdk',
          path: pubspec.relPath,
          line: dep.line,
          detail:
              'engine_vfs must not declare dependency_overrides ("${dep.name}") (ADR-0007, #148).',
        ),
      );
    }
  }

  for (final file in snapshot.packageLibFiles('engine_vfs')) {
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      if (resolved.escapedPackageBoundary) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-vfs-no-sdk',
            path: file.relPath,
            line: ref.line,
            detail:
                'engine_vfs must not escape its package boundary via "${ref.uri}" (ADR-0007, #148).',
          ),
        );
        continue;
      }
      final dartLib = resolved.dartLibrary;
      if (dartLib != null && _engineVfsForbiddenDartLibs.contains(dartLib)) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-vfs-no-sdk',
            path: file.relPath,
            line: ref.line,
            detail:
                'engine_vfs must not ${ref.kindLabel} "$dartLib" (ADR-0007, #148).',
          ),
        );
        continue;
      }
      final pkg = resolved.packageName;
      if (pkg != null &&
          pkg != 'engine_vfs' &&
          !_engineVfsAllowedDeps.contains(pkg)) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-vfs-no-sdk',
            path: file.relPath,
            line: ref.line,
            detail:
                'engine_vfs must not ${ref.kindLabel} forbidden package "$pkg" via "${ref.uri}" (ADR-0007, #148).',
          ),
        );
      }
    }
  }

  return violations;
}

// ---------------------------------------------------------------------------
// Rule F1-10: feature-player-no-media-kit (ADR-0007, #150)
// ---------------------------------------------------------------------------

const Set<String> _featurePlayerForbiddenPackages = <String>{
  'adapter_media',
};

const Set<String> _featurePlayerForbiddenMediaKitSymbols = <String>{
  'MediaKitEngineAdapter',
  'MediaKitVideoRenderSurface',
  'MediaKitVideoSurfaceWidget',
  'VideoController',
  'VideoControllerConfiguration',
  'VideoState',
};

bool _isForbiddenMediaKitPackage(String pkg) =>
    pkg.startsWith('media_kit') || _featurePlayerForbiddenPackages.contains(pkg);

List<ArchViolation> _checkFeaturePlayerNoMediaKit(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];

  for (final pubspec in snapshot.pubspecs) {
    if (pubspec.dirName != 'feature_player' &&
        pubspec.packageName != 'feature_player') {
      continue;
    }
    for (final dep in pubspec.allDependencies) {
      if (_isForbiddenMediaKitPackage(dep.name)) {
        violations.add(
          ArchViolation(
            ruleId: 'feature-player-no-media-kit',
            path: pubspec.relPath,
            line: dep.line,
            detail:
                'feature_player must not depend on "${dep.name}" (ADR-0007, #150).',
          ),
        );
      }
    }
  }

  for (final file in snapshot.dartFiles) {
    if (file.packageName != 'feature_player') continue;
    if (file.scope != ArchScope.packagesLib &&
        file.scope != ArchScope.featureTest) {
      continue;
    }
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      if (resolved.escapedPackageBoundary &&
          (ref.uri.contains('adapter_media') || ref.uri.contains('media_kit'))) {
        violations.add(
          ArchViolation(
            ruleId: 'feature-player-no-media-kit',
            path: file.relPath,
            line: ref.line,
            detail:
                'feature_player must not escape its boundary to media_kit/adapter_media via "${ref.uri}" (ADR-0007, #150).',
          ),
        );
        continue;
      }
      final pkg = resolved.packageName;
      if (pkg != null && _isForbiddenMediaKitPackage(pkg)) {
        violations.add(
          ArchViolation(
            ruleId: 'feature-player-no-media-kit',
            path: file.relPath,
            line: ref.line,
            detail:
                'feature_player must not ${ref.kindLabel} forbidden package "$pkg" via "${ref.uri}" (ADR-0007, #150).',
          ),
        );
      }
    }

    final visitor = _FeaturePlayerMediaKitSymbolVisitor(file: file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }

  return violations;
}

final class _FeaturePlayerMediaKitSymbolVisitor
    extends RecursiveAstVisitor<void> {
  _FeaturePlayerMediaKitSymbolVisitor({required this.file});

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _reportIfForbidden(String name, int offset) {
    if (!_featurePlayerForbiddenMediaKitSymbols.contains(name)) return;
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$name')) return;
    violations.add(
      ArchViolation(
        ruleId: 'feature-player-no-media-kit',
        path: file.relPath,
        line: line,
        detail:
            'feature_player must not reference "$name" directly; use engine_playback ports and opaque VideoRenderSurface (ADR-0007, #150).',
      ),
    );
  }

  @override
  void visitNamedType(NamedType node) {
    _reportIfForbidden(node.name.lexeme, node.offset);
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    _reportIfForbidden(node.name, node.offset);
    super.visitSimpleIdentifier(node);
  }
}

// ---------------------------------------------------------------------------
// Rule F1-09: no-legacy-provider-gateway (ADR-0007, #149)
// ---------------------------------------------------------------------------

const Set<String> _noHttpProviderPackages = <String>{
  'engine_subtitle',
  'engine_media',
  'feature_player',
  'feature_settings',
};

const Set<String> _legacyProviderSymbols = <String>{
  'HttpSubtitleGatewayClient',
  'WyzieSubtitleProvider',
  'wyzieSubs',
  'CoverScraperSource',
};

List<ArchViolation> _checkNoLegacyProviderGateway(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];

  for (final pubspec in snapshot.pubspecs) {
    if (_noHttpProviderPackages.contains(pubspec.dirName) ||
        _noHttpProviderPackages.contains(pubspec.packageName)) {
      for (final dep in pubspec.allDependencies) {
        if (dep.name == 'http') {
          violations.add(
            ArchViolation(
              ruleId: 'no-legacy-provider-gateway',
              path: pubspec.relPath,
              line: dep.line,
              detail:
                  '${pubspec.dirName} must not depend on "http"; move provider HTTP code to adapter_providers (ADR-0007, #149).',
            ),
          );
        }
      }
    }
    if (!pubspec.isApp &&
        (pubspec.dirName.startsWith('engine_') ||
            pubspec.dirName.startsWith('feature_') ||
            pubspec.dirName == 'core_foundation')) {
      for (final dep in pubspec.allDependencies) {
        if (dep.name == 'adapter_providers') {
          violations.add(
            ArchViolation(
              ruleId: 'no-legacy-provider-gateway',
              path: pubspec.relPath,
              line: dep.line,
              detail:
                  '${pubspec.dirName} must not depend on "adapter_providers" (ADR-0007, #149).',
            ),
          );
        }
      }
    }
  }

  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib &&
        file.scope != ArchScope.appsLib &&
        file.scope != ArchScope.featureTest) {
      continue;
    }

    final forbidHttp = _noHttpProviderPackages.contains(file.packageName);
    final forbidAdapterProviders = file.scope != ArchScope.appsLib &&
        (file.packageName.startsWith('engine_') ||
            file.packageName.startsWith('feature_') ||
            file.packageName == 'core_foundation');

    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      if (forbidHttp && resolved.packageName == 'http') {
        violations.add(
          ArchViolation(
            ruleId: 'no-legacy-provider-gateway',
            path: file.relPath,
            line: ref.line,
            detail:
                '${file.packageName} must not ${ref.kindLabel} "package:http" via "${ref.uri}" (ADR-0007, #149).',
          ),
        );
      }
      if (forbidAdapterProviders &&
          (resolved.packageName == 'adapter_providers' ||
              (resolved.escapedPackageBoundary &&
                  ref.uri.contains('adapter_providers')))) {
        violations.add(
          ArchViolation(
            ruleId: 'no-legacy-provider-gateway',
            path: file.relPath,
            line: ref.line,
            detail:
                '${file.packageName} must not ${ref.kindLabel} "adapter_providers" via "${ref.uri}" (ADR-0007, #149).',
          ),
        );
      }
    }

    final visitor = _LegacyProviderSymbolVisitor(file: file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }

  return violations;
}

final class _LegacyProviderSymbolVisitor extends RecursiveAstVisitor<void> {
  _LegacyProviderSymbolVisitor({required this.file});

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _reportIfForbidden(String name, int offset) {
    if (!_legacyProviderSymbols.contains(name)) return;
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$name')) return;
    violations.add(
      ArchViolation(
        ruleId: 'no-legacy-provider-gateway',
        path: file.relPath,
        line: line,
        detail:
            'Forbidden legacy provider symbol "$name" must stay removed (ADR-0007, #149).',
      ),
    );
  }

  @override
  void visitNamedType(NamedType node) {
    _reportIfForbidden(node.name.lexeme, node.offset);
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    _reportIfForbidden(node.name, node.offset);
    super.visitSimpleIdentifier(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #1: ui-layer-dep (ADR-0007, F1-17)
// ---------------------------------------------------------------------------

const Set<String> _uiForbiddenDartLibs = <String>{
  'dart:io',
  'dart:ffi',
  'dart:mirrors',
};

const Set<String> _infraPackages = <String>{
  'core_database',
  'drift',
  'drift_flutter',
  'sqlite3',
  'sqlite3_flutter_libs',
  'http',
  'dio',
  'smb_connect',
  'webdav_client',
  'sodium_libs',
};

bool _isInfraOrSdkPackage(String pkg) =>
    _infraPackages.contains(pkg) ||
    pkg.startsWith('media_kit') ||
    pkg.startsWith('adapter_') ||
    pkg.startsWith('drift_');

List<ArchViolation> _checkUiLayerDep(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.featureLibFiles) {
    final prefix = 'packages/${file.packageName}/lib/src/';
    if (!file.relPath.startsWith(prefix)) continue;
    final subPath = file.relPath.substring(prefix.length);

    if (!subPath.contains('/')) {
      violations.add(
        ArchViolation(
          ruleId: 'ui-layer-dep',
          path: file.relPath,
          line: 1,
          detail:
              '${file.packageName} must place implementation files under lib/src/ui/ or lib/src/application/ instead of flat lib/src/$subPath (ADR-0007).',
        ),
      );
      continue;
    }
    if (!subPath.startsWith('ui/')) continue;

    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      if (resolved.dartLibrary != null &&
          _uiForbiddenDartLibs.contains(resolved.dartLibrary)) {
        violations.add(
          ArchViolation(
            ruleId: 'ui-layer-dep',
            path: file.relPath,
            line: ref.line,
            detail:
                'UI file must not ${ref.kindLabel} "${resolved.dartLibrary}" (ADR-0007).',
          ),
        );
        continue;
      }
      final pkg = resolved.packageName;
      if (pkg != null) {
        final forbiddenPkg = pkg.startsWith('engine_') ||
            _isInfraOrSdkPackage(pkg) ||
            (pkg.startsWith('feature_') && pkg != file.packageName);
        if (forbiddenPkg) {
          violations.add(
            ArchViolation(
              ruleId: 'ui-layer-dep',
              path: file.relPath,
              line: ref.line,
              detail:
                  'UI file must not ${ref.kindLabel} "$pkg" via "${ref.uri}" (ADR-0007).',
            ),
          );
        }
        continue;
      }
      if (resolved.escapedPackageBoundary ||
          (resolved.resolvedRelPath != null &&
              !resolved.resolvedRelPath!.startsWith(prefix))) {
        violations.add(
          ArchViolation(
            ruleId: 'ui-layer-dep',
            path: file.relPath,
            line: ref.line,
            detail:
                'UI file relative ${ref.kindLabel} "${ref.uri}" escapes lib/src/ (ADR-0007).',
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule #2: application-layer-dep (ADR-0007, F1-17)
// ---------------------------------------------------------------------------

const Set<String> _appForbiddenDartLibs = <String>{
  'dart:ui',
  'dart:ffi',
  'dart:html',
  'dart:js',
  'dart:js_interop',
};

const Set<String> _flutterUiPackages = <String>{
  'flutter',
  'flutter_riverpod',
  'flutter_test',
  'flutter_localizations',
  'material_ui',
  'cupertino_ui',
  'core_style',
};

bool _isFlutterOrUiPackage(String pkg) =>
    _flutterUiPackages.contains(pkg) || pkg.startsWith('flutter_');

List<ArchViolation> _checkApplicationLayerDep(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.featureLibFiles) {
    final appPrefix = 'packages/${file.packageName}/lib/src/application/';
    final srcPrefix = 'packages/${file.packageName}/lib/src/';
    final uiPrefix = 'packages/${file.packageName}/lib/src/ui/';
    if (!file.relPath.startsWith(appPrefix)) continue;

    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      if (resolved.dartLibrary != null &&
          _appForbiddenDartLibs.contains(resolved.dartLibrary)) {
        violations.add(
          ArchViolation(
            ruleId: 'application-layer-dep',
            path: file.relPath,
            line: ref.line,
            detail:
                'Application layer must not ${ref.kindLabel} "${resolved.dartLibrary}" (ADR-0007).',
          ),
        );
        continue;
      }
      if (resolved.escapedPackageBoundary ||
          (resolved.resolvedRelPath != null &&
              resolved.resolvedRelPath!.startsWith(uiPrefix))) {
        violations.add(
          ArchViolation(
            ruleId: 'application-layer-dep',
            path: file.relPath,
            line: ref.line,
            detail:
                'Application layer ${ref.kindLabel} "${ref.uri}" must not target ui/ or escape package boundary (ADR-0007).',
          ),
        );
        continue;
      }
      final pkg = resolved.packageName;
      if (pkg != null) {
        if (ref.kind == DirectiveKind.exportDirective &&
            pkg.startsWith('engine_')) {
          violations.add(
            ArchViolation(
              ruleId: 'application-layer-dep',
              path: file.relPath,
              line: ref.line,
              detail:
                  'Application layer must not re-export "$pkg" via "${ref.uri}" (ADR-0007).',
            ),
          );
          continue;
        }
        final forbidden = _isFlutterOrUiPackage(pkg) ||
            _isInfraOrSdkPackage(pkg) ||
            (pkg.startsWith('feature_') && pkg != file.packageName);
        if (forbidden) {
          violations.add(
            ArchViolation(
              ruleId: 'application-layer-dep',
              path: file.relPath,
              line: ref.line,
              detail:
                  'Application layer must not ${ref.kindLabel} "$pkg" via "${ref.uri}" (ADR-0007).',
            ),
          );
        }
        continue;
      }
      if (resolved.resolvedRelPath != null &&
          !resolved.resolvedRelPath!.startsWith(srcPrefix)) {
        violations.add(
          ArchViolation(
            ruleId: 'application-layer-dep',
            path: file.relPath,
            line: ref.line,
            detail:
                'Application layer relative ${ref.kindLabel} "${ref.uri}" must not escape lib/src/ (ADR-0007).',
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule #3: engine-layer-dep (ADR-0007, F1-17)
// ---------------------------------------------------------------------------

const Set<String> _engineForbiddenPluginPackages = <String>{
  'path_provider',
  'file_picker',
  'permission_handler',
  'record',
  'audioplayers',
  'just_audio',
};

bool _isForbiddenEnginePackage(String pkg) =>
    _isFlutterOrUiPackage(pkg) ||
    _isInfraOrSdkPackage(pkg) ||
    _engineForbiddenPluginPackages.contains(pkg) ||
    pkg.startsWith('feature_') ||
    pkg == 'echo_app';

List<ArchViolation> _checkEngineLayerDep(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final pubspec in snapshot.pubspecs) {
    if (!pubspec.dirName.startsWith('engine_') &&
        !pubspec.packageName.startsWith('engine_')) {
      continue;
    }
    for (final dep in pubspec.allDependencies) {
      if (_isForbiddenEnginePackage(dep.name)) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-layer-dep',
            path: pubspec.relPath,
            line: dep.line,
            detail:
                '${pubspec.dirName} must not depend on "${dep.name}" (ADR-0007).',
          ),
        );
      }
    }
  }
  for (final file in snapshot.engineLibFiles) {
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      if (resolved.dartLibrary == 'dart:ui' ||
          resolved.dartLibrary == 'dart:ffi') {
        violations.add(
          ArchViolation(
            ruleId: 'engine-layer-dep',
            path: file.relPath,
            line: ref.line,
            detail:
                '${file.packageName} must not ${ref.kindLabel} "${resolved.dartLibrary}" (ADR-0007).',
          ),
        );
      }
      final pkg = resolved.packageName;
      if (pkg != null && _isForbiddenEnginePackage(pkg)) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-layer-dep',
            path: file.relPath,
            line: ref.line,
            detail:
                '${file.packageName} must not ${ref.kindLabel} "$pkg" via "${ref.uri}" (ADR-0007).',
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule #4: engine-no-sibling-import (ADR-0007, F1-17)
// ---------------------------------------------------------------------------

List<ArchViolation> _checkEngineNoSiblingImport(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final pubspec in snapshot.pubspecs) {
    if (!pubspec.dirName.startsWith('engine_') &&
        !pubspec.packageName.startsWith('engine_')) {
      continue;
    }
    for (final dep in pubspec.allDependencies) {
      if (dep.name.startsWith('engine_') && dep.name != pubspec.packageName) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-no-sibling-import',
            path: pubspec.relPath,
            line: dep.line,
            detail:
                '${pubspec.dirName} must not depend on sibling engine package "${dep.name}" (ADR-0007).',
          ),
        );
      }
    }
  }
  for (final file in snapshot.engineLibFiles) {
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      final pkg = resolved.packageName;
      if (pkg != null &&
          pkg.startsWith('engine_') &&
          pkg != file.packageName) {
        violations.add(
          ArchViolation(
            ruleId: 'engine-no-sibling-import',
            path: file.relPath,
            line: ref.line,
            detail:
                '${file.packageName} must not ${ref.kindLabel} sibling engine package "$pkg" (ADR-0007).',
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule #5: adapter-layer-dep (ADR-0007, F1-17)
// ---------------------------------------------------------------------------

List<ArchViolation> _checkAdapterLayerDep(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final pubspec in snapshot.pubspecs) {
    if (!pubspec.dirName.startsWith('adapter_') &&
        !pubspec.packageName.startsWith('adapter_')) {
      continue;
    }
    for (final dep in pubspec.allDependencies) {
      final forbidden =
          (dep.name.startsWith('adapter_') && dep.name != pubspec.packageName) ||
              dep.name.startsWith('feature_') ||
              dep.name == 'echo_app';
      if (forbidden) {
        violations.add(
          ArchViolation(
            ruleId: 'adapter-layer-dep',
            path: pubspec.relPath,
            line: dep.line,
            detail:
                '${pubspec.dirName} must not depend on "${dep.name}" (ADR-0007).',
          ),
        );
      }
    }
  }
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib ||
        !file.packageName.startsWith('adapter_')) {
      continue;
    }
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      final pkg = resolved.packageName;
      if (pkg == null) continue;
      final forbidden =
          (pkg.startsWith('adapter_') && pkg != file.packageName) ||
              pkg.startsWith('feature_') ||
              pkg == 'echo_app';
      if (forbidden) {
        violations.add(
          ArchViolation(
            ruleId: 'adapter-layer-dep',
            path: file.relPath,
            line: ref.line,
            detail:
                '${file.packageName} must not ${ref.kindLabel} "$pkg" via "${ref.uri}" (ADR-0007).',
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule #6: table-write-ownership (ADR-0007, F1-04/F1-17)
// ---------------------------------------------------------------------------

final RegExp _dbReceiverPattern =
    RegExp(r'^(?:_?db|_?database|.*(?:Db|Database))$');
final RegExp _dmlSqlPattern =
    RegExp(r'\b(INSERT|UPDATE|DELETE|REPLACE)\b', caseSensitive: false);
const Set<String> _dbWriteMethods = <String>{
  'into',
  'update',
  'delete',
  'batch',
  'customInsert',
  'customUpdate',
  'insertSubtitleFtsCues',
  'deleteSubtitleFtsForMedia',
};

List<ArchViolation> _checkTableWriteOwnership(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib && file.scope != ArchScope.appsLib) {
      continue;
    }
    if (file.packageName == 'adapter_storage') continue;
    final visitor = _TableWriteVisitor(
      file: file,
      isCoreDatabase: file.packageName == 'core_database',
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _TableWriteVisitor extends RecursiveAstVisitor<void> {
  _TableWriteVisitor({required this.file, required this.isCoreDatabase});

  final ParsedDartFile file;
  final bool isCoreDatabase;
  final List<ArchViolation> violations = <ArchViolation>[];

  bool _isDbLikeExpression(Expression? target) {
    if (target == null) return isCoreDatabase;
    if (target is SimpleIdentifier) {
      return _dbReceiverPattern.hasMatch(target.name);
    }
    if (target is PrefixedIdentifier) {
      return _dbReceiverPattern.hasMatch(target.identifier.name);
    }
    if (target is PropertyAccess) {
      return _dbReceiverPattern.hasMatch(target.propertyName.name);
    }
    return false;
  }

  String? _extractStaticSql(Expression expr) {
    if (expr is SimpleStringLiteral) return expr.value;
    if (expr is AdjacentStrings) {
      final buf = StringBuffer();
      for (final part in expr.strings) {
        if (part is! SimpleStringLiteral) return null;
        buf.write(part.value);
      }
      return buf.toString();
    }
    return null;
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final target = node.target;
    if (name == 'customStatement' && _isDbLikeExpression(target)) {
      if (isCoreDatabase) {
        final args = node.argumentList.arguments;
        final firstArg = args.isNotEmpty ? args.first : null;
        final sql = firstArg is Expression ? _extractStaticSql(firstArg) : null;
        if (sql == null || sql.isEmpty || _dmlSqlPattern.hasMatch(sql)) {
          violations.add(
            ArchViolation(
              ruleId: 'table-write-ownership',
              path: file.relPath,
              line: file.lineOf(node.offset),
              detail:
                  'core_database customStatement must run DDL/PRAGMA only, never DML writes (ADR-0007).',
            ),
          );
        }
      } else {
        violations.add(
          ArchViolation(
            ruleId: 'table-write-ownership',
            path: file.relPath,
            line: file.lineOf(node.offset),
            detail:
                'Only adapter_storage may execute SQL customStatement outside core_database DDL (ADR-0007).',
          ),
        );
      }
    } else if (_dbWriteMethods.contains(name) && _isDbLikeExpression(target)) {
      violations.add(
        ArchViolation(
          ruleId: 'table-write-ownership',
          path: file.relPath,
          line: file.lineOf(node.offset),
          detail:
              'Only adapter_storage may perform database write "$name(...)" (ADR-0007).',
        ),
      );
    } else if (name == 'setSetting' &&
        target != null &&
        _isDbLikeExpression(target)) {
      violations.add(
        ArchViolation(
          ruleId: 'table-write-ownership',
          path: file.relPath,
          line: file.lineOf(node.offset),
          detail:
              'Only adapter_storage may invoke database setSetting(...) directly (ADR-0007).',
        ),
      );
    }
    super.visitMethodInvocation(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #7: cross-package-result-contract (ADR-0007, F1-17)
// ---------------------------------------------------------------------------

const Set<String> _lifecycleVoidMethods = <String>{
  'dispose',
  'close',
  'stop',
  'stopAccessing',
  'release',
  'cancel',
  'abortInFlight',
  'flush',
  'clear',
  'reset',
};

List<ArchViolation> _checkCrossPackageResultContract(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.engineLibFiles) {
    for (final decl in file.unit.declarations) {
      if (decl is! ClassDeclaration ||
          decl.abstractKeyword == null ||
          decl.interfaceKeyword == null) {
        continue;
      }
      final body = decl.body;
      if (body is! BlockClassBody) continue;
      final className = decl.namePart.typeName.lexeme;
      for (final member in body.members) {
        if (member is! MethodDeclaration ||
            member.name.lexeme.startsWith('_')) {
          continue;
        }
        final ret = member.returnType;
        if (ret is! NamedType || ret.name.lexeme != 'Future') continue;
        final typeArgs = ret.typeArguments?.arguments;
        if (typeArgs == null || typeArgs.isEmpty) continue;
        final inner = typeArgs.first;
        if (inner is NamedType &&
            inner.name.lexeme == 'void' &&
            _lifecycleVoidMethods.contains(member.name.lexeme)) {
          continue;
        }
        if (inner is NamedType && inner.name.lexeme == 'Result') {
          final resArgs = inner.typeArguments?.arguments;
          if (resArgs == null ||
              resArgs.length < 2 ||
              (resArgs[1] is NamedType &&
                  (resArgs[1] as NamedType).name.lexeme == 'EchoError')) {
            continue;
          }
        }
        violations.add(
          ArchViolation(
            ruleId: 'cross-package-result-contract',
            path: file.relPath,
            line: file.lineOf(member.offset),
            detail:
                '$className.${member.name.lexeme} must return Future<Result<..., EchoError>> instead of "${ret.toSource()}" (AGENTS.md §2.4).',
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule #8: long-task-cancel-progress (ADR-0007, F1-17)
// ---------------------------------------------------------------------------

const Set<String> _longTaskMethodNames = <String>{
  'extractClip',
  'extractPcm16',
  'extractSpeechEnvelope',
  'translateMediaSecondaryTrack',
  'hashFile',
  'extract',
  'probe',
  'search',
  'download',
  'push',
  'pull',
  'preAnalyze',
  'runBatch',
  'autoAlignTrackWithAudio',
  'transfer',
};

const Set<String> _longTaskProgressRequiredNames = <String>{
  'extractClip',
  'extractPcm16',
  'extractSpeechEnvelope',
  'translateMediaSecondaryTrack',
};

List<ArchViolation> _checkLongTaskCancelProgress(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.engineLibFiles) {
    final visitor = _LongTaskVisitor(file: file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _LongTaskVisitor extends RecursiveAstVisitor<void> {
  _LongTaskVisitor({required this.file});

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    final name = node.name.lexeme;
    if (name.startsWith('_')) return;
    if (!_longTaskMethodNames.contains(name)) return;
    final ret = node.returnType;
    if (ret is! NamedType || ret.name.lexeme != 'Future') return;
    final inner = ret.typeArguments?.arguments.firstOrNull;
    if (inner is! NamedType || inner.name.lexeme != 'Result') return;

    final paramsSource = node.parameters?.toSource() ?? '';
    if (!paramsSource.contains('CancelToken')) {
      violations.add(
        ArchViolation(
          ruleId: 'long-task-cancel-progress',
          path: file.relPath,
          line: file.lineOf(node.offset),
          detail:
              'Long-running method "$name" must accept a CancelToken parameter (AGENTS.md §2.4).',
        ),
      );
    }
    if (_longTaskProgressRequiredNames.contains(name) &&
        !paramsSource.contains('TaskProgress') &&
        !paramsSource.contains('onProgress')) {
      violations.add(
        ArchViolation(
          ruleId: 'long-task-cancel-progress',
          path: file.relPath,
          line: file.lineOf(node.offset),
          detail:
              'Long-running method "$name" must accept progress reporting (AGENTS.md §2.4).',
        ),
      );
    }
  }
}

// ---------------------------------------------------------------------------
// Rule #9: concrete-impl-location (ADR-0007, F1-10/F1-17)
// ---------------------------------------------------------------------------

const Set<String> _concreteImplExactNames = <String>{
  'EchoDatabase',
  'GlobalDatabase',
  'StudyLibraryDatabase',
  'CasAssetStore',
  'ServiceProviderStore',
  'ProviderQuotaTracker',
  'SqliteBaseEnLexiconBackend',
};

final RegExp _concreteImplPattern =
    RegExp(r'^(?:MediaKit[A-Z]\w*|Smb\w*Adapter|Drift[A-Z]\w*)$');

bool _isConcreteImplAllowed(ParsedDartFile file) {
  if (file.scope == ArchScope.packagesLib) {
    if (file.packageName.startsWith('adapter_') ||
        file.packageName == 'core_database') {
      return true;
    }
  }
  if (file.scope == ArchScope.appsLib) {
    final rel = file.relPath;
    if (rel.startsWith('apps/echo_app/lib/src/adapters/') ||
        rel == 'apps/echo_app/lib/src/composition_root.dart' ||
        rel == 'apps/echo_app/lib/src/providers.dart' ||
        rel == 'apps/echo_app/lib/main.dart' ||
        p.posix.basename(rel).startsWith('platform_')) {
      return true;
    }
  }
  return false;
}

List<ArchViolation> _checkConcreteImplLocation(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib && file.scope != ArchScope.appsLib) {
      continue;
    }
    if (_isConcreteImplAllowed(file)) continue;
    final visitor = _ConcreteImplVisitor(file: file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _ConcreteImplVisitor extends RecursiveAstVisitor<void> {
  _ConcreteImplVisitor({required this.file});

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _check(String name, int offset) {
    if (!_concreteImplExactNames.contains(name) &&
        !_concreteImplPattern.hasMatch(name)) {
      return;
    }
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$name')) return;
    violations.add(
      ArchViolation(
        ruleId: 'concrete-impl-location',
        path: file.relPath,
        line: line,
        detail:
            'Concrete implementation "$name" is allowed only in adapter_*, platform glue, or apps/echo_app composition root (ADR-0007).',
      ),
    );
  }

  @override
  void visitNamedType(NamedType node) {
    _check(node.name.lexeme, node.offset);
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    _check(node.name, node.offset);
    super.visitSimpleIdentifier(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #11: port-placeholder-must-throw (ADR-0007, F1-05/F1-17)
// ---------------------------------------------------------------------------

final RegExp _usableFallbackPattern = RegExp(
  r'\b(?:Fake\w+|Stub\w+|InMemory\w+|Simulated\w+|LocalPathBookmarkService|UnavailableMediaMetadataProbe)\b|CoreEnDictionary\.inMemory',
);

const Set<String> _portProviderFactories = <String>{
  'Provider',
  'FutureProvider',
  'StreamProvider',
};

final class _ThrowsExplicitlyVisitor extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitThrowExpression(ThrowExpression node) {
    found = true;
    super.visitThrowExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'requirePortOverride') {
      found = true;
    }
    super.visitMethodInvocation(node);
  }
}

bool _isPortProviderCall(Expression? init) {
  if (init is MethodInvocation) {
    if (_portProviderFactories.contains(init.methodName.name)) return true;
    final target = init.target;
    if (init.methodName.name == 'family' &&
        target is SimpleIdentifier &&
        _portProviderFactories.contains(target.name)) {
      return true;
    }
  }
  return false;
}

List<ArchViolation> _checkPortPlaceholderMustThrow(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib) continue;
    final isEngine = file.packageName.startsWith('engine_');
    final isFeature = file.packageName.startsWith('feature_');
    if (!isEngine && !isFeature) continue;

    for (final decl in file.unit.declarations) {
      if (decl is! TopLevelVariableDeclaration) continue;
      for (final variable in decl.variables.variables) {
        final init = variable.initializer;
        if (!_isPortProviderCall(init) || init is! MethodInvocation) {
          continue;
        }
        final typeArg = init.typeArguments?.arguments.firstOrNull;
        final isNullable = typeArg != null && typeArg.toSource().endsWith('?');
        final args = init.argumentList.arguments;
        if (args.isEmpty) continue;
        final bodyNode = args.first;
        final bodySource = bodyNode.toSource();
        if (isEngine && !isNullable) {
          final visitor = _ThrowsExplicitlyVisitor();
          bodyNode.accept(visitor);
          if (!visitor.found) {
            violations.add(
              ArchViolation(
                ruleId: 'port-placeholder-must-throw',
                path: file.relPath,
                line: file.lineOf(variable.offset),
                detail:
                    'Engine port placeholder "${variable.name.lexeme}" must throw explicitly or call requirePortOverride (ADR-0007).',
              ),
            );
          }
        } else if (isFeature && _usableFallbackPattern.hasMatch(bodySource)) {
          violations.add(
            ArchViolation(
              ruleId: 'port-placeholder-must-throw',
              path: file.relPath,
              line: file.lineOf(variable.offset),
              detail:
                  'Feature port provider "${variable.name.lexeme}" must not supply a fake/stub fallback implementation (ADR-0007).',
            ),
          );
        }
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule T1: feature-test-no-infra-import (ADR-0007, F1-17)
// ---------------------------------------------------------------------------

List<ArchViolation> _checkFeatureTestNoInfraImport(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.featureTest) continue;
    for (final ref in file.directives) {
      final resolved = _resolveDirective(file.relPath, ref.uri);
      final pkg = resolved.packageName;
      if (pkg != null && _isInfraOrSdkPackage(pkg)) {
        violations.add(
          ArchViolation(
            ruleId: 'feature-test-no-infra-import',
            path: file.relPath,
            line: ref.line,
            detail:
                'feature test must not ${ref.kindLabel} "$pkg" via "${ref.uri}" (ADR-0007).',
          ),
        );
      } else if (resolved.escapedPackageBoundary &&
          (ref.uri.contains('core_database') ||
              ref.uri.contains('adapter_'))) {
        violations.add(
          ArchViolation(
            ruleId: 'feature-test-no-infra-import',
            path: file.relPath,
            line: ref.line,
            detail:
                'feature test must not escape package boundary to infra via "${ref.uri}" (ADR-0007).',
          ),
        );
      }
    }
  }
  return violations;
}

// ---------------------------------------------------------------------------
// Rule T3: test-widgets-no-fake-async-deadlock (#308)
// ---------------------------------------------------------------------------

const Set<String> _asyncDartIoInstanceMethods = <String>{
  'exists',
  'create',
  'delete',
  'readAsBytes',
  'readAsString',
  'readAsLines',
  'writeAsBytes',
  'writeAsString',
  'length',
  'stat',
  'rename',
  'copy',
  'open',
  'openRead',
  'openWrite',
  'createTemp',
  'list',
  'flush',
  'lastModified',
};

const Map<String, Set<String>> _asyncDartIoStaticMethods = <String, Set<String>>{
  'HttpServer': <String>{'bind', 'bindSecure'},
  'Socket': <String>{'connect', 'startConnect'},
  'RawSocket': <String>{'connect', 'startConnect'},
  'ServerSocket': <String>{'bind'},
  'Process': <String>{'run', 'start'},
  'InternetAddress': <String>{'lookup'},
};

const Set<String> _dartIoEntityTypes = <String>{
  'File',
  'Directory',
  'Link',
  'FileSystemEntity',
  'RandomAccessFile',
  'IOSink',
};

List<ArchViolation> _checkTestWidgetsNoFakeAsyncDeadlock(
  RepoSnapshot snapshot,
) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.featureTest &&
        file.scope != ArchScope.packageTest &&
        file.scope != ArchScope.appTest) {
      continue;
    }
    if (!file.content.contains('testWidgets')) continue;
    final importsDartIo = file.directives.any(
      (d) => d.kind == DirectiveKind.importDirective && d.uri == 'dart:io',
    );
    if (!importsDartIo && !file.content.contains('.cancel(')) continue;
    final ioVars = <String>{};
    if (importsDartIo) {
      file.unit.accept(_DartIoVarCollector(ioVars));
    }
    final visitor = _TestWidgetsFakeAsyncVisitor(
      file: file,
      importsDartIo: importsDartIo,
      ioVars: ioVars,
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _DartIoVarCollector extends RecursiveAstVisitor<void> {
  _DartIoVarCollector(this.ioVars);

  final Set<String> ioVars;

  bool _isDartIoType(TypeAnnotation? type) =>
      type is NamedType && _dartIoEntityTypes.contains(type.name.lexeme);

  bool _isDartIoExpr(Expression? expr) {
    if (expr == null) return false;
    final inner = _unwrapExpression(expr);
    if (inner is InstanceCreationExpression) {
      return _dartIoEntityTypes.contains(inner.constructorName.type.name.lexeme);
    }
    if (inner is MethodInvocation) {
      final name = inner.methodName.name;
      if (_dartIoEntityTypes.contains(name) &&
          (inner.target == null || inner.target is SimpleIdentifier)) {
        return true;
      }
      if ((name == 'createTemp' || name == 'createTempSync') &&
          _isDartIoExpr(inner.target)) {
        return true;
      }
    }
    if (inner is PrefixedIdentifier) {
      if (inner.prefix.name == 'Directory' &&
          inner.identifier.name == 'systemTemp') {
        return true;
      }
      if (inner.identifier.name == 'parent' && ioVars.contains(inner.prefix.name)) {
        return true;
      }
    }
    if (inner is PropertyAccess && inner.propertyName.name == 'parent') {
      return _isDartIoExpr(inner.target);
    }
    if (inner is SimpleIdentifier && ioVars.contains(inner.name)) {
      return true;
    }
    if (inner is AwaitExpression) {
      return _isDartIoExpr(inner.expression);
    }
    return false;
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final parent = node.parent;
    final declaredType = parent is VariableDeclarationList ? parent.type : null;
    if (_isDartIoType(declaredType) || _isDartIoExpr(node.initializer)) {
      ioVars.add(node.name.lexeme);
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitFieldDeclaration(FieldDeclaration node) {
    final declaredType = node.fields.type;
    for (final v in node.fields.variables) {
      if (_isDartIoType(declaredType) || _isDartIoExpr(v.initializer)) {
        ioVars.add(v.name.lexeme);
      }
    }
    super.visitFieldDeclaration(node);
  }

  @override
  void visitFormalParameterList(FormalParameterList node) {
    for (final param in node.parameters) {
      if (_isDartIoType(param.type)) {
        final name = param.name?.lexeme;
        if (name != null) ioVars.add(name);
      }
    }
    super.visitFormalParameterList(node);
  }
}

final class _TestWidgetsFakeAsyncVisitor extends RecursiveAstVisitor<void> {
  _TestWidgetsFakeAsyncVisitor({
    required this.file,
    required this.importsDartIo,
    required this.ioVars,
  });

  final ParsedDartFile file;
  final bool importsDartIo;
  final Set<String> ioVars;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  int _testWidgetsDepth = 0;
  int _safeZoneDepth = 0;

  bool get _inFakeAsyncBody => _testWidgetsDepth > 0 && _safeZoneDepth == 0;

  void _report(int offset, String kind, String detail) {
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$kind')) return;
    violations.add(
      ArchViolation(
        ruleId: 'test-widgets-no-fake-async-deadlock',
        path: file.relPath,
        line: line,
        detail: detail,
      ),
    );
  }

  bool _isDartIoTarget(Expression? target) {
    if (target == null) return false;
    final inner = _unwrapExpression(target);
    if (inner is InstanceCreationExpression) {
      return _dartIoEntityTypes.contains(inner.constructorName.type.name.lexeme);
    }
    if (inner is MethodInvocation) {
      final name = inner.methodName.name;
      if (_dartIoEntityTypes.contains(name) &&
          (inner.target == null || inner.target is SimpleIdentifier)) {
        return true;
      }
      if ((name == 'createTemp' || name == 'createTempSync') &&
          _isDartIoTarget(inner.target)) {
        return true;
      }
    }
    if (inner is SimpleIdentifier) {
      return ioVars.contains(inner.name);
    }
    if (inner is PrefixedIdentifier) {
      if (inner.prefix.name == 'Directory' &&
          inner.identifier.name == 'systemTemp') {
        return true;
      }
      if (inner.identifier.name == 'parent' &&
          ioVars.contains(inner.prefix.name)) {
        return true;
      }
    }
    if (inner is PropertyAccess) {
      if (inner.propertyName.name == 'parent') {
        return _isDartIoTarget(inner.target);
      }
      if (inner.propertyName.name == 'systemTemp') {
        final t = inner.target;
        if (t is SimpleIdentifier && t.name == 'Directory') return true;
        if (t is PrefixedIdentifier && t.identifier.name == 'Directory') {
          return true;
        }
      }
    }
    return false;
  }

  bool _isStaticDartIoCall(MethodInvocation node) {
    final methodName = node.methodName.name;
    final target = node.target;
    String? className;
    if (target is SimpleIdentifier) {
      className = target.name;
    } else if (target is PrefixedIdentifier) {
      className = target.identifier.name;
    }
    if (className == null) return false;
    final methods = _asyncDartIoStaticMethods[className];
    return methods != null && methods.contains(methodName);
  }

  @override
  void visitNamedArgument(NamedArgument node) {
    // Closures passed as named factory/callback parameters (e.g. `bindServer:`,
    // `assetStringLoader:`, `onCleanup:`) are invoked later on their own event
    // loop or inside `tester.runAsync`, not immediately in the testWidgets body.
    if (_inFakeAsyncBody && node.argumentExpression is FunctionExpression) {
      _safeZoneDepth++;
      try {
        super.visitNamedArgument(node);
      } finally {
        _safeZoneDepth--;
      }
      return;
    }
    super.visitNamedArgument(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (name == 'testWidgets' && node.argumentList.arguments.length >= 2) {
      final callback = node.argumentList.arguments[1];
      _testWidgetsDepth++;
      try {
        callback.accept(this);
      } finally {
        _testWidgetsDepth--;
      }
      return;
    }

    if (_testWidgetsDepth > 0 &&
        (name == 'runAsync' || name == 'addTearDown')) {
      _safeZoneDepth++;
      try {
        super.visitMethodInvocation(node);
      } finally {
        _safeZoneDepth--;
      }
      return;
    }

    if (_inFakeAsyncBody && importsDartIo) {
      if (_isStaticDartIoCall(node)) {
        _report(
          node.offset,
          'dart-io-static:$name',
          'Async dart:io call "${node.toSource()}" inside testWidgets must run inside tester.runAsync(...) to avoid FakeAsync deadlocks (T3, #308).',
        );
      } else if (_asyncDartIoInstanceMethods.contains(name) &&
          _isDartIoTarget(node.realTarget)) {
        _report(
          node.offset,
          'dart-io-instance:$name',
          'Async dart:io method ".$name(...)" inside testWidgets must use *Sync or run inside tester.runAsync(...) to avoid FakeAsync deadlocks (T3, #308).',
        );
      }
    }

    super.visitMethodInvocation(node);
  }

  @override
  void visitAwaitExpression(AwaitExpression node) {
    if (_inFakeAsyncBody) {
      final expr = _unwrapExpression(node.expression);
      if (expr is MethodInvocation &&
          expr.methodName.name == 'cancel' &&
          expr.target != null) {
        _report(
          node.offset,
          'await-cancel',
          'Direct "await ${expr.toSource()}" inside testWidgets can deadlock FakeAsync; register cleanup via addTearDown(...) or wrap in tester.runAsync(...) (T3, #308).',
        );
      }
    }
    super.visitAwaitExpression(node);
  }
}

// ---------------------------------------------------------------------------
// Rule T4: test-echo-app-requires-device-class (ADR-0005, #308)
// ---------------------------------------------------------------------------

const Set<String> _echoAppBootstrapHelperNames = <String>{
  'buildEchoAppTestOverrides',
  'buildEchoAppTestWidget',
  'pumpEchoAppForTest',
  'bootstrapEchoAppForTest',
};

List<ArchViolation> _checkTestEchoAppRequiresDeviceClass(
  RepoSnapshot snapshot,
) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.appIntegrationTest &&
        file.scope != ArchScope.appTest) {
      continue;
    }
    if (file.relPath.endsWith('/support/echo_app_test_bootstrap.dart')) {
      continue;
    }
    if (!file.content.contains('EchoApp')) continue;
    final scanner = _EchoAppMountScanner();
    file.unit.accept(scanner);
    if (!scanner.mountsEchoApp) continue;

    final helperNodes = _collectEchoAppMountScopes(file.unit);
    for (final scope in helperNodes) {
      final visitor = _EchoAppBootstrapScopeVisitor(
        file: file,
        fileHasValidRootBootstrap: scanner.hasValidRootBootstrap,
      );
      scope.accept(visitor);
      violations.addAll(visitor.violations);
    }
  }
  return violations;
}

/// Returns AST scopes (`testWidgets` callbacks and helper functions that
/// construct `EchoApp` directly) so non-UI `test(...)` blocks in the same
/// file are not falsely flagged.
List<AstNode> _collectEchoAppMountScopes(CompilationUnit unit) {
  final collector = _EchoAppScopeCollector();
  unit.accept(collector);
  return collector.scopes;
}

final class _EchoAppScopeCollector extends RecursiveAstVisitor<void> {
  final List<AstNode> scopes = <AstNode>[];
  final Set<String> _echoAppHelpers = <String>{};

  bool _containsEchoApp(AstNode node) {
    final s = _EchoAppMountScanner();
    node.accept(s);
    return s.mountsEchoApp;
  }

  bool _callsAnyHelper(AstNode node) {
    if (_echoAppHelpers.isEmpty) return false;
    final finder = _CalledNameCollector();
    node.accept(finder);
    return finder.names.any(_echoAppHelpers.contains);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    final name = node.name.lexeme;
    if (name != 'main' && _containsEchoApp(node.functionExpression.body)) {
      _echoAppHelpers.add(name);
      scopes.add(node.functionExpression.body);
      return;
    }
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitFunctionDeclarationStatement(FunctionDeclarationStatement node) {
    final decl = node.functionDeclaration;
    final name = decl.name.lexeme;
    if (_containsEchoApp(decl.functionExpression.body)) {
      _echoAppHelpers.add(name);
      scopes.add(decl.functionExpression.body);
      return;
    }
    super.visitFunctionDeclarationStatement(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'testWidgets' &&
        node.argumentList.arguments.length >= 2) {
      final callback = node.argumentList.arguments[1];
      if (_containsEchoApp(callback) || _callsAnyHelper(callback)) {
        scopes.add(callback);
        return;
      }
    }
    super.visitMethodInvocation(node);
  }
}

final class _CalledNameCollector extends RecursiveAstVisitor<void> {
  final Set<String> names = <String>{};

  @override
  void visitMethodInvocation(MethodInvocation node) {
    names.add(node.methodName.name);
    super.visitMethodInvocation(node);
  }
}

final class _EchoAppMountScanner extends RecursiveAstVisitor<void> {
  bool mountsEchoApp = false;
  bool usesSharedBootstrapHelper = false;
  bool overridesHostOs = false;
  bool overridesHostFormFactor = false;
  bool hasValidRootBootstrap = false;

  bool _hasNamedArg(ArgumentList args, String name) {
    for (final arg in args.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == name) {
        return true;
      }
    }
    return false;
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName.type.name.lexeme;
    if (name == 'EchoApp') mountsEchoApp = true;
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (name == 'EchoApp' && node.target == null) {
      mountsEchoApp = true;
    }
    if (_echoAppBootstrapHelperNames.contains(name)) {
      usesSharedBootstrapHelper = true;
    }
    if ((name == 'bootstrapEchoCompositionRoot' ||
            name == 'buildRootProviderOverrides') &&
        _hasNamedArg(node.argumentList, 'hostOs') &&
        _hasNamedArg(node.argumentList, 'hostFormFactor')) {
      hasValidRootBootstrap = true;
    }
    if (name == 'overrideWith' || name == 'overrideWithValue') {
      final targetSrc = node.target?.toSource() ?? '';
      if (targetSrc == 'hostOperatingSystemProvider') overridesHostOs = true;
      if (targetSrc == 'hostDeviceFormFactorProvider') {
        overridesHostFormFactor = true;
      }
    }
    super.visitMethodInvocation(node);
  }
}

final class _EchoAppBootstrapScopeVisitor extends RecursiveAstVisitor<void> {
  _EchoAppBootstrapScopeVisitor({
    required this.file,
    required this.fileHasValidRootBootstrap,
  });

  final ParsedDartFile file;
  final bool fileHasValidRootBootstrap;
  final List<ArchViolation> violations = <ArchViolation>[];
  bool _sawRootBootstrapCall = false;
  bool _usesSharedBootstrapHelper = false;
  bool _usesUncontrolledScope = false;
  bool _overridesHostOs = false;
  bool _overridesHostFormFactor = false;
  int? _firstEchoAppOffset;

  bool _hasNamedArg(ArgumentList args, String name) {
    for (final arg in args.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == name) {
        return true;
      }
    }
    return false;
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName.type.name.lexeme;
    if (name == 'EchoApp') {
      _firstEchoAppOffset ??= node.offset;
    }
    if (name == 'UncontrolledProviderScope') {
      _usesUncontrolledScope = true;
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (name == 'EchoApp' && node.target == null) {
      _firstEchoAppOffset ??= node.offset;
    }
    if (name == 'UncontrolledProviderScope' && node.target == null) {
      _usesUncontrolledScope = true;
    }
    if (_echoAppBootstrapHelperNames.contains(name)) {
      _usesSharedBootstrapHelper = true;
    }
    if (name == 'overrideWith' || name == 'overrideWithValue') {
      final targetSrc = node.target?.toSource() ?? '';
      if (targetSrc == 'hostOperatingSystemProvider') _overridesHostOs = true;
      if (targetSrc == 'hostDeviceFormFactorProvider') {
        _overridesHostFormFactor = true;
      }
    }
    if (name == 'buildRootProviderOverrides' ||
        name == 'bootstrapEchoCompositionRoot') {
      _sawRootBootstrapCall = true;
      final hasHostOs = _hasNamedArg(node.argumentList, 'hostOs');
      final hasHostFormFactor =
          _hasNamedArg(node.argumentList, 'hostFormFactor');
      if (!hasHostOs || !hasHostFormFactor) {
        final missing = <String>[
          if (!hasHostOs) 'hostOs',
          if (!hasHostFormFactor) 'hostFormFactor',
        ].join(' and ');
        violations.add(
          ArchViolation(
            ruleId: 'test-echo-app-requires-device-class',
            path: file.relPath,
            line: file.lineOf(node.offset),
            detail:
                '$name(...) in a test mounting EchoApp must explicitly pass $missing (or use buildEchoAppTestOverrides / buildEchoAppTestWidget) (ADR-0005, #308).',
          ),
        );
      }
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    super.visitFunctionExpression(node);
    _finalizeIfBareEchoApp();
  }

  @override
  void visitBlockFunctionBody(BlockFunctionBody node) {
    super.visitBlockFunctionBody(node);
    _finalizeIfBareEchoApp();
  }

  @override
  void visitExpressionFunctionBody(ExpressionFunctionBody node) {
    super.visitExpressionFunctionBody(node);
    _finalizeIfBareEchoApp();
  }

  bool _finalized = false;

  void _finalizeIfBareEchoApp() {
    if (_finalized) return;
    final inheritedFromContainer =
        _usesUncontrolledScope && fileHasValidRootBootstrap;
    if (!_sawRootBootstrapCall &&
        !_usesSharedBootstrapHelper &&
        !inheritedFromContainer &&
        !(_overridesHostOs && _overridesHostFormFactor) &&
        _firstEchoAppOffset != null) {
      _finalized = true;
      violations.add(
        ArchViolation(
          ruleId: 'test-echo-app-requires-device-class',
          path: file.relPath,
          line: file.lineOf(_firstEchoAppOffset!),
          detail:
              'Test mounts EchoApp without explicit DeviceClass (hostOs + hostFormFactor) initialization; use buildEchoAppTestOverrides / buildEchoAppTestWidget (ADR-0005, #308).',
        ),
      );
    }
  }
}

// ---------------------------------------------------------------------------
// Rule T5: test-no-unisolated-rfc1918-ip (#308)
// ---------------------------------------------------------------------------

final RegExp _rfc1918Ipv4Pattern = RegExp(
  r'(?<![\d.])(?:10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})(?![\d.])',
);

bool _containsRfc1918Ipv4(String text) {
  for (final match in _rfc1918Ipv4Pattern.allMatches(text)) {
    final octets = match.group(0)!.split('.');
    if (octets.length == 4 &&
        octets.every((o) {
          final v = int.tryParse(o);
          return v != null && v >= 0 && v <= 255;
        })) {
      return true;
    }
  }
  return false;
}

const Set<String> _realNetworkWiringTokens = <String>{
  'EchoApp',
  'buildRootProviderOverrides',
  'bootstrapEchoCompositionRoot',
  'buildEchoAppTestOverrides',
  'buildEchoAppTestWidget',
  'SmbVfsAdapter',
  'SmbConnectTransport',
  'CompositeSmbTransport',
  'TcpAndUncSmbTransport',
  'HttpClient',
  'HttpStreamUrlValidator',
  'HttpRssFeedClient',
};

const Set<String> _syntheticSmbTransportTokens = <String>{
  'SmbTransport',
  'InMemorySmbTransport',
  'VfsAdapter',
};

const Set<String> _syntheticSmbTransportNamedArgs = <String>{
  'smbTransport',
  'transport',
  'clientFactory',
  'connectOverride',
  'vfsAdapterFactory',
};

const Set<String> _syntheticHttpTransportTokens = <String>{
  'MockClient',
};

const Set<String> _syntheticHttpTransportNamedArgs = <String>{
  'dnsLookup',
  'outboundDnsLookup',
  'httpClient',
  'vfsHttpClient',
};

List<ArchViolation> _checkTestNoUnisolatedRfc1918Ip(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.appIntegrationTest &&
        file.scope != ArchScope.appTest &&
        file.scope != ArchScope.featureTest &&
        file.scope != ArchScope.packageTest) {
      continue;
    }
    if (!_rfc1918Ipv4Pattern.hasMatch(file.content)) continue;

    final ctx = _TestNetworkContextScanner();
    file.unit.accept(ctx);
    if (ctx.rfc1918Literals.isEmpty) continue;

    final isAppOrIntegration = file.scope == ArchScope.appIntegrationTest ||
        file.scope == ArchScope.appTest;
    final requiresSyntheticTransport =
        isAppOrIntegration || ctx.touchesRealNetworkWiring;
    if (!requiresSyntheticTransport) continue;

    for (final hit in ctx.rfc1918Literals) {
      final isSmbLiteral = hit.literal.toLowerCase().startsWith('smb://') ||
          hit.literal.startsWith(r'\\');
      final isolated = isSmbLiteral
          ? ctx.injectsSyntheticSmbTransport
          : (ctx.injectsSyntheticSmbTransport ||
              ctx.injectsSyntheticHttpTransport);
      if (isolated) continue;
      violations.add(
        ArchViolation(
          ruleId: 'test-no-unisolated-rfc1918-ip',
          path: file.relPath,
          line: file.lineOf(hit.offset),
          detail:
              'RFC1918 private IP literal "${hit.literal}" in test without injected synthetic SmbTransport/VfsAdapter/network fake risks flaky external probes (T5, #308).',
        ),
      );
    }
  }
  return violations;
}

final class _TestNetworkContextScanner extends RecursiveAstVisitor<void> {
  final List<({int offset, String literal})> rfc1918Literals =
      <({int offset, String literal})>[];
  bool touchesRealNetworkWiring = false;
  bool injectsSyntheticSmbTransport = false;
  bool injectsSyntheticHttpTransport = false;

  void _checkStringValue(int offset, String value) {
    if (_containsRfc1918Ipv4(value)) {
      rfc1918Literals.add((offset: offset, literal: value));
    }
  }

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    _checkStringValue(node.offset, node.value);
    super.visitSimpleStringLiteral(node);
  }

  @override
  void visitInterpolationString(InterpolationString node) {
    _checkStringValue(node.offset, node.value);
    super.visitInterpolationString(node);
  }

  @override
  void visitNamedType(NamedType node) {
    final name = node.name.lexeme;
    if (_realNetworkWiringTokens.contains(name)) {
      touchesRealNetworkWiring = true;
    }
    if (_syntheticSmbTransportTokens.contains(name)) {
      injectsSyntheticSmbTransport = true;
    }
    if (_syntheticHttpTransportTokens.contains(name)) {
      injectsSyntheticHttpTransport = true;
    }
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final name = node.name;
    if (_realNetworkWiringTokens.contains(name)) {
      touchesRealNetworkWiring = true;
    }
    if (_syntheticSmbTransportTokens.contains(name)) {
      injectsSyntheticSmbTransport = true;
    }
    if (_syntheticHttpTransportTokens.contains(name)) {
      injectsSyntheticHttpTransport = true;
    }
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitNamedArgument(NamedArgument node) {
    final argName = node.name.lexeme;
    final argExpr = _unwrapExpression(node.argumentExpression);
    if (argExpr is! NullLiteral) {
      if (_syntheticSmbTransportNamedArgs.contains(argName)) {
        injectsSyntheticSmbTransport = true;
      }
      if (_syntheticHttpTransportNamedArgs.contains(argName)) {
        injectsSyntheticHttpTransport = true;
      }
    }
    super.visitNamedArgument(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #17: composition-root-dispose-wiring (#279, #308)
// ---------------------------------------------------------------------------

const Set<String> _compositionRootFiles = <String>{
  'apps/echo_app/lib/src/providers.dart',
  'apps/echo_app/lib/src/composition_root.dart',
};

const Set<String> _knownDisposableSingletonTypes = <String>{
  'MediaKitEngineAdapter',
  'MediaKitFrameThumbnailAdapter',
  'CompositeSmbTransport',
  'SmbConnectTransport',
  'LocalVfsStreamProxy',
  'MethodChannelAudioSessionBridge',
  'PlatformShadowAudioRecorder',
  'CasAudioBytesPlayer',
  'DictationSfxPlayer',
  'BlindGlossPreAnalyzer',
  'BackgroundTaskManager',
  'IsolateCueGlossExecutor',
  'InProcessCueGlossExecutor',
  'AudioFocusCoordinator',
  'DomainEventBus',
  'EchoLogger',
  'CoreEnDictionary',
  'Client',
};

const Set<String> _borrowedHttpClientWrappers = <String>{
  'HttpStreamUrlValidator',
  'HttpRssFeedClient',
};

Set<String> _collectDisposableAdapterClassNames(RepoSnapshot snapshot) {
  final names = <String>{..._knownDisposableSingletonTypes};
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib && file.scope != ArchScope.appsLib) {
      continue;
    }
    for (final decl in file.unit.declarations) {
      if (decl is! ClassDeclaration) continue;
      if (decl.abstractKeyword != null) continue;
      final superName = decl.extendsClause?.superclass.name.lexeme;
      if (superName == 'State' ||
          superName == 'ConsumerState' ||
          superName == 'StatelessWidget' ||
          superName == 'StatefulWidget' ||
          superName == 'ConsumerWidget' ||
          superName == 'ConsumerStatefulWidget' ||
          superName == 'StateNotifier' ||
          superName == 'ChangeNotifier') {
        continue;
      }
      final body = decl.body;
      if (body is! BlockClassBody) continue;
      final hasDispose = body.members.any(
        (m) =>
            m is MethodDeclaration &&
            (m.name.lexeme == 'dispose' || m.name.lexeme == 'close') &&
            !m.isStatic,
      );
      if (hasDispose) {
        names.add(decl.namePart.typeName.lexeme);
      }
    }
  }
  return names;
}

List<ArchViolation> _checkCompositionRootDisposeWiring(RepoSnapshot snapshot) {
  final disposableTypes = _collectDisposableAdapterClassNames(snapshot);
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.appsLib) continue;
    if (!_compositionRootFiles.contains(file.relPath)) continue;
    final visitor = _CompositionRootDisposeVisitor(
      file: file,
      disposableTypes: disposableTypes,
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _CompositionRootDisposeVisitor extends RecursiveAstVisitor<void> {
  _CompositionRootDisposeVisitor({
    required this.file,
    required this.disposableTypes,
  });

  final ParsedDartFile file;
  final Set<String> disposableTypes;
  final List<ArchViolation> violations = <ArchViolation>[];

  void _inspectProviderCallback(FunctionExpression callback, int reportOffset) {
    final scanner = _ProviderCallbackDisposeScanner(disposableTypes);
    callback.body.accept(scanner);
    if (scanner.constructedDisposableTypes.isEmpty) return;
    if (scanner.hasOnDispose) return;
    final types = scanner.constructedDisposableTypes.toList()..sort();
    violations.add(
      ArchViolation(
        ruleId: 'composition-root-dispose-wiring',
        path: file.relPath,
        line: file.lineOf(reportOffset),
        detail:
            'Composition-root provider constructs disposable singleton(s) ${types.join(", ")} without registering ref.onDispose(...) (#279, #308).',
      ),
    );
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final isProviderFactory = _portProviderFactories.contains(name) ||
        (name == 'family' &&
            node.target is SimpleIdentifier &&
            _portProviderFactories.contains((node.target! as SimpleIdentifier).name)) ||
        name == 'overrideWith';
    if (isProviderFactory && node.argumentList.arguments.isNotEmpty) {
      final first = node.argumentList.arguments.first;
      final argExpr = first is NamedArgument ? first.argumentExpression : first;
      if (argExpr is FunctionExpression) {
        _inspectProviderCallback(argExpr, node.offset);
      }
    }
    super.visitMethodInvocation(node);
  }
}

final class _ProviderCallbackDisposeScanner extends RecursiveAstVisitor<void> {
  _ProviderCallbackDisposeScanner(this.disposableTypes);

  final Set<String> disposableTypes;
  final Set<String> constructedDisposableTypes = <String>{};
  bool hasOnDispose = false;
  int _nestedClosureDepth = 0;

  bool _passesBorrowedHttpClient(ArgumentList args) {
    for (final arg in args.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'httpClient') {
        return true;
      }
    }
    return false;
  }

  void _recordIfDisposable(String typeName, ArgumentList args) {
    if (_nestedClosureDepth > 0) return;
    if (!disposableTypes.contains(typeName)) return;
    if (_borrowedHttpClientWrappers.contains(typeName) &&
        _passesBorrowedHttpClient(args)) {
      return;
    }
    constructedDisposableTypes.add(typeName);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    _nestedClosureDepth++;
    try {
      super.visitFunctionExpression(node);
    } finally {
      _nestedClosureDepth--;
    }
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _recordIfDisposable(
      node.constructorName.type.name.lexeme,
      node.argumentList,
    );
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (name == 'onDispose' && _nestedClosureDepth == 0) {
      hasOnDispose = true;
    }
    if (_nestedClosureDepth == 0) {
      final target = node.target;
      if (target == null) {
        _recordIfDisposable(name, node.argumentList);
      } else if (target is SimpleIdentifier) {
        if (disposableTypes.contains(target.name)) {
          // Named constructor / factory call like CoreEnDictionary.inMemory()
          _recordIfDisposable(target.name, node.argumentList);
        } else if (disposableTypes.contains(name)) {
          // Prefixed constructor call like http.Client()
          _recordIfDisposable(name, node.argumentList);
        }
      }
    }
    super.visitMethodInvocation(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #18: no-nullable-enum-inequality (#275, #282, #308)
// ---------------------------------------------------------------------------

const Set<String> _knownSdkEnumTypes = <String>{
  'ThemeMode',
  'Brightness',
  'TargetPlatform',
  'Orientation',
  'TextDirection',
  'Axis',
  'MainAxisAlignment',
  'CrossAxisAlignment',
  'HitTestBehavior',
  'ConnectionState',
  'AppLifecycleState',
  'TextAlign',
  'BoxFit',
};

const Set<String> _nonEnumStaticClasses = <String>{
  'Colors',
  'Icons',
  'Platform',
  'DateTime',
  'Duration',
  'Directory',
  'File',
  'Offset',
  'Size',
  'EdgeInsets',
  'BorderRadius',
  'Alignment',
  'SystemMouseCursors',
  'LogicalKeyboardKey',
  'EchoStyleRegistry',
  'SettingsRepository',
  'MediaSourceHandle',
  'SecurityBookmarkService',
  'StudyLibraryId',
  'ServiceDomains',
  'ProviderTypeIds',
  'DemoSeeder',
  'UuidV4',
  'UuidV7',
  'Double',
  'double',
  'int',
  'num',
  'String',
};

final RegExp _upperCamelIdent = RegExp(r'^[A-Z][A-Za-z0-9_]*$');
final RegExp _lowerCamelIdent = RegExp(r'^[a-z][A-Za-z0-9_]*$');

List<ArchViolation> _checkNoNullableEnumInequality(RepoSnapshot snapshot) {
  final enumNames = <String>{..._knownSdkEnumTypes};
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib && file.scope != ArchScope.appsLib) {
      continue;
    }
    for (final decl in file.unit.declarations) {
      if (decl is EnumDeclaration) {
        enumNames.add(decl.namePart.typeName.lexeme);
      }
    }
  }

  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.isL10n) continue;
    if (file.scope != ArchScope.packagesLib && file.scope != ArchScope.appsLib) {
      continue;
    }
    if (!file.content.contains('?.') || !file.content.contains('!=')) continue;
    final visitor = _NullableEnumInequalityVisitor(
      file: file,
      enumNames: enumNames,
    );
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _NullableEnumInequalityVisitor extends RecursiveAstVisitor<void> {
  _NullableEnumInequalityVisitor({
    required this.file,
    required this.enumNames,
  });

  final ParsedDartFile file;
  final Set<String> enumNames;
  final List<ArchViolation> violations = <ArchViolation>[];

  bool _isEnumConstantExpr(Expression raw) {
    final expr = _unwrapExpression(raw);
    if (expr is PrefixedIdentifier) {
      final typeName = expr.prefix.name;
      final memberName = expr.identifier.name;
      if (enumNames.contains(typeName) &&
          _lowerCamelIdent.hasMatch(memberName) &&
          memberName != 'values') {
        return true;
      }
      if (_upperCamelIdent.hasMatch(typeName) &&
          _lowerCamelIdent.hasMatch(memberName) &&
          !_nonEnumStaticClasses.contains(typeName) &&
          memberName != 'values' &&
          (typeName.endsWith('Mode') ||
              typeName.endsWith('State') ||
              typeName.endsWith('Status') ||
              typeName.endsWith('Kind') ||
              typeName.endsWith('Type') ||
              typeName.endsWith('Phase') ||
              typeName.endsWith('Stage') ||
              typeName.endsWith('Panel') ||
              typeName.endsWith('Level') ||
              typeName.endsWith('Scheme') ||
              typeName.endsWith('Protocol') ||
              typeName.endsWith('Enum'))) {
        return true;
      }
    } else if (expr is PropertyAccess) {
      final memberName = expr.propertyName.name;
      final target = expr.target;
      if (target is PrefixedIdentifier) {
        final typeName = target.identifier.name;
        if (enumNames.contains(typeName) &&
            _lowerCamelIdent.hasMatch(memberName) &&
            memberName != 'values') {
          return true;
        }
      }
    }
    return false;
  }

  bool _isUncoalescedNullAwareChain(Expression raw) {
    final expr = _unwrapExpression(raw);
    if (expr is BinaryExpression && expr.operator.lexeme == '??') {
      return false;
    }
    if (expr is PropertyAccess) {
      return expr.isNullAware ||
          (expr.target != null && _isUncoalescedNullAwareChain(expr.target!));
    }
    if (expr is MethodInvocation) {
      return expr.isNullAware ||
          (expr.target != null && _isUncoalescedNullAwareChain(expr.target!));
    }
    if (expr is IndexExpression) {
      return expr.isNullAware ||
          (expr.target != null && _isUncoalescedNullAwareChain(expr.target!));
    }
    return false;
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    if (node.operator.lexeme == '!=') {
      final leftNullChain = _isUncoalescedNullAwareChain(node.leftOperand);
      final rightNullChain = _isUncoalescedNullAwareChain(node.rightOperand);
      final leftEnum = _isEnumConstantExpr(node.leftOperand);
      final rightEnum = _isEnumConstantExpr(node.rightOperand);
      if ((leftNullChain && rightEnum) || (rightNullChain && leftEnum)) {
        violations.add(
          ArchViolation(
            ruleId: 'no-nullable-enum-inequality',
            path: file.relPath,
            line: file.lineOf(node.offset),
            detail:
                'Nullable-chain enum inequality "${node.toSource()}" evaluates to true when receiver is null; handle null explicitly via `!= null &&` or `??` (#275, #282, #308).',
          ),
        );
      }
    }
    super.visitBinaryExpression(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #19: feature-ui-no-direct-snackbar (#273, #308)
// ---------------------------------------------------------------------------

const Set<String> _forbiddenDirectSnackBarSymbols = <String>{
  'ScaffoldMessenger',
  'ScaffoldMessengerState',
  'SnackBar',
  'SnackBarAction',
  'SnackBarBehavior',
};

List<ArchViolation> _checkFeatureUiNoDirectSnackBar(RepoSnapshot snapshot) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.featureLibFiles) {
    if (file.isL10n) continue;
    if (!file.content.contains('SnackBar') &&
        !file.content.contains('ScaffoldMessenger')) {
      continue;
    }
    final visitor = _FeatureNoDirectSnackBarVisitor(file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _FeatureNoDirectSnackBarVisitor extends RecursiveAstVisitor<void> {
  _FeatureNoDirectSnackBarVisitor(this.file);

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _report(int offset, String symbol) {
    final line = file.lineOf(offset);
    if (!_reported.add('$line:$symbol')) return;
    violations.add(
      ArchViolation(
        ruleId: 'feature-ui-no-direct-snackbar',
        path: file.relPath,
        line: line,
        detail:
            'Direct "$symbol" usage in feature_* UI is forbidden; use unified top Toast (showEchoToast in core_style) (#273, #308).',
      ),
    );
  }

  @override
  void visitNamedType(NamedType node) {
    final name = node.name.lexeme;
    if (_forbiddenDirectSnackBarSymbols.contains(name)) {
      _report(node.offset, name);
    }
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final name = node.name;
    if (_forbiddenDirectSnackBarSymbols.contains(name)) {
      _report(node.offset, name);
    }
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'showSnackBar') {
      _report(node.offset, 'showSnackBar');
    }
    super.visitMethodInvocation(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #20: no-hardcoded-managed-local-ref-literal (#261, #308)
// ---------------------------------------------------------------------------

const String _mediaSourceHandleRelPath =
    'packages/core_foundation/lib/src/media_source_handle.dart';

List<ArchViolation> _checkNoHardcodedManagedLocalRefLiteral(
  RepoSnapshot snapshot,
) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.scope != ArchScope.packagesLib && file.scope != ArchScope.appsLib) {
      continue;
    }
    if (file.relPath == _mediaSourceHandleRelPath) continue;
    if (!file.content.contains('local-bookmark://') &&
        !file.content.contains('phasset://')) {
      continue;
    }
    final visitor = _ManagedLocalRefLiteralVisitor(file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _ManagedLocalRefLiteralVisitor extends RecursiveAstVisitor<void> {
  _ManagedLocalRefLiteralVisitor(this.file);

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];
  final Set<String> _reported = <String>{};

  void _checkLiteral(int offset, String value) {
    for (final scheme in const <String>['local-bookmark://', 'phasset://']) {
      if (value.contains(scheme)) {
        final line = file.lineOf(offset);
        if (_reported.add('$line:$scheme')) {
          violations.add(
            ArchViolation(
              ruleId: 'no-hardcoded-managed-local-ref-literal',
              path: file.relPath,
              line: line,
              detail:
                  'Hardcoded "$scheme" literal outside MediaSourceHandle is forbidden; use MediaSourceHandle.isManagedLocalReference / isPhotoAssetReference / prefix constants (#261, #308).',
            ),
          );
        }
      }
    }
  }

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    _checkLiteral(node.offset, node.value);
    super.visitSimpleStringLiteral(node);
  }

  @override
  void visitInterpolationString(InterpolationString node) {
    _checkLiteral(node.offset, node.value);
    super.visitInterpolationString(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #21: gesture-detector-empty-callback-semantics (#297, #308)
// ---------------------------------------------------------------------------

const Set<String> _gestureDetectorCallbackArgs = <String>{
  'onTap',
  'onTapDown',
  'onTapUp',
  'onTapCancel',
  'onSecondaryTap',
  'onSecondaryTapDown',
  'onSecondaryTapUp',
  'onSecondaryTapCancel',
  'onDoubleTap',
  'onDoubleTapDown',
  'onDoubleTapCancel',
  'onLongPress',
  'onLongPressStart',
  'onLongPressMoveUpdate',
  'onLongPressUp',
  'onLongPressEnd',
  'onLongPressCancel',
  'onVerticalDragDown',
  'onVerticalDragStart',
  'onVerticalDragUpdate',
  'onVerticalDragEnd',
  'onHorizontalDragDown',
  'onHorizontalDragStart',
  'onHorizontalDragUpdate',
  'onHorizontalDragEnd',
  'onPanDown',
  'onPanStart',
  'onPanUpdate',
  'onPanEnd',
  'onScaleStart',
  'onScaleUpdate',
  'onScaleEnd',
};

const Set<String> _interactiveChildWidgets = <String>{
  'InkWell',
  'InkResponse',
  'IconButton',
  'TextButton',
  'ElevatedButton',
  'OutlinedButton',
  'FilledButton',
  'PopupMenuButton',
  'CupertinoButton',
  'Slider',
  'Switch',
  'Checkbox',
  'Radio',
  'TextField',
  'TextFormField',
  'GestureDetector',
  'DropdownButton',
};

List<ArchViolation> _checkGestureDetectorEmptyCallbackSemantics(
  RepoSnapshot snapshot,
) {
  final violations = <ArchViolation>[];
  for (final file in snapshot.dartFiles) {
    if (file.isL10n) continue;
    final isUiScope = file.scope == ArchScope.appsLib ||
        (file.scope == ArchScope.packagesLib &&
            (file.packageName.startsWith('feature_') ||
                file.packageName == 'core_style'));
    if (!isUiScope) continue;
    if (!file.content.contains('GestureDetector')) continue;
    final visitor = _EmptyGestureDetectorSemanticsVisitor(file);
    file.unit.accept(visitor);
    violations.addAll(visitor.violations);
  }
  return violations;
}

final class _EmptyGestureDetectorSemanticsVisitor
    extends RecursiveAstVisitor<void> {
  _EmptyGestureDetectorSemanticsVisitor(this.file);

  final ParsedDartFile file;
  final List<ArchViolation> violations = <ArchViolation>[];

  bool _isEmptyCallback(Expression raw) {
    final expr = _unwrapExpression(raw);
    if (expr is! FunctionExpression) return false;
    final body = expr.body;
    if (body is BlockFunctionBody) {
      return body.block.statements.isEmpty;
    }
    return false;
  }

  void _checkGestureDetector(int offset, ArgumentList args) {
    var hasEmptyCallback = false;
    var hasNonEmptyCallback = false;
    var excludesFromSemantics = false;
    Expression? childExpr;

    for (final arg in args.arguments) {
      if (arg is! NamedArgument) continue;
      final name = arg.name.lexeme;
      final expr = _unwrapExpression(arg.argumentExpression);
      if (name == 'excludeFromSemantics') {
        if (expr is BooleanLiteral && expr.value) {
          excludesFromSemantics = true;
        }
      } else if (name == 'child') {
        childExpr = expr;
      } else if (_gestureDetectorCallbackArgs.contains(name)) {
        if (expr is NullLiteral) continue;
        if (_isEmptyCallback(expr)) {
          hasEmptyCallback = true;
        } else {
          hasNonEmptyCallback = true;
        }
      }
    }

    if (!hasEmptyCallback || hasNonEmptyCallback || excludesFromSemantics) {
      return;
    }
    if (childExpr == null) return;

    final childScanner = _InteractiveChildScanner();
    childExpr.accept(childScanner);
    if (!childScanner.hasInteractiveChild) return;

    violations.add(
      ArchViolation(
        ruleId: 'gesture-detector-empty-callback-semantics',
        path: file.relPath,
        line: file.lineOf(offset),
        detail:
            'Empty-callback GestureDetector wrapping interactive children must set excludeFromSemantics: true so accessibility / iOS XCUITest semantics are not swallowed (#297, #308).',
      ),
    );
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (node.constructorName.type.name.lexeme == 'GestureDetector') {
      _checkGestureDetector(node.offset, node.argumentList);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'GestureDetector' &&
        (node.target == null || node.target is SimpleIdentifier)) {
      _checkGestureDetector(node.offset, node.argumentList);
    }
    super.visitMethodInvocation(node);
  }
}

final class _InteractiveChildScanner extends RecursiveAstVisitor<void> {
  bool hasInteractiveChild = false;

  bool _isInteractiveWidgetName(String name) {
    if (_interactiveChildWidgets.contains(name)) return true;
    return name.endsWith('Button') ||
        name.endsWith('Slider') ||
        name.endsWith('Scrubber') ||
        name.endsWith('Progress') ||
        name.endsWith('ControlBar');
  }

  void _inspectSemanticsArgs(ArgumentList args) {
    for (final arg in args.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'button') {
        final v = _unwrapExpression(arg.argumentExpression);
        if (v is BooleanLiteral && v.value) {
          hasInteractiveChild = true;
        }
      }
    }
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (hasInteractiveChild) return;
    final name = node.constructorName.type.name.lexeme;
    if (_isInteractiveWidgetName(name)) {
      hasInteractiveChild = true;
      return;
    }
    if (name == 'Semantics') {
      _inspectSemanticsArgs(node.argumentList);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (hasInteractiveChild) return;
    final name = node.methodName.name;
    if (node.target == null || node.target is SimpleIdentifier) {
      if (_isInteractiveWidgetName(name)) {
        hasInteractiveChild = true;
        return;
      }
      if (name == 'Semantics') {
        _inspectSemanticsArgs(node.argumentList);
      }
    }
    super.visitMethodInvocation(node);
  }
}

// ---------------------------------------------------------------------------
// Rule #22: adr-id-unique-and-consistent (#318)
// ---------------------------------------------------------------------------

final RegExp _adrFilePrefixPattern = RegExp(r'^(\d{4})-[^/\\]+\.md$');
final RegExp _adrHeadingPattern = RegExp(r'^#\s+ADR-(\d{4})\b');
final RegExp _markdownLinkPattern =
    RegExp(r'\]\(([^)\s#]+?\.md)(?:#[^)\s]*)?\)');

List<ArchViolation> _checkAdrIdUniqueAndConsistent(RepoSnapshot snapshot) {
  const ruleId = 'adr-id-unique-and-consistent';
  final adrDir = Directory(p.join(snapshot.repoRoot.path, 'docs', 'adr'));
  if (!adrDir.existsSync()) return const <ArchViolation>[];

  final violations = <ArchViolation>[];
  final entries = adrDir
      .listSync(followLinks: false)
      .whereType<File>()
      .where((f) => p.extension(f.path).toLowerCase() == '.md')
      .toList()
    ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));

  final filesByPrefix = <String, List<String>>{};
  final numberedFileNames = <String>[];
  File? indexFile;

  for (final file in entries) {
    final name = p.basename(file.path);
    final relPath =
        p.relative(file.path, from: snapshot.repoRoot.path).replaceAll('\\', '/');
    if (name == 'INDEX.md') {
      indexFile = file;
      continue;
    }
    if (name == 'README.md') continue;

    final match = _adrFilePrefixPattern.firstMatch(name);
    if (match == null) {
      violations.add(
        ArchViolation(
          ruleId: ruleId,
          path: relPath,
          line: 1,
          detail:
              'ADR file "$name" must use a four-digit prefix "NNNN-<slug>.md" (#318).',
        ),
      );
      continue;
    }

    final prefix = match.group(1)!;
    numberedFileNames.add(name);
    filesByPrefix.putIfAbsent(prefix, () => <String>[]).add(name);

    final lines = file.readAsLinesSync();
    int? headingLine;
    String? headingId;
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trimLeft();
      if (trimmed.startsWith('# ')) {
        headingLine = i + 1;
        headingId = _adrHeadingPattern.firstMatch(trimmed)?.group(1);
        break;
      }
    }
    if (headingId == null) {
      violations.add(
        ArchViolation(
          ruleId: ruleId,
          path: relPath,
          line: headingLine ?? 1,
          detail:
              'ADR "$name" must declare an H1 heading starting with "# ADR-$prefix:" (#318).',
        ),
      );
    } else if (headingId != prefix) {
      violations.add(
        ArchViolation(
          ruleId: ruleId,
          path: relPath,
          line: headingLine ?? 1,
          detail:
              'ADR filename prefix "$prefix" does not match H1 heading "ADR-$headingId" (#318).',
        ),
      );
    }
  }

  for (final entry in filesByPrefix.entries) {
    if (entry.value.length <= 1) continue;
    final joined = entry.value.join(', ');
    for (final fileName in entry.value) {
      violations.add(
        ArchViolation(
          ruleId: ruleId,
          path: 'docs/adr/$fileName',
          line: 1,
          detail:
              'Duplicate ADR ID "${entry.key}" used by ${entry.value.length} files: $joined (#318).',
        ),
      );
    }
  }

  if (indexFile != null) {
    final indexRelPath = p
        .relative(indexFile.path, from: snapshot.repoRoot.path)
        .replaceAll('\\', '/');
    final lines = indexFile.readAsLinesSync();
    final linkedNames = <String>{};
    for (var i = 0; i < lines.length; i++) {
      for (final m in _markdownLinkPattern.allMatches(lines[i])) {
        final rawTarget = m.group(1)!.trim();
        if (rawTarget.startsWith('http://') ||
            rawTarget.startsWith('https://')) {
          continue;
        }
        final resolved = File(p.normalize(p.join(adrDir.path, rawTarget)));
        if (!resolved.existsSync()) {
          violations.add(
            ArchViolation(
              ruleId: ruleId,
              path: indexRelPath,
              line: i + 1,
              detail:
                  'Broken relative link "$rawTarget" in docs/adr/INDEX.md (#318).',
            ),
          );
        } else if (p.equals(resolved.parent.path, adrDir.path)) {
          linkedNames.add(p.basename(resolved.path));
        }
      }
    }
    for (final name in numberedFileNames) {
      if (!linkedNames.contains(name)) {
        violations.add(
          ArchViolation(
            ruleId: ruleId,
            path: indexRelPath,
            line: 1,
            detail:
                'ADR file "$name" is missing from docs/adr/INDEX.md (#318).',
          ),
        );
      }
    }
  }

  return violations;
}
