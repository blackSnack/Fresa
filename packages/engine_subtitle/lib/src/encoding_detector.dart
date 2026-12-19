import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:cp949_codec/cp949_codec.dart';
import 'package:enough_convert/enough_convert.dart' show Big5Codec;

import 'subtitle_models.dart';

/// Stage 1: Automatic character encoding detector covering UTF-8, UTF-16,
/// GBK, Big5, Shift-JIS, and EUC-KR without garbled characters.
final class EncodingDetector {
  EncodingDetector._();

  static const Big5Codec _big5Strict = Big5Codec(allowInvalid: false);
  static const Big5Codec _big5Lossy = Big5Codec(allowInvalid: true);

  // Frequent Traditional-only vs Simplified-only codepoints to disambiguate GBK vs Big5.
  static const String _traditionalMarkers =
      '體繁語學習電腦歡迎這來國說時為會過從對開關點實際線題聽寫閃';
  static const String _simplifiedMarkers =
      '体简语学习电脑欢迎这来国说时为会过从对开关点实际线题听写闪';
  // High-frequency Simplified Chinese function/common characters for GBK vs CP949 scoring.
  static const String _commonChineseMarkers =
      '的了是在我不有和人这中大为上个国到说们子时要就出会可也你对能好那看新来';
  // High-frequency Korean syllables (KS X 1001) to separate real Korean from GBK-misdecoded Hangul.
  static const String _commonKoreanMarkers =
      '이가은는을를의에에서으로와과도만하다있없안하세요일니습네';

  /// Detects encoding and decodes [bytes] to clean Unicode text.
  static Result<DecodedSubtitle, EchoError> detectAndDecode(Uint8List bytes) {
    if (bytes.isEmpty) {
      return const Ok<DecodedSubtitle, EchoError>(
        DecodedSubtitle(encodingName: 'UTF-8', text: ''),
      );
    }

    // 1. BOM detection
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      try {
        return Ok<DecodedSubtitle, EchoError>(
          DecodedSubtitle(
            encodingName: 'UTF-8-BOM',
            text: utf8.decode(bytes.sublist(3)),
          ),
        );
      } catch (_) {}
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return Ok<DecodedSubtitle, EchoError>(
        DecodedSubtitle(
          encodingName: 'UTF-16LE',
          text: _decodeUtf16(bytes.sublist(2), littleEndian: true),
        ),
      );
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return Ok<DecodedSubtitle, EchoError>(
        DecodedSubtitle(
          encodingName: 'UTF-16BE',
          text: _decodeUtf16(bytes.sublist(2), littleEndian: false),
        ),
      );
    }

    // 2. Strict UTF-8 (handles ASCII and valid UTF-8 unambiguously)
    try {
      final strictUtf8 = utf8.decode(bytes, allowMalformed: false);
      return Ok<DecodedSubtitle, EchoError>(
        DecodedSubtitle(encodingName: 'UTF-8', text: strictUtf8),
      );
    } catch (_) {}

    // 3. Legacy CJK candidate scoring
    final candidates = <_ScoredCandidate>[];
    _tryCandidate(candidates, 'GBK', bytes, () => gbk.decode(bytes));
    _tryCandidate(candidates, 'Big5', bytes, () => _big5Strict.decode(bytes));
    _tryCandidate(
      candidates,
      'Shift-JIS',
      bytes,
      () => shiftJis.decode(bytes),
    );
    _tryCandidate(candidates, 'EUC-KR', bytes, () => cp949.decode(bytes));

    if (candidates.isNotEmpty) {
      candidates.sort((a, b) => b.score.compareTo(a.score));
      final best = candidates.first;
      return Ok<DecodedSubtitle, EchoError>(
        DecodedSubtitle(encodingName: best.name, text: best.text),
      );
    }

    // 4. Lossy fallback
    try {
      return Ok<DecodedSubtitle, EchoError>(
        DecodedSubtitle(
          encodingName: 'Big5-lossy',
          text: _big5Lossy.decode(bytes),
        ),
      );
    } catch (_) {
      return Ok<DecodedSubtitle, EchoError>(
        DecodedSubtitle(
          encodingName: 'UTF-8-lossy',
          text: utf8.decode(bytes, allowMalformed: true),
        ),
      );
    }
  }

  static void _tryCandidate(
    List<_ScoredCandidate> out,
    String name,
    Uint8List bytes,
    String Function() decode,
  ) {
    try {
      final text = decode();
      final score = _scoreDecodedText(name, text);
      out.add(_ScoredCandidate(name: name, text: text, score: score));
    } catch (_) {
      // Invalid byte sequence for this encoding; skip candidate.
    }
  }

  static int _scoreDecodedText(String encodingName, String text) {
    var score = 0;
    var kanaCount = 0;
    var hangulCount = 0;
    var commonKoreanHits = 0;
    var cjkCount = 0;
    var commonChineseHits = 0;
    var tradHits = 0;
    var simpHits = 0;
    var malformedCount = 0;

    for (final rune in text.runes) {
      if (rune == 0xFFFD || rune == 0x0000) {
        malformedCount++;
      } else if (rune >= 0x3040 && rune <= 0x30FF) {
        kanaCount++;
      } else if (rune >= 0xAC00 && rune <= 0xD7AF) {
        hangulCount++;
        final ch = String.fromCharCode(rune);
        if (_commonKoreanMarkers.contains(ch)) commonKoreanHits++;
      } else if (rune >= 0x4E00 && rune <= 0x9FFF) {
        cjkCount++;
        final ch = String.fromCharCode(rune);
        if (_commonChineseMarkers.contains(ch)) commonChineseHits++;
        if (_traditionalMarkers.contains(ch)) tradHits++;
        if (_simplifiedMarkers.contains(ch)) simpHits++;
      } else if ((rune >= 0xE000 && rune <= 0xF8FF) ||
          (rune >= 0x0080 && rune <= 0x024F)) {
        // Private-use or stray Latin-extended glyphs inside CJK byte streams signal wrong decode.
        score -= 4;
      }
    }

    score -= malformedCount * 50;
    score += cjkCount * 2;

    if (encodingName == 'Shift-JIS') {
      score += kanaCount * 14;
      if (kanaCount == 0 && cjkCount > 0) score -= 8;
    } else if (encodingName == 'EUC-KR') {
      score += commonKoreanHits * 12;
      score += hangulCount * 4;
      // GBK bytes decoded as CP949 produce a noisy soup of Hangul + obscure Hanja.
      if (hangulCount > 0 && cjkCount > 0) {
        score -= (cjkCount * 10);
      }
      if (hangulCount == 0 && cjkCount > 0) score -= 12;
    } else if (encodingName == 'Big5') {
      score += commonChineseHits * 4;
      score += tradHits * 12;
      score -= simpHits * 3;
    } else if (encodingName == 'GBK') {
      score += commonChineseHits * 4;
      score += simpHits * 12;
      score -= tradHits * 3;
    }

    return score;
  }

  static String _decodeUtf16(Uint8List bytes, {required bool littleEndian}) {
    final codeUnits = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final unit = littleEndian
          ? (bytes[i] | (bytes[i + 1] << 8))
          : ((bytes[i] << 8) | bytes[i + 1]);
      codeUnits.add(unit);
    }
    return String.fromCharCodes(codeUnits);
  }
}

final class _ScoredCandidate {
  const _ScoredCandidate({
    required this.name,
    required this.text,
    required this.score,
  });

  final String name;
  final String text;
  final int score;
}
