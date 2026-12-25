import 'package:material_ui/material_ui.dart';

import 'echo_shared_widgets.dart';
import 'echo_style_tokens.dart';
import 'echo_v6_palettes.dart';

/// Metadata for a single step in the 6-level CEFR staircase.
final class _CefrStepMeta {
  const _CefrStepMeta({
    required this.code,
    required this.height,
    required this.description,
  });

  final String code;
  final double height;
  final String description;
}

const List<_CefrStepMeta> _kCefrSteps = <_CefrStepMeta>[
  _CefrStepMeta(code: 'A1', height: 42, description: '入门 · 日常高频基础词'),
  _CefrStepMeta(code: 'A2', height: 56, description: '基础 · 简单对话与短句'),
  _CefrStepMeta(code: 'B1', height: 72, description: '中级 · 清晰标准新闻与剧集'),
  _CefrStepMeta(code: 'B2', height: 90, description: '中高级 · 复杂访谈与抽象讨论'),
  _CefrStepMeta(code: 'C1', height: 110, description: '高级 · 学术/深度纪录片表达'),
  _CefrStepMeta(code: 'C2', height: 130, description: '精通 · 文学修辞与细微语感'),
];

const Map<String, Map<String, String>> _kLanguageExamAliases =
    <String, Map<String, String>>{
  'ja': <String, String>{
    'A1': 'N5',
    'A2': 'N4',
    'B1': 'N3',
    'B2': 'N2',
    'C1': 'N1',
    'C2': 'N1+',
  },
  'ko': <String, String>{
    'A1': 'TOPIK 1',
    'A2': 'TOPIK 2',
    'B1': 'TOPIK 3',
    'B2': 'TOPIK 4',
    'C1': 'TOPIK 5',
    'C2': 'TOPIK 6',
  },
  'zh': <String, String>{
    'A1': 'HSK1',
    'A2': 'HSK2',
    'B1': 'HSK3-4',
    'B2': 'HSK5',
    'C1': 'HSK6',
    'C2': 'HSK7-9',
  },
};

final class _PreviewToken {
  const _PreviewToken(this.text, this.rank);

  final String text;
  final int rank;
}

const Map<String, List<_PreviewToken>> _kSampleSentences =
    <String, List<_PreviewToken>>{
  'en': <_PreviewToken>[
    _PreviewToken('Listening', 0),
    _PreviewToken('past', 0),
    _PreviewToken('the', 0),
    _PreviewToken('threshold', 4),
    _PreviewToken('of', 0),
    _PreviewToken('unfamiliar', 3),
    _PreviewToken('cadence', 5),
    _PreviewToken('reveals', 2),
    _PreviewToken('subtle', 4),
    _PreviewToken('nuance.', 5),
  ],
  'ja': <_PreviewToken>[
    _PreviewToken('静かな', 1),
    _PreviewToken('夜に', 0),
    _PreviewToken('響く', 2),
    _PreviewToken('微細な', 4),
    _PreviewToken('余韻を', 5),
    _PreviewToken('聞き分ける。', 3),
  ],
  'es': <_PreviewToken>[
    _PreviewToken('Escuchar', 0),
    _PreviewToken('más', 0),
    _PreviewToken('allá', 1),
    _PreviewToken('del', 0),
    _PreviewToken('umbral', 4),
    _PreviewToken('revela', 3),
    _PreviewToken('matices', 5),
    _PreviewToken('sutiles.', 4),
  ],
  'zh': <_PreviewToken>[
    _PreviewToken('越过', 1),
    _PreviewToken('陌生', 1),
    _PreviewToken('语调的', 3),
    _PreviewToken('门槛，', 2),
    _PreviewToken('捕捉', 4),
    _PreviewToken('微妙的', 4),
    _PreviewToken('韵律。', 5),
  ],
  'ko': <_PreviewToken>[
    _PreviewToken('낯선', 2),
    _PreviewToken('억양의', 3),
    _PreviewToken('문턱을', 4),
    _PreviewToken('넘어', 1),
    _PreviewToken('미묘한', 4),
    _PreviewToken('뉘앙스를', 5),
    _PreviewToken('듣다.', 0),
  ],
};

/// Visual 6-step CEFR proficiency staircase card shared by Settings and
/// Onboarding, with live vocabulary highlight threshold preview driven solely
/// by [EchoStyleTokens] and [EchoV6Palettes].
class EchoCefrLadderCard extends StatelessWidget {
  const EchoCefrLadderCard({
    super.key,
    required this.languageCode,
    required this.languageLabel,
    required this.selectedLevel,
    required this.onLevelSelected,
    this.levelKeyBuilder,
  });

  final String languageCode;
  final String languageLabel;
  final String selectedLevel;
  final ValueChanged<String> onLevelSelected;
  final Key Function(String levelCode)? levelKeyBuilder;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final normLang = languageCode.trim().toLowerCase();
    final normLevel = selectedLevel.trim().toUpperCase();
    final activeIndex = _kCefrSteps
        .indexWhere((step) => step.code == normLevel)
        .clamp(0, _kCefrSteps.length - 1);
    final activeMeta = _kCefrSteps[activeIndex];
    final activePalette = EchoV6Palettes.cefrLevel(activeMeta.code);
    final examAliases = _kLanguageExamAliases[normLang];
    final activeAlias = examAliases?[activeMeta.code];
    final sampleTokens = _kSampleSentences[normLang] ?? _kSampleSentences['en']!;
    final isCjkNoSpace = normLang == 'ja' || normLang == 'zh';

    return EchoSectionCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '$languageLabel · 等级阶梯',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: activePalette.softBg,
                  borderRadius: BorderRadius.circular(tokens.pillRadius),
                ),
                child: Text(
                  activeAlias == null
                      ? activeMeta.code
                      : '${activeMeta.code} · $activeAlias',
                  style: TextStyle(
                    color: activePalette.solid,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Semantics(
            label: '$languageLabel CEFR 等级阶梯',
            container: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (var i = 0; i < _kCefrSteps.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: _CefrStepBar(
                      key: levelKeyBuilder?.call(_kCefrSteps[i].code),
                      step: _kCefrSteps[i],
                      alias: examAliases?[_kCefrSteps[i].code],
                      selected: i == activeIndex,
                      onTap: () => onLevelSelected(_kCefrSteps[i].code),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.bgCanvas,
              borderRadius: BorderRadius.circular(tokens.controlRadius),
              border: Border.fromBorderSide(tokens.subtleBorderSide),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  activeMeta.description,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '高亮阈值预览（标出高于 ${activeMeta.code} 的生词）：',
                  style: TextStyle(
                    color: tokens.textTertiary,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: isCjkNoSpace ? 0 : 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    for (final token in sampleTokens)
                      _LadderPreviewToken(
                        text: token.text,
                        highlighted: token.rank > activeIndex,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CefrStepBar extends StatelessWidget {
  const _CefrStepBar({
    super.key,
    required this.step,
    required this.alias,
    required this.selected,
    required this.onTap,
  });

  final _CefrStepMeta step;
  final String? alias;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final palette = EchoV6Palettes.cefrLevel(step.code);
    final radius = BorderRadius.circular(tokens.controlRadius - 2);

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: alias == null ? step.code : '${step.code} $alias',
      child: Material(
        color: selected ? palette.softBg : tokens.bgElevated,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            height: step.height,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: selected ? palette.solid : tokens.borderSubtle,
                width: selected ? 1.5 : tokens.borderWidth,
              ),
              boxShadow: selected
                  ? <BoxShadow>[
                      BoxShadow(
                        color: palette.softBg,
                        blurRadius: 12,
                        spreadRadius: -2,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : const <BoxShadow>[],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                Text(
                  step.code,
                  maxLines: 1,
                  style: TextStyle(
                    color: palette.solid,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
                if (alias != null) ...<Widget>[
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      alias!,
                      maxLines: 1,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LadderPreviewToken extends StatelessWidget {
  const _LadderPreviewToken({
    required this.text,
    required this.highlighted,
  });

  final String text;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final baseStyle = TextStyle(
      color: tokens.textPrimary,
      fontFamily: tokens.subtitleFontFamily,
      fontFamilyFallback: tokens.subtitleFontFamilyFallback,
      fontSize: 14,
      fontWeight: highlighted ? FontWeight.w600 : FontWeight.w400,
      height: 1.45,
    );
    if (!highlighted) {
      return Text(text, style: baseStyle);
    }

    return switch (tokens.vocabHighlightStyle) {
      VocabHighlightStyle.underline => Container(
          padding: const EdgeInsets.only(bottom: 1),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: tokens.accentPrimary,
                width: 2,
              ),
            ),
          ),
          child: Text(text, style: baseStyle),
        ),
      VocabHighlightStyle.brush => Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            color: tokens.accentAcousticSoft,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(text, style: baseStyle),
        ),
      VocabHighlightStyle.bracket => Container(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: tokens.accentAcoustic, width: 2),
              right: BorderSide(color: tokens.accentAcoustic, width: 2),
            ),
          ),
          child: Text(text, style: baseStyle),
        ),
    };
  }
}
