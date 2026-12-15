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

  /// Detects a matching same-stem subtitle either from explicitly co-selected
  /// [companionSubtitlePaths] or inside [mediaPath]'s immediate directory.
  static String? findMatchingSidecarSubtitle(
    String mediaPath, {
    List<String> companionSubtitlePaths = const <String>[],
  }) {
    final mediaStem = p.basenameWithoutExtension(mediaPath).toLowerCase();
    for (final candidate in companionSubtitlePaths) {
      if (isSubtitleFile(candidate) &&
          p.basenameWithoutExtension(candidate).toLowerCase() == mediaStem) {
        return candidate;
      }
    }

    final dir = p.dirname(mediaPath);
    for (final ext in subtitleExtensions) {
      final exact = File(p.join(dir, '$mediaStem$ext'));
      if (exact.existsSync()) return exact.path;
    }

    try {
      final entities = Directory(dir).listSync(recursive: false);
      for (final entity in entities) {
        if (entity is! File) continue;
        if (!isSubtitleFile(entity.path)) continue;
        if (p.basenameWithoutExtension(entity.path).toLowerCase() ==
            mediaStem) {
          return entity.path;
        }
      }
    } catch (_) {
      // Ignore directory enumeration failures under OS sandboxes.
    }
    return null;
  }

  /// Scans ONLY [dirPath]'s immediate children (`recursive: false`) and pairs
  /// detected video/audio items with same-stem sidecar subtitles.
  static List<ScannedMediaFile> scanDirectoryNonRecursive(String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return const <ScannedMediaFile>[];

    final files = dir.listSync(recursive: false).whereType<File>().toList();
    final subtitlesByStem = <String, String>{};
    for (final file in files) {
      if (!isSubtitleFile(file.path)) continue;
      final stem = p.basenameWithoutExtension(file.path).toLowerCase();
      subtitlesByStem.putIfAbsent(stem, () => file.path);
    }

    final results = <ScannedMediaFile>[];
    for (final file in files) {
      final mediaType = classifyMediaType(file.path);
      if (mediaType == null) continue;
      final fileName = p.basename(file.path);
      final title = p.basenameWithoutExtension(file.path);
      final sidecar = subtitlesByStem[title.toLowerCase()];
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
