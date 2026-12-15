import 'package:core_style/core_style.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'flashcard_providers.dart';

/// Opens the Flashcards configuration sheet/dialog persisting to `app_settings`.
Future<void> showFlashcardSettingsSheet(BuildContext context, WidgetRef ref) async {
  final current = ref.read(flashcardSettingsProvider).valueOrNull ??
      const FlashcardSettings();

  await showDialog<void>(
    context: context,
    builder: (_) => _FlashcardSettingsDialog(initial: current),
  );
}

class _FlashcardSettingsDialog extends ConsumerStatefulWidget {
  const _FlashcardSettingsDialog({required this.initial});

  final FlashcardSettings initial;

  @override
  ConsumerState<_FlashcardSettingsDialog> createState() =>
      _FlashcardSettingsDialogState();
}

class _FlashcardSettingsDialogState
    extends ConsumerState<_FlashcardSettingsDialog> {
  late FlashcardSettings _draft = widget.initial;
  bool _saving = false;

  Future<void> _update(FlashcardSettings next) async {
    setState(() {
      _draft = next;
      _saving = true;
    });
    final repo = ref.read(flashcardRepositoryProvider);
    await repo.saveSettings(next);
    if (!mounted) return;
    ref.read(flashcardIsCardModeProvider.notifier).state =
        next.defaultViewMode == FlashcardViewMode.card;
    ref.read(flashcardRefreshTickProvider.notifier).state++;
    setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);

    return AlertDialog(
      title: const Text('闪卡设置'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '默认视图模式',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  ChoiceChip(
                    key: const ValueKey<String>('fc_setting_mode_card'),
                    label: const Text('卡片模式'),
                    selected: _draft.defaultViewMode == FlashcardViewMode.card,
                    onSelected: (_) => _update(
                      _draft.copyWith(defaultViewMode: FlashcardViewMode.card),
                    ),
                  ),
                  ChoiceChip(
                    key: const ValueKey<String>('fc_setting_mode_list'),
                    label: const Text('列表模式'),
                    selected: _draft.defaultViewMode == FlashcardViewMode.list,
                    onSelected: (_) => _update(
                      _draft.copyWith(defaultViewMode: FlashcardViewMode.list),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('翻卡自动发音'),
                value: _draft.autoPlayAudio,
                onChanged: (v) => _update(_draft.copyWith(autoPlayAudio: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('显示原句上下文'),
                value: _draft.showContextSentence,
                onChanged: (v) =>
                    _update(_draft.copyWith(showContextSentence: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('正面提示中文释义'),
                value: _draft.showTranslationOnFront,
                onChanged: (v) =>
                    _update(_draft.copyWith(showTranslationOnFront: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('评分触觉反馈'),
                value: _draft.hapticFeedback,
                onChanged: (v) => _update(_draft.copyWith(hapticFeedback: v)),
              ),
              const Divider(height: 20),
              Text(
                '英语发音口音与语速',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  ChoiceChip(
                    key: const ValueKey<String>('fc_setting_accent_uk'),
                    label: const Text('英式 UK'),
                    selected: _draft.englishAccentTag == 'en-GB',
                    onSelected: (_) =>
                        _update(_draft.copyWith(englishAccentTag: 'en-GB')),
                  ),
                  ChoiceChip(
                    key: const ValueKey<String>('fc_setting_accent_us'),
                    label: const Text('美式 US'),
                    selected: _draft.englishAccentTag == 'en-US',
                    onSelected: (_) =>
                        _update(_draft.copyWith(englishAccentTag: 'en-US')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  for (final speed in const <double>[0.75, 1.0, 1.25])
                    ChoiceChip(
                      key: ValueKey<String>('fc_setting_speed_$speed'),
                      label: Text('${speed}x'),
                      selected: (_draft.audioSpeed - speed).abs() < 0.01,
                      onSelected: (_) =>
                          _update(_draft.copyWith(audioSpeed: speed)),
                    ),
                ],
              ),
              if (_saving) ...<Widget>[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        FilledButton(
          key: const ValueKey<String>('fc_settings_close_btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    );
  }
}
