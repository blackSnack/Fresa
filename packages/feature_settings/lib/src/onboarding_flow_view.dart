import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_providers.dart';

/// Compact 3-step first-launch onboarding flow (Milestone 2A · T-03.6).
///
/// Step 1: UI locale + English 6-level CEFR accordion.
/// Step 2: 3 vocabulary recognition switches wired to a live subtitle preview card.
/// Step 3: 3-card overview of Echo Speak's Stage 1/2 core loop + start CTA.
class OnboardingFlowView extends ConsumerStatefulWidget {
  const OnboardingFlowView({
    super.key,
    required this.onFinished,
  });

  final VoidCallback onFinished;

  @override
  ConsumerState<OnboardingFlowView> createState() => _OnboardingFlowViewState();
}

class _OnboardingFlowViewState extends ConsumerState<OnboardingFlowView> {
  static const String _previewSentence =
      'Look at this adorable dark matter cartographer.';
  static const String _previewTranslation = '快看这位可爱的暗物质制图师。';

  static const Map<CefrLevel, String> _cefrDescriptions = <CefrLevel, String>{
    CefrLevel.a1: '入门基础：能理解日常高频基础词与简单短句',
    CefrLevel.a2: '初级进阶：能看懂常见生活场景对话与高频表达',
    CefrLevel.b1: '中级主力（推荐默认）：可专注电影日常对话并精准标出 C1/C2 进阶生词',
    CefrLevel.b2: '中高级进阶：能顺畅理解纪录片/剧集主体语义，重点攻克专业抽象词',
    CefrLevel.c1: '高级熟练：仅突出少数地道俚语、文学修辞与高阶词汇',
    CefrLevel.c2: '母语级精通：几乎不打扰正常阅读，仅保留极少数罕见词提示',
  };

  int _step = 0;
  late final CoreEnDictionary _dictionary;
  late final CefrAnalyzer _analyzer;

  @override
  void initState() {
    super.initState();
    _dictionary = CoreEnDictionary.inMemory();
    _analyzer = CefrAnalyzer(dictionary: _dictionary);
  }

  @override
  void dispose() {
    _dictionary.dispose();
    super.dispose();
  }

  Future<void> _completeOnboarding() async {
    await ref.read(settingsRepositoryProvider).markOnboardingCompleted();
    if (!mounted) return;
    widget.onFinished();
  }

  Future<void> _updateLocale(Locale next) async {
    ref.read(settingsLocaleProvider.notifier).state = next;
    ref.read(settingsOnLocaleChangedProvider)?.call(next);
    await ref.read(settingsRepositoryProvider).saveLocaleCode(next.languageCode);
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
      onErr: (_) {},
    );
  }

  Future<void> _updateVocabPrefs(VocabRecognitionPrefs next) async {
    final lang = ref.read(settingsActiveLanguageProvider);
    ref.read(settingsVocabPrefsProvider.notifier).state = next;
    ref.read(settingsOnVocabPrefsChangedProvider)?.call(next);
    await ref.read(settingsRepositoryProvider).saveVocabPrefs(lang, next);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final locale = ref.watch(settingsLocaleProvider);
    final cefr = ref.watch(settingsCefrLevelProvider);
    final vocabPrefs = ref.watch(settingsVocabPrefsProvider);
    final stepBadgeSuffix = switch (_step) {
      0 => '语言基准',
      1 => '生词过滤预览',
      _ => '核心能力',
    };

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentPrimarySoft,
                        borderRadius: BorderRadius.circular(tokens.pillRadius),
                      ),
                      child: Text(
                        '引导 ${_step + 1} / 3 · $stepBadgeSuffix',
                        key: const ValueKey<String>('onboarding_step_badge'),
                        style: TextStyle(
                          color: tokens.accentPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      key: const ValueKey<String>('onboarding_skip_btn'),
                      onPressed: _completeOnboarding,
                      child: const Text('跳过'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: (_step + 1) / 3,
                  backgroundColor: tokens.bgElevated,
                  color: tokens.accentPrimary,
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: SingleChildScrollView(
                    child: switch (_step) {
                      0 => _buildStep1LanguageAndCefr(tokens, locale, cefr),
                      1 => _buildStep2LiveVocabPreview(
                          tokens,
                          cefr,
                          vocabPrefs,
                        ),
                      _ => _buildStep3SummaryCards(tokens),
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    if (_step > 0)
                      OutlinedButton(
                        key: const ValueKey<String>('onboarding_prev_btn'),
                        onPressed: () => setState(() => _step--),
                        child: const Text('上一步'),
                      ),
                    const Spacer(),
                    if (_step < 2)
                      FilledButton(
                        key: const ValueKey<String>('onboarding_next_btn'),
                        onPressed: () => setState(() => _step++),
                        child: const Text('下一步'),
                      )
                    else
                      FilledButton(
                        key: const ValueKey<String>('onboarding_finish_btn'),
                        onPressed: _completeOnboarding,
                        child: const Text('开始使用'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStep1LanguageAndCefr(
    EchoStyleTokens tokens,
    Locale locale,
    CefrLevel selectedCefr,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '设定你的学习语种与词汇起点',
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '界面语言随时可切，CEFR 阈值决定字幕中哪些单词会优先提示。',
          style: TextStyle(color: tokens.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 4),
        Text(
          '母语（译文语言）：简体中文 · 首个学习语种：英语',
          style: TextStyle(
            color: tokens.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: <Widget>[
                const Expanded(child: Text('界面母语')),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      key: const ValueKey<String>('onboarding_locale_zh'),
                      label: const Text('简体中文'),
                      selected: locale.languageCode == 'zh',
                      onSelected: (_) => _updateLocale(const Locale('zh')),
                    ),
                    ChoiceChip(
                      key: const ValueKey<String>('onboarding_locale_en'),
                      label: const Text('English'),
                      selected: locale.languageCode == 'en',
                      onSelected: (_) => _updateLocale(const Locale('en')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '主学习语种：英语（English） · 6 级 CEFR 等级',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                for (final level in CefrLevel.values)
                  _CefrAccordionTile(
                    key: ValueKey<String>('onboarding_cefr_${level.label}'),
                    level: level,
                    description: _cefrDescriptions[level] ?? '',
                    selected: selectedCefr == level,
                    tokens: tokens,
                    onTap: () => _selectCefr(level),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStep2LiveVocabPreview(
    EchoStyleTokens tokens,
    CefrLevel cefr,
    VocabRecognitionPrefs prefs,
  ) {
    final analyzed = _analyzer.analyzeCue(
      _previewSentence,
      userLevel: cefr,
      prefs: prefs,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '生词标注与盲听策略预览',
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '当前级别 ${cefr.label}，切换下方开关可即时查看字幕呈现效果。',
          style: TextStyle(color: tokens.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 14),
        Container(
          key: const ValueKey<String>('onboarding_live_preview'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(tokens.cardRadius),
            border: Border.all(
              color: tokens.borderSubtle,
              width: tokens.borderWidth,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '字幕实时效果预览（${tokens.displayName}）',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final token in analyzed)
                    _buildPreviewToken(tokens, token, prefs),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _previewTranslation,
                style: TextStyle(color: tokens.textSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Column(
            children: <Widget>[
              SwitchListTile(
                key: const ValueKey<String>('onboarding_vocab_highlight_switch'),
                title: const Text('生词高亮'),
                subtitle: const Text('标出高于当前 CEFR 等级的进阶单词'),
                value: prefs.highlightUnfamiliar,
                onChanged: (v) => _updateVocabPrefs(
                  prefs.copyWith(highlightUnfamiliar: v),
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const ValueKey<String>('onboarding_vocab_blind_switch'),
                title: const Text('盲听模式仅透出生词'),
                subtitle: const Text('隐藏已掌握的基础词汇，只透出重点生词'),
                value: prefs.blindRevealUnfamiliarOnly,
                onChanged: (v) => _updateVocabPrefs(
                  prefs.copyWith(blindRevealUnfamiliarOnly: v),
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const ValueKey<String>('onboarding_vocab_autoadd_switch'),
                title: const Text('自动将生词加入闪卡'),
                subtitle: const Text('默认关闭，建议在查词后按需手动收藏'),
                value: prefs.autoAddToFlashcards,
                onChanged: (v) => _updateVocabPrefs(
                  prefs.copyWith(autoAddToFlashcards: v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewToken(
    EchoStyleTokens tokens,
    AnalyzedToken token,
    VocabRecognitionPrefs prefs,
  ) {
    if (!token.isWord) {
      return Text(
        token.surface,
        style: TextStyle(
          fontFamily: tokens.subtitleFontFamily,
          fontSize: 17,
          color: tokens.textPrimary,
        ),
      );
    }

    final maskedByBlind =
        prefs.blindRevealUnfamiliarOnly && !token.isUnfamiliar;
    if (maskedByBlind) {
      return Text(
        '_____',
        style: TextStyle(
          fontFamily: tokens.monoFontFamily,
          fontSize: 16,
          color: tokens.textSecondary,
        ),
      );
    }

    if (prefs.highlightUnfamiliar && token.isUnfamiliar) {
      switch (tokens.vocabHighlightStyle) {
        case VocabHighlightStyle.brush:
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: tokens.accentAcousticSoft,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              token.surface,
              style: TextStyle(
                fontFamily: tokens.subtitleFontFamily,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: tokens.accentAcoustic,
              ),
            ),
          );
        case VocabHighlightStyle.bracket:
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: tokens.accentPrimarySoft,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: tokens.accentPrimary,
                width: tokens.borderWidth,
              ),
            ),
            child: Text(
              '[${token.surface}]',
              style: TextStyle(
                fontFamily: tokens.monoFontFamily,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: tokens.accentPrimary,
              ),
            ),
          );
        case VocabHighlightStyle.underline:
          return Container(
            padding: const EdgeInsets.only(bottom: 1),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: tokens.accentPrimary,
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: Text(
              token.surface,
              style: TextStyle(
                fontFamily: tokens.subtitleFontFamily,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: tokens.accentPrimary,
              ),
            ),
          );
      }
    }

    return Text(
      token.surface,
      style: TextStyle(
        fontFamily: tokens.subtitleFontFamily,
        fontSize: 17,
        color: tokens.textPrimary,
      ),
    );
  }

  Widget _buildStep3SummaryCards(EchoStyleTokens tokens) {
    const cards = <({IconData icon, String title, String desc})>[
      (
        icon: Icons.video_library_outlined,
        title: '1. 双轨精听与磁吸切片',
        desc: '自动剥离 80KB 独立音频，删原片仍可随时复习',
      ),
      (
        icon: Icons.content_cut,
        title: '2. 零干扰呼吸打字机听写',
        desc: '逐词即时反馈与整句盲打 Diff 双模式',
      ),
      (
        icon: Icons.auto_awesome,
        title: '3. FSRS 间隔重复闪卡与跨端同步',
        desc: '桌面切剧、手机通勤无缝衔接',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '一切就绪，开启沉浸精听工作台',
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        for (final card in cards) ...<Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: tokens.accentPrimarySoft,
                    child: Icon(card.icon, color: tokens.accentPrimary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          card.title,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          card.desc,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _CefrAccordionTile extends StatelessWidget {
  const _CefrAccordionTile({
    super.key,
    required this.level,
    required this.description,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final CefrLevel level;
  final String description;
  final bool selected;
  final EchoStyleTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: selected ? tokens.accentPrimarySoft : tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.all(
          color: selected ? tokens.accentPrimary : tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    level.label,
                    style: TextStyle(
                      color:
                          selected ? tokens.accentPrimary : tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 18,
                    color:
                        selected ? tokens.accentPrimary : tokens.textSecondary,
                  ),
                ],
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox.shrink(),
                secondChild: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    description,
                    style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                  ),
                ),
                crossFadeState: selected
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 160),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
