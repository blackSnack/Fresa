import 'dart:convert';

import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'flashcard_providers.dart';

/// Opens the V6 Flashcards configuration bottom sheet.
Future<void> showFlashcardSettingsSheet(BuildContext context, WidgetRef ref) async {
  final tokens = EchoStyleTokens.of(context);
  final current = ref.read(flashcardSettingsProvider).valueOrNull ??
      const FlashcardSettings();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: tokens.bgCanvas,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(tokens.sheetRadius),
      ),
    ),
    builder: (_) => _FlashcardSettingsSheet(initial: current),
  );
}

class _FlashcardSettingsSheet extends ConsumerStatefulWidget {
  const _FlashcardSettingsSheet({required this.initial});

  final FlashcardSettings initial;

  @override
  ConsumerState<_FlashcardSettingsSheet> createState() =>
      _FlashcardSettingsSheetState();
}

class _FlashcardSettingsSheetState
    extends ConsumerState<_FlashcardSettingsSheet> {
  late FlashcardSettings _draft = widget.initial;
  bool _saving = false;

  Future<void> _update(FlashcardSettings next) async {
    setState(() {
      _draft = next;
      _saving = true;
    });

    final repo = ref.read(flashcardRepositoryProvider);
    await repo.saveSettings(next.toEngineSettings());
    await ref.read(flashcardsDatabaseProvider).setSetting(
          FlashcardSettings.settingsKey,
          jsonEncode(next.toJson()),
        );

    if (!mounted) return;
    ref.read(flashcardIsCardModeProvider.notifier).state =
        next.defaultViewMode == FlashcardViewMode.card;
    ref.read(flashcardRefreshTickProvider.notifier).state++;
    setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isMobile = MediaQuery.of(context).size.width <= 1024;

    return Material(
      color: tokens.bgCanvas,
      child: SizedBox(
        width: double.infinity,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: 56,
                  child: Row(
                    children: <Widget>[
                      Text(
                        '闪卡设置',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      InkWell(
                        key: const ValueKey<String>('fc_settings_close_btn'),
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: tokens.bgElevated,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: EchoV6Icon(
                            EchoV6IconKind.close,
                            size: 15,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isMobile) ...<Widget>[
                  Text(
                    '显示模式',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildModeToggle(tokens),
                  const SizedBox(height: 16),
                ],
                _buildSwitchCard(tokens),
                if (_saving) ...<Widget>[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    minHeight: 2,
                    color: tokens.accentPrimary,
                    backgroundColor: tokens.bgElevated,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModeToggle(EchoStyleTokens tokens) {
    final isCard = _draft.defaultViewMode == FlashcardViewMode.card;
    return Container(
      key: const ValueKey<String>('fc_setting_mode_toggle'),
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _modeButton(
              tokens: tokens,
              label: '卡片',
              selected: isCard,
              onTap: () => _update(
                _draft.copyWith(defaultViewMode: FlashcardViewMode.card),
              ),
            ),
          ),
          Expanded(
            child: _modeButton(
              tokens: tokens,
              label: '列表',
              selected: !isCard,
              onTap: () => _update(
                _draft.copyWith(defaultViewMode: FlashcardViewMode.list),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeButton({
    required EchoStyleTokens tokens,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      onTap: onTap,
      child: Container(
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? tokens.bgSurface : null,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? tokens.textPrimary : tokens.textSecondary,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildSwitchCard(EchoStyleTokens tokens) {
    return Container(
      key: const ValueKey<String>('fc_settings_switch_card'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: Column(
        children: <Widget>[
          _buildSwitchRow(
            tokens: tokens,
            key: const ValueKey<String>('fc_setting_auto_play'),
            label: '自动播放发音',
            value: _draft.autoPlayAudio,
            onChanged: (value) =>
                _update(_draft.copyWith(autoPlayAudio: value)),
          ),
          _buildDivider(tokens),
          _buildSwitchRow(
            tokens: tokens,
            key: const ValueKey<String>('fc_setting_sidebar_delete'),
            label: '边栏 · 删除',
            value: _draft.sidebarDelete,
            onChanged: (value) =>
                _update(_draft.copyWith(sidebarDelete: value)),
          ),
          _buildDivider(tokens),
          _buildSwitchRow(
            tokens: tokens,
            key: const ValueKey<String>('fc_setting_sidebar_archive'),
            label: '边栏 · 归档',
            value: _draft.sidebarArchive,
            onChanged: (value) =>
                _update(_draft.copyWith(sidebarArchive: value)),
          ),
          _buildDivider(tokens),
          _buildSwitchRow(
            tokens: tokens,
            key: const ValueKey<String>('fc_setting_sidebar_definition'),
            label: '边栏 · 定义',
            value: _draft.sidebarDefinition,
            onChanged: (value) =>
                _update(_draft.copyWith(sidebarDefinition: value)),
          ),
          _buildDivider(tokens),
          _buildSwitchRow(
            tokens: tokens,
            key: const ValueKey<String>('fc_setting_sidebar_network'),
            label: '边栏 · 网络',
            value: _draft.sidebarNetwork,
            onChanged: (value) =>
                _update(_draft.copyWith(sidebarNetwork: value)),
          ),
        ],
      ),
    );
  }

  Widget _buildDivider(EchoStyleTokens tokens) {
    return Divider(
      height: tokens.borderWidth,
      thickness: tokens.borderWidth,
      color: tokens.borderSubtle,
      indent: 16,
      endIndent: 16,
    );
  }

  Widget _buildSwitchRow({
    required EchoStyleTokens tokens,
    required Key key,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 5, 10, 5),
      constraints: const BoxConstraints(minHeight: 52),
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
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: tokens.accentPrimary,
            activeTrackColor: tokens.accentPrimarySoft,
            inactiveThumbColor: tokens.textTertiary,
            inactiveTrackColor: tokens.bgElevated,
          ),
        ],
      ),
    );
  }
}
