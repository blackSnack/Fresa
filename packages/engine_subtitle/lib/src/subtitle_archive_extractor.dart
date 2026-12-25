import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:core_foundation/core_foundation.dart';

/// Single subtitle file extracted from a downloaded payload or `.zip` archive.
final class ExtractedSubtitleEntry {
  const ExtractedSubtitleEntry({
    required this.fileName,
    required this.format,
    required this.bytes,
    this.score = 0,
    this.isRecommended = false,
  });

  final String fileName;
  final String format;
  final Uint8List bytes;
  final int score;
  final bool isRecommended;
}

/// Pure-Dart, Isolate-backed subtitle payload & ZIP extractor with zip-bomb
/// and path-traversal guards.
final class SubtitleArchiveExtractor {
  const SubtitleArchiveExtractor._();

  static const int maxCompressedBytes = 5 * 1024 * 1024;
  static const int maxEntryBytes = 5 * 1024 * 1024;
  static const int maxTotalDecompressedBytes = 15 * 1024 * 1024;
  static const int maxEntries = 200;
  static const double maxCompressionRatio = 50.0;

  static const Set<String> _supportedExts = <String>{
    'srt',
    'ass',
    'ssa',
    'vtt',
    'lrc',
    'smi',
  };

  static const Set<String> _nestedArchiveExts = <String>{
    'zip',
    'rar',
    '7z',
    'gz',
    'tar',
  };

  /// Inspects [bytes] by magic header, extracts valid subtitle entries inside
  /// a background [Isolate] for ZIP archives, and ranks them by relevance.
  static Future<Result<List<ExtractedSubtitleEntry>, EchoError>> extract({
    required Uint8List bytes,
    required String fileName,
    String? preferredLanguage,
    int? season,
    int? episode,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<List<ExtractedSubtitleEntry>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '字幕解压已取消'),
      );
    }
    if (bytes.isEmpty) {
      return const Err<List<ExtractedSubtitleEntry>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '下载的字幕文件内容为空'),
      );
    }
    if (bytes.length > maxCompressedBytes) {
      return const Err<List<ExtractedSubtitleEntry>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '字幕文件体积超过 5MB 上限'),
      );
    }

    if (_isRarMagic(bytes)) {
      return const Err<List<ExtractedSubtitleEntry>, EchoError>(
        EchoError(
          code: EchoErrorCode.unsupportedFormat,
          message: '暂不支持 .rar 压缩包字幕，请选择单文件字幕或 .zip 格式候选',
        ),
      );
    }
    if (_is7zMagic(bytes)) {
      return const Err<List<ExtractedSubtitleEntry>, EchoError>(
        EchoError(
          code: EchoErrorCode.unsupportedFormat,
          message: '暂不支持 .7z 压缩包字幕，请选择单文件字幕或 .zip 格式候选',
        ),
      );
    }

    if (!_isZipMagic(bytes)) {
      final safeName = _sanitizeBaseName(fileName);
      return Ok<List<ExtractedSubtitleEntry>, EchoError>(
        <ExtractedSubtitleEntry>[
          ExtractedSubtitleEntry(
            fileName: safeName,
            format: _inferFormat(safeName),
            bytes: bytes,
            score: 100,
            isRecommended: true,
          ),
        ],
      );
    }

    final payload = Uint8List.fromList(bytes);
    return Isolate.run(
      () => _extractZipSync(
        payload,
        preferredLanguage: preferredLanguage,
        season: season,
        episode: episode,
      ),
    );
  }

  static Result<List<ExtractedSubtitleEntry>, EchoError> _extractZipSync(
    Uint8List zipBytes, {
    String? preferredLanguage,
    int? season,
    int? episode,
  }) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(zipBytes, verify: false);
    } catch (e) {
      return Err<List<ExtractedSubtitleEntry>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'ZIP 字幕包损坏或无法解压',
          cause: e.toString(),
        ),
      );
    }

    if (archive.files.length > maxEntries) {
      return const Err<List<ExtractedSubtitleEntry>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'ZIP 压缩包包含过多文件（超过 200 项），已拒绝解压',
        ),
      );
    }

    var totalDecompressed = 0;
    final extracted = <ExtractedSubtitleEntry>[];

    for (final file in archive.files) {
      if (!file.isFile || file.isSymbolicLink) continue;

      final normalizedPath = file.name.replaceAll('\\', '/').trim();
      if (_isUnsafePath(normalizedPath)) {
        continue;
      }
      if (normalizedPath.startsWith('__MACOSX/') ||
          normalizedPath.contains('/__MACOSX/')) {
        continue;
      }
      final baseName = normalizedPath.split('/').last;
      if (baseName.isEmpty || baseName.startsWith('._')) continue;

      final ext = _extensionOf(baseName);
      if (_nestedArchiveExts.contains(ext) || !_supportedExts.contains(ext)) {
        continue;
      }

      if (file.size > maxEntryBytes) {
        return const Err<List<ExtractedSubtitleEntry>, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'ZIP 内单条字幕文件超过 5MB 安全上限，已拦截',
          ),
        );
      }

      final entryBytes = Uint8List.fromList(file.content);

      if (entryBytes.isEmpty) continue;
      if (entryBytes.length > maxEntryBytes) {
        return const Err<List<ExtractedSubtitleEntry>, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'ZIP 内单条字幕解压体积超过 5MB 上限，已拦截',
          ),
        );
      }

      totalDecompressed += entryBytes.length;
      if (totalDecompressed > maxTotalDecompressedBytes) {
        return const Err<List<ExtractedSubtitleEntry>, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'ZIP 总解压体积超过 15MB 安全上限，已拦截',
          ),
        );
      }
      if (zipBytes.isNotEmpty &&
          (totalDecompressed / zipBytes.length) > maxCompressionRatio) {
        return const Err<List<ExtractedSubtitleEntry>, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'ZIP 压缩率异常（疑似压缩炸弹），已拒绝解压',
          ),
        );
      }

      final score = _scoreEntry(
        fileName: baseName,
        format: ext,
        preferredLanguage: preferredLanguage,
        season: season,
        episode: episode,
      );
      extracted.add(
        ExtractedSubtitleEntry(
          fileName: baseName,
          format: ext,
          bytes: entryBytes,
          score: score,
        ),
      );
    }

    if (extracted.isEmpty) {
      return const Err<List<ExtractedSubtitleEntry>, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message: 'ZIP 压缩包内未找到支持的字幕文件（.srt/.ass/.vtt/.lrc/.smi）',
        ),
      );
    }

    extracted.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.fileName.compareTo(b.fileName);
    });

    final ranked = <ExtractedSubtitleEntry>[
      for (var i = 0; i < extracted.length; i++)
        ExtractedSubtitleEntry(
          fileName: extracted[i].fileName,
          format: extracted[i].format,
          bytes: extracted[i].bytes,
          score: extracted[i].score,
          isRecommended: i == 0,
        ),
    ];

    return Ok<List<ExtractedSubtitleEntry>, EchoError>(
      List<ExtractedSubtitleEntry>.unmodifiable(ranked),
    );
  }

  static bool _isZipMagic(Uint8List b) =>
      b.length >= 4 && b[0] == 0x50 && b[1] == 0x4B && b[2] == 0x03 && b[3] == 0x04;

  static bool _isRarMagic(Uint8List b) =>
      b.length >= 4 && b[0] == 0x52 && b[1] == 0x61 && b[2] == 0x72 && b[3] == 0x21;

  static bool _is7zMagic(Uint8List b) =>
      b.length >= 6 &&
      b[0] == 0x37 &&
      b[1] == 0x7A &&
      b[2] == 0xBC &&
      b[3] == 0xAF &&
      b[4] == 0x27 &&
      b[5] == 0x1C;

  static bool _isUnsafePath(String normalizedPath) {
    if (normalizedPath.isEmpty) return true;
    if (normalizedPath.startsWith('/') || normalizedPath.startsWith('~')) {
      return true;
    }
    if (RegExp(r'^[A-Za-z]:').hasMatch(normalizedPath)) return true;
    final parts = normalizedPath.split('/');
    for (final part in parts) {
      if (part == '..') return true;
    }
    return false;
  }

  static String _extensionOf(String name) {
    final idx = name.lastIndexOf('.');
    if (idx < 0 || idx == name.length - 1) return '';
    return name.substring(idx + 1).toLowerCase();
  }

  static String _sanitizeBaseName(String raw) {
    final clean = raw.replaceAll('\\', '/').split('/').last.trim();
    return clean.isEmpty ? 'subtitle.srt' : clean;
  }

  static String _inferFormat(String fileName) {
    final ext = _extensionOf(fileName);
    return _supportedExts.contains(ext) ? ext : 'srt';
  }

  static int _scoreEntry({
    required String fileName,
    required String format,
    String? preferredLanguage,
    int? season,
    int? episode,
  }) {
    final lower = fileName.toLowerCase();
    var score = 0;

    if (format == 'srt') score += 15;
    if (format == 'ass' || format == 'ssa') score += 12;
    if (format == 'vtt') score += 8;

    final lang = preferredLanguage?.trim().toLowerCase();
    if (lang == 'en') {
      if (RegExp(r'(^|[._\-\s])(en|eng|english)([._\-\s]|$)').hasMatch(lower)) {
        score += 40;
      }
      if (lower.contains('chs&eng') || lower.contains('bilingual') || lower.contains('双语')) {
        score += 25;
      }
    } else if (lang == 'zh') {
      if (RegExp(r'(^|[._\-\s])(zh|chs|cht|chi|cn|简体|繁体|双语|中英)([._\-\s]|$)')
          .hasMatch(lower)) {
        score += 40;
      }
    } else if (lang == 'ja') {
      if (RegExp(r'(^|[._\-\s])(ja|jp|jpn|japanese|日语)([._\-\s]|$)').hasMatch(lower)) {
        score += 40;
      }
    }

    if (season != null && episode != null) {
      final s2 = season.toString().padLeft(2, '0');
      final e2 = episode.toString().padLeft(2, '0');
      if (lower.contains('s${s2}e$e2') ||
          lower.contains('s${season}e$episode') ||
          lower.contains('${season}x$e2')) {
        score += 60;
      }
    } else if (episode != null) {
      final e2 = episode.toString().padLeft(2, '0');
      if (RegExp('(?:e|ep)$e2\\b').hasMatch(lower)) {
        score += 35;
      }
    }

    return score;
  }
}
