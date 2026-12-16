import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_providers.dart';
import 'settings_repository.dart';

/// Complete Stage 1 Settings screen featuring 6-level CEFR accordion,
/// appearance & locale toggles, vocab recognition preferences, Dictation Deck
/// Configuration, and `TempCache/` + orphan storage cleanup.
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
  String? _expandedLanguageCode;
  bool _hydrated = false;
  String? _gatewayStatusMessage;
  bool _gatewayStatusIsError = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _hydrateInitial());
  }

  Future<void> _hydrateInitial() async {
    if (_hydrated) return;
    _hydrated = true;
    final repo = ref.read(settingsRepositoryProvider);
    final lang = ref.read(settingsActiveLanguageProvider);
    final profileRes = await repo.loadLanguageProfile(lang);
    final prefsRes = await repo.loadVocabPrefs(lang);
    final savedStyleId = await repo.loadStyleId();
    final savedGatewayUrl = await repo.loadSubtitleGatewayBaseUrl();
    if (!mounted) return;
    if (savedStyleId != null && savedStyleId.isNotEmpty) {
      ref.read(settingsStyleIdProvider.notifier).state = savedStyleId;
      ref.read(settingsOnStyleIdChangedProvider)?.call(savedStyleId);
    }
    ref.read(settingsSubtitleGatewayUrlProvider.notifier).state = savedGatewayUrl;
    ref.read(settingsOnSubtitleGatewayUrlChangedProvider)?.call(savedGatewayUrl);
    profileRes.fold(
      onOk: (profile) {
        final cefr = CefrLevel.parse(profile.cefrLevel);
        ref.read(settingsCefrLevelProvider.notifier).state = cefr;
        ref.read(settingsOnCefrChangedProvider)?.call(cefr);
      },
      onErr: (_) {},
    );
    prefsRes.fold(
      onOk: (prefs) {
        ref.read(settingsVocabPrefsProvider.notifier).state = prefs;
        ref.read(settingsOnVocabPrefsChangedProvider)?.call(prefs);
      },
      onErr: (_) {},
    );
  }

  Future<void> _selectCefr(CefrLevel level) async {
    final lang = ref.read(settingsActiveLanguageProvider);
    final res =
        await ref.read(settingsRepositoryProvider).updateCefrLevel(lang, level);
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        ref.read(settingsCefrLevelProvider.notifier).state = level;
        ref.read(settingsOnCefrChangedProvider)?.call(level);
      },
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  Future<void> _updateThemeMode(ThemeMode mode) async {
    ref.read(settingsThemeModeProvider.notifier).state = mode;
    ref.read(settingsOnThemeModeChangedProvider)?.call(mode);
    await ref.read(settingsRepositoryProvider).saveThemeModeName(mode.name);
  }

  Future<void> _updateStylePreset(String presetId) async {
    ref.read(settingsStyleIdProvider.notifier).state = presetId;
    ref.read(settingsOnStyleIdChangedProvider)?.call(presetId);
    await ref.read(settingsRepositoryProvider).saveStyleId(presetId);
  }

  Future<void> _updateLocale(Locale locale) async {
    ref.read(settingsLocaleProvider.notifier).state = locale;
    ref.read(settingsOnLocaleChangedProvider)?.call(locale);
    await ref.read(settingsRepositoryProvider).saveLocaleCode(locale.languageCode);
  }

  Future<void> _updateVocabPrefs(VocabRecognitionPrefs next) async {
    final lang = ref.read(settingsActiveLanguageProvider);
    ref.read(settingsVocabPrefsProvider.notifier).state = next;
    ref.read(settingsOnVocabPrefsChangedProvider)?.call(next);
    await ref.read(settingsRepositoryProvider).saveVocabPrefs(lang, next);
  }

  Future<void> _updateDictationConfig(DictationDeckSettings next) async {
    final lang = ref.read(settingsActiveLanguageProvider);
    await ref.read(settingsRepositoryProvider).saveDictationConfig(lang, next);
    if (mounted) ref.read(settingsRefreshTickProvider.notifier).state++;
  }

  Future<void> _updateStudyPlayback(StudyPlaybackSettings next) async {
    await ref.read(settingsRepositoryProvider).saveStudyPlaybackSettings(next);
    if (mounted) ref.read(settingsRefreshTickProvider.notifier).state++;
  }

  Future<void> _updateAudioDevicePrefs(AudioDevicePrefs next) async {
    await ref.read(settingsRepositoryProvider).saveAudioDevicePrefs(next);
    await ref.read(settingsAudioSessionBridgeProvider).selectWindowsDevices(
          inputDeviceId: next.preferredInputDeviceId,
          outputDeviceId: next.preferredOutputDeviceId,
        );
    ref.read(settingsOnAudioDevicesChangedProvider)?.call(
          next.preferredInputDeviceId,
          next.preferredOutputDeviceId,
        );
    if (mounted) ref.read(settingsRefreshTickProvider.notifier).state++;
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

  Future<void> _cleanCache() async {
    final res = await ref.read(storageMaintenanceProvider).cleanCacheAndOrphans();
    if (!mounted) return;
    res.fold(
      onOk: (report) {
        ref.read(settingsRefreshTickProvider.notifier).state++;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '已清理 ${_formatStorageBytes(report.deletedTempBytes)} 临时缓存与 '
              '${report.deletedOrphanCount} 个孤儿资源，已完整保留离线切片音频',
            ),
          ),
        );
      },
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  Future<void> _editGatewayUrl(String currentUrl) async {
    final savedUrl = await showDialog<String>(
      context: context,
      builder: (_) => _GatewayConfigDialog(initialUrl: currentUrl),
    );
    if (savedUrl == null || !mounted) return;

    if (savedUrl.isEmpty) {
      await ref
          .read(settingsRepositoryProvider)
          .saveSubtitleGatewayBaseUrl('');
      if (!mounted) return;
    }

    ref.read(settingsSubtitleGatewayUrlProvider.notifier).state = savedUrl;
    ref.read(settingsOnSubtitleGatewayUrlChangedProvider)?.call(savedUrl);
    setState(() {
      _gatewayStatusMessage = savedUrl.isEmpty
          ? '已清空网关地址，在线字幕检索与智能翻译将提示未配置'
          : '已保存网关地址：$savedUrl';
      _gatewayStatusIsError = false;
    });
  }

  Future<void> _testCurrentGateway(String gatewayUrl) async {
    final res = await ref.read(settingsGatewayHealthCheckProvider)(gatewayUrl);
    if (!mounted) return;
    setState(() {
      res.fold(
        onOk: (_) {
          _gatewayStatusMessage = '网关连通正常（$gatewayUrl）';
          _gatewayStatusIsError = false;
        },
        onErr: (err) {
          _gatewayStatusMessage = err.message;
          _gatewayStatusIsError = true;
        },
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final cefr = ref.watch(settingsCefrLevelProvider);
    final themeMode = ref.watch(settingsThemeModeProvider);
    final currentPresetId = ref.watch(settingsStyleIdProvider);
    final locale = ref.watch(settingsLocaleProvider);
    final onReplayOnboarding = ref.watch(settingsOnReplayOnboardingProvider);
    final vocabPrefs = ref.watch(settingsVocabPrefsProvider);
    final studyPrefs = ref.watch(settingsStudyPlaybackProvider).valueOrNull ??
        const StudyPlaybackSettings();
    final dictationCfg =
        ref.watch(settingsDictationConfigProvider).valueOrNull ??
            const DictationDeckSettings();
    final mediaOptions = ref.watch(settingsMediaOptionsProvider).valueOrNull ??
        const <DictationMediaOption>[];
    final audioDevices = ref.watch(settingsAudioDevicesProvider).valueOrNull ??
        const <AudioDeviceInfo>[];
    final audioPrefs = ref.watch(settingsAudioDevicePrefsProvider).valueOrNull ??
        const AudioDevicePrefs();
    final gatewayUrl = ref.watch(settingsSubtitleGatewayUrlProvider);
    final storageStats = ref.watch(settingsStorageStatsProvider).valueOrNull;

    final inputDevices =
        audioDevices.where((d) => d.isInput).toList(growable: false);
    final outputDevices =
        audioDevices.where((d) => !d.isInput).toList(growable: false);
    final effectiveInputId = inputDevices.any(
      (d) => d.id == audioPrefs.preferredInputDeviceId,
    )
        ? audioPrefs.preferredInputDeviceId
        : null;
    final effectiveOutputId = outputDevices.any(
      (d) => d.id == audioPrefs.preferredOutputDeviceId,
    )
        ? audioPrefs.preferredOutputDeviceId
        : null;
    AudioDeviceInfo? selectedIn;
    for (final d in inputDevices) {
      if (d.id == effectiveInputId) {
        selectedIn = d;
        break;
      }
    }
    final showHfpWarning = selectedIn != null &&
        (selectedIn.isHandsFree || isLikelyBluetoothHandsFree(selectedIn.name));

    final isEnExpanded = _expandedLanguageCode == 'en';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (widget.onBack != null)
                    OutlinedButton.icon(
                      key: const ValueKey<String>('settings_back_btn'),
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back, size: 16),
                      label: const Text('返回我的'),
                    ),
                  if (widget.onBack != null) const SizedBox(width: 12),
                  Text(
                    '设置',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _SectionTitle(tokens: tokens, title: '界面语言与学习语种等级'),
              Card(
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          const Expanded(child: Text('界面显示语言')),
                          Wrap(
                            spacing: 8,
                            children: <Widget>[
                              ChoiceChip(
                                key: const ValueKey<String>('settings_locale_zh'),
                                label: const Text('简体中文'),
                                selected: locale.languageCode == 'zh',
                                onSelected: (_) =>
                                    _updateLocale(const Locale('zh')),
                              ),
                              ChoiceChip(
                                key: const ValueKey<String>('settings_locale_en'),
                                label: const Text('English'),
                                selected: locale.languageCode == 'en',
                                onSelected: (_) =>
                                    _updateLocale(const Locale('en')),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      key: const ValueKey<String>('settings_lang_row_en'),
                      title: const Text('英语（English）'),
                      subtitle: Text('当前词汇分级阈值：${cefr.label}'),
                      trailing: Icon(
                        isEnExpanded ? Icons.expand_less : Icons.expand_more,
                      ),
                      onTap: () => setState(() {
                        _expandedLanguageCode = isEnExpanded ? null : 'en';
                      }),
                    ),
                    AnimatedCrossFade(
                      firstChild: const SizedBox.shrink(),
                      secondChild: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '选择 CEFR 等级（A1–C2）',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                for (final level in CefrLevel.values)
                                  ChoiceChip(
                                    key: ValueKey<String>(
                                      'settings_cefr_${level.label}',
                                    ),
                                    label: Text(level.label),
                                    selected: cefr == level,
                                    onSelected: (_) => _selectCefr(level),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      crossFadeState: isEnExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 180),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('日语 / 法语等更多语种词典包'),
                      subtitle: Text(
                        'Stage 2 离线扩展支持',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionTitle(tokens: tokens, title: '外观与视觉风格'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text('明暗模式'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: <Widget>[
                          ChoiceChip(
                            key: const ValueKey<String>('settings_theme_system'),
                            label: const Text('跟随系统'),
                            selected: themeMode == ThemeMode.system,
                            onSelected: (_) =>
                                _updateThemeMode(ThemeMode.system),
                          ),
                          ChoiceChip(
                            key: const ValueKey<String>('settings_theme_light'),
                            label: const Text('浅色'),
                            selected: themeMode == ThemeMode.light,
                            onSelected: (_) => _updateThemeMode(ThemeMode.light),
                          ),
                          ChoiceChip(
                            key: const ValueKey<String>('settings_theme_dark'),
                            label: const Text('深色'),
                            selected: themeMode == ThemeMode.dark,
                            onSelected: (_) => _updateThemeMode(ThemeMode.dark),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text('主题风格'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          for (final preset in EchoStyleRegistry.presets)
                            ChoiceChip(
                              key: ValueKey<String>(
                                'settings_style_${preset.id}',
                              ),
                              label: Text(
                                '${preset.displayName} · ${preset.highlightLabel}',
                              ),
                              selected: EchoStyleRegistry.isPresetSelected(
                                currentPresetId,
                                preset.id,
                              ),
                              onSelected: (_) => _updateStylePreset(preset.id),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _SectionTitle(tokens: tokens, title: '学习偏好与播控'),
              Card(
                child: Column(
                  children: <Widget>[
                    SwitchListTile(
                      key: const ValueKey<String>('settings_vocab_highlight_switch'),
                      title: const Text('生词高亮'),
                      subtitle: const Text('在精听字幕中高亮高于当前 CEFR 等级的生词'),
                      value: vocabPrefs.highlightUnfamiliar,
                      onChanged: (v) => _updateVocabPrefs(
                        vocabPrefs.copyWith(highlightUnfamiliar: v),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      key: const ValueKey<String>('settings_vocab_blind_switch'),
                      title: const Text('盲听模式仅透出生词'),
                      value: vocabPrefs.blindRevealUnfamiliarOnly,
                      onChanged: (v) => _updateVocabPrefs(
                        vocabPrefs.copyWith(blindRevealUnfamiliarOnly: v),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      key: const ValueKey<String>('settings_vocab_autoadd_switch'),
                      title: const Text('自动将生词加入闪卡'),
                      subtitle: const Text('默认关闭，建议手动收入更有针对性'),
                      value: vocabPrefs.autoAddToFlashcards,
                      onChanged: (v) => _updateVocabPrefs(
                        vocabPrefs.copyWith(autoAddToFlashcards: v),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('点词查词时自动暂停'),
                      value: studyPrefs.autoPauseOnWordTap,
                      onChanged: (v) => _updateStudyPlayback(
                        studyPrefs.copyWith(autoPauseOnWordTap: v),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('允许后台连续播放音频'),
                      value: studyPrefs.backgroundPlayback,
                      onChanged: (v) => _updateStudyPlayback(
                        studyPrefs.copyWith(backgroundPlayback: v),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionTitle(tokens: tokens, title: '跟读音频路由与设备'),
              Card(
                key: const ValueKey<String>('settings_audio_routing_card'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        '播放阶段保持蓝牙 A2DP 立体声，跟读录音默认强制切换至独立内置/桌面麦克风以防跌落 8kHz 通话音质。',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      InputDecorator(
                        decoration: const InputDecoration(
                          labelText: '麦克风输入设备（独立于耳机输出）',
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String?>(
                            key: const ValueKey<String>(
                              'settings_audio_input_dropdown',
                            ),
                            isExpanded: true,
                            value: effectiveInputId,
                            items: <DropdownMenuItem<String?>>[
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('自动防 HFP 降质（推荐内置麦克风）'),
                              ),
                              for (final d in inputDevices)
                                DropdownMenuItem<String?>(
                                  value: d.id,
                                  child: Text(d.name),
                                ),
                            ],
                            onChanged: (val) => _updateAudioDevicePrefs(
                              val == null
                                  ? audioPrefs.copyWith(clearInput: true)
                                  : audioPrefs.copyWith(
                                      preferredInputDeviceId: val,
                                    ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      InputDecorator(
                        decoration: const InputDecoration(
                          labelText: '音频输出设备',
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String?>(
                            key: const ValueKey<String>(
                              'settings_audio_output_dropdown',
                            ),
                            isExpanded: true,
                            value: effectiveOutputId,
                            items: <DropdownMenuItem<String?>>[
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('跟随系统默认高音质输出'),
                              ),
                              for (final d in outputDevices)
                                DropdownMenuItem<String?>(
                                  value: d.id,
                                  child: Text(d.name),
                                ),
                            ],
                            onChanged: (val) => _updateAudioDevicePrefs(
                              val == null
                                  ? audioPrefs.copyWith(clearOutput: true)
                                  : audioPrefs.copyWith(
                                      preferredOutputDeviceId: val,
                                    ),
                            ),
                          ),
                        ),
                      ),
                      if (showHfpWarning) ...<Widget>[
                        const SizedBox(height: 10),
                        Text(
                          '警告：所选麦克风「${selectedIn.name}」为蓝牙通话模式 (HFP)，可能将耳机音质降级为 8kHz 单声道。',
                          key: const ValueKey<String>('settings_audio_hfp_warning'),
                          style: TextStyle(
                            color: tokens.danger,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _SectionTitle(tokens: tokens, title: '在线字幕与智能翻译网关'),
              Card(
                key: const ValueKey<String>('settings_gateway_card'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      ListTile(
                        key: const ValueKey<String>('settings_gateway_url_tile'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('字幕与智能翻译网关地址'),
                        subtitle: Text(
                          gatewayUrl.isEmpty
                              ? '未配置（请点击右侧配置您的自建网关 URL，离线学习功能不受影响）'
                              : gatewayUrl,
                          style: TextStyle(
                            color: gatewayUrl.isEmpty
                                ? tokens.textSecondary
                                : tokens.textPrimary,
                            fontFamily: gatewayUrl.isEmpty
                                ? null
                                : tokens.monoFontFamily,
                            fontSize: 12.5,
                          ),
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          children: <Widget>[
                            if (gatewayUrl.isNotEmpty)
                              OutlinedButton(
                                key: const ValueKey<String>(
                                  'settings_gateway_probe_btn',
                                ),
                                onPressed: () => _testCurrentGateway(gatewayUrl),
                                child: const Text('检测'),
                              ),
                            FilledButton.tonal(
                              key: const ValueKey<String>(
                                'settings_gateway_config_btn',
                              ),
                              onPressed: () => _editGatewayUrl(gatewayUrl),
                              child: const Text('配置'),
                            ),
                          ],
                        ),
                        onTap: () => _editGatewayUrl(gatewayUrl),
                      ),
                      if (_gatewayStatusMessage != null) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          _gatewayStatusMessage!,
                          key: const ValueKey<String>(
                            'settings_gateway_status_text',
                          ),
                          style: TextStyle(
                            color: _gatewayStatusIsError
                                ? tokens.danger
                                : tokens.success,
                            fontSize: 12.5,
                          ),
                        ),
                      ] else if (gatewayUrl.isEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          '提示：未部署或不可达时，「在线检索字幕」与「智能翻译」会提示前往此处配置服务地址。',
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _SectionTitle(
                tokens: tokens,
                title: '听写题库配置（入口页已保持纯净，配置全部收口于此）',
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text('每轮听写句数'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: <Widget>[
                          for (final size in const <int>[5, 10, 20, 0])
                            ChoiceChip(
                              key: ValueKey<String>(
                                'settings_dictation_batch_$size',
                              ),
                              label: Text(size == 0 ? '无限' : '$size 句'),
                              selected: dictationCfg.batchSize == size,
                              onSelected: (_) => _updateDictationConfig(
                                dictationCfg.copyWith(batchSize: size),
                              ),
                            ),
                        ],
                      ),
                      const Divider(height: 20),
                      SwitchListTile(
                        key: const ValueKey<String>('settings_dictation_src_clips'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('切片与收藏句子'),
                        value: dictationCfg.enableClipsAndFavorites,
                        onChanged: (v) => _updateDictationConfig(
                          dictationCfg.copyWith(enableClipsAndFavorites: v),
                        ),
                      ),
                      SwitchListTile(
                        key: const ValueKey<String>(
                          'settings_dictation_src_intensive',
                        ),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('精听课程句子'),
                        value: dictationCfg.enableIntensiveCues,
                        onChanged: (v) => _updateDictationConfig(
                          dictationCfg.copyWith(enableIntensiveCues: v),
                        ),
                      ),
                      SwitchListTile(
                        key: const ValueKey<String>(
                          'settings_dictation_src_mistake',
                        ),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('错题库与遗忘闪卡句子'),
                        value: dictationCfg.enableMistakePool,
                        onChanged: (v) => _updateDictationConfig(
                          dictationCfg.copyWith(enableMistakePool: v),
                        ),
                      ),
                      if (mediaOptions.isNotEmpty) ...<Widget>[
                        const Divider(height: 20),
                        Text(
                          '纳入听写范围的媒体素材（默认全选）',
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final media in mediaOptions)
                          CheckboxListTile(
                            key: ValueKey<String>(
                              'settings_dictation_media_${media.id}',
                            ),
                            contentPadding: EdgeInsets.zero,
                            title: Text(media.title),
                            value: !dictationCfg.excludedMediaIds
                                .contains(media.id),
                            onChanged: (checked) {
                              final nextExcluded = Set<String>.from(
                                dictationCfg.excludedMediaIds,
                              );
                              if (checked ?? true) {
                                nextExcluded.remove(media.id);
                              } else {
                                nextExcluded.add(media.id);
                              }
                              _updateDictationConfig(
                                dictationCfg.copyWith(
                                  excludedMediaIds:
                                      nextExcluded.toList(growable: false),
                                ),
                              );
                            },
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _SectionTitle(tokens: tokens, title: '存储空间与离线缓存'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        '临时缓存：${_formatStorageBytes(storageStats?.tempCacheBytes ?? 0)} · '
                        '孤儿条目：${storageStats?.orphanBlobCount ?? 0}',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '离线切片音频资产：${_formatStorageBytes(storageStats?.persistentAssetBytes ?? 0)}（受保护，绝不误删）',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonal(
                          key: const ValueKey<String>('settings_clean_cache_btn'),
                          onPressed: _cleanCache,
                          child: const Text('清理缓存'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: ListTile(
                  key: const ValueKey<String>('settings_replay_onboarding_btn'),
                  leading: Icon(
                    Icons.explore_outlined,
                    color: tokens.accentPrimary,
                  ),
                  title: const Text('查看首次使用引导'),
                  subtitle: Text(
                    '重看语种等级设定与生词高亮实时字幕预览',
                    style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: onReplayOnboarding,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GatewayConfigDialog extends ConsumerStatefulWidget {
  const _GatewayConfigDialog({required this.initialUrl});

  final String initialUrl;

  @override
  ConsumerState<_GatewayConfigDialog> createState() =>
      _GatewayConfigDialogState();
}

class _GatewayConfigDialogState extends ConsumerState<_GatewayConfigDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialUrl);
  String? _error;
  String? _info;
  bool _testing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _testConnectivity() async {
    setState(() {
      _testing = true;
      _error = null;
      _info = null;
    });
    final res = await ref.read(settingsGatewayHealthCheckProvider)(
      _controller.text,
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      res.fold(
        onOk: (_) => _info = '网关连通正常 (/health 200 OK)',
        onErr: (err) => _error = err.message,
      );
    });
  }

  Future<void> _save() async {
    final saveRes = await ref
        .read(settingsRepositoryProvider)
        .saveSubtitleGatewayBaseUrl(_controller.text);
    if (!mounted) return;
    saveRes.fold(
      onOk: (normalized) => Navigator.of(context).pop(normalized),
      onErr: (err) => setState(() {
        _error = err.message;
        _info = null;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return AlertDialog(
      title: const Text('配置字幕与智能翻译网关'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '用于「在线检索字幕」与副轨「智能翻译」。未配置或离线时不影响本地导入、精听、听写与闪卡功能。',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey<String>('settings_gateway_url_input'),
                controller: _controller,
                decoration: const InputDecoration(
                  labelText: '网关基础地址 (Base URL)',
                  hintText: 'https://your-echo-gateway.workers.dev',
                ),
              ),
              if (_error != null || _info != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _error ?? _info!,
                  key: const ValueKey<String>(
                    'settings_gateway_dialog_status',
                  ),
                  style: TextStyle(
                    color: _error != null ? tokens.danger : tokens.success,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('settings_gateway_test_btn'),
          onPressed: _testing ? null : _testConnectivity,
          child: Text(_testing ? '检测中...' : '测试连通性'),
        ),
        TextButton(
          key: const ValueKey<String>('settings_gateway_clear_btn'),
          onPressed: () => Navigator.of(context).pop(''),
          child: const Text('清空'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey<String>('settings_gateway_save_btn'),
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.tokens, required this.title});

  final EchoStyleTokens tokens;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          color: tokens.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
