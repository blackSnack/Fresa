import 'dart:convert';
import 'dart:math' as math;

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

  /// Upper bound for `libmpv`'s `volume` property (`250%` ≈ `+23.88 dB` on
  /// mpv's cubic curve), covering [AudioTrackConfig.maxGainDb] (`+20 dB`).
  static const String playbackVolumeMax = '250';

  /// Converts integer decibels into `libmpv`'s cubic `volume` percentage
  /// (`linear = (volume / 100)^3`, so `volume = 100 * 10^(gainDb / 60)`).
  ///
  /// Stock prebuilt `media_kit` `libmpv` builds omit FFmpeg's `volume`,
  /// `alimiter`, and `aresample` filters, so live playback applies per-track
  /// gain through native `volume` (with `volume-max` set to
  /// [playbackVolumeMax]) instead of `lavfi`.
  static String buildPlaybackVolumePercent(int gainDb) {
    final clamped = AudioTrackConfig.clampGainDb(gainDb);
    if (clamped == 0) return '100';
    final volume = 100.0 * math.pow(10.0, clamped / 60.0);
    return volume.toStringAsFixed(4);
  }

  /// Returns the `libmpv` `af` filter chain for live playback.
  ///
  /// Always returns `''` because stock prebuilt `media_kit` `libmpv` builds
  /// omit FFmpeg's `volume`, `alimiter`, and `aresample` filters; sending
  /// `lavfi=[volume=...]` triggers `AVFilterGraph` errors and disables the
  /// audio stream. Live gain uses [buildPlaybackVolumePercent] (note: stock
  /// prebuilt `libmpv` lacks a dynamic live limiter, so hot peaks clamp at
  /// `<= 1.0` in mpv's mixer; soft-knee `0.95` peak limiting runs in native
  /// clip/PCM extraction inside `media_extractor_core.cpp`).
  static String buildAudioFilterChain({
    required int gainDb,
    bool preventClipping = true,
  }) =>
      '';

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
