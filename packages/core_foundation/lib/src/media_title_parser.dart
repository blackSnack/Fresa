/// Structured result produced by [MediaTitleParser] for shared use across
/// subtitle search and cover scraping.
final class ParsedMediaQuery {
  const ParsedMediaQuery({
    required this.raw,
    required this.cleanedTitle,
    this.fallbackQueries = const <String>[],
    this.year,
    this.season,
    this.episode,
  });

  final String raw;
  final String cleanedTitle;
  final List<String> fallbackQueries;
  final int? year;
  final int? season;
  final int? episode;

  /// All unique search terms ordered from most specific to broadest.
  List<String> get rankedQueries {
    final out = <String>[];
    final seen = <String>{};
    void add(String value) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return;
      if (seen.add(trimmed.toLowerCase())) {
        out.add(trimmed);
      }
    }

    add(cleanedTitle);
    for (final q in fallbackQueries) {
      add(q);
    }
    return List<String>.unmodifiable(out);
  }
}

/// Cleans release-tagged media filenames and series titles into structured
/// search queries with season/episode/year extraction.
final class MediaTitleParser {
  const MediaTitleParser._();

  static final RegExp _fileExt = RegExp(
    r'\.(mp4|mkv|mov|webm|avi|m4v|ts|flv|mp3|m4a|flac|wav|ogg|opus|m3u8|srt|ass|ssa|vtt)$',
    caseSensitive: false,
  );
  static final RegExp _brackets = RegExp(r'\[[^\]]*\]|\([^)]*\)|【[^】]*】');
  static final RegExp _sXeY = RegExp(
    r'\bS(\d{1,2})\s*[-_.]?\s*E(\d{1,3})\b',
    caseSensitive: false,
  );
  static final RegExp _xFormat = RegExp(r'\b(\d{1,2})x(\d{1,3})\b', caseSensitive: false);
  static final RegExp _seasonOnly = RegExp(
    r'(?:\b(?:season|s)\s*(\d{1,2})\b|第\s*(\d{1,2})\s*季)',
    caseSensitive: false,
  );
  static final RegExp _episodeOnly = RegExp(
    r'(?:\b(?:episode|ep?)\s*(\d{1,3})\b|第\s*(\d{1,3})\s*[集话])',
    caseSensitive: false,
  );
  static final RegExp _seasonEpMarker = RegExp(
    r'(?:\b(?:s\d{1,2}\s*[-_.]?\s*e\d{1,3}|\d{1,2}x\d{1,3}|s\d{1,2}|e\d{1,3}|ep?\s*\d{1,3}|season\s*\d{1,2}|episode\s*\d{1,3})\b|第\s*\d+\s*[季集话])',
    caseSensitive: false,
  );
  static final RegExp _trailingSeason = RegExp(
    r'[-_\s.]*(?:s\d{1,2}|season\s*\d{1,2}|第\s*\d+\s*季)$',
    caseSensitive: false,
  );
  static final RegExp _releaseNoise = RegExp(
    r'\b(?:2160p|1080p|720p|480p|360p|4k|uhd|hdr|hdr10|dv|bluray|blu-ray|bdrip|brrip|web-dl|webdl|webrip|hdtv|dvdrip|remux|x264|x265|h264|h265|hevc|av1|10bit|8bit|aac|ac3|eac3|ddp\d*(?:\.\d+)?|dts|truehd|atmos|flac|mp3|chs|cht|eng|sub|subs|dual|multi)\b.*$',
    caseSensitive: false,
  );
  static final RegExp _yearToken = RegExp(r'\b((?:19|20)\d{2})\b');
  static final RegExp _regionSuffix =
      RegExp(r'\s+(?:US|UK|AU|CA|CN|JP|KR)$', caseSensitive: false);
  static final RegExp _separators = RegExp(r'[._\-]+');
  static final RegExp _nonWordNoise = RegExp(r'[£€¥@#\$%^&*+=|~`]+');
  static final RegExp _multiSpace = RegExp(r'\s+');

  /// Parses [rawTitle] (plus an optional [fallbackTitle], e.g. episode filename)
  /// into cleaned queries and structured season/episode/year metadata.
  static ParsedMediaQuery parse(
    String rawTitle, {
    String? fallbackTitle,
  }) {
    final trimmedRaw = rawTitle.trim();
    final combinedForMeta = <String>[
      trimmedRaw,
      if (fallbackTitle != null && fallbackTitle.trim().isNotEmpty)
        fallbackTitle.trim(),
    ].join(' ');

    int? season;
    int? episode;

    final sXeYMatch = _sXeY.firstMatch(combinedForMeta);
    if (sXeYMatch != null) {
      season = int.tryParse(sXeYMatch.group(1)!);
      episode = int.tryParse(sXeYMatch.group(2)!);
    } else {
      final xMatch = _xFormat.firstMatch(combinedForMeta);
      if (xMatch != null) {
        season = int.tryParse(xMatch.group(1)!);
        episode = int.tryParse(xMatch.group(2)!);
      } else {
        final sMatch = _seasonOnly.firstMatch(combinedForMeta);
        if (sMatch != null) {
          season = int.tryParse(sMatch.group(1) ?? sMatch.group(2) ?? '');
        }
        final eMatch = _episodeOnly.firstMatch(combinedForMeta);
        if (eMatch != null) {
          episode = int.tryParse(eMatch.group(1) ?? eMatch.group(2) ?? '');
        }
      }
    }

    int? year;
    final yearMatches = _yearToken.allMatches(combinedForMeta);
    for (final m in yearMatches) {
      final parsedYear = int.tryParse(m.group(1)!);
      if (parsedYear != null && parsedYear >= 1920 && parsedYear <= 2035) {
        year = parsedYear;
        break;
      }
    }

    final candidates = <String>[];
    final seen = <String>{};
    void addCandidate(String raw) {
      final cleaned = raw.replaceAll(_multiSpace, ' ').trim();
      if (cleaned.length < 2) return;
      if (seen.add(cleaned.toLowerCase())) {
        candidates.add(cleaned);
      }
    }

    for (final src in <String?>[trimmedRaw, fallbackTitle]) {
      if (src == null || src.trim().isEmpty) continue;
      final base = _cleanBaseTitle(src);
      if (base.isEmpty) continue;
      addCandidate(base);
      final withoutRegion = base.replaceFirst(_regionSuffix, '').trim();
      if (withoutRegion != base && withoutRegion.length >= 2) {
        addCandidate(withoutRegion);
      }
    }

    final primary = candidates.isNotEmpty
        ? candidates.first
        : trimmedRaw.replaceFirst(_fileExt, '').replaceAll(_separators, ' ').trim();
    final fallbacks = candidates.length > 1
        ? List<String>.unmodifiable(candidates.sublist(1))
        : const <String>[];

    return ParsedMediaQuery(
      raw: trimmedRaw,
      cleanedTitle: primary,
      fallbackQueries: fallbacks,
      year: year,
      season: season,
      episode: episode,
    );
  }

  static String _cleanBaseTitle(String raw) {
    var out = raw.trim().replaceFirst(_fileExt, '');
    out = out.replaceAll(_brackets, ' ');
    out = out.replaceAll(_separators, ' ');
    out = out.replaceFirst(_trailingSeason, '');
    final epMatch = _seasonEpMarker.firstMatch(out);
    if (epMatch != null && epMatch.start >= 2) {
      out = out.substring(0, epMatch.start);
    }
    final noiseMatch = _releaseNoise.firstMatch(out);
    if (noiseMatch != null && noiseMatch.start >= 2) {
      out = out.substring(0, noiseMatch.start);
    }
    final yearMatch = _yearToken.firstMatch(out);
    if (yearMatch != null && yearMatch.start >= 2) {
      out = out.substring(0, yearMatch.start);
    }
    out = out.replaceAll(_nonWordNoise, ' ');
    out = out.replaceAll(_multiSpace, ' ').trim();
    return out;
  }
}
