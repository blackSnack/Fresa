/// Identifier representing a muted dictation sound channel.
const String kDictationSfxNoneId = 'none';

/// Built-in "sentence correct" chime played when a whole sentence is typed
/// correctly, before the short pause that advances to the next question.
const String kDictationSfxCorrectAssetPath =
    'assets/sfx/system/Correct_Chime.wav';

/// Built-in soft tick played when a character is deleted from a word slot.
const String kDictationSfxDeleteAssetPath =
    'assets/sfx/system/Delete_Tick.wav';

/// Metadata descriptor for one of the 6 bundled 48 kHz PCM WAV dictation SFX sets.
final class DictationSfxSet {
  const DictationSfxSet({
    required this.id,
    required this.name,
    required this.keyAssetPath,
    required this.errorAssetPath,
    required this.keyDescription,
    required this.keyDurationMs,
    required this.errorDescription,
    required this.errorDurationMs,
  });

  final String id;
  final String name;
  final String keyAssetPath;
  final String errorAssetPath;
  final String keyDescription;
  final int keyDurationMs;
  final String errorDescription;
  final int errorDurationMs;
}

/// The six finalized dictation SFX sets bundled under `apps/echo_app/assets/sfx/`.
const List<DictationSfxSet> kDictationSfxSets = <DictationSfxSet>[
  DictationSfxSet(
    id: '01',
    name: '轻柔',
    keyAssetPath: 'assets/sfx/01/Key_01_Soft.wav',
    errorAssetPath: 'assets/sfx/01/Error_01_Soft_Fall.wav',
    keyDescription: '短而闷的轻触',
    keyDurationMs: 37,
    errorDescription: '柔和的下行双音',
    errorDurationMs: 146,
  ),
  DictationSfxSet(
    id: '02',
    name: '木质',
    keyAssetPath: 'assets/sfx/02/Key_02_Wood.wav',
    errorAssetPath: 'assets/sfx/02/Error_02_Wood_Double.wav',
    keyDescription: '干脆的木键敲击',
    keyDurationMs: 44,
    errorDescription: '两下低沉木敲',
    errorDurationMs: 169,
  ),
  DictationSfxSet(
    id: '03',
    name: '电子',
    keyAssetPath: 'assets/sfx/03/Key_03_Digital.wav',
    errorAssetPath: 'assets/sfx/03/Error_03_Digital_Fall.wav',
    keyDescription: '清脆的电子短音',
    keyDurationMs: 30,
    errorDescription: '分明的下行电子双音',
    errorDurationMs: 186,
  ),
  DictationSfxSet(
    id: '04',
    name: '纸感 / 下滑',
    keyAssetPath: 'assets/sfx/04/Key_04_Paper.wav',
    errorAssetPath: 'assets/sfx/04/Error_04_Glide_Down.wav',
    keyDescription: '极短的纸面轻点',
    keyDurationMs: 22,
    errorDescription: '单声滑向低音',
    errorDurationMs: 128,
  ),
  DictationSfxSet(
    id: '05',
    name: '软胶 / 铃音',
    keyAssetPath: 'assets/sfx/05/Key_05_Rubber.wav',
    errorAssetPath: 'assets/sfx/05/Error_05_Mellow_Chime.wav',
    keyDescription: '低沉、圆润的软胶按键',
    keyDurationMs: 48,
    errorDescription: '两声柔和铃音',
    errorDurationMs: 206,
  ),
  DictationSfxSet(
    id: '06',
    name: '机械 / 低频',
    keyAssetPath: 'assets/sfx/06/Key_06_Mechanical.wav',
    errorAssetPath: 'assets/sfx/06/Error_06_Low_Buzz.wav',
    keyDescription: '带回弹感的机械轻敲',
    keyDurationMs: 46,
    errorDescription: '低频双段嗡声',
    errorDurationMs: 188,
  ),
];

/// Persisted JSON contract under `app_settings` key `'dictation.sfx'`.
final class DictationSfxSettings {
  const DictationSfxSettings({
    this.enabled = true,
    this.volume = 80,
    this.keySfxId = '01',
    this.errorSfxId = '01',
  });

  static const String storageKey = 'dictation.sfx';

  final bool enabled;

  /// Playback volume percentage in `[0, 100]`.
  final int volume;

  /// `'01'`..`'06'` or [kDictationSfxNoneId].
  final String keySfxId;

  /// `'01'`..`'06'` or [kDictationSfxNoneId].
  final String errorSfxId;

  static DictationSfxSet? findSet(String id) {
    for (final set in kDictationSfxSets) {
      if (set.id == id) return set;
    }
    return null;
  }

  static String _normalizeSfxId(String? raw) {
    if (raw == kDictationSfxNoneId) return kDictationSfxNoneId;
    if (raw != null && findSet(raw) != null) return raw;
    return '01';
  }

  String? get keyAssetPath =>
      !enabled || keySfxId == kDictationSfxNoneId ? null : findSet(keySfxId)?.keyAssetPath;

  String? get errorAssetPath => !enabled || errorSfxId == kDictationSfxNoneId
      ? null
      : findSet(errorSfxId)?.errorAssetPath;

  String get summaryLabel {
    if (!enabled) return '已关闭';
    if (keySfxId == kDictationSfxNoneId && errorSfxId == kDictationSfxNoneId) {
      return '静音';
    }
    if (keySfxId == errorSfxId) {
      return findSet(keySfxId)?.name ?? '轻柔';
    }
    final keyName = keySfxId == kDictationSfxNoneId
        ? '静音'
        : (findSet(keySfxId)?.name ?? keySfxId);
    final errName = errorSfxId == kDictationSfxNoneId
        ? '静音'
        : (findSet(errorSfxId)?.name ?? errorSfxId);
    return '$keyName / $errName';
  }

  DictationSfxSettings copyWith({
    bool? enabled,
    int? volume,
    String? keySfxId,
    String? errorSfxId,
  }) {
    return DictationSfxSettings(
      enabled: enabled ?? this.enabled,
      volume: (volume ?? this.volume).clamp(0, 100),
      keySfxId: keySfxId != null ? _normalizeSfxId(keySfxId) : this.keySfxId,
      errorSfxId:
          errorSfxId != null ? _normalizeSfxId(errorSfxId) : this.errorSfxId,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'enabled': enabled,
        'volume': volume.clamp(0, 100),
        'keySfxId': keySfxId,
        'errorSfxId': errorSfxId,
      };

  factory DictationSfxSettings.fromJson(Map<String, dynamic> json) {
    final rawVolume = (json['volume'] as num?)?.round() ?? 80;
    return DictationSfxSettings(
      enabled: json['enabled'] as bool? ?? true,
      volume: rawVolume.clamp(0, 100),
      keySfxId: _normalizeSfxId(json['keySfxId'] as String?),
      errorSfxId: _normalizeSfxId(json['errorSfxId'] as String?),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DictationSfxSettings &&
        other.enabled == enabled &&
        other.volume == volume &&
        other.keySfxId == keySfxId &&
        other.errorSfxId == errorSfxId;
  }

  @override
  int get hashCode => Object.hash(enabled, volume, keySfxId, errorSfxId);
}
