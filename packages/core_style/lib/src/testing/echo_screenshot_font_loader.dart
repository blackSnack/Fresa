import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, immutable;
import 'package:flutter/services.dart';

/// Callback signature used to load discovered font files into a font family.
///
/// Defaults to Flutter's [FontLoader]; injectable for deterministic unit tests.
typedef EchoFontFamilyRegisterCallback = Future<void> Function(
  String family,
  List<File> files,
);

/// Diagnostic report produced by [loadEchoScreenshotFonts].
///
/// When a minimal environment lacks CJK, Latin, Monospace, or `MaterialIcons`
/// fonts, [diagnostics] records explicit human-readable messages instead of
/// silently pretending readable rendering.
@immutable
final class EchoScreenshotFontLoadResult {
  const EchoScreenshotFontLoadResult({
    required this.loadedFamilies,
    required this.latinFontPath,
    required this.monoFontPath,
    required this.cjkFontPath,
    required this.materialIconsFontPath,
    required this.searchedFontRoots,
    required this.diagnostics,
  });

  /// Map of registered Flutter font family names to the exact font file paths
  /// loaded into each family.
  final Map<String, List<String>> loadedFamilies;

  /// Resolved Latin UI font file path, or `null` if unavailable.
  final String? latinFontPath;

  /// Resolved monospace font file path, or `null` if unavailable.
  final String? monoFontPath;

  /// Resolved CJK font file path, or `null` if unavailable.
  final String? cjkFontPath;

  /// Resolved `MaterialIcons` font file path, or `null` if unavailable.
  final String? materialIconsFontPath;

  /// Concrete directories searched for system/override fonts.
  final List<String> searchedFontRoots;

  /// Explicit diagnostics emitted for any missing font category.
  final List<String> diagnostics;

  bool get hasLatinFont => latinFontPath != null;
  bool get hasMonoFont => monoFontPath != null;
  bool get hasCjkFont => cjkFontPath != null;
  bool get hasMaterialIconsFont => materialIconsFontPath != null;
  bool get isComplete =>
      hasLatinFont && hasMonoFont && hasCjkFont && hasMaterialIconsFont;
}

const List<String> _latinFontFileNames = <String>[
  'segoeui.ttf',
  'sfns.ttf',
  'dejavusans.ttf',
  'liberationsans-regular.ttf',
  'notosans-regular.ttf',
  'notosans-regular.otf',
  'arial.ttf',
  'calibri.ttf',
  'helveticaneue.ttc',
];

const List<String> _monoFontFileNames = <String>[
  'consola.ttf',
  'cascadiamono.ttf',
  'sfnsmono.ttf',
  'dejavusansmono.ttf',
  'liberationmono-regular.ttf',
  'notosansmono-regular.ttf',
  'menlo.ttc',
  'courier new.ttf',
  'lucon.ttf',
];

// Standalone TTF/OTF CJK fonts are strongly preferred over TTC collections
// because Flutter's test font loader loads single-face TTF/OTF files reliably.
const List<String> _standaloneCjkFontFileNames = <String>[
  'deng.ttf',
  'notosanssc-vf.ttf',
  'notosanssc-regular.ttf',
  'notosanssc-regular.otf',
  'notosanscjksc-regular.otf',
  'notosanscjk-regular.otf',
  'sourcehansanssc-regular.otf',
  'simhei.ttf',
  'arial unicode.ttf',
  'droidsansfallbackfull.ttf',
];

const List<String> _collectionCjkFontFileNames = <String>[
  'notosanscjk-regular.ttc',
  'wqy-zenhei.ttc',
  'wqy-microhei.ttc',
  'pingfang.ttc',
  'hiragino sans gb.ttc',
  'stheiti light.ttc',
  'msyh.ttc',
];

const List<String> _materialIconsFileNames = <String>[
  'materialicons-regular.otf',
  'MaterialIcons-Regular.otf',
];

/// Portably discovers the Flutter SDK's `MaterialIcons` font without
/// hardcoding any user- or machine-specific drive letter or install directory.
///
/// Discovery order:
/// 1. Explicit [explicitPath] (if provided and exists).
/// 2. `ECHO_TEST_MATERIAL_ICONS_FONT` environment variable.
/// 3. Explicit [flutterRoot] or `FLUTTER_ROOT` environment variable.
/// 4. Ancestor walk from [resolvedExecutablePath] (defaults to
///    [Platform.resolvedExecutable], which inside `flutter test` resides under
///    `<flutter_root>/bin/cache/...`).
/// 5. Directories on `PATH` containing a Flutter/Dart binary.
String? discoverFlutterMaterialIconsFont({
  String? explicitPath,
  String? flutterRoot,
  String? resolvedExecutablePath,
  Map<String, String>? environment,
  bool includeEnvironmentDiscovery = true,
}) {
  final env = environment ?? Platform.environment;

  if (_isReadableFile(explicitPath)) {
    return File(explicitPath!).path;
  }

  if (includeEnvironmentDiscovery) {
    final envFile = env['ECHO_TEST_MATERIAL_ICONS_FONT']?.trim();
    if (_isReadableFile(envFile)) {
      return File(envFile!).path;
    }
  }

  final candidateRoots = <String>[];
  void addRoot(String? dirPath) {
    final trimmed = dirPath?.trim();
    if (trimmed == null || trimmed.isEmpty) return;
    if (!candidateRoots.contains(trimmed)) {
      candidateRoots.add(trimmed);
    }
  }

  addRoot(flutterRoot);
  if (includeEnvironmentDiscovery) {
    addRoot(env['FLUTTER_ROOT']);
  }

  final executable = resolvedExecutablePath ?? Platform.resolvedExecutable;
  _collectAncestors(executable, maxDepth: 10, sink: addRoot);

  if (includeEnvironmentDiscovery) {
    final rawPath = env['PATH'] ?? env['Path'] ?? '';
    final pathListSeparator = Platform.pathSeparator == r'\' ? ';' : ':';
    for (final rawEntry in rawPath.split(pathListSeparator)) {
      final entry = rawEntry.trim();
      if (entry.isEmpty) continue;
      final dir = Directory(entry);
      if (!dir.existsSync()) continue;
      final hasFlutterOrDart = _isReadableFile(_joinPath(entry, 'flutter')) ||
          _isReadableFile(_joinPath(entry, 'flutter.bat')) ||
          _isReadableFile(_joinPath(entry, 'dart')) ||
          _isReadableFile(_joinPath(entry, 'dart.exe'));
      if (hasFlutterOrDart) {
        addRoot(entry);
        final parent = dir.parent.path;
        if (parent != entry) {
          addRoot(parent);
        }
      }
    }
  }

  for (final root in candidateRoots) {
    for (final relativeSegments in const <List<String>>[
      <String>['bin', 'cache', 'artifacts', 'material_fonts'],
      <String>['cache', 'artifacts', 'material_fonts'],
      <String>['artifacts', 'material_fonts'],
      <String>['material_fonts'],
    ]) {
      final baseDir = _joinSegments(root, relativeSegments);
      for (final fileName in _materialIconsFileNames) {
        final candidate = _joinPath(baseDir, fileName);
        if (_isReadableFile(candidate)) {
          return File(candidate).path;
        }
      }
    }
  }

  return null;
}

/// Discovers portable system and environment font search directories on
/// Windows, macOS, and Linux without calling `Platform.is*` or hardcoding
/// user-specific paths.
List<String> discoverEchoFontSearchRoots({
  List<String>? extraRoots,
  Map<String, String>? environment,
  bool includeSystemFontRoots = true,
  bool includeEnvironmentDiscovery = true,
}) {
  final env = environment ?? Platform.environment;
  final roots = <String>[];

  void addIfExists(String? dirPath) {
    final trimmed = dirPath?.trim();
    if (trimmed == null || trimmed.isEmpty) return;
    if (roots.contains(trimmed)) return;
    if (Directory(trimmed).existsSync()) {
      roots.add(trimmed);
    }
  }

  if (extraRoots != null) {
    for (final root in extraRoots) {
      addIfExists(root);
    }
  }

  if (includeEnvironmentDiscovery) {
    addIfExists(env['ECHO_TEST_FONT_DIR']);
  }

  if (includeSystemFontRoots) {
    final winDir = env['WINDIR'] ?? env['SystemRoot'];
    if (winDir != null && winDir.trim().isNotEmpty) {
      addIfExists(_joinPath(winDir.trim(), 'Fonts'));
    } else if (Platform.pathSeparator == r'\') {
      addIfExists(r'C:\Windows\Fonts');
    }

    // macOS & Linux standard system font directories (added only if present).
    for (final posixRoot in const <String>[
      '/System/Library/Fonts',
      '/System/Library/Fonts/Supplemental',
      '/Library/Fonts',
      '/usr/share/fonts',
      '/usr/local/share/fonts',
    ]) {
      addIfExists(posixRoot);
    }

    final home = env['HOME']?.trim();
    if (home != null && home.isNotEmpty) {
      addIfExists(_joinSegments(home, const <String>['Library', 'Fonts']));
      addIfExists(
        _joinSegments(home, const <String>['.local', 'share', 'fonts']),
      );
    }
  }

  return List<String>.unmodifiable(roots);
}

/// Loads portable Latin UI, monospace, CJK, and `MaterialIcons` fonts into
/// Flutter's test engine so widget screenshots render readable glyphs without
/// modifying production font configuration.
///
/// When any font category is unavailable (for example, no CJK font installed on
/// a minimal Linux container), this helper records explicit diagnostics in
/// [EchoScreenshotFontLoadResult.diagnostics] and emits them via
/// [onDiagnostic] (defaulting to [debugPrint]) instead of silently pretending
/// readable rendering.
Future<EchoScreenshotFontLoadResult> loadEchoScreenshotFonts({
  List<String>? fontSearchRoots,
  String? latinFontPath,
  String? monoFontPath,
  String? cjkFontPath,
  String? materialIconsFontPath,
  String? flutterRoot,
  String? resolvedExecutablePath,
  Map<String, String>? environment,
  bool includeSystemFontRoots = true,
  bool includeEnvironmentDiscovery = true,
  void Function(String message)? onDiagnostic,
  EchoFontFamilyRegisterCallback? fontFamilyRegister,
}) async {
  final env = environment ?? Platform.environment;
  final emitDiagnostic = onDiagnostic ?? debugPrint;
  final registerFamily = fontFamilyRegister ?? _defaultRegisterFontFamily;

  final searchedRoots = discoverEchoFontSearchRoots(
    extraRoots: fontSearchRoots,
    environment: env,
    includeSystemFontRoots: includeSystemFontRoots,
    includeEnvironmentDiscovery: includeEnvironmentDiscovery,
  );

  final fileIndex = _indexFontFiles(searchedRoots, maxDepth: 4);

  String? resolveExplicitOrIndexed({
    required String? explicit,
    required String envKey,
    required List<String> preferredFileNames,
  }) {
    if (_isReadableFile(explicit)) return File(explicit!).path;
    if (includeEnvironmentDiscovery) {
      final envOverride = env[envKey]?.trim();
      if (_isReadableFile(envOverride)) return File(envOverride!).path;
    }
    for (final fileName in preferredFileNames) {
      final match = fileIndex[fileName.toLowerCase()];
      if (match != null) return match;
    }
    return null;
  }

  final resolvedLatin = resolveExplicitOrIndexed(
    explicit: latinFontPath,
    envKey: 'ECHO_TEST_LATIN_FONT',
    preferredFileNames: _latinFontFileNames,
  );
  final resolvedMono = resolveExplicitOrIndexed(
    explicit: monoFontPath,
    envKey: 'ECHO_TEST_MONO_FONT',
    preferredFileNames: _monoFontFileNames,
  );
  final resolvedCjk = resolveExplicitOrIndexed(
        explicit: cjkFontPath,
        envKey: 'ECHO_TEST_CJK_FONT',
        preferredFileNames: _standaloneCjkFontFileNames,
      ) ??
      resolveExplicitOrIndexed(
        explicit: null,
        envKey: 'ECHO_TEST_CJK_FONT',
        preferredFileNames: _collectionCjkFontFileNames,
      );
  final resolvedMaterialIcons = discoverFlutterMaterialIconsFont(
    explicitPath: materialIconsFontPath,
    flutterRoot: flutterRoot,
    resolvedExecutablePath: resolvedExecutablePath,
    environment: env,
    includeEnvironmentDiscovery: includeEnvironmentDiscovery,
  );

  final loadedFamilies = <String, List<String>>{};
  Future<void> loadFamily(String family, List<String?> candidatePaths) async {
    final files = <File>[];
    final seen = <String>{};
    for (final path in candidatePaths) {
      if (path == null || !seen.add(path)) continue;
      final file = File(path);
      if (file.existsSync()) {
        files.add(file);
      }
    }
    if (files.isEmpty) return;
    await registerFamily(family, files);
    loadedFamilies[family] =
        files.map((File f) => f.path).toList(growable: false);
  }

  // Register Echo V6 primary UI, mono, and fallback families.
  await loadFamily('Inter', <String?>[resolvedLatin, resolvedCjk]);
  await loadFamily('Segoe UI', <String?>[resolvedLatin, resolvedCjk]);
  await loadFamily('SF Mono', <String?>[resolvedMono, resolvedCjk]);
  await loadFamily('Consolas', <String?>[resolvedMono]);

  if (resolvedCjk != null) {
    for (final cjkFamily in const <String>[
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'PingFang SC',
      'Deng',
      'Noto Sans SC',
    ]) {
      await loadFamily(cjkFamily, <String?>[resolvedCjk]);
    }
  }

  if (resolvedMaterialIcons != null) {
    await loadFamily('MaterialIcons', <String?>[resolvedMaterialIcons]);
  }

  final diagnostics = <String>[];
  void reportMissing(String category, String hint) {
    final msg =
        'EchoScreenshotFontLoader: Missing $category font (searched roots: '
        '${searchedRoots.isEmpty ? '<none>' : searchedRoots.join(', ')}). $hint';
    diagnostics.add(msg);
    emitDiagnostic(msg);
  }

  if (resolvedCjk == null) {
    reportMissing(
      'CJK',
      'CJK glyphs in widget screenshots may render as tofu boxes. '
          'Install a CJK .ttf/.otf font or set ECHO_TEST_CJK_FONT / ECHO_TEST_FONT_DIR.',
    );
  }
  if (resolvedLatin == null) {
    reportMissing(
      'Latin UI',
      'Set ECHO_TEST_LATIN_FONT or ECHO_TEST_FONT_DIR to a readable Latin .ttf/.otf font.',
    );
  }
  if (resolvedMono == null) {
    reportMissing(
      'monospace',
      'Set ECHO_TEST_MONO_FONT or ECHO_TEST_FONT_DIR to a readable monospace .ttf/.otf font.',
    );
  }
  if (resolvedMaterialIcons == null) {
    reportMissing(
      'MaterialIcons',
      'Material icons in widget screenshots may render as tofu boxes. '
          'Ensure FLUTTER_ROOT points to the Flutter SDK or set ECHO_TEST_MATERIAL_ICONS_FONT.',
    );
  }

  return EchoScreenshotFontLoadResult(
    loadedFamilies: Map<String, List<String>>.unmodifiable(loadedFamilies),
    latinFontPath: resolvedLatin,
    monoFontPath: resolvedMono,
    cjkFontPath: resolvedCjk,
    materialIconsFontPath: resolvedMaterialIcons,
    searchedFontRoots: searchedRoots,
    diagnostics: List<String>.unmodifiable(diagnostics),
  );
}

Future<void> _defaultRegisterFontFamily(
  String family,
  List<File> files,
) async {
  final loader = FontLoader(family);
  for (final file in files) {
    final bytes = file.readAsBytesSync();
    loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Map<String, String> _indexFontFiles(
  List<String> roots, {
  required int maxDepth,
}) {
  final index = <String, String>{};

  void visit(Directory dir, int depth) {
    if (depth > maxDepth) return;
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final entity in entries) {
      if (entity is File) {
        final name = _baseName(entity.path).toLowerCase();
        if (name.endsWith('.ttf') ||
            name.endsWith('.otf') ||
            name.endsWith('.ttc')) {
          index.putIfAbsent(name, () => entity.path);
        }
      } else if (entity is Directory && depth < maxDepth) {
        visit(entity, depth + 1);
      }
    }
  }

  for (final root in roots) {
    final dir = Directory(root);
    if (dir.existsSync()) {
      visit(dir, 0);
    }
  }
  return index;
}

void _collectAncestors(
  String fileOrDirPath, {
  required int maxDepth,
  required void Function(String) sink,
}) {
  if (fileOrDirPath.trim().isEmpty) return;
  var current = Directory(fileOrDirPath);
  if (!current.existsSync()) {
    current = File(fileOrDirPath).parent;
  }
  for (var depth = 0; depth < maxDepth; depth++) {
    sink(current.path);
    final parent = current.parent;
    if (parent.path == current.path) break;
    current = parent;
  }
}

bool _isReadableFile(String? path) {
  if (path == null || path.trim().isEmpty) return false;
  return File(path.trim()).existsSync();
}

String _baseName(String path) {
  final slashIndex = path.lastIndexOf('/');
  final backslashIndex = path.lastIndexOf(r'\');
  final index = slashIndex > backslashIndex ? slashIndex : backslashIndex;
  return index == -1 ? path : path.substring(index + 1);
}

String _joinPath(String base, String child) {
  final sep = Platform.pathSeparator;
  if (base.endsWith('/') || base.endsWith(r'\')) {
    return '$base$child';
  }
  return '$base$sep$child';
}

String _joinSegments(String base, List<String> segments) {
  var current = base;
  for (final segment in segments) {
    current = _joinPath(current, segment);
  }
  return current;
}
