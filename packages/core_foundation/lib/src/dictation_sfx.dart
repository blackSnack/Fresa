/// Identifier representing a muted dictation sound channel.
const String kDictationSfxNoneId = 'none';

/// Backwards-compatible default style 01 correct chime path.
const String kDictationSfxCorrectAssetPath =
    'assets/sfx/01/Correct_01_Soft_Ascend.wav';

/// Backwards-compatible default style 01 delete tick path.
const String kDictationSfxDeleteAssetPath =
    'assets/sfx/01/Delete_01_Soft_Tick.wav';

/// Metadata descriptor for one of the six bundled dictation SFX styles.
final class DictationSfxSet {
  const DictationSfxSet({
    required this.id,
    required this.name,
    required this.keyAssetPath,
    required this.errorAssetPath,
    required this.correctAssetPath,
    required this.deleteAssetPath,
    required this.keyDescription,
    required this.keyDurationMs,
    required this.errorDescription,
    required this.errorDurationMs,
    required this.correctDescription,
    required this.correctDurationMs,
    required this.deleteDescription,
    required this.deleteDurationMs,
  });

  final String id;
  final String name;
  final String keyAssetPath;
  final String errorAssetPath;
  final String correctAssetPath;
  final String deleteAssetPath;
  final String keyDescription;
  final int keyDurationMs;
  final String errorDescription;
  final int errorDurationMs;
  final String correctDescription;
  final int correctDurationMs;
  final String deleteDescription;
  final int deleteDurationMs;
}

/// The six finalized dictation SFX styles bundled under `assets/sfx/`.
/// Each style has four independently selectable sounds: key, error, correct,
/// and delete.
const List<DictationSfxSet> kDictationSfxSets = <DictationSfxSet>[
  DictationSfxSet(
    id: '01',
    name: '轻柔',
    keyAssetPath: 'assets/sfx/01/Key_01_Soft.wav',
    errorAssetPath: 'assets/sfx/01/Error_01_Soft_Fall.wav',
    correctAssetPath: 'assets/sfx/01/Correct_01_Soft_Ascend.wav',
    deleteAssetPath: 'assets/sfx/01/Delete_01_Soft_Tick.wav',
    keyDescription: '短而闷的轻触',
    keyDurationMs: 37,
    errorDescription: '柔和的下行双音',
    errorDurationMs: 146,
    correctDescription: '轻柔上行确认',
    correctDurationMs: 424,
    deleteDescription: '柔和短促删除',
    deleteDurationMs: 30,
  ),
  DictationSfxSet(
    id: '02',
    name: '木质',
    keyAssetPath: 'assets/sfx/02/Key_02_Wood.wav',
    errorAssetPath: 'assets/sfx/02/Error_02_Wood_Double.wav',
    correctAssetPath: 'assets/sfx/02/Correct_02_Wood_Double.wav',
    deleteAssetPath: 'assets/sfx/02/Delete_02_Wood_Tick.wav',
    keyDescription: '干脆的木键敲击',
    keyDurationMs: 44,
    errorDescription: '两下低沉木敲',
    errorDurationMs: 169,
    correctDescription: '两下清脆木确认',
    correctDurationMs: 168,
    deleteDescription: '木质轻敲删除',
    deleteDurationMs: 40,
  ),
  DictationSfxSet(
    id: '03',
    name: '电子',
    keyAssetPath: 'assets/sfx/03/Key_03_Digital.wav',
    errorAssetPath: 'assets/sfx/03/Error_03_Digital_Fall.wav',
    correctAssetPath: 'assets/sfx/03/Correct_03_Digital_Ascend.wav',
    deleteAssetPath: 'assets/sfx/03/Delete_03_Digital_Tick.wav',
    keyDescription: '清脆的电子短音',
    keyDurationMs: 30,
    errorDescription: '分明的下行电子双音',
    errorDurationMs: 186,
    correctDescription: '明亮电子上行',
    correctDurationMs: 163,
    deleteDescription: '电子短促删除',
    deleteDurationMs: 24,
  ),
  DictationSfxSet(
    id: '04',
    name: '纸感 / 下滑',
    keyAssetPath: 'assets/sfx/04/Key_04_Paper.wav',
    errorAssetPath: 'assets/sfx/04/Error_04_Glide_Down.wav',
    correctAssetPath: 'assets/sfx/04/Correct_04_Paper_Up.wav',
    deleteAssetPath: 'assets/sfx/04/Delete_04_Paper_Tick.wav',
    keyDescription: '极短的纸面轻点',
    keyDurationMs: 22,
    errorDescription: '单声滑向低音',
    errorDurationMs: 128,
    correctDescription: '纸面轻滑上扬',
    correctDurationMs: 288,
    deleteDescription: '纸感轻擦删除',
    deleteDurationMs: 20,
  ),
  DictationSfxSet(
    id: '05',
    name: '软胶 / 铃音',
    keyAssetPath: 'assets/sfx/05/Key_05_Rubber.wav',
    errorAssetPath: 'assets/sfx/05/Error_05_Mellow_Chime.wav',
    correctAssetPath: 'assets/sfx/05/Correct_05_Mellow_Chime.wav',
    deleteAssetPath: 'assets/sfx/05/Delete_05_Rubber_Tick.wav',
    keyDescription: '低沉、圆润的软胶按键',
    keyDurationMs: 48,
    errorDescription: '两声柔和铃音',
    errorDurationMs: 206,
    correctDescription: '圆润柔和确认铃',
    correctDurationMs: 488,
    deleteDescription: '软胶低沉删除',
    deleteDurationMs: 48,
  ),
  DictationSfxSet(
    id: '06',
    name: '机械 / 低频',
    keyAssetPath: 'assets/sfx/06/Key_06_Mechanical.wav',
    errorAssetPath: 'assets/sfx/06/Error_06_Low_Buzz.wav',
    correctAssetPath: 'assets/sfx/06/Correct_06_Mechanical_Confirm.wav',
    deleteAssetPath: 'assets/sfx/06/Delete_06_Mechanical_Tick.wav',
    keyDescription: '带回弹感的机械轻敲',
    keyDurationMs: 46,
    errorDescription: '低频双段嗡声',
    errorDurationMs: 188,
    correctDescription: '机械双击确认',
    correctDurationMs: 192,
    deleteDescription: '机械短促删除',
    deleteDurationMs: 45,
  ),
];

/// Persisted JSON contract under `app_settings` key `'dictation.sfx'`.
final class DictationSfxSettings {
  const DictationSfxSettings({
    this.enabled = true,
    this.volume = 80,
    this.keySfxId = '01',
    this.errorSfxId = '01',
    this.correctSfxId = '01',
    this.deleteSfxId = '01',
  });

  static const String storageKey = 'dictation.sfx';

  final bool enabled;
  final int volume;
  final String keySfxId;
  final String errorSfxId;
  final String correctSfxId;
  final String deleteSfxId;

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

  String? _assetPath(String id, String Function(DictationSfxSet) pick) {
    if (!enabled || id == kDictationSfxNoneId) return null;
    return findSet(id) == null ? null : pick(findSet(id)!);
  }

  String? get keyAssetPath => _assetPath(keySfxId, (s) => s.keyAssetPath);
  String? get errorAssetPath => _assetPath(errorSfxId, (s) => s.errorAssetPath);
  String? get correctAssetPath =>
      _assetPath(correctSfxId, (s) => s.correctAssetPath);
  String? get deleteAssetPath =>
      _assetPath(deleteSfxId, (s) => s.deleteAssetPath);

  String get summaryLabel {
    if (!enabled) return '已关闭';
    final ids = {keySfxId, errorSfxId, correctSfxId, deleteSfxId};
    if (ids.length > 1) return '自定义组合';
    final id = ids.single;
    return id == kDictationSfxNoneId ? '静音' : findSet(id)?.name ?? id;
  }

  DictationSfxSettings copyWith({
    bool? enabled,
    int? volume,
    String? keySfxId,
    String? errorSfxId,
    String? correctSfxId,
    String? deleteSfxId,
  }) {
    return DictationSfxSettings(
      enabled: enabled ?? this.enabled,
      volume: (volume ?? this.volume).clamp(0, 100),
      keySfxId: keySfxId != null ? _normalizeSfxId(keySfxId) : this.keySfxId,
      errorSfxId:
          errorSfxId != null ? _normalizeSfxId(errorSfxId) : this.errorSfxId,
      correctSfxId: correctSfxId != null
          ? _normalizeSfxId(correctSfxId)
          : this.correctSfxId,
      deleteSfxId:
          deleteSfxId != null ? _normalizeSfxId(deleteSfxId) : this.deleteSfxId,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'enabled': enabled,
        'volume': volume.clamp(0, 100),
        'keySfxId': keySfxId,
        'errorSfxId': errorSfxId,
        'correctSfxId': correctSfxId,
        'deleteSfxId': deleteSfxId,
      };

  factory DictationSfxSettings.fromJson(Map<String, dynamic> json) {
    final rawVolume = (json['volume'] as num?)?.round() ?? 80;
    return DictationSfxSettings(
      enabled: json['enabled'] as bool? ?? true,
      volume: rawVolume.clamp(0, 100),
      keySfxId: _normalizeSfxId(json['keySfxId'] as String?),
      errorSfxId: _normalizeSfxId(json['errorSfxId'] as String?),
      correctSfxId: _normalizeSfxId(json['correctSfxId'] as String?),
      deleteSfxId: _normalizeSfxId(json['deleteSfxId'] as String?),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DictationSfxSettings &&
        other.enabled == enabled &&
        other.volume == volume &&
        other.keySfxId == keySfxId &&
        other.errorSfxId == errorSfxId &&
        other.correctSfxId == correctSfxId &&
        other.deleteSfxId == deleteSfxId;
  }

  @override
  int get hashCode => Object.hash(
      enabled, volume, keySfxId, errorSfxId, correctSfxId, deleteSfxId);
}
