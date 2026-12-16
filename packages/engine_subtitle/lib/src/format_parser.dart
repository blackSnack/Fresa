import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'subtitle_models.dart';

/// Stage 2: Parses SRT, VTT, ASS, SSA, LRC, and SMI into normalized cues,
/// and rejects Blu-ray/DVD image subtitle tracks (`.sup` / `.sub`).
final class FormatParser {
  FormatParser._();

  static final RegExp _srtOrVttTime = RegExp(
    r'(?:(\d{1,2}):)?(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(?:(\d{1,2}):)?(\d{2}):(\d{2})[,.](\d{3})',
  );
  static final RegExp _lrcLine = RegExp(
    r'^\[(\d{1,3}):(\d{2})(?:[.:](\d{2,3}))?\](.*)$',
  );
  static final RegExp _smiSync = RegExp(
    r'<SYNC\s+Start\s*=\s*(\d+)[^>]*>([\s\S]*?)(?=<SYNC\s+Start=|<\/BODY>|$)',
    caseSensitive: false,
  );
  static final RegExp _assTime = RegExp(
    r'(\d+):(\d{2}):(\d{2})[.](\d{2,3})',
  );

  /// Parses [rawText] (or rejects image subtitle tracks via [fileName]/[rawBytes]).
  static Result<List<ParsedSubtitleCue>, EchoError> parse({
    required String rawText,
    String? fileName,
    Uint8List? rawBytes,
  }) {
    if (_isImageSubtitle(fileName: fileName, rawBytes: rawBytes, rawText: rawText)) {
      return const Err<List<ParsedSubtitleCue>, EchoError>(
        EchoError(
          code: EchoErrorCode.unsupportedImageTrack,
          message: '图片字幕暂不支持点词查义，建议使用在线检索字幕或 AI 生成字幕',
        ),
      );
    }

    final text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (text.isEmpty) {
      return const Err<List<ParsedSubtitleCue>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '字幕文件为空',
        ),
      );
    }

    final ext = _ext(fileName);
    try {
      List<ParsedSubtitleCue> cues;
      if (ext == 'ass' ||
          ext == 'ssa' ||
          text.contains('[Events]') ||
          text.contains('Dialogue:')) {
        cues = _parseAss(text);
      } else if (ext == 'vtt' || text.startsWith('WEBVTT')) {
        cues = _parseSrtOrVtt(text);
      } else if (ext == 'lrc' || _looksLikeLrc(text)) {
        cues = _parseLrc(text);
      } else if (ext == 'smi' ||
          text.toUpperCase().contains('<SAMI>') ||
          _smiSync.hasMatch(text)) {
        cues = _parseSmi(text);
      } else {
        cues = _parseSrtOrVtt(text);
      }

      if (cues.isEmpty) {
        return const Err<List<ParsedSubtitleCue>, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '未能解析出有效字幕时间轴',
          ),
        );
      }
      return Ok<List<ParsedSubtitleCue>, EchoError>(cues);
    } catch (e) {
      return Err<List<ParsedSubtitleCue>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '字幕格式解析失败',
          cause: e,
        ),
      );
    }
  }

  static bool _isImageSubtitle({
    String? fileName,
    Uint8List? rawBytes,
    required String rawText,
  }) {
    final ext = _ext(fileName);
    if (ext == 'sup' || ext == 'idx') return true;
    if (rawBytes != null && rawBytes.length >= 2) {
      // PGS ("PG") or MPEG-PS VobSub (0x00 0x00 0x01 0xBA)
      if (rawBytes[0] == 0x50 && rawBytes[1] == 0x47) return true;
      if (rawBytes.length >= 4 &&
          rawBytes[0] == 0x00 &&
          rawBytes[1] == 0x00 &&
          rawBytes[2] == 0x01 &&
          rawBytes[3] == 0xBA) {
        return true;
      }
    }
    if (ext == 'sub') {
      final isMicroDvdText =
          RegExp(r'^\{\d+\}\{\d+\}').hasMatch(rawText.trimLeft());
      if (!isMicroDvdText) return true;
    }
    return false;
  }

  static List<ParsedSubtitleCue> _parseSrtOrVtt(String text) {
    final blocks = text.split(RegExp(r'\n\s*\n'));
    final cues = <ParsedSubtitleCue>[];

    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList(growable: false);
      if (lines.isEmpty) continue;
      if (lines.first.startsWith('WEBVTT') ||
          lines.first.startsWith('NOTE')) {
        continue;
      }

      final timeIdx = lines.indexWhere((l) => _srtOrVttTime.hasMatch(l));
      if (timeIdx < 0) continue;
      final m = _srtOrVttTime.firstMatch(lines[timeIdx])!;
      final startMs = _hmsToMs(
        hours: int.parse(m.group(1) ?? '0'),
        minutes: int.parse(m.group(2)!),
        seconds: int.parse(m.group(3)!),
        millis: int.parse(m.group(4)!),
      );
      final endMs = _hmsToMs(
        hours: int.parse(m.group(5) ?? '0'),
        minutes: int.parse(m.group(6)!),
        seconds: int.parse(m.group(7)!),
        millis: int.parse(m.group(8)!),
      );

      final body = lines.sublist(timeIdx + 1).join('\n').trim();
      if (body.isEmpty) continue;

      cues.add(
        ParsedSubtitleCue(
          index: cues.length,
          startMs: startMs,
          endMs: endMs > startMs ? endMs : startMs + 500,
          text: body,
        ),
      );
    }
    return cues;
  }

  static List<ParsedSubtitleCue> _parseAss(String text) {
    final lines = text.split('\n');
    var startCol = 1;
    var endCol = 2;
    var textCol = 9;
    var totalCols = 10;

    final cues = <ParsedSubtitleCue>[];
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.startsWith('Format:')) {
        final cols = line
            .substring('Format:'.length)
            .split(',')
            .map((c) => c.trim().toLowerCase())
            .toList(growable: false);
        totalCols = cols.length;
        final sIdx = cols.indexOf('start');
        final eIdx = cols.indexOf('end');
        final tIdx = cols.indexOf('text');
        if (sIdx >= 0) startCol = sIdx;
        if (eIdx >= 0) endCol = eIdx;
        if (tIdx >= 0) textCol = tIdx;
      } else if (line.startsWith('Dialogue:')) {
        final payload = line.substring('Dialogue:'.length).trimLeft();
        final fields = _splitWithLimit(payload, ',', totalCols);
        if (fields.length <= textCol) continue;

        final startMs = _parseAssTimestamp(fields[startCol].trim());
        final endMs = _parseAssTimestamp(fields[endCol].trim());
        final body = fields[textCol].trim();
        if (startMs == null || endMs == null || body.isEmpty) continue;

        cues.add(
          ParsedSubtitleCue(
            index: cues.length,
            startMs: startMs,
            endMs: endMs > startMs ? endMs : startMs + 500,
            text: body,
          ),
        );
      }
    }
    return cues;
  }

  static List<ParsedSubtitleCue> _parseLrc(String text) {
    final rawEntries = <(int, String)>[];
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      final m = _lrcLine.firstMatch(line);
      if (m == null) continue;
      final mins = int.parse(m.group(1)!);
      final secs = int.parse(m.group(2)!);
      final frac = m.group(3) ?? '00';
      final ms = frac.length == 2 ? int.parse(frac) * 10 : int.parse(frac);
      final startMs = (mins * 60 + secs) * 1000 + ms;
      final body = m.group(4)!.trim();
      if (body.isEmpty) continue;
      rawEntries.add((startMs, body));
    }
    rawEntries.sort((a, b) => a.$1.compareTo(b.$1));

    final cues = <ParsedSubtitleCue>[];
    for (var i = 0; i < rawEntries.length; i++) {
      final startMs = rawEntries[i].$1;
      final endMs = i + 1 < rawEntries.length
          ? rawEntries[i + 1].$1
          : startMs + 3000;
      cues.add(
        ParsedSubtitleCue(
          index: cues.length,
          startMs: startMs,
          endMs: endMs > startMs ? endMs : startMs + 1000,
          text: rawEntries[i].$2,
        ),
      );
    }
    return cues;
  }

  static List<ParsedSubtitleCue> _parseSmi(String text) {
    final matches = _smiSync.allMatches(text).toList(growable: false);
    final rawEntries = <(int, String)>[];

    for (final m in matches) {
      final startMs = int.parse(m.group(1)!);
      final rawHtml = m.group(2)!
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('&nbsp;', ' ')
          .trim();
      rawEntries.add((startMs, rawHtml));
    }

    final cues = <ParsedSubtitleCue>[];
    for (var i = 0; i < rawEntries.length; i++) {
      final startMs = rawEntries[i].$1;
      final body = rawEntries[i].$2;
      if (body.isEmpty) continue;
      final endMs = i + 1 < rawEntries.length
          ? rawEntries[i + 1].$1
          : startMs + 3000;
      cues.add(
        ParsedSubtitleCue(
          index: cues.length,
          startMs: startMs,
          endMs: endMs > startMs ? endMs : startMs + 1000,
          text: body,
        ),
      );
    }
    return cues;
  }

  static bool _looksLikeLrc(String text) {
    for (final line in text.split('\n')) {
      if (_lrcLine.hasMatch(line.trim())) return true;
    }
    return false;
  }

  static List<String> _splitWithLimit(String input, String sep, int limit) {
    if (limit <= 1) return <String>[input];
    final result = <String>[];
    var start = 0;
    while (result.length < limit - 1) {
      final idx = input.indexOf(sep, start);
      if (idx < 0) break;
      result.add(input.substring(start, idx));
      start = idx + sep.length;
    }
    result.add(input.substring(start));
    return result;
  }

  static int? _parseAssTimestamp(String raw) {
    final m = _assTime.firstMatch(raw);
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    final s = int.parse(m.group(3)!);
    final frac = m.group(4)!;
    final ms = frac.length == 2 ? int.parse(frac) * 10 : int.parse(frac);
    return _hmsToMs(hours: h, minutes: min, seconds: s, millis: ms);
  }

  static int _hmsToMs({
    required int hours,
    required int minutes,
    required int seconds,
    required int millis,
  }) =>
      (((hours * 60) + minutes) * 60 + seconds) * 1000 + millis;

  static String _ext(String? fileName) {
    if (fileName == null || !fileName.contains('.')) return '';
    return fileName.split('.').last.trim().toLowerCase();
  }
}
