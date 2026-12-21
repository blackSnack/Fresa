import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_providers.dart';

/// The three-step V6 first-launch guide.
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

  int _step = 0;

  Future<void> _completeOnboarding() async {
    await ref.read(settingsRepositoryProvider).markOnboardingCompleted();
    if (!mounted) return;
    widget.onFinished();
  }

  Future<void> _selectCefr(CefrLevel level) async {
    final languageCode = ref.read(settingsActiveLanguageProvider);
    final result = await ref
        .read(settingsRepositoryProvider)
        .updateCefrLevel(languageCode, level);
    if (!mounted) return;
    result.fold(
      onOk: (_) {
        ref.read(settingsCefrLevelProvider.notifier).state = level;
        ref.read(settingsOnCefrChangedProvider)?.call(level);
      },
      onErr: (error) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      ),
    );
  }

  Future<void> _updateVocabPrefs(VocabRecognitionPrefs next) async {
    final languageCode = ref.read(settingsActiveLanguageProvider);
    ref.read(settingsVocabPrefsProvider.notifier).state = next;
    ref.read(settingsOnVocabPrefsChangedProvider)?.call(next);
    await ref
        .read(settingsRepositoryProvider)
        .saveVocabPrefs(languageCode, next);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final cefr = ref.watch(settingsCefrLevelProvider);
    final vocabPrefs = ref.watch(settingsVocabPrefsProvider);

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              children: <Widget>[
                _buildHeader(tokens),
                const SizedBox(height: 12),
                Expanded(
                  child: SingleChildScrollView(
                    child: switch (_step) {
                      0 => _buildStep1(tokens, cefr),
                      1 => _buildStep2(tokens, vocabPrefs),
                      _ => _buildStep3(tokens),
                    },
                  ),
                ),
                const SizedBox(height: 14),
                _V6PrimaryButton(
                  key: ValueKey<String>(
                    _step < 2
                        ? 'onboarding_next_btn'
                        : 'onboarding_finish_btn',
                  ),
                  tokens: tokens,
                  label: _step < 2 ? '下一步' : '开始使用',
                  onTap: () {
                    if (_step < 2) {
                      setState(() => _step++);
                    } else {
                      _completeOnboarding();
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(EchoStyleTokens tokens) {
    return SizedBox(
      height: 28,
      child: Row(
        children: <Widget>[
          Row(
            children: <Widget>[
              for (var index = 0; index < 3; index++) ...<Widget>[
                AnimatedContainer(
                  key: ValueKey<String>('onboarding_progress_$index'),
                  duration: const Duration(milliseconds: 160),
                  width: _step == index ? 20 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: _step == index
                        ? tokens.accentPrimary
                        : tokens.borderSubtle,
                    borderRadius: BorderRadius.circular(tokens.pillRadius),
                  ),
                ),
                if (index < 2) const SizedBox(width: 6),
              ],
            ],
          ),
          const Spacer(),
          GestureDetector(
            key: const ValueKey<String>('onboarding_skip_btn'),
            onTap: _completeOnboarding,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: Text(
                '跳过',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep1(EchoStyleTokens tokens, CefrLevel selected) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '选择学习语言与水平',
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _OnboardingInfoRow(
                tokens: tokens,
                label: '母语',
                value: '简体中文',
              ),
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              _OnboardingInfoRow(
                tokens: tokens,
                label: '首个学习语种',
                value: '英语',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (final level in CefrLevel.values)
          _CefrAccordionTile(
            key: ValueKey<String>('onboarding_cefr_${level.label}'),
            level: level,
            selected: selected == level,
            tokens: tokens,
            name: _cefrNames[level.label]!,
            description: _cefrDescriptions[level.label]!,
            onTap: () => _selectCefr(level),
          ),
      ],
    );
  }

  Widget _buildStep2(EchoStyleTokens tokens, VocabRecognitionPrefs prefs) {
    final vocabEnabled = prefs.highlightUnfamiliar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '生词识别预览',
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        _V6Card(
          key: const ValueKey<String>('onboarding_live_preview'),
          tokens: tokens,
          padding: const EdgeInsets.all(18),
          child: RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 16,
                height: 1.45,
              ),
              children: <InlineSpan>[
                const TextSpan(
                  text: 'to take on board our new dark matter ',
                ),
                TextSpan(
                  text: 'cartographer',
                  style: TextStyle(
                    color: vocabEnabled
                        ? tokens.accentPrimary
                        : tokens.textPrimary,
                    fontWeight: vocabEnabled
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                if (vocabEnabled)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.top,
                    child: Container(
                      margin: const EdgeInsets.only(left: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentPrimarySoft,
                        borderRadius: BorderRadius.circular(tokens.pillRadius),
                      ),
                      child: Text(
                        'C1',
                        style: TextStyle(
                          color: tokens.accentPrimary,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                const TextSpan(text: '.'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _V6Card(
          tokens: tokens,
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              SwitchListTile(
                key: const ValueKey<String>('onboarding_vocab_highlight_switch'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: const Text('生词识别'),
                value: prefs.highlightUnfamiliar,
                onChanged: (value) => _updateVocabPrefs(
                  prefs.copyWith(highlightUnfamiliar: value),
                ),
              ),
              if (vocabEnabled) ...<Widget>[
                Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                SwitchListTile(
                  key: const ValueKey<String>('onboarding_vocab_blind_switch'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  title: const Text('显示生词'),
                  value: prefs.blindRevealUnfamiliarOnly,
                  onChanged: (value) => _updateVocabPrefs(
                    prefs.copyWith(blindRevealUnfamiliarOnly: value),
                  ),
                ),
                Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                SwitchListTile(
                  key: const ValueKey<String>('onboarding_vocab_autoadd_switch'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  title: const Text('自动添加生词并生成闪卡'),
                  value: prefs.autoAddToFlashcards,
                  onChanged: (value) => _updateVocabPrefs(
                    prefs.copyWith(autoAddToFlashcards: value),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep3(EchoStyleTokens tokens) {
    const capabilities = <({
      EchoV6IconKind icon,
      String title,
      String description,
    })>[
      (
        icon: EchoV6IconKind.subtitles,
        title: '精听盲听与切片',
        description: '双轨字幕与磁吸时间轴，自由截取难句。',
      ),
      (
        icon: EchoV6IconKind.dictation,
        title: '专注打字机听写',
        description: '零干扰盲听输入，暴露连读与拼写盲区。',
      ),
      (
        icon: EchoV6IconKind.cards,
        title: '语境闪卡与跨端衔接',
        description: '间隔重复调度，桌面与移动端随时续学。',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '核心能力速览',
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        for (final capability in capabilities) ...<Widget>[
          _V6Card(
            tokens: tokens,
            padding: const EdgeInsets.all(15),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: tokens.accentPrimarySoft,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: EchoV6Icon(
                    capability.icon,
                    size: 17,
                    color: tokens.accentPrimary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        capability.title,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        capability.description,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _OnboardingInfoRow extends StatelessWidget {
  const _OnboardingInfoRow({
    required this.tokens,
    required this.label,
    required this.value,
  });

  final EchoStyleTokens tokens;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: tokens.textSecondary, fontSize: 13),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _CefrAccordionTile extends StatelessWidget {
  const _CefrAccordionTile({
    Key? key,
    required this.level,
    required this.selected,
    required this.tokens,
    required this.name,
    required this.description,
    required this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final CefrLevel level;
  final bool selected;
  final EchoStyleTokens tokens;
  final String name;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = EchoV6Palettes.cefrLevel(level.label);
    return Padding(
      key: _renderKey,
      padding: const EdgeInsets.only(bottom: 8),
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
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: palette.solid,
                  borderRadius: BorderRadius.circular(tokens.cardRadius),
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      level.label,
                      style: TextStyle(
                        color: tokens.onAccentPrimary,
                        fontFamily: 'monospace',
                        fontSize: 13,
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
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 13),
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

class _V6PrimaryButton extends StatelessWidget {
  const _V6PrimaryButton({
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
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        child: SizedBox(
          width: double.infinity,
          height: 50,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: tokens.onAccentPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
