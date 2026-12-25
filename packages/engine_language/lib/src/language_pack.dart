import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

import 'study_language_pack.dart';

/// Single proficiency scale entry mapped to an internal [CefrLevel] step.
@immutable
final class LanguageLevelEntry {
  const LanguageLevelEntry({
    required this.cefrLevel,
    required this.displayLabel,
    required this.descriptorZh,
  });

  final CefrLevel cefrLevel;

  /// Scale label owned by the language itself (e.g. `N5`, `HSK1`, `TOPIK 1`, `A1`).
  final String displayLabel;

  /// Concise Chinese description for ladder/picker presentation.
  final String descriptorZh;
}

/// Pure-Dart audio or subtitle track candidate inspected by base language packs
/// during D10 / D12 automatic selection.
@immutable
final class MediaTrackCandidate {
  const MediaTrackCandidate({
    required this.id,
    required this.label,
    this.languageTag,
    this.isDefault = false,
  });

  final String id;
  final String label;
  final String? languageTag;
  final bool isDefault;
}

/// Pure-Dart base language pack definition for Stage 2.95 (D11).
///
/// Carries only language metadata, starting level, own-scale labels, and
/// audio/subtitle matching rules. Runtime semantic availability (word glosses,
/// difficulty filters, sense resolution) is separately gated by installed
/// resource packs.
@immutable
final class BaseLanguagePack implements StudyLanguagePack {
  const BaseLanguagePack({
    required this.code,
    required this.displayNameZh,
    required this.nativeName,
    required this.levels,
    required this.hasSemanticSupport,
    required this.audioTagAliases,
    required this.subtitleTagAliases,
    this.dictationTokenizerMode = DictationTokenizerMode.whitespace,
    this.semanticUnavailableNoticeZh =
        '当前学习语种离线语义能力暂不可用，不影响基本听写、设置与引导',
  });

  @override
  final String code;
  @override
  final String displayNameZh;
  @override
  final String nativeName;
  final List<LanguageLevelEntry> levels;

  /// Indicates whether a semantic extension pack tier exists for this language
  /// in Stage 2.95 (`true` only for English; runtime availability still checks
  /// installed resource pack verification).
  final bool hasSemanticSupport;

  final Set<String> audioTagAliases;
  final Set<String> subtitleTagAliases;
  final DictationTokenizerMode dictationTokenizerMode;
  final String semanticUnavailableNoticeZh;

  @override
  String normalizeForLooseGrading(String token) =>
      DictationTokenizerEngine.normalizeForLooseGrading(
        token,
        mode: dictationTokenizerMode,
      );

  @override
  bool isWordMatchLoose(String typed, String expected) =>
      DictationTokenizerEngine.isWordMatchLoose(
        typed,
        expected,
        mode: dictationTokenizerMode,
      );

  @override
  List<DictationToken> tokenizeSentence(String sentence) =>
      DictationTokenizerEngine.tokenizeSentence(
        sentence,
        mode: dictationTokenizerMode,
      );

  /// Lowest proficiency entry on this language's own scale (D3).
  LanguageLevelEntry get startingLevel => levels.first;

  /// Returns true when [rawTag] matches any alias in [aliases].
  ///
  /// Unknown / empty / `und` tags always return `false`.
  bool _matchesTag(String? rawTag, Set<String> aliases) {
    if (rawTag == null) return false;
    final normalized = rawTag.trim().toLowerCase().replaceAll('_', '-');
    if (normalized.isEmpty || normalized == 'und' || normalized == 'unknown') {
      return false;
    }
    if (aliases.contains(normalized)) return true;
    final primary = normalized.split('-').first;
    if (primary.isEmpty || primary == 'und') return false;
    return aliases.contains(primary);
  }

  /// Whether [rawTag] matches this pack's audio-track language rules.
  bool matchesAudioTag(String? rawTag) => _matchesTag(rawTag, audioTagAliases);

  /// Whether [rawTag] matches this pack's subtitle-track language rules.
  bool matchesSubtitleTag(String? rawTag) =>
      _matchesTag(rawTag, subtitleTagAliases);

  /// Selects the initial audio track per D10:
  /// 1. Among tracks matching this language, prefer `isDefault == true`.
  /// 2. Otherwise pick the first matching track.
  /// 3. If none match, fall back to the container default track (else first).
  MediaTrackCandidate? matchAudioTrack(List<MediaTrackCandidate> tracks) {
    if (tracks.isEmpty) return null;
    final matched = tracks
        .where((t) => matchesAudioTag(t.languageTag))
        .toList(growable: false);
    if (matched.isNotEmpty) {
      for (final track in matched) {
        if (track.isDefault) return track;
      }
      return matched.first;
    }
    for (final track in tracks) {
      if (track.isDefault) return track;
    }
    return tracks.first;
  }

  /// Selects the initial primary subtitle track per D12:
  /// 1. Among tracks with evidenced matching language metadata, prefer
  ///    `isDefault == true`, else first match.
  /// 2. When none match (including `und`), return `null` without guessing.
  MediaTrackCandidate? matchPrimarySubtitle(List<MediaTrackCandidate> tracks) {
    if (tracks.isEmpty) return null;
    final matched = tracks
        .where((t) => matchesSubtitleTag(t.languageTag))
        .toList(growable: false);
    if (matched.isEmpty) return null;
    for (final track in matched) {
      if (track.isDefault) return track;
    }
    return matched.first;
  }

  /// Returns ONLY this language's own scale label for [cefrCode] (never double
  /// tags like `A1 · N5` and never descriptors like `A1 入门`).
  String displayLabelForCefr(String? cefrCode) {
    final normalized = cefrCode?.trim().toUpperCase();
    for (final entry in levels) {
      if (entry.cefrLevel.label == normalized) {
        return entry.displayLabel;
      }
    }
    return startingLevel.displayLabel;
  }

  /// Returns the [LanguageLevelEntry] matching [raw] as either an own-scale
  /// label (`N5`, `HSK1`, `TOPIK 1`, whitespace/case-insensitive) or CEFR code
  /// (`A1`..`C2`). Falls back to [startingLevel] when unrecognized.
  LanguageLevelEntry parseLevel(String? raw) {
    final normalized = _compactLevelKey(raw);
    if (normalized.isEmpty) return startingLevel;
    for (final entry in levels) {
      if (_compactLevelKey(entry.displayLabel) == normalized ||
          _compactLevelKey(entry.cefrLevel.label) == normalized) {
        return entry;
      }
    }
    return startingLevel;
  }

  /// Convenience mapping from [raw] to [CefrLevel] defaulting to [CefrLevel.a1].
  CefrLevel toCefrLevel(String? raw) => parseLevel(raw).cefrLevel;

  static String _compactLevelKey(String? raw) {
    if (raw == null) return '';
    return raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  }
}

/// Canonical registry of the five Stage 2.95 base language packs (`en`/`es`/`ja`/`zh`/`ko`).
abstract final class BaseLanguagePacks {
  static const List<LanguageLevelEntry> _cefrLevels = <LanguageLevelEntry>[
    LanguageLevelEntry(cefrLevel: CefrLevel.a1, displayLabel: 'A1', descriptorZh: '入门'),
    LanguageLevelEntry(cefrLevel: CefrLevel.a2, displayLabel: 'A2', descriptorZh: '初级'),
    LanguageLevelEntry(cefrLevel: CefrLevel.b1, displayLabel: 'B1', descriptorZh: '中级'),
    LanguageLevelEntry(cefrLevel: CefrLevel.b2, displayLabel: 'B2', descriptorZh: '中高级'),
    LanguageLevelEntry(cefrLevel: CefrLevel.c1, displayLabel: 'C1', descriptorZh: '高级'),
    LanguageLevelEntry(cefrLevel: CefrLevel.c2, displayLabel: 'C2', descriptorZh: '精通'),
  ];

  static const BaseLanguagePack en = BaseLanguagePack(
    code: 'en',
    displayNameZh: '英语',
    nativeName: 'English',
    levels: _cefrLevels,
    hasSemanticSupport: true,
    audioTagAliases: <String>{'en', 'eng', 'english'},
    subtitleTagAliases: <String>{'en', 'eng', 'english'},
    dictationTokenizerMode: DictationTokenizerMode.english,
  );

  static const BaseLanguagePack es = BaseLanguagePack(
    code: 'es',
    displayNameZh: '西班牙语',
    nativeName: 'Español',
    levels: _cefrLevels,
    hasSemanticSupport: false,
    audioTagAliases: <String>{'es', 'spa', 'espanol', 'spanish'},
    subtitleTagAliases: <String>{'es', 'spa', 'espanol', 'spanish'},
    dictationTokenizerMode: DictationTokenizerMode.spanish,
  );

  static const BaseLanguagePack ja = BaseLanguagePack(
    code: 'ja',
    displayNameZh: '日语',
    nativeName: '日本語',
    levels: <LanguageLevelEntry>[
      LanguageLevelEntry(cefrLevel: CefrLevel.a1, displayLabel: 'N5', descriptorZh: '入门'),
      LanguageLevelEntry(cefrLevel: CefrLevel.a2, displayLabel: 'N4', descriptorZh: '初级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.b1, displayLabel: 'N3', descriptorZh: '中级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.b2, displayLabel: 'N2', descriptorZh: '中高级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.c1, displayLabel: 'N1', descriptorZh: '高级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.c2, displayLabel: 'N1+', descriptorZh: '精通'),
    ],
    hasSemanticSupport: false,
    audioTagAliases: <String>{'ja', 'jpn', 'japanese'},
    subtitleTagAliases: <String>{'ja', 'jpn', 'japanese'},
    dictationTokenizerMode: DictationTokenizerMode.japanese,
  );

  static const BaseLanguagePack zh = BaseLanguagePack(
    code: 'zh',
    displayNameZh: '中文',
    nativeName: '中文',
    levels: <LanguageLevelEntry>[
      LanguageLevelEntry(cefrLevel: CefrLevel.a1, displayLabel: 'HSK1', descriptorZh: '入门'),
      LanguageLevelEntry(cefrLevel: CefrLevel.a2, displayLabel: 'HSK2', descriptorZh: '初级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.b1, displayLabel: 'HSK3-4', descriptorZh: '中级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.b2, displayLabel: 'HSK5', descriptorZh: '中高级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.c1, displayLabel: 'HSK6', descriptorZh: '高级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.c2, displayLabel: 'HSK7-9', descriptorZh: '精通'),
    ],
    hasSemanticSupport: false,
    audioTagAliases: <String>{
      'zh',
      'zho',
      'chi',
      'cmn',
      'yue',
      'chs',
      'cht',
      'chinese',
      'zh-cn',
      'zh-tw',
      'zh-hk',
      'zh-hans',
      'zh-hant',
    },
    subtitleTagAliases: <String>{
      'zh',
      'zho',
      'chi',
      'cmn',
      'yue',
      'chs',
      'cht',
      'chinese',
      'zh-cn',
      'zh-tw',
      'zh-hk',
      'zh-hans',
      'zh-hant',
    },
    dictationTokenizerMode: DictationTokenizerMode.chinese,
  );

  static const BaseLanguagePack ko = BaseLanguagePack(
    code: 'ko',
    displayNameZh: '韩语',
    nativeName: '한국어',
    levels: <LanguageLevelEntry>[
      LanguageLevelEntry(cefrLevel: CefrLevel.a1, displayLabel: 'TOPIK 1', descriptorZh: '入门'),
      LanguageLevelEntry(cefrLevel: CefrLevel.a2, displayLabel: 'TOPIK 2', descriptorZh: '初级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.b1, displayLabel: 'TOPIK 3', descriptorZh: '中级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.b2, displayLabel: 'TOPIK 4', descriptorZh: '中高级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.c1, displayLabel: 'TOPIK 5', descriptorZh: '高级'),
      LanguageLevelEntry(cefrLevel: CefrLevel.c2, displayLabel: 'TOPIK 6', descriptorZh: '精通'),
    ],
    hasSemanticSupport: false,
    audioTagAliases: <String>{'ko', 'kor', 'korean'},
    subtitleTagAliases: <String>{'ko', 'kor', 'korean'},
    dictationTokenizerMode: DictationTokenizerMode.korean,
  );

  /// Ordered list of the five supported base study languages.
  static const List<BaseLanguagePack> all = <BaseLanguagePack>[
    en,
    es,
    ja,
    zh,
    ko,
  ];

  /// Looks up a base pack by canonical language code (case-insensitive).
  static BaseLanguagePack? byCode(String? code) {
    final normalized = code?.trim().toLowerCase().replaceAll('_', '-');
    if (normalized == null || normalized.isEmpty) return null;
    for (final pack in all) {
      if (pack.code == normalized) return pack;
    }
    final primary = normalized.split('-').first;
    for (final pack in all) {
      if (pack.code == primary) return pack;
    }
    return null;
  }

  /// Looks up a base pack by [code], falling back to [en] only when unknown.
  static BaseLanguagePack requireByCode(String? code) => byCode(code) ?? en;

  /// Converts a [BaseLanguagePack] into a UI-safe [LanguagePackSummary].
  static LanguagePackSummary toSummary(BaseLanguagePack pack) =>
      LanguagePackSummary(
        code: pack.code,
        displayNameZh: pack.displayNameZh,
        nativeName: pack.nativeName,
        levels: pack.levels
            .map(
              (l) => LanguageLevelSummary(
                cefrLevel: l.cefrLevel,
                displayLabel: l.displayLabel,
                descriptorZh: l.descriptorZh,
              ),
            )
            .toList(growable: false),
        hasSemanticSupport: pack.hasSemanticSupport,
        semanticUnavailableNoticeZh: pack.semanticUnavailableNoticeZh,
      );

  /// Chinese display name for [code], falling back to `英语`.
  static String displayNameFor(String? code) =>
      byCode(code)?.displayNameZh ?? en.displayNameZh;

  /// Infers a canonical base language tag strictly from filename suffix evidence
  /// (e.g. `Movie.en.srt` -> `'en'`, `Doc.zh-CN.ass` -> `'zh'`).
  ///
  /// Returns `'und'` whenever no known base language tag is present; never
  /// guesses `'en'` or `'zh'`.
  static String inferKnownLanguageTagFromFileName(String fileName) {
    final baseName = fileName.split(RegExp(r'[\\/]')).last;
    final lastDot = baseName.lastIndexOf('.');
    if (lastDot <= 0) return 'und';
    final stem = baseName.substring(0, lastDot);
    final suffixDot = stem.lastIndexOf('.');
    if (suffixDot < 0 || suffixDot + 1 >= stem.length) return 'und';
    final candidate = stem.substring(suffixDot + 1).trim();
    if (candidate.isEmpty) return 'und';
    for (final pack in all) {
      if (pack.matchesSubtitleTag(candidate)) {
        return pack.code;
      }
    }
    return 'und';
  }
}
