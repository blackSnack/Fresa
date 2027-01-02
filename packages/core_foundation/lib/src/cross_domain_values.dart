import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'subtitle_vocabulary.dart' show SubtitleSlot;

/// Supported CEFR proficiency levels ordered from beginner (A1) to mastery (C2).
enum CefrLevel {
  a1(1, 'A1', '入门'),
  a2(2, 'A2', '初级'),
  b1(3, 'B1', '中级'),
  b2(4, 'B2', '中高级'),
  c1(5, 'C1', '高级'),
  c2(6, 'C2', '精通');

  const CefrLevel(this.rank, this.label, this.descriptorZh);

  final int rank;
  final String label;
  final String descriptorZh;

  static CefrLevel parse(String? raw, {CefrLevel fallback = CefrLevel.b1}) {
    final upper = raw?.trim().toUpperCase();
    for (final value in CefrLevel.values) {
      if (value.label == upper) return value;
    }
    return fallback;
  }
}

/// Per-language vocabulary recognition switches stored in `app_settings`.
/// Frozen invariant: [autoAddToFlashcards] defaults to `false`.
final class VocabRecognitionPrefs {
  const VocabRecognitionPrefs({
    this.highlightUnfamiliar = true,
    this.blindRevealUnfamiliarOnly = true,
    this.autoAddToFlashcards = false,
  });

  const VocabRecognitionPrefs.defaults()
      : highlightUnfamiliar = true,
        blindRevealUnfamiliarOnly = true,
        autoAddToFlashcards = false;

  final bool highlightUnfamiliar;
  final bool blindRevealUnfamiliarOnly;
  final bool autoAddToFlashcards;

  VocabRecognitionPrefs copyWith({
    bool? highlightUnfamiliar,
    bool? blindRevealUnfamiliarOnly,
    bool? autoAddToFlashcards,
  }) {
    return VocabRecognitionPrefs(
      highlightUnfamiliar: highlightUnfamiliar ?? this.highlightUnfamiliar,
      blindRevealUnfamiliarOnly:
          blindRevealUnfamiliarOnly ?? this.blindRevealUnfamiliarOnly,
      autoAddToFlashcards: autoAddToFlashcards ?? this.autoAddToFlashcards,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'highlightUnfamiliar': highlightUnfamiliar,
        'blindRevealUnfamiliarOnly': blindRevealUnfamiliarOnly,
        'autoAddToFlashcards': autoAddToFlashcards,
      };

  factory VocabRecognitionPrefs.fromJson(Map<String, dynamic> json) {
    return VocabRecognitionPrefs(
      highlightUnfamiliar: json['highlightUnfamiliar'] as bool? ?? true,
      blindRevealUnfamiliarOnly:
          json['blindRevealUnfamiliarOnly'] as bool? ?? true,
      autoAddToFlashcards: json['autoAddToFlashcards'] as bool? ?? false,
    );
  }
}

/// Offline core dictionary entry value object shared across language port and UI.
@immutable
final class DictEntry {
  const DictEntry({
    required this.lemma,
    required this.cefr,
    required this.ipaUk,
    required this.ipaUs,
    required this.pos,
    required this.meaningZh,
    required this.meaningEn,
    this.example = '',
    this.hasAuthoritativeCefr = true,
  });

  final String lemma;
  final CefrLevel cefr;
  final String ipaUk;
  final String ipaUs;
  final String pos;
  final String meaningZh;
  final String meaningEn;
  final String example;

  /// Whether [cefr] comes from an authoritative reference level rather than a
  /// fallback placeholder for an unrated headword.
  final bool hasAuthoritativeCefr;
}

/// Token emitted by cue analysis preserving raw surface spelling.
@immutable
final class AnalyzedToken {
  const AnalyzedToken({
    required this.surface,
    required this.normalized,
    required this.lemma,
    required this.isWord,
    required this.isUnfamiliar,
    this.cefr,
  });

  final String surface;
  final String normalized;
  final String lemma;
  final bool isWord;
  final bool isUnfamiliar;
  final CefrLevel? cefr;
}

/// Supported English TTS accent variants (`UK` / `US`).
enum PronunciationAccent {
  uk('en-GB'),
  us('en-US');

  const PronunciationAccent(this.localeTag);

  final String localeTag;
}

/// Pure-Dart language proficiency scale entry shared with presentation layers.
@immutable
final class LanguageLevelSummary {
  const LanguageLevelSummary({
    required this.cefrLevel,
    required this.displayLabel,
    required this.descriptorZh,
  });

  final CefrLevel cefrLevel;
  final String displayLabel;
  final String descriptorZh;
}

/// UI-safe immutable descriptor of a registered base language pack.
@immutable
final class LanguagePackSummary {
  const LanguagePackSummary({
    required this.code,
    required this.displayNameZh,
    required this.nativeName,
    required this.levels,
    required this.hasSemanticSupport,
    this.semanticUnavailableNoticeZh =
        '当前学习语种离线语义能力暂不可用，不影响基本听写、设置与引导',
  });

  final String code;
  final String displayNameZh;
  final String nativeName;
  final List<LanguageLevelSummary> levels;
  final bool hasSemanticSupport;
  final String semanticUnavailableNoticeZh;

  LanguageLevelSummary get startingLevel => levels.first;

  String displayLabelForCefr(String? cefrCode) {
    final normalized = cefrCode?.trim().toUpperCase();
    for (final entry in levels) {
      if (entry.cefrLevel.label == normalized) {
        return entry.displayLabel;
      }
    }
    return startingLevel.displayLabel;
  }

  LanguageLevelSummary parseLevel(String? raw) {
    final normalized = (raw ?? '').trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    if (normalized.isEmpty) return startingLevel;
    for (final entry in levels) {
      final labelKey = entry.displayLabel.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
      if (labelKey == normalized || entry.cefrLevel.label == normalized) {
        return entry;
      }
    }
    return startingLevel;
  }

  CefrLevel toCefrLevel(String? raw) => parseLevel(raw).cefrLevel;
}

/// Algorithm-agnostic binary review rating matching `review_logs.rating`.
enum ReviewRating {
  forgot(1),
  easy(3);

  const ReviewRating(this.value);

  final int value;
}

/// Match status between a bound primary subtitle language and its owning study
/// library (D12–D14).
enum SubtitleLanguageMatchStatus {
  matched,
  mismatch,
  unknown,
}

/// Subtitle source provenance stored in `subtitle_bindings.origin_type`.
enum SubtitleOriginType {
  embedded('embedded'),
  localFile('local_file'),
  onlineDl('online_dl'),
  aiAsr('ai_asr'),
  aiTranslate('ai_translate');

  const SubtitleOriginType(this.dbValue);
  final String dbValue;
}

/// Single normalized subtitle cue value object shared across subtitle port and UI.
final class ParsedSubtitleCue {
  const ParsedSubtitleCue({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.translation = '',
  });

  final int index;
  final int startMs;
  final int endMs;
  final String text;
  final String translation;

  ParsedSubtitleCue copyWith({
    int? index,
    int? startMs,
    int? endMs,
    String? text,
    String? translation,
  }) {
    return ParsedSubtitleCue(
      index: index ?? this.index,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      text: text ?? this.text,
      translation: translation ?? this.translation,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'startMs': startMs,
        'endMs': endMs,
        'text': text,
        'translation': translation,
      };

  factory ParsedSubtitleCue.fromJson(Map<String, dynamic> json) {
    return ParsedSubtitleCue(
      index: (json['index'] as num).toInt(),
      startMs: (json['startMs'] as num).toInt(),
      endMs: (json['endMs'] as num).toInt(),
      text: json['text'] as String? ?? '',
      translation: json['translation'] as String? ?? '',
    );
  }
}

/// Stored subtitle candidate attached to a specific media slot.
final class SubtitleTrackCandidate {
  const SubtitleTrackCandidate({
    required this.id,
    required this.slot,
    required this.originType,
    required this.label,
    required this.languageCode,
    required this.fileBlobHash,
    required this.addedAtMs,
    this.isActive = false,
  });

  final String id;
  final SubtitleSlot slot;
  final SubtitleOriginType originType;
  final String label;
  final String languageCode;
  final String fileBlobHash;
  final int addedAtMs;
  final bool isActive;

  SubtitleTrackCandidate copyWith({
    String? label,
    String? languageCode,
    bool? isActive,
  }) {
    return SubtitleTrackCandidate(
      id: id,
      slot: slot,
      originType: originType,
      label: label ?? this.label,
      languageCode: languageCode ?? this.languageCode,
      fileBlobHash: fileBlobHash,
      addedAtMs: addedAtMs,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'slot': slot.dbValue,
        'originType': originType.dbValue,
        'label': label,
        'languageCode': languageCode,
        'fileBlobHash': fileBlobHash,
        'addedAtMs': addedAtMs,
      };

  factory SubtitleTrackCandidate.fromJson(
    Map<String, dynamic> json, {
    bool isActive = false,
  }) {
    final slotDb = json['slot'] as String? ?? SubtitleSlot.primaryTarget.dbValue;
    final originDb =
        json['originType'] as String? ?? SubtitleOriginType.localFile.dbValue;
    return SubtitleTrackCandidate(
      id: json['id'] as String? ?? '',
      slot: SubtitleSlot.values.firstWhere(
        (s) => s.dbValue == slotDb,
        orElse: () => SubtitleSlot.primaryTarget,
      ),
      originType: SubtitleOriginType.values.firstWhere(
        (o) => o.dbValue == originDb,
        orElse: () => SubtitleOriginType.localFile,
      ),
      label: json['label'] as String? ?? '已导入字幕',
      languageCode: json['languageCode'] as String? ?? 'und',
      fileBlobHash: json['fileBlobHash'] as String? ?? '',
      addedAtMs: (json['addedAtMs'] as num?)?.toInt() ?? 0,
      isActive: isActive,
    );
  }
}

/// Persisted subtitle track snapshot shared across player UI and subtitle port.
final class AlignedSubtitleTrack {
  const AlignedSubtitleTrack({
    required this.mediaId,
    required this.cues,
    this.primaryBindingId,
    this.primaryLanguageCode,
    this.primaryOriginType,
    this.primaryOffsetMs = 0,
    this.primarySegmentCount = 1,
    this.primaryScale = 1.0,
    this.primaryRawCues = const <ParsedSubtitleCue>[],
    this.secondaryBindingId,
    this.secondaryLanguageCode,
    this.secondaryOriginType,
    this.secondaryOffsetMs = 0,
    this.secondarySegmentCount = 1,
    this.secondaryScale = 1.0,
    this.secondaryRawCues = const <ParsedSubtitleCue>[],
  });

  final String mediaId;
  final List<ParsedSubtitleCue> cues;
  final String? primaryBindingId;
  final String? primaryLanguageCode;
  final String? primaryOriginType;
  final int primaryOffsetMs;
  final int primarySegmentCount;
  final double primaryScale;
  final List<ParsedSubtitleCue> primaryRawCues;
  final String? secondaryBindingId;
  final String? secondaryLanguageCode;
  final String? secondaryOriginType;
  final int secondaryOffsetMs;
  final int secondarySegmentCount;
  final double secondaryScale;
  final List<ParsedSubtitleCue> secondaryRawCues;
}

/// Supported remote virtual file system / feed protocols.
enum VfsProtocol {
  webdav('webdav'),
  rss('rss'),
  smb('smb');

  const VfsProtocol(this.dbValue);
  final String dbValue;

  static VfsProtocol? parse(String raw) {
    final lower = raw.trim().toLowerCase();
    for (final v in values) {
      if (v.dbValue == lower) return v;
    }
    return null;
  }
}

/// Decrypted connection credentials. [toString] strictly redacts secrets.
final class VfsCredentials {
  const VfsCredentials({
    required this.username,
    required this.password,
  });

  final String username;
  final String password;

  String toBasicAuthHeader() =>
      'Basic ${base64Encode(utf8.encode('$username:$password'))}';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'username': username,
        'password': password,
      };

  factory VfsCredentials.fromJson(Map<String, dynamic> json) {
    return VfsCredentials(
      username: json['username'] as String? ?? '',
      password: json['password'] as String? ?? '',
    );
  }

  @override
  String toString() =>
      'VfsCredentials(username: $username, password: [REDACTED])';
}

/// UI-safe saved remote connection metadata excluding ciphertext/secrets.
final class VfsConnectionConfig {
  const VfsConnectionConfig({
    required this.id,
    required this.protocol,
    required this.name,
    required this.endpointUrl,
    required this.updatedAt,
    this.lastBrowseDir,
    this.hasCredentials = false,
  });

  final String id;
  final VfsProtocol protocol;
  final String name;
  final String endpointUrl;
  final String? lastBrowseDir;
  final int updatedAt;
  final bool hasCredentials;
}

/// Single file or directory entry returned by a VFS source.
final class VfsEntry {
  const VfsEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    this.sizeBytes,
    this.modifiedAt,
    this.contentType,
    this.etag,
    this.downloadUri,
  });

  final String path;
  final String name;
  final bool isDirectory;
  final int? sizeBytes;
  final DateTime? modifiedAt;
  final String? contentType;
  final String? etag;
  final Uri? downloadUri;
}

/// Contiguous byte window read from a remote VFS file.
final class VfsByteSlice {
  const VfsByteSlice({
    required this.offset,
    required this.bytes,
    this.totalSize,
    this.etag,
  });

  final int offset;
  final Uint8List bytes;
  final int? totalSize;
  final String? etag;
}

/// Active Bluetooth / microphone audio routing profile.
enum AudioRouteMode {
  playbackA2dp('A2DP 高音质立体声'),
  shadowingAntiHfp('防降质跟读（A2DP + 内置麦）'),
  handsFreeCall('蓝牙通话模式 (HFP)');

  const AudioRouteMode(this.label);
  final String label;
}

/// Hardware audio endpoint metadata surfaced on iOS AVAudioSession & Windows WASAPI.
final class AudioDeviceInfo {
  const AudioDeviceInfo({
    required this.id,
    required this.name,
    required this.isInput,
    this.isBluetooth = false,
    this.isHandsFree = false,
    this.isBuiltIn = false,
    this.isDefault = false,
  });

  final String id;
  final String name;
  final bool isInput;
  final bool isBluetooth;
  final bool isHandsFree;
  final bool isBuiltIn;
  final bool isDefault;
}

/// Snapshot of current input/output devices and Anti-HFP protection status.
final class AudioRouteState {
  const AudioRouteState({
    required this.mode,
    required this.isHfpProtected,
    required this.isBluetoothOutput,
    required this.inputDeviceName,
    required this.outputDeviceName,
    this.inputDeviceId,
    this.outputDeviceId,
    this.hasHfpWarning = false,
  });

  static const AudioRouteState defaultPlayback = AudioRouteState(
    mode: AudioRouteMode.playbackA2dp,
    isHfpProtected: true,
    isBluetoothOutput: false,
    inputDeviceName: 'Built-in Microphone',
    outputDeviceName: 'System Default Output',
  );

  final AudioRouteMode mode;
  final bool isHfpProtected;
  final bool isBluetoothOutput;
  final String inputDeviceName;
  final String outputDeviceName;
  final String? inputDeviceId;
  final String? outputDeviceId;
  final bool hasHfpWarning;

  AudioRouteState copyWith({
    AudioRouteMode? mode,
    bool? isHfpProtected,
    bool? isBluetoothOutput,
    String? inputDeviceName,
    String? outputDeviceName,
    String? inputDeviceId,
    String? outputDeviceId,
    bool? hasHfpWarning,
  }) {
    return AudioRouteState(
      mode: mode ?? this.mode,
      isHfpProtected: isHfpProtected ?? this.isHfpProtected,
      isBluetoothOutput: isBluetoothOutput ?? this.isBluetoothOutput,
      inputDeviceName: inputDeviceName ?? this.inputDeviceName,
      outputDeviceName: outputDeviceName ?? this.outputDeviceName,
      inputDeviceId: inputDeviceId ?? this.inputDeviceId,
      outputDeviceId: outputDeviceId ?? this.outputDeviceId,
      hasHfpWarning: hasHfpWarning ?? this.hasHfpWarning,
    );
  }
}

/// Active comparison playback target in the Shadowing Studio.
enum ShadowComparisonTarget {
  none,
  originalCue,
  selfRecording,
}

/// Configurable Echo Shadowing Studio parameters shared across settings,
/// audio engine, and player UI without cross-engine coupling.
final class ShadowingConfig {
  const ShadowingConfig({
    this.repeatCount = 1,
    this.echoAutoPause = false,
    this.echoPauseDurationMs = 2500,
    this.skipSilence = false,
    this.minSilenceGapMs = 1500,
    this.antiHfpEnabled = true,
    this.preferredInputDeviceId,
    this.preferredOutputDeviceId,
  });

  final int repeatCount;
  final bool echoAutoPause;
  final int echoPauseDurationMs;
  final bool skipSilence;
  final int minSilenceGapMs;
  final bool antiHfpEnabled;
  final String? preferredInputDeviceId;
  final String? preferredOutputDeviceId;

  ShadowingConfig copyWith({
    int? repeatCount,
    bool? echoAutoPause,
    int? echoPauseDurationMs,
    bool? skipSilence,
    int? minSilenceGapMs,
    bool? antiHfpEnabled,
    String? preferredInputDeviceId,
    String? preferredOutputDeviceId,
  }) {
    return ShadowingConfig(
      repeatCount: repeatCount ?? this.repeatCount,
      echoAutoPause: echoAutoPause ?? this.echoAutoPause,
      echoPauseDurationMs: echoPauseDurationMs ?? this.echoPauseDurationMs,
      skipSilence: skipSilence ?? this.skipSilence,
      minSilenceGapMs: minSilenceGapMs ?? this.minSilenceGapMs,
      antiHfpEnabled: antiHfpEnabled ?? this.antiHfpEnabled,
      preferredInputDeviceId:
          preferredInputDeviceId ?? this.preferredInputDeviceId,
      preferredOutputDeviceId:
          preferredOutputDeviceId ?? this.preferredOutputDeviceId,
    );
  }
}
