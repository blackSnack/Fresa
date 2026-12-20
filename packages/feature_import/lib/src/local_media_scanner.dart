import 'dart:io';

import 'package:path/path.dart' as p;

/// Discovered local media file alongside an optional paired sidecar subtitle.
final class ScannedMediaFile {
  const ScannedMediaFile({
    required this.filePath,
    required this.fileName,
    required this.title,
    required this.mediaType,
    this.sidecarSubtitlePath,
  });

  final String filePath;
  final String fileName;
  final String title;
  final String mediaType; // 'video' | 'audio'
  final String? sidecarSubtitlePath;
}

/// Classifies local media/subtitle files and performs strictly non-recursive
/// directory scans and same-stem sidecar subtitle detection.
final class LocalMediaScanner {
  LocalMediaScanner._();

  static const Set<String> videoExtensions = <String>{
    '.mp4',
    '.mkv',
    '.mov',
    '.avi',
    '.webm',
  };

  static const Set<String> audioExtensions = <String>{
    '.mp3',
    '.m4a',
    '.wav',
    '.flac',
    '.aac',
    '.ogg',
  };

  static const Set<String> subtitleExtensions = <String>{
    '.srt',
    '.vtt',
    '.ass',
    '.ssa',
    '.lrc',
    '.smi',
  };

  /// Returns `'video'`, `'audio'`, or `null` based on extension.
  static String? classifyMediaType(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    if (videoExtensions.contains(ext)) return 'video';
    if (audioExtensions.contains(ext)) return 'audio';
    return null;
  }

  /// Returns true if [filePath] has a supported text subtitle extension.
  static bool isSubtitleFile(String filePath) {
    return subtitleExtensions.contains(p.extension(filePath).toLowerCase());
  }

  static final RegExp _languageTagSuffix =
      RegExp(r'^[a-z]{2,3}(?:[-_][a-z0-9]{2,4})?$', caseSensitive: false);

  /// Returns whether [subtitlePath] matches [mediaPath], allowing exact stem
  /// match (`video.srt`) or language-tagged suffix (`video.en.srt`, `video.zh-CN.srt`).
  /// Returns `2` for exact stem match, `1` for language-tagged match, or `0`.
  static int subtitleMatchPriority(String mediaPath, String subtitlePath) {
    if (!isSubtitleFile(subtitlePath)) return 0;
    final mediaStem = p.basenameWithoutExtension(mediaPath).toLowerCase();
    final subStem = p.basenameWithoutExtension(subtitlePath).toLowerCase();
    if (subStem == mediaStem) return 2;
    if (subStem.startsWith('$mediaStem.')) {
      final suffix = subStem.substring(mediaStem.length + 1);
      if (_languageTagSuffix.hasMatch(suffix)) return 1;
    }
    return 0;
  }

  /// Detects a matching same-stem (or language-tagged stem) subtitle either from
  /// explicitly co-selected [companionSubtitlePaths] or inside [mediaPath]'s
  /// immediate directory. Exact stem matches win over language-tagged matches.
  static String? findMatchingSidecarSubtitle(
    String mediaPath, {
    List<String> companionSubtitlePaths = const <String>[],
  }) {
    String? bestCompanion;
    var bestCompanionScore = 0;
    for (final candidate in companionSubtitlePaths) {
      final score = subtitleMatchPriority(mediaPath, candidate);
      if (score > bestCompanionScore) {
        bestCompanionScore = score;
        bestCompanion = candidate;
      }
    }
    if (bestCompanion != null) return bestCompanion;

    final dir = p.dirname(mediaPath);
    final mediaStem = p.basenameWithoutExtension(mediaPath).toLowerCase();
    for (final ext in subtitleExtensions) {
      final exact = File(p.join(dir, '$mediaStem$ext'));
      if (exact.existsSync()) return exact.path;
    }

    String? bestDisk;
    var bestDiskScore = 0;
    try {
      final entities = Directory(dir).listSync(recursive: false);
      for (final entity in entities) {
        if (entity is! File) continue;
        final score = subtitleMatchPriority(mediaPath, entity.path);
        if (score > bestDiskScore) {
          bestDiskScore = score;
          bestDisk = entity.path;
        }
      }
    } catch (_) {
      // Ignore directory enumeration failures under OS sandboxes.
    }
    return bestDisk;
  }

  /// Scans ONLY [dirPath]'s immediate children (`recursive: false`) and pairs
  /// detected video/audio items with same-stem or language-tagged sidecar subtitles.
  static List<ScannedMediaFile> scanDirectoryNonRecursive(String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return const <ScannedMediaFile>[];

    final files = dir.listSync(recursive: false).whereType<File>().toList();
    final subtitleFiles =
        files.where((f) => isSubtitleFile(f.path)).toList(growable: false);

    final results = <ScannedMediaFile>[];
    for (final file in files) {
      final mediaType = classifyMediaType(file.path);
      if (mediaType == null) continue;
      final fileName = p.basename(file.path);
      final title = p.basenameWithoutExtension(file.path);
      String? sidecar;
      var bestScore = 0;
      for (final sub in subtitleFiles) {
        final score = subtitleMatchPriority(file.path, sub.path);
        if (score > bestScore) {
          bestScore = score;
          sidecar = sub.path;
        }
      }
      results.add(
        ScannedMediaFile(
          filePath: file.path,
          fileName: fileName,
          title: title,
          mediaType: mediaType,
          sidecarSubtitlePath: sidecar,
        ),
      );
    }

    results.sort((a, b) => a.fileName.compareTo(b.fileName));
    return results;
  }
}
