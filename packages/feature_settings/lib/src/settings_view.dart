import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'dictation_sfx_settings_page.dart';
import 'settings_providers.dart';
import 'settings_repository.dart';
import 'storage_maintenance_service.dart';
import 'subtitle_providers_settings_page.dart';

/// The layered V6 settings routes. The root intentionally contains only the
/// three compact groups from the V6 profile prototype.
enum _SettingsSubView {
  root,
  langs,
  cefrPicker,
  appearance,
  dictation,
  dictationSfx,
  subtitles,
  audio,
  scraper,
  diagnostics,
}

class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({
    super.key,
    this.onBack,
  });

  final VoidCallback? onBack;

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  static const List<({String code, String label})> _nativeLanguages =
      <({String code, String label})>[
    (code: 'zh-Hans', label: '简体中文'),
    (code: 'zh-Hant', label: '繁體中文'),
    (code: 'en', label: 'English'),
    (code: 'ja', label: '日本語'),
    (code: 'ko', label: '한국어'),
    (code: 'es', label: 'Español'),
  ];

  static const Map<String, String> _cefrNames = <String, String>{
    'A1': '入门级',
    'A2': '初级',
    'B1': '中级',
    'B2': '中高级',
    'C1': '高级',
    'C2': '精通级',
  };

  static const Map<String, String> _cefrDescriptions = <String, String>{
    'A1': '可以理解和使用日常基本短语与表达，能够进行简单的自我介绍与基础问答。',
    'A2': '可以理解常用句子和日常高频表达，能在简单直接的日常任务中进行信息交流。',
    'B1': '可以理解熟悉话题的标准清晰输入，能描述经历、事件、梦想与计划原因。',
    'B2': '可以理解具体与抽象主题复杂文本的主旨，与母语人士自然流利互动。',
    'C1': '可以理解广泛且要求较高的长文本及隐含含义，流利自然地表达复杂观点。',
    'C2': '可以轻松理解几乎所有听说读内容，综合多源信息重构精准一致的表达。',
  };

  _SettingsSubView _subView = _SettingsSubView.root;
  int _subtitleTabIndex = 0;
  String? _cefrPickerLanguageCode;
  CefrLevel? _cefrTempLevel;
  bool _isSwitchingLanguage = false;
  final Map<String, CefrLevel> _languageLevels = <String, CefrLevel>{
    for (final pack in BaseLanguagePacks.all)
      pack.code: pack.startingLevel.cefrLevel,
  };
  bool _hydrated = false;
  bool _tmdbHasSecret = false;
  StreamSubscription<Int16List>? _micTestPcmSub;
  StreamSubscription<EchoError>? _micTestErrorSub;
  StreamSubscription<({String reason, EchoError? error})>? _micTestAbortSub;
  Timer? _micTestAutoStopTimer;
  final List<int> _micTestSamples = <int>[];
  bool _isTestingMic = false;
  bool _isTestingSpeaker = false;
  double _micTestLevel = 0.0;
  String? _micTestStatus;
  bool _micTestIsError = false;
  String? _speakerTestStatus;
  bool _speakerTestIsError = false;
  String? _audioRoutingError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _hydrateInitial());
  }

  @override
  void dispose() {
    _micTestAutoStopTimer?.cancel();
    _micTestAutoStopTimer = null;
    unawaited(_micTestPcmSub?.cancel());
    _micTestPcmSub = null;
    unawaited(_micTestErrorSub?.cancel());
    _micTestErrorSub = null;
    unawaited(_micTestAbortSub?.cancel());
    _micTestAbortSub = null;
    if (_isTestingMic) {
      unawaited(
        ref.read(settingsShadowAudioRecorderProvider)?.abortRecording(),
      );
      final coordinator = ref.read(settingsAudioFocusCoordinatorProvider);
      if (coordinator != null) {
        unawaited(coordinator.releaseShadowRecording());
      }
    }
    super.dispose();
  }

  Future<void> _hydrateInitial() async {
    if (_hydrated) return;
    _hydrated = true;
    final port = ref.read(settingsPortProvider);
    final activeLanguage = ref.read(settingsActiveLanguageProvider);
    final profileResult = await port.loadLanguageProfile(activeLanguage);
    final prefsResult = await port.loadVocabPrefs(activeLanguage);
    final savedStyleId = await port.loadStyleId();
    final savedNativeLang = await port.loadNativeLanguageCode();
    final savedSubtitleAutoAlign = await port.loadSubtitleAutoAlign();
    final savedDictationSfx = await port.loadDictationSfx();
    final savedGatewayUrl = await port.loadSubtitleGatewayBaseUrl();
    final savedExitBehavior = await port.loadExitBehavior();
    final savedShadowAutoCompare = await port.loadShadowAutoCompare();
    final savedClipMaxDurationSec = await port.loadClipMaxDurationSec();
    final savedShadowingConfig = await port.loadShadowingConfig();
    final savedStudyPlayback = await port.loadStudyPlaybackSettings();
    final savedCoverScraper = await port.loadCoverScraperSettings();
    final tmdbHasSecret = await port.hasTmdbCredential();
    final mirrors =
        await ref.read(settingsLanguageLevelMirrorsProvider.future);
    if (!mounted) return;
    setState(() {
      _tmdbHasSecret = tmdbHasSecret;
      for (final pack in BaseLanguagePacks.all) {
        final mirrorLabel = mirrors[pack.code];
        if (mirrorLabel != null && mirrorLabel.trim().isNotEmpty) {
          _languageLevels[pack.code] = pack.toCefrLevel(mirrorLabel);
        }
      }
    });

    ref.read(settingsNativeLanguageProvider.notifier).state = savedNativeLang;
    ref.read(settingsSubtitleAutoAlignProvider.notifier).state =
        savedSubtitleAutoAlign;
    ref.read(settingsDictationSfxProvider.notifier).state = savedDictationSfx;
    ref.read(settingsOnDictationSfxChangedProvider)?.call(savedDictationSfx);
    ref.read(settingsOnStudyPlaybackChangedProvider)?.call(savedStudyPlayback);
    ref.read(settingsCoverScraperProvider.notifier).state = savedCoverScraper;
    ref.read(settingsOnCoverScraperChangedProvider)?.call(savedCoverScraper);

    ref.read(settingsExitBehaviorProvider.notifier).state = savedExitBehavior;
    ref.read(settingsOnExitBehaviorChangedProvider)?.call(savedExitBehavior);
    ref.read(settingsShadowAutoCompareProvider.notifier).state =
        savedShadowAutoCompare;
    ref.read(settingsOnShadowAutoCompareChangedProvider)?.call(
          savedShadowAutoCompare,
        );
    ref.read(settingsClipMaxDurationSecProvider.notifier).state =
        savedClipMaxDurationSec;
    ref.read(settingsOnClipMaxDurationSecChangedProvider)?.call(
          savedClipMaxDurationSec,
        );
    ref.read(settingsShadowingConfigProvider.notifier).state =
        savedShadowingConfig;
    ref.read(settingsOnShadowingConfigChangedProvider)?.call(
          savedShadowingConfig,
        );

    if (savedStyleId != null && savedStyleId.isNotEmpty) {
      ref.read(settingsStyleIdProvider.notifier).state = savedStyleId;
      ref.read(settingsOnStyleIdChangedProvider)?.call(savedStyleId);
    }
    ref.read(settingsSubtitleGatewayUrlProvider.notifier).state = savedGatewayUrl;
    ref.read(settingsOnSubtitleGatewayUrlChangedProvider)?.call(savedGatewayUrl);
    profileResult.fold(
      onOk: (profile) {
        final pack = BaseLanguagePacks.requireByCode(activeLanguage);
        final level = pack.toCefrLevel(profile.levelLabel);
        _languageLevels[activeLanguage] = level;
        ref.read(settingsCefrLevelProvider.notifier).state = level;
        ref.read(settingsOnCefrChangedProvider)?.call(level);
      },
      onErr: (_) {},
    );
    prefsResult.fold(
      onOk: (prefs) {
        ref.read(settingsVocabPrefsProvider.notifier).state = prefs;
        ref.read(settingsOnVocabPrefsChangedProvider)?.call(prefs);
      },
      onErr: (_) {},
    );
    setState(() {});
  }

  Future<void> _selectLanguage(String languageCode) async {
    if (_isSwitchingLanguage) return;
    final currentLanguage = ref.read(settingsActiveLanguageProvider);
    if (currentLanguage == languageCode) {
      _openCefrPicker(languageCode);
      return;
    }

    final targetPack = BaseLanguagePacks.requireByCode(languageCode);
    final confirmed = await showEchoModal<bool>(
      context: context,
      maxWidth: 380,
      contentPadding: const EdgeInsets.all(20),
      builder: (modalContext) {
        final tokens = EchoStyleTokens.of(modalContext);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            EchoModalHeader(
              title: '切换学习语言？',
              centered: false,
              onClose: () => Navigator.of(modalContext).pop(false),
            ),
            const SizedBox(height: 12),
            Text(
              '确认后将切换至「${targetPack.displayNameZh}」学习语库并停留在设置页，资料库将原地刷新；你可以在右侧等级阶梯调整该语种等级。',
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: <Widget>[
                Expanded(
                  child: EchoPillButton(
                    key: const ValueKey<String>('settings_switch_lang_cancel'),
                    label: '取消',
                    onTap: () => Navigator.of(modalContext).pop(false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: EchoPillButton(
                    key: const ValueKey<String>('settings_switch_lang_confirm'),
                    label: '继续',
                    primary: true,
                    onTap: () => Navigator.of(modalContext).pop(true),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isSwitchingLanguage = true);
    try {
      final switchHandler = ref.read(settingsOnSwitchStudyLanguageProvider);
      if (switchHandler != null) {
        final switchRes = await switchHandler(languageCode);
        if (!mounted) return;
        switchRes.fold(
          onOk: (outcome) {
            final level = targetPack.toCefrLevel(outcome.levelLabel);
            _languageLevels[outcome.languageCode] = level;
            // Production StudyLibrarySwitchController commits these providers
            // and refresh ticks before returning; only sync when a standalone
            // port handler has not already flipped the active language.
            if (ref.read(settingsActiveLanguageProvider) !=
                outcome.languageCode) {
              ref.read(settingsActiveLanguageProvider.notifier).state =
                  outcome.languageCode;
              ref.read(settingsCefrLevelProvider.notifier).state = level;
              ref.read(settingsOnCefrChangedProvider)?.call(level);
              ref.read(settingsVocabPrefsProvider.notifier).state =
                  outcome.vocabPrefs;
              ref
                  .read(settingsOnVocabPrefsChangedProvider)
                  ?.call(outcome.vocabPrefs);
              ref.read(settingsRefreshTickProvider.notifier).state++;
            }
          },
          onErr: (error) => ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(error.message)),
          ),
        );
        return;
      }

      final port = ref.read(settingsPortProvider);
      final profileResult = await port.loadLanguageProfile(languageCode);
      if (!mounted) return;
      if (profileResult.isErr) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(profileResult.errorOrNull!.message)),
        );
        return;
      }
      final prefsResult = await port.loadVocabPrefs(languageCode);
      if (!mounted) return;
      if (prefsResult.isErr) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(prefsResult.errorOrNull!.message)),
        );
        return;
      }
      final profile = profileResult.valueOrNull!;
      final prefs = prefsResult.valueOrNull!;
      final level = targetPack.toCefrLevel(profile.levelLabel);
      _languageLevels[languageCode] = level;
      ref.read(settingsActiveLanguageProvider.notifier).state = languageCode;
      ref.read(settingsCefrLevelProvider.notifier).state = level;
      ref.read(settingsOnCefrChangedProvider)?.call(level);
      ref.read(settingsVocabPrefsProvider.notifier).state = prefs;
      ref.read(settingsOnVocabPrefsChangedProvider)?.call(prefs);
      ref.read(settingsRefreshTickProvider.notifier).state++;
    } finally {
      if (mounted) {
        setState(() => _isSwitchingLanguage = false);
      }
    }
  }

  Future<void> _selectCefr(String languageCode, CefrLevel level) async {
    final result = await ref
        .read(settingsPortProvider)
        .updateCefrLevel(languageCode, level);
    if (!mounted) return;
    result.fold(
      onOk: (_) {
        _languageLevels[languageCode] = level;
        if (ref.read(settingsActiveLanguageProvider) == languageCode) {
          ref.read(settingsCefrLevelProvider.notifier).state = level;
          ref.read(settingsOnCefrChangedProvider)?.call(level);
        }
        setState(() => _cefrTempLevel = level);
      },
      onErr: (error) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      ),
    );
  }

  void _openCefrPicker(String languageCode) {
    final activeLanguage = ref.read(settingsActiveLanguageProvider);
    // D2 / #120 ruling 15: only the currently active study language badge may
    // edit proficiency level inside Settings.
    if (languageCode != activeLanguage) return;
    final pack = BaseLanguagePacks.requireByCode(languageCode);
    final level = _languageLevels[languageCode] ??
        ref.read(settingsCefrLevelProvider);
    setState(() {
      _cefrPickerLanguageCode = pack.code;
      _cefrTempLevel = level;
      _subView = _SettingsSubView.cefrPicker;
    });
  }

  Future<void> _updateThemeMode(ThemeMode mode) async {
    ref.read(settingsThemeModeProvider.notifier).state = mode;
    ref.read(settingsOnThemeModeChangedProvider)?.call(mode);
    await ref.read(settingsPortProvider).saveThemeModeName(mode.name);
  }

  Future<void> _updateStylePreset(String presetId) async {
    ref.read(settingsStyleIdProvider.notifier).state = presetId;
    ref.read(settingsOnStyleIdChangedProvider)?.call(presetId);
    await ref.read(settingsPortProvider).saveStyleId(presetId);
  }

  Future<void> _selectNativeLanguage(String code) async {
    // #120 ruling 7 / #146: native/gloss language is decoupled from UI locale.
    ref.read(settingsNativeLanguageProvider.notifier).state = code;
    await ref.read(settingsPortProvider).saveNativeLanguageCode(code);
  }

  Future<void> _updateSubtitleAutoAlign(bool enabled) async {
    ref.read(settingsSubtitleAutoAlignProvider.notifier).state = enabled;
    await ref.read(settingsPortProvider).saveSubtitleAutoAlign(enabled);
  }

  Future<void> _updateVocabPrefs(VocabRecognitionPrefs next) async {
    final languageCode = ref.read(settingsActiveLanguageProvider);
    ref.read(settingsVocabPrefsProvider.notifier).state = next;
    ref.read(settingsOnVocabPrefsChangedProvider)?.call(next);
    await ref.read(settingsPortProvider).saveVocabPrefs(languageCode, next);
  }

  Future<void> _updateDictationConfig(DictationDeckSettings next) async {
    final languageCode = ref.read(settingsActiveLanguageProvider);
    await ref.read(settingsPortProvider).saveDictationConfig(
          languageCode,
          next,
        );
    if (mounted) ref.read(settingsRefreshTickProvider.notifier).state++;
  }

  Future<void> _updateStudyPlayback(StudyPlaybackSettings next) async {
    ref.read(settingsOnStudyPlaybackChangedProvider)?.call(next);
    await ref.read(settingsPortProvider).saveStudyPlaybackSettings(next);
    if (mounted) ref.read(settingsRefreshTickProvider.notifier).state++;
  }

  Future<void> _cancelMicTestSilently() async {
    _micTestAutoStopTimer?.cancel();
    _micTestAutoStopTimer = null;
    await _micTestPcmSub?.cancel();
    _micTestPcmSub = null;
    await _micTestErrorSub?.cancel();
    _micTestErrorSub = null;
    await _micTestAbortSub?.cancel();
    _micTestAbortSub = null;
    if (_isTestingMic) {
      _isTestingMic = false;
      _micTestLevel = 0.0;
      await ref
          .read(settingsShadowAudioRecorderProvider)
          ?.abortRecording();
      final coordinator = ref.read(settingsAudioFocusCoordinatorProvider);
      if (coordinator != null) {
        await coordinator.releaseShadowRecording();
      }
    }
  }

  Future<void> _toggleMicTest(String? inputDeviceId) async {
    final recorder = ref.read(settingsShadowAudioRecorderProvider);
    final playTest = ref.read(settingsPlayTestAudioProvider);
    if (recorder == null) {
      setState(() {
        _micTestStatus = '当前环境不支持麦克风自测';
        _micTestIsError = true;
      });
      return;
    }

    if (_isTestingMic) {
      await _finishMicTestAndPlayback(recorder, playTest);
      return;
    }

    final coordinator = ref.read(settingsAudioFocusCoordinatorProvider);
    final bridge = ref.read(settingsAudioSessionBridgeProvider);
    final permOrRouteErr = coordinator != null
        ? (await coordinator.requestShadowRecording(
            antiHfpEnabled: true,
            preferredInputId: inputDeviceId,
          ))
            .errorOrNull
        : await () async {
            final permRes = await bridge.ensureMicrophonePermission();
            if (permRes.isErr) return permRes.errorOrNull;
            if (permRes.valueOrNull != true) {
              return const EchoError(
                code: EchoErrorCode.permissionDenied,
                message: '未获得麦克风权限，请检查系统隐私设置',
              );
            }
            return null;
          }();
    if (!mounted) return;
    if (permOrRouteErr != null) {
      setState(() {
        _micTestStatus = permOrRouteErr.message;
        _micTestIsError = true;
      });
      return;
    }

    _micTestSamples.clear();
    await _micTestPcmSub?.cancel();
    await _micTestErrorSub?.cancel();
    await _micTestAbortSub?.cancel();
    _micTestPcmSub = recorder.pcmChunkStream.listen((chunk) {
      if (!mounted || !_isTestingMic) return;
      _micTestSamples.addAll(chunk);
      final rms = PcmWaveformMeter.computeRms(chunk);
      final gated = rms < 0.025 ? 0.0 : ((rms - 0.025) / 0.25).clamp(0.0, 1.0);
      setState(() => _micTestLevel = gated);
    });
    _micTestErrorSub = recorder.errorStream.listen((err) {
      if (!mounted) return;
      _micTestAutoStopTimer?.cancel();
      _micTestAutoStopTimer = null;
      unawaited(_micTestPcmSub?.cancel());
      _micTestPcmSub = null;
      unawaited(_micTestAbortSub?.cancel());
      _micTestAbortSub = null;
      if (coordinator != null) {
        unawaited(coordinator.releaseShadowRecording());
      }
      setState(() {
        _isTestingMic = false;
        _micTestLevel = 0.0;
        _micTestStatus = err.message;
        _micTestIsError = true;
      });
    });
    if (coordinator != null) {
      _micTestAbortSub = coordinator.recordingAbortStream.listen((event) {
        if (!mounted || !_isTestingMic) return;
        _micTestAutoStopTimer?.cancel();
        _micTestAutoStopTimer = null;
        unawaited(_micTestPcmSub?.cancel());
        _micTestPcmSub = null;
        unawaited(_micTestErrorSub?.cancel());
        _micTestErrorSub = null;
        unawaited(_micTestAbortSub?.cancel());
        _micTestAbortSub = null;
        unawaited(recorder.abortRecording());
        setState(() {
          _isTestingMic = false;
          _micTestLevel = 0.0;
          _micTestStatus = event.error?.message ?? '麦克风测试已中止';
          _micTestIsError = true;
        });
      });
    }

    final startRes = await recorder.startRecording(inputDeviceId: inputDeviceId);
    if (!mounted) return;
    if (coordinator != null &&
        !coordinator.activeChannels.contains(AudioFocusChannel.shadowRecording)) {
      await _micTestPcmSub?.cancel();
      _micTestPcmSub = null;
      await _micTestErrorSub?.cancel();
      _micTestErrorSub = null;
      await _micTestAbortSub?.cancel();
      _micTestAbortSub = null;
      if (startRes.isOk) {
        await recorder.abortRecording();
      }
      setState(() {
        _isTestingMic = false;
        _micTestLevel = 0.0;
        _micTestStatus = '麦克风测试已中止';
        _micTestIsError = true;
      });
      return;
    }
    if (startRes.isErr) {
      await _micTestPcmSub?.cancel();
      _micTestPcmSub = null;
      await _micTestErrorSub?.cancel();
      _micTestErrorSub = null;
      await _micTestAbortSub?.cancel();
      _micTestAbortSub = null;
      if (coordinator != null) {
        await coordinator.releaseShadowRecording();
      }
      setState(() {
        _isTestingMic = false;
        _micTestLevel = 0.0;
        _micTestStatus = startRes.errorOrNull?.message ?? '启动麦克风测试失败';
        _micTestIsError = true;
      });
      return;
    }

    setState(() {
      _isTestingMic = true;
      _micTestLevel = 0.0;
      _micTestStatus = '正在采集 4 秒，请对麦克风说一句话…';
      _micTestIsError = false;
    });

    _micTestAutoStopTimer?.cancel();
    _micTestAutoStopTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isTestingMic) {
        unawaited(_finishMicTestAndPlayback(recorder, playTest));
      }
    });
  }

  Future<void> _finishMicTestAndPlayback(
    ShadowAudioRecorder recorder,
    Future<void> Function(Uint8List wavBytes)? playTest,
  ) async {
    _micTestAutoStopTimer?.cancel();
    _micTestAutoStopTimer = null;
    await _micTestPcmSub?.cancel();
    _micTestPcmSub = null;
    await _micTestErrorSub?.cancel();
    _micTestErrorSub = null;
    await _micTestAbortSub?.cancel();
    _micTestAbortSub = null;

    final stopRes = await recorder.stopRecording(cueIndex: -1);
    final coordinator = ref.read(settingsAudioFocusCoordinatorProvider);
    if (coordinator != null) {
      await coordinator.releaseShadowRecording();
    }
    if (!mounted) return;
    setState(() {
      _isTestingMic = false;
      _micTestLevel = 0.0;
    });

    final take = stopRes.valueOrNull;
    final rawPcm = (take != null && take.pcm16Samples.isNotEmpty)
        ? take.pcm16Samples
        : Int16List.fromList(_micTestSamples);
    final peak = PcmWaveformMeter.computePeak(rawPcm);
    if (rawPcm.isEmpty || peak < 0.003) {
      setState(() {
        _micTestStatus = '未检测到声音输入，请确认麦克风未静音或换一个输入设备';
        _micTestIsError = true;
      });
      return;
    }

    final normalized = PcmLoudnessNormalizer.normalizeForPlayback(rawPcm);
    final dbPeak = (20.0 * (math.log(peak.clamp(0.0001, 1.0)) / math.ln10))
        .toStringAsFixed(1);
    final wav = PcmWavEncoder.encodePcm16MonoWav(
      normalized.samples,
      leadingSilenceMs: 120,
      trailingSilenceMs: 120,
    );
    if (playTest != null) {
      await playTest(wav);
    }
    if (!mounted) return;
    setState(() {
      _micTestStatus = '麦克风正常（峰值 $dbPeak dBFS），正在回放试音…';
      _micTestIsError = false;
    });
  }

  Future<void> _runSpeakerTest(
    String? outputDeviceId,
    String? outputDeviceName,
  ) async {
    final playTest = ref.read(settingsPlayTestAudioProvider);
    if (playTest == null) {
      setState(() {
        _speakerTestStatus = '当前环境不支持扬声器试音';
        _speakerTestIsError = true;
      });
      return;
    }
    setState(() {
      _isTestingSpeaker = true;
      _speakerTestStatus = '正在播放双音提示声…';
      _speakerTestIsError = false;
    });
    try {
      final selRes =
          await ref.read(settingsAudioSessionBridgeProvider).selectWindowsDevices(
                outputDeviceId: outputDeviceId,
                outputDeviceName: outputDeviceName,
              );
      if (selRes.isErr) {
        if (!mounted) return;
        setState(() {
          _isTestingSpeaker = false;
          _speakerTestStatus =
              '切换输出设备失败（${selRes.errorOrNull!.message}），请改选系统默认输出';
          _speakerTestIsError = true;
        });
        return;
      }
      final chime = PcmWavEncoder.encodeTestChimeWav();
      await playTest(chime);
      if (!mounted) return;
      final devLabel = (outputDeviceName == null || outputDeviceName.isEmpty)
          ? '系统默认输出'
          : outputDeviceName;
      setState(() {
        _isTestingSpeaker = false;
        _speakerTestStatus = '已向「$devLabel」发送提示音，听到叮咚声即表示正常';
        _speakerTestIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTestingSpeaker = false;
        _speakerTestStatus = '播放试音失败：$e';
        _speakerTestIsError = true;
      });
    }
  }

  Future<void> _updateExitBehavior(SettingsExitBehavior next) async {
    ref.read(settingsExitBehaviorProvider.notifier).state = next;
    ref.read(settingsOnExitBehaviorChangedProvider)?.call(next);
    await ref.read(settingsPortProvider).saveExitBehavior(next);
  }

  Future<void> _updateShadowAutoCompare(bool enabled) async {
    ref.read(settingsShadowAutoCompareProvider.notifier).state = enabled;
    ref.read(settingsOnShadowAutoCompareChangedProvider)?.call(enabled);
    await ref.read(settingsPortProvider).saveShadowAutoCompare(enabled);
  }

  Future<void> _updateClipMaxDurationSec(int seconds) async {
    if (!SettingsRepository.clipMaxDurationOptions.contains(seconds)) return;
    ref.read(settingsClipMaxDurationSecProvider.notifier).state = seconds;
    ref.read(settingsOnClipMaxDurationSecChangedProvider)?.call(seconds);
    await ref.read(settingsPortProvider).saveClipMaxDurationSec(seconds);
  }

  Future<void> _updateShadowingConfig(ShadowingConfig next) async {
    ref.read(settingsShadowingConfigProvider.notifier).state = next;
    ref.read(settingsOnShadowingConfigChangedProvider)?.call(next);
    await ref.read(settingsPortProvider).saveShadowingConfig(next);
  }

  ShadowingConfig _shadowingConfigWithDevicePrefs(
    ShadowingConfig current,
    AudioDevicePrefs prefs,
  ) {
    return ShadowingConfig(
      repeatCount: current.repeatCount,
      echoAutoPause: current.echoAutoPause,
      echoPauseDurationMs: current.echoPauseDurationMs,
      skipSilence: current.skipSilence,
      minSilenceGapMs: current.minSilenceGapMs,
      antiHfpEnabled: current.antiHfpEnabled,
      preferredInputDeviceId: prefs.preferredInputDeviceId,
      preferredOutputDeviceId: prefs.preferredOutputDeviceId,
    );
  }

  String? _findDeviceName(List<AudioDeviceInfo> devices, String? id) {
    if (id == null) return null;
    for (final d in devices) {
      if (d.id == id) return d.name;
    }
    return null;
  }

  Future<void> _updateAudioDevicePrefs(
    AudioDevicePrefs next, {
    String? inputName,
    String? outputName,
  }) async {
    final selRes =
        await ref.read(settingsAudioSessionBridgeProvider).selectWindowsDevices(
              inputDeviceId: next.preferredInputDeviceId,
              inputDeviceName: inputName,
              outputDeviceId: next.preferredOutputDeviceId,
              outputDeviceName: outputName,
            );
    String? routingError = selRes.errorOrNull?.message;
    final applier = ref.read(settingsApplyAudioDeviceSelectionProvider);
    if (applier != null) {
      final applyRes = await applier(
        inputId: next.preferredInputDeviceId,
        inputName: inputName,
        outputId: next.preferredOutputDeviceId,
        outputName: outputName,
      );
      if (applyRes.isErr) {
        routingError = routingError == null
            ? applyRes.errorOrNull!.message
            : '$routingError；${applyRes.errorOrNull!.message}';
      }
    } else if (routingError == null) {
      ref.read(settingsOnAudioDevicesChangedProvider)?.call(
            next.preferredInputDeviceId,
            next.preferredOutputDeviceId,
          );
    }
    if (routingError == null) {
      final currentConfig = ref.read(settingsShadowingConfigProvider);
      final nextConfig = _shadowingConfigWithDevicePrefs(currentConfig, next);
      ref.read(settingsShadowingConfigProvider.notifier).state = nextConfig;
      ref.read(settingsOnShadowingConfigChangedProvider)?.call(nextConfig);
      await ref.read(settingsPortProvider).saveAudioDevicePrefs(next);
    }
    if (mounted) {
      setState(() => _audioRoutingError = routingError);
      ref.read(settingsRefreshTickProvider.notifier).state++;
    }
  }

  String _formatStorageBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  String _formatCacheMegabytes(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  Future<void> _cleanCache() async {
    final stats = ref.read(settingsStorageStatsProvider).valueOrNull;
    final cacheLabel = _formatStorageBytes(stats?.tempCacheBytes ?? 0);
    final orphanCount = stats?.orphanBlobCount ?? 0;

    final confirmed = await showEchoModal<bool>(
      context: context,
      maxWidth: 400,
      contentPadding: const EdgeInsets.all(20),
      builder: (modalContext) {
        final tokens = EchoStyleTokens.of(modalContext);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            EchoModalHeader(
              title: '清理本地缓存',
              centered: false,
              onClose: () => Navigator.of(modalContext).pop(false),
            ),
            const SizedBox(height: 12),
            Text(
              '将清理临时缓存（$cacheLabel）与 $orphanCount 个无引用孤儿文件。',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.accentAcousticSoft,
                borderRadius: BorderRadius.circular(tokens.controlRadius),
              ),
              child: Text(
                '100% 完整保留：~80KB 离线切片音频、闪卡、听写题库与本地原始媒体文件；不影响其他学习语库正在引用的下载。',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: <Widget>[
                Expanded(
                  child: EchoPillButton(
                    key: const ValueKey<String>('settings_clean_cache_cancel'),
                    label: '取消',
                    onTap: () => Navigator.of(modalContext).pop(false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: EchoPillButton(
                    key: const ValueKey<String>('settings_clean_cache_confirm'),
                    label: '确认清理',
                    primary: true,
                    destructive: true,
                    onTap: () => Navigator.of(modalContext).pop(true),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final result = await ref
        .read(settingsStorageMaintenancePortProvider)
        .cleanCacheAndOrphans();
    if (!mounted) return;
    result.fold(
      onOk: (report) {
        ref.read(settingsRefreshTickProvider.notifier).state++;
        showEchoToast(
          context,
          '已清理 ${_formatStorageBytes(report.deletedTempBytes)} 临时缓存与 '
          '${report.deletedOrphanCount} 个孤儿资源，已完整保留离线切片音频',
        );
      },
      onErr: (error) => showEchoToast(context, error.message, isError: true),
    );
  }

  String _coverScraperSourceLabel(CoverScraperSource source) {
    return switch (source) {
      CoverScraperSource.auto => '自动推荐',
      CoverScraperSource.tvmaze => 'TVmaze',
      CoverScraperSource.itunes => 'iTunes',
      CoverScraperSource.tmdb => 'TMDB',
    };
  }

  String _titleForSubView() {
    final pickerLang =
        _cefrPickerLanguageCode ?? ref.read(settingsActiveLanguageProvider);
    final pickerName = BaseLanguagePacks.displayNameFor(pickerLang);
    return switch (_subView) {
      _SettingsSubView.root => '设置',
      _SettingsSubView.langs => '学习语种与等级',
      _SettingsSubView.cefrPicker => '$pickerName · 选择等级',
      _SettingsSubView.appearance => '外观与皮肤',
      _SettingsSubView.dictation => '听写配置与题库',
      _SettingsSubView.dictationSfx => '听写音效配置',
      _SettingsSubView.subtitles => '字幕',
      _SettingsSubView.audio => '跟读与音频',
      _SettingsSubView.scraper => '刮削器',
      _SettingsSubView.diagnostics => '诊断',
    };
  }

  void _popSubView() {
    unawaited(_cancelMicTestSilently());
    if (_subView == _SettingsSubView.root) {
      widget.onBack?.call();
      return;
    }
    setState(() {
      if (_subView == _SettingsSubView.dictationSfx) {
        _subView = _SettingsSubView.dictation;
      } else {
        _subView = _SettingsSubView.root;
      }
      _cefrPickerLanguageCode = null;
      _cefrTempLevel = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final activeLanguage = ref.watch(settingsActiveLanguageProvider);
    final activeCefr = ref.watch(settingsCefrLevelProvider);
    final themeMode = ref.watch(settingsThemeModeProvider);
    final currentStyleId = ref.watch(settingsStyleIdProvider);
    final vocabPrefs = ref.watch(settingsVocabPrefsProvider);
    final dictationConfig =
        ref.watch(settingsDictationConfigProvider).valueOrNull ??
            const DictationDeckSettings();
    final mediaOptions = ref.watch(settingsMediaOptionsProvider).valueOrNull ??
        const <DictationMediaOption>[];
    final storageStats = ref.watch(settingsStorageStatsProvider).valueOrNull;
    final studyPrefs = ref.watch(settingsStudyPlaybackProvider).valueOrNull ??
        const StudyPlaybackSettings();
    final subtitleAutoAlign = ref.watch(settingsSubtitleAutoAlignProvider);
    final exitBehavior = ref.watch(settingsExitBehaviorProvider);
    final shadowAutoCompare = ref.watch(settingsShadowAutoCompareProvider);
    final clipMaxDurationSec = ref.watch(settingsClipMaxDurationSecProvider);
    final shadowingConfig = ref.watch(settingsShadowingConfigProvider);
    final coverScraper = ref.watch(settingsCoverScraperProvider);
    final isDesktopPlatform = ref.watch(settingsIsDesktopPlatformProvider);
    final audioDevicesAsync = ref.watch(settingsAudioDevicesProvider);
    final audioDevices =
        audioDevicesAsync.valueOrNull ?? const <AudioDeviceInfo>[];
    final audioDevicesLoadError = audioDevicesAsync.hasError
        ? (audioDevicesAsync.error is EchoError
            ? (audioDevicesAsync.error! as EchoError).message
            : audioDevicesAsync.error.toString())
        : null;
    final audioPrefs =
        ref.watch(settingsAudioDevicePrefsProvider).valueOrNull ??
            const AudioDevicePrefs();
    final inputDevices =
        audioDevices.where((device) => device.isInput).toList(growable: false);
    final outputDevices =
        audioDevices.where((device) => !device.isInput).toList(growable: false);
    final effectiveInputId = inputDevices.any(
      (device) => device.id == audioPrefs.preferredInputDeviceId,
    )
        ? audioPrefs.preferredInputDeviceId
        : null;
    final effectiveOutputId = outputDevices.any(
      (device) => device.id == audioPrefs.preferredOutputDeviceId,
    )
        ? audioPrefs.preferredOutputDeviceId
        : null;
    AudioDeviceInfo? selectedInput;
    for (final device in inputDevices) {
      if (device.id == effectiveInputId) {
        selectedInput = device;
        break;
      }
    }
    final showHfpWarning = selectedInput != null &&
        (selectedInput.isHandsFree ||
            isLikelyBluetoothHandsFree(selectedInput.name));
    final activePreset = EchoStyleRegistry.presets.firstWhere(
      (preset) => EchoStyleRegistry.isPresetSelected(
        currentStyleId,
        preset.id,
      ),
      orElse: () => EchoStyleRegistry.presets.first,
    );

    return Column(
      children: <Widget>[
        _SettingsTopBar(
          tokens: tokens,
          title: _titleForSubView(),
          showBack: widget.onBack != null || _subView != _SettingsSubView.root,
          showDone: _subView == _SettingsSubView.cefrPicker,
          onBack: _popSubView,
          onDone: _popSubView,
        ),
        Expanded(
          child: _SettingsBody(
            maxWidth: switch (_subView) {
              _SettingsSubView.langs => 840,
              _SettingsSubView.dictationSfx => 740,
              _ => 540,
            },
            child: switch (_subView) {
              _SettingsSubView.root => _buildRoot(
                  tokens,
                  activeLanguage,
                  activeCefr,
                  activePreset,
                  vocabPrefs,
                  dictationConfig,
                  coverScraper,
                  storageStats,
                ),
              _SettingsSubView.langs => _buildLanguages(
                  tokens,
                  activeLanguage,
                  activeCefr,
                ),
              _SettingsSubView.cefrPicker => _buildCefrPicker(tokens),
              _SettingsSubView.appearance => _buildAppearance(
                  tokens,
                  themeMode,
                  currentStyleId,
                ),
              _SettingsSubView.dictation => _buildDictation(
                  tokens,
                  dictationConfig,
                  mediaOptions,
                ),
              _SettingsSubView.dictationSfx =>
                const DictationSfxSettingsPage(),
              _SettingsSubView.subtitles => _buildSubtitlesHub(
                  tokens,
                  subtitleAutoAlign,
                  studyPrefs,
                ),
              _SettingsSubView.audio => _buildAudioSettingsSubpage(
                  tokens,
                  exitBehavior,
                  shadowAutoCompare,
                  clipMaxDurationSec,
                  shadowingConfig,
                  studyPrefs,
                  inputDevices,
                  outputDevices,
                  effectiveInputId,
                  effectiveOutputId,
                  selectedInput,
                  showHfpWarning,
                  audioPrefs,
                  isDesktopPlatform,
                  audioDevicesLoadError: audioDevicesLoadError,
                ),
              _SettingsSubView.scraper => _buildScraperSubpage(
                  tokens,
                  coverScraper,
                ),
              _SettingsSubView.diagnostics =>
                kDebugMode ? _buildDiagnosticsSubpage(tokens) : const SizedBox.shrink(),
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRoot(
    EchoStyleTokens tokens,
    String activeLanguage,
    CefrLevel activeCefr,
    EchoStylePreset activePreset,
    VocabRecognitionPrefs vocabPrefs,
    DictationDeckSettings dictationConfig,
    CoverScraperSettings coverScraper,
    StorageStats? storageStats,
  ) {
    final activePack = BaseLanguagePacks.requireByCode(activeLanguage);
    final activeOwnLevel = activePack.displayLabelForCefr(activeCefr.label);
    final vocabEnabled = vocabPrefs.highlightUnfamiliar;
    final blindGlossAvailability =
        ref.watch(settingsBlindGlossPackAvailabilityProvider);
    final blindGlossAvailable = blindGlossAvailability.isAvailable;
    final blindGlossEnabled = ref.watch(settingsBlindGlossEnabledProvider);
    final blindGlossReason = blindGlossAvailable
        ? null
        : settingsBlindGlossUnavailableReasonText(
            blindGlossAvailability.unavailableReason ??
                ResourceUnavailableReason.packMissing,
          );
    final roundLabel = dictationConfig.batchSize == 0
        ? '无限'
        : '${dictationConfig.batchSize}';
    final nativeLang = ref.watch(settingsNativeLanguageProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '母语（释义语言）',
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '仅影响词典短释与翻译目标语言，不改变界面语言',
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 11,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: tokens.bgElevated,
                        borderRadius:
                            BorderRadius.circular(tokens.controlRadius),
                        border: Border.fromBorderSide(tokens.subtleBorderSide),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          key: const ValueKey<String>(
                            'settings_native_lang_dropdown',
                          ),
                          value: _nativeLanguages.any(
                            (e) => e.code == nativeLang,
                          )
                              ? nativeLang
                              : 'zh-Hans',
                          isDense: true,
                          dropdownColor: tokens.bgSurface,
                          borderRadius:
                              BorderRadius.circular(tokens.controlRadius),
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                          items: <DropdownMenuItem<String>>[
                            for (final lang in _nativeLanguages)
                              DropdownMenuItem<String>(
                                value: lang.code,
                                child: Text(lang.label),
                              ),
                          ],
                          onChanged: (next) {
                            if (next != null) _selectNativeLanguage(next);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsRow(
                key: const ValueKey<String>('settings_nav_langs_btn'),
                tokens: tokens,
                label: '学习语种与等级',
                trailing: Text(
                  '${activePack.displayNameZh} · $activeOwnLevel ›',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
                onTap: () => setState(() => _subView = _SettingsSubView.langs),
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsRow(
                key: const ValueKey<String>('settings_nav_appearance_btn'),
                tokens: tokens,
                label: '外观与皮肤',
                trailing: Text(
                  '${activePreset.displayName} ›',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
                onTap: () => setState(
                  () => _subView = _SettingsSubView.appearance,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              SwitchListTile(
                key: const ValueKey<String>('settings_vocab_highlight_switch'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: const Text('生词识别'),
                value: vocabPrefs.highlightUnfamiliar,
                onChanged: (value) => _updateVocabPrefs(
                  vocabPrefs.copyWith(highlightUnfamiliar: value),
                ),
              ),
              if (vocabEnabled) ...<Widget>[
                _SettingsDivider(tokens: tokens),
                SwitchListTile(
                  key: const ValueKey<String>('settings_vocab_blind_switch'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  title: const Text('显示生词'),
                  value: vocabPrefs.blindRevealUnfamiliarOnly,
                  onChanged: (value) => _updateVocabPrefs(
                    vocabPrefs.copyWith(blindRevealUnfamiliarOnly: value),
                  ),
                ),
                _SettingsDivider(tokens: tokens),
                SwitchListTile(
                  key: const ValueKey<String>('settings_vocab_autoadd_switch'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  title: const Text('自动添加生词并生成闪卡'),
                  value: vocabPrefs.autoAddToFlashcards,
                  onChanged: (value) => _updateVocabPrefs(
                    vocabPrefs.copyWith(autoAddToFlashcards: value),
                  ),
                ),
              ],
              _SettingsDivider(tokens: tokens),
              SwitchListTile(
                key: const ValueKey<String>('settings_blind_show_gloss_switch'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: const Text('盲听显示极简释义'),
                subtitle: blindGlossReason == null
                    ? null
                    : Text(
                        blindGlossReason,
                        key: const ValueKey<String>(
                          'settings_blind_show_gloss_reason',
                        ),
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                value: blindGlossAvailable && blindGlossEnabled,
                onChanged: blindGlossAvailable
                    ? (value) {
                        ref
                            .read(settingsBlindGlossEnabledProvider.notifier)
                            .state = value;
                        ref
                            .read(settingsOnBlindGlossEnabledChangedProvider)
                            ?.call(value);
                      }
                    : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _SettingsRow(
                key: const ValueKey<String>('settings_nav_dictation_btn'),
                tokens: tokens,
                label: '听写配置与题库',
                trailing: Text(
                  '$roundLabel 句/轮 ›',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
                onTap: () => setState(
                  () => _subView = _SettingsSubView.dictation,
                ),
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsRow(
                key: const ValueKey<String>('settings_nav_subtitles_btn'),
                tokens: tokens,
                label: '字幕',
                trailing: Text(
                  '供应商、翻译与模型 ›',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
                onTap: () =>
                    setState(() => _subView = _SettingsSubView.subtitles),
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsRow(
                key: const ValueKey<String>('settings_nav_audio_btn'),
                tokens: tokens,
                label: '跟读与音频',
                trailing: Text(
                  '播放、录音与设备 ›',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
                onTap: () => setState(() => _subView = _SettingsSubView.audio),
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsRow(
                key: const ValueKey<String>('settings_nav_scraper_btn'),
                tokens: tokens,
                label: '刮削器',
                trailing: Text(
                  coverScraper.enabled
                      ? '${_coverScraperSourceLabel(coverScraper.provider)} ›'
                      : '已关闭 ›',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
                onTap: () => setState(() => _subView = _SettingsSubView.scraper),
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsRow(
                key: const ValueKey<String>('settings_clean_cache_btn'),
                tokens: tokens,
                label: '本地缓存清理',
                trailing: Text(
                  _formatCacheMegabytes(storageStats?.tempCacheBytes ?? 0),
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
                onTap: _cleanCache,
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsRow(
                key: const ValueKey<String>('settings_replay_onboarding_btn'),
                tokens: tokens,
                label: '重新播放新手引导',
                onTap: ref.read(settingsOnReplayOnboardingProvider),
              ),
              if (kDebugMode) ...<Widget>[
                _SettingsDivider(tokens: tokens),
                _SettingsRow(
                  key: const ValueKey<String>('settings_nav_diagnostics_btn'),
                  tokens: tokens,
                  label: '诊断',
                  trailing: Text(
                    ref.watch(settingsDebugDevicePreviewProvider) == null
                        ? '调试预览 ›'
                        : '已覆盖 ›',
                    style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                  ),
                  onTap: () =>
                      setState(() => _subView = _SettingsSubView.diagnostics),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDiagnosticsSubpage(EchoStyleTokens tokens) {
    final deviceClass = EchoDeviceClassScope.of(context);
    final currentOverride = ref.watch(settingsDebugDevicePreviewProvider);

    void applyOverride(DevicePreviewOverride? next) {
      ref.read(settingsDebugDevicePreviewProvider.notifier).state = next;
    }

    return Column(
      key: const ValueKey<String>('settings_diagnostics_debug_preview'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingsCaption(tokens: tokens, text: '设备身份调试预览（仅 Debug 可见）'),
        _V6Card(
          tokens: tokens,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '当前生效：${deviceClass.os.name} · ${deviceClass.formFactor.name} · ${deviceClass.orientation.name}',
                key: const ValueKey<String>('settings_debug_effective_device'),
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontFamily: tokens.monoFontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '仅替换 DeviceClass 身份输入与可选逻辑视口外框，走 100% 真实布局路径；Release 构建零编译。',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '预设视口（一键切换）',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final preset in kEchoDevicePreviewPresets)
                    _SmallActionButton(
                      key: ValueKey<String>('settings_debug_preset_${preset.id}'),
                      tokens: tokens,
                      label: preset.label,
                      primary: currentOverride?.presetId == preset.id,
                      onTap: () => applyOverride(preset.toOverride()),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '形态与朝向覆盖',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final factor in DeviceFormFactor.values)
                    _SmallActionButton(
                      key: ValueKey<String>(
                        'settings_debug_form_${factor.name}',
                      ),
                      tokens: tokens,
                      label: switch (factor) {
                        DeviceFormFactor.desktop => '桌面',
                        DeviceFormFactor.tablet => '平板',
                        DeviceFormFactor.phone => '手机',
                      },
                      primary: currentOverride?.formFactor == factor &&
                          currentOverride?.presetId == null,
                      onTap: () => applyOverride(
                        (currentOverride ?? const DevicePreviewOverride())
                            .copyWith(
                          clearPresetId: true,
                          clearViewportSize: true,
                          formFactor: factor,
                        ),
                      ),
                    ),
                  for (final orient in ScreenOrientation.values)
                    _SmallActionButton(
                      key: ValueKey<String>(
                        'settings_debug_orientation_${orient.name}',
                      ),
                      tokens: tokens,
                      label: switch (orient) {
                        ScreenOrientation.portrait => '竖屏',
                        ScreenOrientation.landscape => '横屏',
                      },
                      primary: currentOverride?.orientation == orient &&
                          currentOverride?.presetId == null,
                      onTap: () => applyOverride(
                        (currentOverride ?? const DevicePreviewOverride())
                            .copyWith(
                          clearPresetId: true,
                          clearViewportSize: true,
                          orientation: orient,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: _SmallActionButton(
                  key: const ValueKey<String>('settings_debug_reset_btn'),
                  tokens: tokens,
                  label: '恢复真实设备身份',
                  onTap: () => applyOverride(null),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLanguages(
    EchoStyleTokens tokens,
    String activeLanguage,
    CefrLevel activeCefr,
  ) {
    final activePack = BaseLanguagePacks.requireByCode(activeLanguage);
    final mirrors =
        ref.watch(settingsLanguageLevelMirrorsProvider).valueOrNull ??
            const <String, String>{};
    final rows = <Widget>[];
    for (var index = 0; index < BaseLanguagePacks.all.length; index++) {
      final pack = BaseLanguagePacks.all[index];
      final isSelected = pack.code == activeLanguage;
      final mirrorLabel = mirrors[pack.code];
      final mirrorLevel = (mirrorLabel != null && mirrorLabel.trim().isNotEmpty)
          ? pack.toCefrLevel(mirrorLabel)
          : null;
      final level = _languageLevels[pack.code] ??
          mirrorLevel ??
          (isSelected ? activeCefr : pack.startingLevel.cefrLevel);
      if (index > 0) rows.add(_SettingsDivider(tokens: tokens));
      rows.add(
        _LanguageRow(
          key: ValueKey<String>('settings_lang_row_${pack.code}'),
          tokens: tokens,
          languageCode: pack.code,
          languageName: pack.displayNameZh,
          level: level,
          selected: isSelected,
          onRowTap: () => _selectLanguage(pack.code),
          onLevelTap: isSelected ? () => _openCefrPicker(pack.code) : null,
          levelName: pack.displayLabelForCefr(level.label),
        ),
      );
    }
    final listCard = _V6Card(
      tokens: tokens,
      padding: EdgeInsets.zero,
      child: Column(children: rows),
    );
    final ladderColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EchoCefrLadderCard(
          languageCode: activePack.code,
          languageLabel: activePack.displayNameZh,
          selectedLevel: activeCefr.label,
          levelKeyBuilder: (code) =>
              ValueKey<String>('settings_ladder_cefr_$code'),
          onLevelSelected: (code) => _selectCefr(
            activePack.code,
            CefrLevel.parse(code, fallback: activePack.startingLevel.cefrLevel),
          ),
        ),
        if (!activePack.hasSemanticSupport) ...<Widget>[
          const SizedBox(height: 10),
          Container(
            key: const ValueKey<String>(
              'settings_lang_semantic_unavailable_notice',
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.bgElevated,
              borderRadius: BorderRadius.circular(tokens.controlRadius),
              border: Border.fromBorderSide(tokens.subtleBorderSide),
            ),
            child: Row(
              children: <Widget>[
                EchoV6Icon(
                  EchoV6IconKind.info,
                  size: 14,
                  color: tokens.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    activePack.semanticUnavailableNoticeZh,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 680) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(flex: 5, child: listCard),
              const SizedBox(width: 16),
              Expanded(flex: 6, child: ladderColumn),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            listCard,
            const SizedBox(height: 16),
            ladderColumn,
          ],
        );
      },
    );
  }

  Widget _buildCefrPicker(EchoStyleTokens tokens) {
    final languageCode =
        _cefrPickerLanguageCode ?? ref.read(settingsActiveLanguageProvider);
    final pack = BaseLanguagePacks.requireByCode(languageCode);
    final selected = _cefrTempLevel ??
        _languageLevels[languageCode] ??
        ref.read(settingsCefrLevelProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final entry in pack.levels)
          _CefrPickerBar(
            key: ValueKey<String>('settings_cefr_${entry.cefrLevel.label}'),
            level: entry.cefrLevel,
            displayLabel: entry.displayLabel,
            name: _cefrNames[entry.cefrLevel.label]!,
            description: _cefrDescriptions[entry.cefrLevel.label]!,
            selected: selected == entry.cefrLevel,
            tokens: tokens,
            onTap: () {
              setState(() => _cefrTempLevel = entry.cefrLevel);
              _selectCefr(pack.code, entry.cefrLevel);
            },
          ),
      ],
    );
  }

  Widget _buildAppearance(
    EchoStyleTokens tokens,
    ThemeMode themeMode,
    String currentStyleId,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SegmentBar(
          tokens: tokens,
          children: <Widget>[
            _SegmentButton(
              key: const ValueKey<String>('settings_theme_system'),
              tokens: tokens,
              label: '跟随系统',
              selected: themeMode == ThemeMode.system,
              onTap: () => _updateThemeMode(ThemeMode.system),
            ),
            _SegmentButton(
              key: const ValueKey<String>('settings_theme_light'),
              tokens: tokens,
              label: '浅色',
              selected: themeMode == ThemeMode.light,
              onTap: () => _updateThemeMode(ThemeMode.light),
            ),
            _SegmentButton(
              key: const ValueKey<String>('settings_theme_dark'),
              tokens: tokens,
              label: '深色',
              selected: themeMode == ThemeMode.dark,
              onTap: () => _updateThemeMode(ThemeMode.dark),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final preset in EchoStyleRegistry.presets) ...<Widget>[
          _StylePresetCard(
            key: ValueKey<String>('settings_style_${preset.id}'),
            tokens: tokens,
            preset: preset,
            selected: EchoStyleRegistry.isPresetSelected(
              currentStyleId,
              preset.id,
            ),
            onTap: () => _updateStylePreset(preset.id),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildDictation(
    EchoStyleTokens tokens,
    DictationDeckSettings config,
    List<DictationMediaOption> mediaOptions,
  ) {
    final sfx = ref.watch(settingsDictationSfxProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingsCaption(tokens: tokens, text: '默认听写模式'),
        _SegmentBar(
          tokens: tokens,
          children: <Widget>[
            _SegmentButton(
              key: const ValueKey<String>('settings_dictation_mode_word'),
              tokens: tokens,
              label: '逐词即时',
              selected: config.defaultInputMode != 'fullSentence',
              onTap: () => _updateDictationConfig(
                config.copyWith(defaultInputMode: 'wordByWord'),
              ),
            ),
            _SegmentButton(
              key: const ValueKey<String>('settings_dictation_mode_full'),
              tokens: tokens,
              label: '整句盲打',
              selected: config.defaultInputMode == 'fullSentence',
              onTap: () => _updateDictationConfig(
                config.copyWith(defaultInputMode: 'fullSentence'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _SettingsCaption(tokens: tokens, text: '反馈音效'),
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: _SettingsRow(
            key: const ValueKey<String>('settings_nav_dictation_sfx_btn'),
            tokens: tokens,
            label: '听写音效配置（6 套）',
            trailing: Text(
              '${sfx.summaryLabel} ›',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            ),
            onTap: () =>
                setState(() => _subView = _SettingsSubView.dictationSfx),
          ),
        ),
        const SizedBox(height: 18),
        _SettingsCaption(tokens: tokens, text: '单轮题量'),
        _SegmentBar(
          tokens: tokens,
          children: <Widget>[
            _SegmentButton(
              key: const ValueKey<String>('settings_dictation_batch_5'),
              tokens: tokens,
              label: '5 句',
              selected: config.batchSize == 5,
              onTap: () => _updateDictationConfig(config.copyWith(batchSize: 5)),
            ),
            _SegmentButton(
              key: const ValueKey<String>('settings_dictation_batch_10'),
              tokens: tokens,
              label: '10 句',
              selected: config.batchSize == 10,
              onTap: () =>
                  _updateDictationConfig(config.copyWith(batchSize: 10)),
            ),
            _SegmentButton(
              key: const ValueKey<String>('settings_dictation_batch_20'),
              tokens: tokens,
              label: '20 句',
              selected: config.batchSize == 20,
              onTap: () =>
                  _updateDictationConfig(config.copyWith(batchSize: 20)),
            ),
            _SegmentButton(
              key: const ValueKey<String>('settings_dictation_batch_0'),
              tokens: tokens,
              label: '无限',
              selected: config.batchSize == 0,
              onTap: () => _updateDictationConfig(config.copyWith(batchSize: 0)),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _SettingsCaption(tokens: tokens, text: '题库来源（默认全选）'),
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              SwitchListTile(
                key: const ValueKey<String>('settings_dictation_src_clips'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: const Text('我的切片与收藏句'),
                value: config.enableClipsAndFavorites,
                onChanged: (value) => _updateDictationConfig(
                  config.copyWith(enableClipsAndFavorites: value),
                ),
              ),
              _SettingsDivider(tokens: tokens),
              SwitchListTile(
                key: const ValueKey<String>('settings_dictation_src_intensive'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: const Text('智能精听句'),
                value: config.enableIntensiveCues,
                onChanged: (value) => _updateDictationConfig(
                  config.copyWith(enableIntensiveCues: value),
                ),
              ),
              _SettingsDivider(tokens: tokens),
              SwitchListTile(
                key: const ValueKey<String>('settings_dictation_src_mistake'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: const Text('错句重练'),
                value: config.enableMistakePool,
                onChanged: (value) => _updateDictationConfig(
                  config.copyWith(enableMistakePool: value),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SettingsCaption(tokens: tokens, text: '按资料纳入 / 排除'),
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: mediaOptions.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '暂无可配置资料',
                    style: TextStyle(color: tokens.textTertiary, fontSize: 12),
                  ),
                )
              : Column(
                  children: <Widget>[
                    for (var index = 0; index < mediaOptions.length; index++) ...<Widget>[
                      if (index > 0) _SettingsDivider(tokens: tokens),
                      CheckboxListTile(
                        key: ValueKey<String>(
                          'settings_dictation_media_${mediaOptions[index].id}',
                        ),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 14),
                        title: Text(mediaOptions[index].title),
                        value: !config.excludedMediaIds
                            .contains(mediaOptions[index].id),
                        onChanged: (checked) {
                          final excluded = Set<String>.of(
                            config.excludedMediaIds,
                          );
                          if (checked ?? true) {
                            excluded.remove(mediaOptions[index].id);
                          } else {
                            excluded.add(mediaOptions[index].id);
                          }
                          _updateDictationConfig(
                            config.copyWith(
                              excludedMediaIds: excluded.toList(growable: false),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildSubtitlesHub(
    EchoStyleTokens tokens,
    bool subtitleAutoAlign,
    StudyPlaybackSettings studyPrefs,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingsCaption(tokens: tokens, text: '通用字幕偏好'),
        _V6Card(
          key: const ValueKey<String>('settings_subtitles_general_prefs'),
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _SettingsSwitchTile(
                key: const ValueKey<String>(
                  'settings_subtitle_auto_align_switch',
                ),
                tokens: tokens,
                title: '双轨字幕自动时间对齐',
                helper: '合并主字幕与智能翻译副轨时自动校正微偏',
                value: subtitleAutoAlign,
                onChanged: _updateSubtitleAutoAlign,
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsSwitchTile(
                key: const ValueKey<String>(
                  'settings_subtitle_auto_pause_switch',
                ),
                tokens: tokens,
                title: '点词查词时自动暂停播放',
                helper: '关闭后查释义期间音频保持播放',
                value: studyPrefs.autoPauseOnWordTap,
                onChanged: (value) => _updateStudyPlayback(
                  studyPrefs.copyWith(autoPauseOnWordTap: value),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SegmentBar(
          tokens: tokens,
          children: <Widget>[
            _SegmentButton(
              key: const ValueKey<String>('settings_nav_subtitle_providers_btn'),
              tokens: tokens,
              label: '字幕供应商',
              selected: _subtitleTabIndex == 0,
              onTap: () => setState(() => _subtitleTabIndex = 0),
            ),
            _SegmentButton(
              key: const ValueKey<String>(
                'settings_nav_translation_providers_btn',
              ),
              tokens: tokens,
              label: '智能翻译',
              selected: _subtitleTabIndex == 1,
              onTap: () => setState(() => _subtitleTabIndex = 1),
            ),
            _SegmentButton(
              key: const ValueKey<String>('settings_nav_models_btn'),
              tokens: tokens,
              label: 'AI 字幕模型',
              selected: _subtitleTabIndex == 2,
              onTap: () => setState(() => _subtitleTabIndex = 2),
            ),
          ],
        ),
        const SizedBox(height: 14),
        switch (_subtitleTabIndex) {
          0 => const SubtitleProvidersSettingsView(
              domain: ServiceDomains.subtitleSearch,
            ),
          1 => const SubtitleProvidersSettingsView(
              domain: ServiceDomains.subtitleTranslation,
            ),
          _ => _buildModels(tokens),
        },
      ],
    );
  }

  Widget _buildModels(EchoStyleTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          key: const ValueKey<String>('settings_models_unavailable_banner'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: tokens.bgElevated,
            borderRadius: BorderRadius.circular(tokens.controlRadius),
            border: Border.fromBorderSide(tokens.subtleBorderSide),
          ),
          child: Row(
            children: <Widget>[
              EchoV6Icon(
                EchoV6IconKind.info,
                size: 14,
                color: tokens.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '本阶段不提供端侧 ASR；下方模型状态为真实安装状态，不会出现下载或移除假动作。',
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _ModelRow(
          key: const ValueKey<String>('settings_model_english_row'),
          tokens: tokens,
          title: '英语语音识别模型',
          size: '240 MB · 本阶段不提供',
        ),
        const SizedBox(height: 10),
        _ModelRow(
          key: const ValueKey<String>('settings_model_multilingual_row'),
          tokens: tokens,
          title: '多语种通用模型 (西/日/中/韩)',
          size: '460 MB · 本阶段不提供',
        ),
      ],
    );
  }

  Widget _buildScraperSubpage(
    EchoStyleTokens tokens,
    CoverScraperSettings coverScraper,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildCoverScraperCard(tokens, coverScraper),
      ],
    );
  }

  Future<void> _updateCoverScraper(CoverScraperSettings next) async {
    ref.read(settingsCoverScraperProvider.notifier).state = next;
    ref.read(settingsOnCoverScraperChangedProvider)?.call(next);
    await ref.read(settingsPortProvider).saveCoverScraperSettings(next);
  }

  Future<void> _editTmdbApiKey(CoverScraperSettings current) async {
    final store = ref.read(settingsServiceProviderStoreProvider);
    await store.ensureSeededAndMigrated();
    final existingRow = (await store.getById('builtin_cover_tmdb')).valueOrNull;
    final hasStoredKey =
        (existingRow?.hasCredential ?? false) || current.tmdbApiKey.isNotEmpty;
    if (!mounted) return;

    final controller = TextEditingController();
    final saved = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final tokens = EchoStyleTokens.of(dialogContext);
        return AlertDialog(
          backgroundColor: tokens.bgSurface,
          title: const Text('配置 TMDB API Key'),
          content: TextField(
            key: const ValueKey<String>('settings_tmdb_key_input'),
            controller: controller,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'TMDB API Key 或 Read Access Token',
              hintText: hasStoredKey
                  ? '已加密保存，留空保持不变'
                  : '留空时自动使用免 Key 的 TVmaze / iTunes',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            if (hasStoredKey)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(''),
                child: const Text('清除'),
              ),
            FilledButton(
              key: const ValueKey<String>('settings_tmdb_key_save_btn'),
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (saved == null || !mounted) return;

    // Persist TMDB key strictly in encrypted SecretStore (never plaintext app_settings).
    if (existingRow != null) {
      await store.saveInstance(
        existingRow.copyWith(enabled: saved.isNotEmpty),
        secretPlaintext: saved,
      );
    }
    if (mounted) {
      setState(() => _tmdbHasSecret = saved.isNotEmpty);
    }
    await _updateCoverScraper(current.copyWith(tmdbApiKey: ''));
  }

  Widget _buildCoverScraperCard(
    EchoStyleTokens tokens,
    CoverScraperSettings config,
  ) {
    final sourceLabel = _coverScraperSourceLabel(config.provider);
    final hasTmdbKey = _tmdbHasSecret || config.tmdbApiKey.isNotEmpty;
    return _V6Card(
      key: const ValueKey<String>('settings_cover_scraper_card'),
      tokens: tokens,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SettingsSwitchTile(
            key: const ValueKey<String>('settings_cover_scraper_enabled_switch'),
            tokens: tokens,
            title: '启用封面刮削',
            helper: '在剧集详情页自动匹配或更换封面',
            value: config.enabled,
            onChanged: (value) =>
                _updateCoverScraper(config.copyWith(enabled: value)),
          ),
          if (config.enabled) ...<Widget>[
            _SettingsDivider(tokens: tokens),
            _SettingsSwitchTile(
              key: const ValueKey<String>('settings_cover_autoscrape_switch'),
              tokens: tokens,
              title: '导入剧集时自动匹配封面',
              helper: '后台静默获取海报，不阻塞导入',
              value: config.autoScrapeOnImport,
              onChanged: (value) => _updateCoverScraper(
                config.copyWith(autoScrapeOnImport: value),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                for (final entry in const <(CoverScraperSource, String)>[
                  (CoverScraperSource.auto, '自动推荐'),
                  (CoverScraperSource.tvmaze, 'TVmaze'),
                  (CoverScraperSource.itunes, 'iTunes'),
                  (CoverScraperSource.tmdb, 'TMDB'),
                ])
                  ChoiceChip(
                    key: ValueKey<String>(
                      'settings_cover_source_${entry.$1.name}',
                    ),
                    label: Text(entry.$2),
                    selected: config.provider == entry.$1,
                    onSelected: (_) => _updateCoverScraper(
                      config.copyWith(provider: entry.$1),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    hasTmdbKey
                        ? 'TMDB API Key：已配置 · 当前源 $sourceLabel'
                        : 'TMDB API Key：未配置 · 当前源 $sourceLabel',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _SmallActionButton(
                  key: const ValueKey<String>('settings_tmdb_key_btn'),
                  tokens: tokens,
                  label: hasTmdbKey ? '修改 Key' : '配置 Key',
                  onTap: () => _editTmdbApiKey(config),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAudioSettingsSubpage(
    EchoStyleTokens tokens,
    SettingsExitBehavior exitBehavior,
    bool shadowAutoCompare,
    int clipMaxDurationSec,
    ShadowingConfig shadowingConfig,
    StudyPlaybackSettings studyPrefs,
    List<AudioDeviceInfo> inputDevices,
    List<AudioDeviceInfo> outputDevices,
    String? effectiveInputId,
    String? effectiveOutputId,
    AudioDeviceInfo? selectedInput,
    bool showHfpWarning,
    AudioDevicePrefs audioPrefs,
    bool isDesktopPlatform, {
    String? audioDevicesLoadError,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SettingsCaption(tokens: tokens, text: '播放与退出'),
        _V6Card(
          tokens: tokens,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '退出播放页时',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              _SegmentBar(
                tokens: tokens,
                children: <Widget>[
                  _SegmentButton(
                    key: const ValueKey<String>(
                      'settings_exit_behavior_pause',
                    ),
                    tokens: tokens,
                    label: '退出即暂停关闭',
                    selected:
                        exitBehavior == SettingsExitBehavior.pauseAndClose,
                    onTap: () => _updateExitBehavior(
                      SettingsExitBehavior.pauseAndClose,
                    ),
                  ),
                  _SegmentButton(
                    key: const ValueKey<String>(
                      'settings_exit_behavior_mini',
                    ),
                    tokens: tokens,
                    label: '应用内悬浮小窗',
                    selected: exitBehavior ==
                        SettingsExitBehavior.miniFloatingPlayer,
                    onTap: () => _updateExitBehavior(
                      SettingsExitBehavior.miniFloatingPlayer,
                    ),
                  ),
                ],
              ),
              _SettingsHelperText(
                tokens: tokens,
                text: '控制播放过程中返回时立即暂停关闭，或保留软件内迷你浮窗继续播放。',
              ),
              const SizedBox(height: 12),
              _SettingsDivider(tokens: tokens),
              _SettingsSwitchTile(
                key: const ValueKey<String>('audio_routing_auto_pause_switch'),
                tokens: tokens,
                title: '点词查词时自动暂停',
                helper: '查词时先暂停当前音频，方便阅读释义；关闭后查词期间继续播放。',
                value: studyPrefs.autoPauseOnWordTap,
                onChanged: (value) => _updateStudyPlayback(
                  studyPrefs.copyWith(autoPauseOnWordTap: value),
                ),
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsSwitchTile(
                key: const ValueKey<String>('audio_routing_background_switch'),
                tokens: tokens,
                title: '允许后台连续播放音频',
                helper: '切到其他应用或锁屏后仍可继续播放；关闭后离开应用即暂停。',
                value: studyPrefs.backgroundPlayback,
                onChanged: (value) => _updateStudyPlayback(
                  studyPrefs.copyWith(backgroundPlayback: value),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SettingsCaption(tokens: tokens, text: '跟读体验'),
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _SettingsSwitchTile(
                key: const ValueKey<String>(
                  'settings_shadow_auto_compare_switch',
                ),
                tokens: tokens,
                title: '录完自动原声与自录对比',
                helper: '停录后自动先播一遍当前句原声，再播一遍你的跟读录音。',
                value: shadowAutoCompare,
                onChanged: _updateShadowAutoCompare,
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsSwitchTile(
                key: const ValueKey<String>(
                  'settings_shadow_echo_auto_pause_switch',
                ),
                tokens: tokens,
                title: '回声自动暂停',
                helper: '每句播完自动停下，留出开口跟读时间，按空格或继续继续播放。',
                value: shadowingConfig.echoAutoPause,
                onChanged: (value) => _updateShadowingConfig(
                  shadowingConfig.copyWith(echoAutoPause: value),
                ),
              ),
              _SettingsDivider(tokens: tokens),
              _SettingsSwitchTile(
                key: const ValueKey<String>(
                  'settings_shadow_skip_silence_switch',
                ),
                tokens: tokens,
                title: '跳过静音空白',
                helper: '自动跳过台词之间过长的无声停顿，跟读节奏更紧凑。',
                value: shadowingConfig.skipSilence,
                onChanged: (value) => _updateShadowingConfig(
                  shadowingConfig.copyWith(skipSilence: value),
                ),
              ),
              _SettingsDivider(tokens: tokens),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '单句连读次数',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '每句台词连续重复播放的遍数，默认 1x。',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final count in const <int>[1, 2, 3, 5])
                          ChoiceChip(
                            key: ValueKey<String>(
                              'settings_shadow_repeat_$count',
                            ),
                            label: Text('${count}x'),
                            selected: shadowingConfig.repeatCount == count,
                            onSelected: (_) => _updateShadowingConfig(
                              shadowingConfig.copyWith(repeatCount: count),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              _SettingsDivider(tokens: tokens),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '切片最大时长上限',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '时间轴单次截取允许框选的最大秒数。',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 8,
                      children: <Widget>[
                        for (final seconds in SettingsRepository
                            .clipMaxDurationOptions)
                          ChoiceChip(
                            key: ValueKey<String>(
                              'settings_clip_max_${seconds}s',
                            ),
                            label: Text('${seconds}s'),
                            selected: clipMaxDurationSec == seconds,
                            onSelected: (_) =>
                                _updateClipMaxDurationSec(seconds),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SettingsCaption(tokens: tokens, text: '音频输入与输出设备'),
        _buildAudioRoutingCard(
          tokens,
          studyPrefs,
          shadowingConfig,
          inputDevices,
          outputDevices,
          effectiveInputId,
          effectiveOutputId,
          selectedInput,
          showHfpWarning,
          audioPrefs,
          isDesktopPlatform,
          audioDevicesLoadError: audioDevicesLoadError,
        ),
      ],
    );
  }

  Widget _buildAudioRoutingCard(
    EchoStyleTokens tokens,
    StudyPlaybackSettings studyPrefs,
    ShadowingConfig shadowingConfig,
    List<AudioDeviceInfo> inputDevices,
    List<AudioDeviceInfo> outputDevices,
    String? effectiveInputId,
    String? effectiveOutputId,
    AudioDeviceInfo? selectedInput,
    bool showHfpWarning,
    AudioDevicePrefs audioPrefs,
    bool isDesktopPlatform, {
    String? audioDevicesLoadError,
  }) {
    AudioDeviceInfo? selectedOutput;
    for (final device in outputDevices) {
      if (device.id == effectiveOutputId) {
        selectedOutput = device;
        break;
      }
    }
    return KeyedSubtree(
      key: const ValueKey<String>('audio_routing_card'),
      child: _V6Card(
        key: const ValueKey<String>('settings_audio_routing_card'),
        tokens: tokens,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '音频输入与输出设备',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '已默认开启蓝牙防降质保护；桌面端可独立指定录音麦克风与播放设备并现场测试。',
              style: TextStyle(color: tokens.textSecondary, fontSize: 11.5),
            ),
            const SizedBox(height: 12),
            if (isDesktopPlatform) ...<Widget>[
              KeyedSubtree(
                key: const ValueKey<String>('audio_routing_input_dropdown'),
                child: _AudioDropdown(
                  tokens: tokens,
                  label: '麦克风输入设备（独立于耳机输出）',
                  value: effectiveInputId,
                  settingKey: 'settings_audio_input_dropdown',
                  emptyLabel: '自动防 HFP 降质（推荐内置麦克风）',
                  devices: inputDevices,
                  onChanged: (value) {
                    unawaited(
                      _updateAudioDevicePrefs(
                        value == null
                            ? audioPrefs.copyWith(clearInput: true)
                            : audioPrefs.copyWith(preferredInputDeviceId: value),
                        inputName: _findDeviceName(inputDevices, value),
                        outputName: selectedOutput?.name,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  _SmallActionButton(
                    key: const ValueKey<String>('settings_test_mic_btn'),
                    tokens: tokens,
                    label: _isTestingMic ? '停止并回放' : '测试麦克风',
                    primary: _isTestingMic,
                    onTap: () => unawaited(_toggleMicTest(effectiveInputId)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        key: const ValueKey<String>('settings_mic_level_bar'),
                        minHeight: 6,
                        value: _isTestingMic ? _micTestLevel : 0.0,
                        backgroundColor: tokens.bgElevated,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          _micTestLevel > 0.7
                              ? tokens.danger
                              : tokens.accentAcoustic,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_micTestStatus != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  _micTestStatus!,
                  key: const ValueKey<String>('settings_mic_test_status'),
                  style: TextStyle(
                    color: _micTestIsError
                        ? tokens.danger
                        : tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              KeyedSubtree(
                key: const ValueKey<String>('audio_routing_output_dropdown'),
                child: _AudioDropdown(
                  tokens: tokens,
                  label: '音频输出设备',
                  value: effectiveOutputId,
                  settingKey: 'settings_audio_output_dropdown',
                  emptyLabel: '跟随系统默认高音质输出',
                  devices: outputDevices,
                  onChanged: (value) {
                    unawaited(
                      _updateAudioDevicePrefs(
                        value == null
                            ? audioPrefs.copyWith(clearOutput: true)
                            : audioPrefs.copyWith(
                                preferredOutputDeviceId: value,
                              ),
                        inputName: selectedInput?.name,
                        outputName: _findDeviceName(outputDevices, value),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  _SmallActionButton(
                    key: const ValueKey<String>('settings_test_speaker_btn'),
                    tokens: tokens,
                    label: _isTestingSpeaker ? '播放中…' : '测试扬声器',
                    onTap: _isTestingSpeaker
                        ? null
                        : () => unawaited(
                              _runSpeakerTest(
                                effectiveOutputId,
                                selectedOutput?.name,
                              ),
                            ),
                  ),
                ],
              ),
              if (_speakerTestStatus != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  _speakerTestStatus!,
                  key: const ValueKey<String>('settings_speaker_test_status'),
                  style: TextStyle(
                    color: _speakerTestIsError
                        ? tokens.danger
                        : tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ],
              if (audioDevicesLoadError != null ||
                  _audioRoutingError != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _audioRoutingError ?? '音频设备枚举失败：$audioDevicesLoadError',
                  key: const ValueKey<String>('settings_audio_routing_error'),
                  style: TextStyle(
                    color: tokens.danger,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              if (showHfpWarning && selectedInput != null) ...<Widget>[
                const SizedBox(height: 10),
                KeyedSubtree(
                  key: const ValueKey<String>('audio_routing_hfp_warning'),
                  child: Text(
                    '警告：所选麦克风「${selectedInput.name}」为蓝牙通话模式 (HFP)，可能将耳机音质降级为 8kHz 单声道。',
                    key: const ValueKey<String>('settings_audio_hfp_warning'),
                    style: TextStyle(
                      color: tokens.danger,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ] else
              KeyedSubtree(
                key: const ValueKey<String>('audio_routing_mobile_info'),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '手机端由系统音频路由自动托管蓝牙耳机与机身麦克风',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 11,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsTopBar extends StatelessWidget {
  const _SettingsTopBar({
    required this.tokens,
    required this.title,
    required this.showBack,
    required this.showDone,
    required this.onBack,
    required this.onDone,
  });

  final EchoStyleTokens tokens;
  final String title;
  final bool showBack;
  final bool showDone;
  final VoidCallback onBack;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: showBack
                ? EchoNavButton.back(
                    key: const ValueKey<String>('settings_back_btn'),
                    onPressed: onBack,
                  )
                : const SizedBox(width: 34),
          ),
          Text(
            title,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (showDone)
            Align(
              alignment: Alignment.centerRight,
              child: _PillActionButton(
                key: const ValueKey<String>('settings_cefr_done_btn'),
                tokens: tokens,
                label: '完成',
                onTap: onDone,
              ),
            )
          else
            const Align(
              alignment: Alignment.centerRight,
              child: SizedBox(width: 32),
            ),
        ],
      ),
    );
  }
}

class _SettingsBody extends StatelessWidget {
  const _SettingsBody({
    required this.child,
    this.maxWidth = 540,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    Key? key,
    required this.tokens,
    required this.label,
    this.trailing,
    this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String label;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: _renderKey,
      color: tokens.bgSurface,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              trailing ??
                  EchoV6Icon(
                    EchoV6IconKind.chev,
                    size: 14,
                    color: tokens.textTertiary,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsDivider extends StatelessWidget {
  const _SettingsDivider({required this.tokens});

  final EchoStyleTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Divider(height: 1, thickness: 1, color: tokens.borderSubtle);
  }
}

class _V6Card extends StatelessWidget {
  const _V6Card({
    Key? key,
    required this.tokens,
    required this.padding,
    required this.child,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: _renderKey,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        boxShadow: tokens.cardShadows,
      ),
      child: Material(
        color: tokens.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          side: tokens.subtleBorderSide,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class _SettingsCaption extends StatelessWidget {
  const _SettingsCaption({required this.tokens, required this.text});

  final EchoStyleTokens tokens;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: tokens.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SettingsHelperText extends StatelessWidget {
  const _SettingsHelperText({required this.tokens, required this.text});

  final EchoStyleTokens tokens;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        text,
        style: TextStyle(
          color: tokens.textSecondary,
          fontSize: 11,
          height: 1.35,
        ),
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  const _SettingsSwitchTile({
    Key? key,
    required this.tokens,
    required this.title,
    required this.helper,
    required this.value,
    required this.onChanged,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String title;
  final String helper;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      key: _renderKey,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      title: Text(title),
      subtitle: Text(
        helper,
        style: TextStyle(
          color: tokens.textSecondary,
          fontSize: 11,
          height: 1.35,
        ),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _LanguageRow extends StatelessWidget {
  const _LanguageRow({
    Key? key,
    required this.tokens,
    required this.languageCode,
    required this.languageName,
    required this.level,
    required this.levelName,
    required this.selected,
    required this.onRowTap,
    required this.onLevelTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String languageCode;
  final String languageName;
  final CefrLevel level;
  final String levelName;
  final bool selected;
  final VoidCallback onRowTap;
  final VoidCallback? onLevelTap;

  @override
  Widget build(BuildContext context) {
    final palette = EchoV6Palettes.cefrLevel(level.label);
    final badgePill = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            levelName,
            style: TextStyle(
              color: palette.solid,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (selected && onLevelTap != null) ...<Widget>[
            const SizedBox(width: 3),
            EchoV6Icon(
              EchoV6IconKind.chev,
              size: 11,
              color: palette.solid,
            ),
          ],
        ],
      ),
    );
    final badgeWidget = selected && onLevelTap != null
        ? Material(
            color: palette.softBg,
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            child: InkWell(
              key: ValueKey<String>('settings_lang_level_$languageCode'),
              onTap: onLevelTap,
              borderRadius: BorderRadius.circular(tokens.pillRadius),
              child: badgePill,
            ),
          )
        : MouseRegion(
            cursor: SystemMouseCursors.basic,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: Semantics(
                button: false,
                enabled: false,
                label: '$languageName $levelName 只读',
                child: Opacity(
                  opacity: 0.55,
                  child: DecoratedBox(
                    key: ValueKey<String>('settings_lang_level_$languageCode'),
                    decoration: BoxDecoration(
                      color: palette.softBg,
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                    ),
                    child: badgePill,
                  ),
                ),
              ),
            ),
          );

    return Material(
      key: _renderKey,
      color: tokens.bgSurface,
      child: InkWell(
        onTap: onRowTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: selected ? tokens.accentPrimary : tokens.bgSurface,
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(
                    BorderSide(
                      color: selected
                          ? tokens.accentPrimary
                          : tokens.borderSubtle,
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: selected
                    ? EchoV6Icon(
                        EchoV6IconKind.check,
                        size: 12,
                        color: tokens.onAccentPrimary,
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  languageName,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              badgeWidget,
            ],
          ),
        ),
      ),
    );
  }
}

class _CefrPickerBar extends StatelessWidget {
  const _CefrPickerBar({
    Key? key,
    required this.level,
    required this.displayLabel,
    required this.name,
    required this.description,
    required this.selected,
    required this.tokens,
    required this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final CefrLevel level;
  final String displayLabel;
  final String name;
  final String description;
  final bool selected;
  final EchoStyleTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = EchoV6Palettes.cefrLevel(level.label);
    return Padding(
      key: _renderKey,
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? palette.softBg : tokens.bgCanvas,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: palette.solid,
                  borderRadius: BorderRadius.circular(tokens.cardRadius),
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      displayLabel,
                      style: TextStyle(
                        color: tokens.onAccentPrimary,
                        fontFamily: tokens.monoFontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      name,
                      style: TextStyle(
                        color: tokens.onAccentPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (selected)
                      Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: tokens.onAccentPrimary,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: EchoV6Icon(
                          EchoV6IconKind.check,
                          size: 12,
                          color: palette.solid,
                        ),
                      ),
                  ],
                ),
              ),
              if (selected)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 11, 16, 14),
                  child: Text(
                    description,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentBar extends StatelessWidget {
  const _SegmentBar({
    required this.tokens,
    required this.children,
  });

  final EchoStyleTokens tokens;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      child: Row(
        children: <Widget>[
          for (var index = 0; index < children.length; index++) ...<Widget>[
            if (index > 0) const SizedBox(width: 4),
            Expanded(child: children[index]),
          ],
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    Key? key,
    required this.tokens,
    required this.label,
    required this.selected,
    required this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: _renderKey,
      color: selected ? tokens.accentPrimary : tokens.bgElevated,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? tokens.onAccentPrimary : tokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StylePresetCard extends StatelessWidget {
  const _StylePresetCard({
    Key? key,
    required this.tokens,
    required this.preset,
    required this.selected,
    required this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final EchoStylePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: _renderKey,
      color: selected ? tokens.accentPrimarySoft : tokens.bgSurface,
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.cardRadius),
            border: Border.fromBorderSide(
              BorderSide(
                color: selected ? tokens.accentPrimary : tokens.borderSubtle,
              ),
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            preset.displayName,
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.bgElevated,
                            borderRadius:
                                BorderRadius.circular(tokens.pillRadius),
                          ),
                          child: Text(
                            preset.tag,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      preset.subtitle,
                      style: TextStyle(color: tokens.textSecondary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Row(
                children: <Widget>[
                  for (final swatch in preset.swatches)
                    Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: swatch,
                          shape: BoxShape.circle,
                          border: Border.fromBorderSide(tokens.subtleBorderSide),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({
    Key? key,
    required this.tokens,
    required this.title,
    required this.size,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String title;
  final String size;

  @override
  Widget build(BuildContext context) {
    return _V6Card(
      key: _renderKey,
      tokens: tokens,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgElevated,
                        borderRadius: BorderRadius.circular(tokens.pillRadius),
                      ),
                      child: Text(
                        '未安装',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  size,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.bgElevated,
              borderRadius: BorderRadius.circular(tokens.controlRadius),
              border: Border.fromBorderSide(tokens.subtleBorderSide),
            ),
            child: Text(
              '不可用',
              style: TextStyle(
                color: tokens.textTertiary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AudioDropdown extends StatelessWidget {
  const _AudioDropdown({
    required this.tokens,
    required this.label,
    required this.value,
    required this.settingKey,
    required this.emptyLabel,
    required this.devices,
    required this.onChanged,
  });

  final EchoStyleTokens tokens;
  final String label;
  final String? value;
  final String settingKey;
  final String emptyLabel;
  final List<AudioDeviceInfo> devices;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return EchoSelectField<String?>(
      fieldKey: ValueKey<String>(settingKey),
      label: label,
      dialogTitle: label,
      value: value,
      placeholder: emptyLabel,
      options: <EchoSelectOption<String?>>[
        EchoSelectOption<String?>(value: null, label: emptyLabel),
        for (final device in devices)
          EchoSelectOption<String?>(value: device.id, label: device.name),
      ],
      onChanged: onChanged,
    );
  }
}

class _PillActionButton extends StatelessWidget {
  const _PillActionButton({
    Key? key,
    required this.tokens,
    required this.label,
    required this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: _renderKey,
      color: tokens.accentPrimary,
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              color: tokens.onAccentPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallActionButton extends StatelessWidget {
  const _SmallActionButton({
    Key? key,
    required this.tokens,
    required this.label,
    required this.onTap,
    this.primary = false,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final background = primary ? tokens.accentPrimary : tokens.bgElevated;
    final foreground = primary ? tokens.onAccentPrimary : tokens.textPrimary;
    return Material(
      key: _renderKey,
      color: background,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
