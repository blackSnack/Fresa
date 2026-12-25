import 'package:path/path.dart' as p;

/// Pure-Dart media/subtitle path classification helpers with zero `dart:io`
/// imports so UI widgets can reuse extension and sidecar matching rules safely.
final class MediaPathClassifier {
  MediaPathClassifier._();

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

  static final RegExp _languageTagSuffix =
      RegExp(r'^[a-z]{2,3}(?:[-_][a-z0-9]{2,4})?$', caseSensitive: false);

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

  static String stemOf(String fileName) {
    final dot = fileName.lastIndexOf('.');
    return dot > 0 ? fileName.substring(0, dot) : fileName;
  }

  static String basenameOf(String filePath) => p.basename(filePath);

  static String dirnameOf(String filePath) => p.dirname(filePath);
}
