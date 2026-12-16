import 'dart:async';

import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'player_models.dart';
import 'player_providers.dart';
import 'shadowing_studio_panel.dart';

/// Sentence `(i)` deep-study sheet displaying `单词 | 跟读 | 语法` tabs.
class SentenceStudySheet extends ConsumerWidget {
  const SentenceStudySheet({
    super.key,
    required this.cue,
    required this.mediaId,
    required this.languageCode,
  });

  final PlayerCueItem cue;
  final String mediaId;
  final String languageCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final analyzer = ref.watch(cefrAnalyzerProvider);
    final cefrLevel = ref.watch(activeCefrLevelProvider);
    final prefs = ref.watch(vocabRecognitionPrefsProvider);
    final speaker = ref.watch(pronunciationSpeakerProvider);
    final profileService = ref.watch(languageProfileServiceProvider);

    final analyzed = analyzer.analyzeCue(
      cue.text,
      userLevel: cefrLevel,
      prefs: prefs,
    );
    final seenLemmas = <String>{};
    final wordTokens = analyzed.where((t) {
      if (!t.isWord || t.lemma.isEmpty) return false;
      return seenLemmas.add(t.lemma);
    }).toList(growable: false);

    return Dialog(
      backgroundColor: tokens.bgSurface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 540),
        child: DefaultTabController(
          length: 3,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '句型精讲 · ${cefrLevel.label}',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey<String>('sentence_study_close_btn'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.bgElevated,
                    borderRadius: BorderRadius.circular(tokens.cardRadius),
                    border: Border.all(
                      color: tokens.borderSubtle,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          cue.text,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontFamily: tokens.subtitleFontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.45,
                          ),
                        ),
                        if (cue.translation.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            cue.translation,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.bgElevated,
                    borderRadius: BorderRadius.circular(tokens.buttonRadius),
                  ),
                  child: TabBar(
                    indicator: BoxDecoration(
                      color: tokens.accentPrimarySoft,
                      borderRadius: BorderRadius.circular(tokens.buttonRadius),
                    ),
                    indicatorSize: TabBarIndicatorSize.tab,
                    labelColor: tokens.accentPrimary,
                    unselectedLabelColor: tokens.textSecondary,
                    labelStyle: const TextStyle(fontWeight: FontWeight.w700),
                    tabs: const <Tab>[
                      Tab(
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            Text('单词拆解'),
                            Opacity(
                              opacity: 0,
                              child: Text('单词'),
                            ),
                          ],
                        ),
                      ),
                      Tab(
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            Text('跟读对比'),
                            Opacity(
                              opacity: 0,
                              child: Text('跟读'),
                            ),
                          ],
                        ),
                      ),
                      Tab(
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            Text('语法解析 (AI 预留)'),
                            Opacity(
                              opacity: 0,
                              child: Text('语法'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: TabBarView(
                    children: <Widget>[
                      ListView.separated(
                        itemCount: wordTokens.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (ctx, idx) {
                          final tok = wordTokens[idx];
                          final entry = analyzer.lookup(tok.lemma);
                          return Card(
                             color: tokens.bgSurface,
                             shape: RoundedRectangleBorder(
                               borderRadius: BorderRadius.circular(tokens.cardRadius),
                               side: tokens.subtleBorderSide,
                             ),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Row(
                                          children: <Widget>[
                                            Text(
                                              tok.lemma,
                                              style: TextStyle(
                                                color: tokens.textPrimary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            if (tok.cefr != null) ...<Widget>[
                                              const SizedBox(width: 6),
                                              Chip(
                                                label: Text(tok.cefr!.label),
                                                visualDensity:
                                                    VisualDensity.compact,
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          entry != null
                                              ? '${entry.pos} ${entry.meaningZh}'
                                              : '离线基础词汇',
                                          style: TextStyle(
                                            color: tokens.textSecondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'UK',
                                    onPressed: () => unawaited(
                                      speaker.speak(
                                        tok.lemma,
                                        accent: PronunciationAccent.uk,
                                      ),
                                    ),
                                    icon: const Icon(Icons.volume_up, size: 18),
                                  ),
                                  IconButton(
                                    tooltip: 'US',
                                    onPressed: () => unawaited(
                                      speaker.speak(
                                        tok.lemma,
                                        accent: PronunciationAccent.us,
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.record_voice_over,
                                      size: 18,
                                    ),
                                  ),
                                  if (profileService != null && entry != null)
                                    TextButton(
                                      onPressed: () async {
                                        await profileService
                                            .saveWordToFlashcard(
                                          languageCode: languageCode,
                                          entry: entry,
                                          contextSentence: cue.text,
                                          contextTrans: cue.translation,
                                          mediaId: mediaId,
                                          timestampMs: cue.startMs,
                                        );
                                        if (ctx.mounted) {
                                          ScaffoldMessenger.maybeOf(ctx)
                                              ?.showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                '已收入单词闪卡：${entry.lemma}',
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      child: const Text('+ 收入闪卡'),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      SingleChildScrollView(
                        child: ShadowingStudioPanel(
                          cueIndex: cue.index,
                          cueText: cue.text,
                        ),
                      ),
                      Center(
                        child: Text(
                          'AI 句法结构与长难句解析将在 Stage 2/AI 阶段接入',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
