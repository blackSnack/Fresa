import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';

/// Pure-Dart helpers mapping [MediaSourceHandle] and [AudioTrackConfig] onto
/// `libmpv` options and filter strings without leaking secrets or allowing
/// header injection.
final class MpvAudioFilterBuilder {
  const MpvAudioFilterBuilder._();

  static final RegExp _crlfPattern = RegExp(r'[\r\n]+');
  static final RegExp _safeTrackIdPattern = RegExp(r'^[A-Za-z0-9._-]+$');

  /// Sanitizes HTTP headers for `libmpv` `http-header-fields`.
  ///
  /// Drops empty header names and strips CR/LF characters to prevent header
  /// injection.
  static List<String> sanitizeHeaderFields(Map<String, String> headers) {
    if (headers.isEmpty) return const <String>[];
    final fields = <String>[];
    for (final entry in headers.entries) {
      final cleanKey = entry.key.replaceAll(_crlfPattern, '').trim();
      if (cleanKey.isEmpty || cleanKey.contains(':')) continue;
      final cleanVal = entry.value.replaceAll(_crlfPattern, '').trim();
      fields.add('$cleanKey: $cleanVal');
    }
    return List<String>.unmodifiable(fields);
  }

  /// Returns a stable 64-bit FNV-1a digest over canonicalized HTTP header
  /// entries so cache keys isolate distinct auth contexts without storing
  /// secret header values verbatim.
  static String canonicalHeadersDigest(Map<String, String> headers) {
    if (headers.isEmpty) return 'none';
    final normalized = headers.entries
        .map((e) => '${e.key.trim().toLowerCase()}=${e.value}')
        .toList()
      ..sort();
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(normalized.join('\n'))) {
      h ^= b;
      h = (h * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return h.toRadixString(16).padLeft(16, '0');
  }

  /// Validates an audio track identifier safe to pass to `libmpv` (`aid`).
  ///
  /// Returns `null` for blank, `'auto'`, `'no'`, or unsafe strings.
  static String? sanitizeAudioTrackId(String? trackId) {
    if (trackId == null) return null;
    final trimmed = trackId.trim();
    if (trimmed.isEmpty || trimmed == 'auto' || trimmed == 'no') return null;
    if (!_safeTrackIdPattern.hasMatch(trimmed)) return null;
    return trimmed;
  }

  /// Converts integer milliseconds into `libmpv` `audio-delay` seconds string.
  static String buildAudioDelaySeconds(int delayMs) {
    final clamped = AudioTrackConfig.clampDelayMs(delayMs);
    return (clamped / 1000.0).toStringAsFixed(3);
  }

  /// Builds a `libmpv` `af` filter chain applying [gainDb] and optional
  /// anti-clipping peak limiting (`alimiter`) when boosting above `0 dB`.
  static String buildAudioFilterChain({
    required int gainDb,
    bool preventClipping = true,
  }) {
    final clamped = AudioTrackConfig.clampGainDb(gainDb);
    if (clamped == 0) return '';
    if (clamped > 0 && preventClipping) {
      return 'lavfi=[volume=${clamped}dB,alimiter=limit=0.95:attack=5:release=50:level=disabled]';
    }
    return 'lavfi=[volume=${clamped}dB]';
  }

  /// Infers a [MediaSourceScheme] from a raw URI when adapting legacy string
  /// callers (`IMediaEngine.open` / `AudioExtractor.extractClip`).
  static MediaSourceScheme inferScheme(String uri) {
    final lower = uri.trim().toLowerCase();
    if (lower.startsWith('asset:///') || lower.startsWith('assets/')) {
      return MediaSourceScheme.asset;
    }
    if (lower.startsWith('smb://')) {
      return MediaSourceScheme.smb;
    }
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return MediaSourceScheme.webdav;
    }
    return MediaSourceScheme.local;
  }
}
