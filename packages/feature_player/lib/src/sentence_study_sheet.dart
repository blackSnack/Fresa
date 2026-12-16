import 'dart:async';

import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'player_models.dart';
import 'player_providers.dart';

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
                Text(
                  cue.text,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontFamily: tokens.subtitleFontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (cue.translation.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    cue.translation,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                const TabBar(
                  tabs: <Tab>[
                    Tab(text: '单词'),
                    Tab(text: '跟读'),
                    Tab(text: '语法'),
                  ],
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
                      Center(
                        child: Text(
                          'AI 跟读评分与音素发音对比将在 Stage 2/AI 阶段接入',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: tokens.textSecondary),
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
