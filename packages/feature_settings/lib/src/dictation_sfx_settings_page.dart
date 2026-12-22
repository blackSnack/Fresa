import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_providers.dart';

/// Dedicated Settings subpage for the 6 bundled 48 kHz PCM WAV dictation SFX sets.
/// Supports master toggle, volume slider, combination preview, individual sound audition,
/// and free mix-and-match dropdowns including Mute (`none`).
class DictationSfxSettingsPage extends ConsumerStatefulWidget {
  const DictationSfxSettingsPage({super.key});

  @override
  ConsumerState<DictationSfxSettingsPage> createState() =>
      _DictationSfxSettingsPageState();
}

class _DictationSfxSettingsPageState
    extends ConsumerState<DictationSfxSettingsPage> {
  String? _playingTag;
  Timer? _tagTimer;
  Timer? _previewTimer;

  @override
  void dispose() {
    _tagTimer?.cancel();
    _previewTimer?.cancel();
    super.dispose();
  }

  Future<void> _save(DictationSfxSettings next) async {
    _previewTimer?.cancel();
    ref.read(settingsDictationSfxProvider.notifier).state = next;
    ref.read(settingsOnDictationSfxChangedProvider)?.call(next);
    await ref.read(settingsRepositoryProvider).saveDictationSfx(next);
  }

  void _flashTag(String tag) {
    _tagTimer?.cancel();
    setState(() => _playingTag = tag);
    _tagTimer = Timer(const Duration(milliseconds: 340), () {
      if (mounted) setState(() => _playingTag = null);
    });
  }

  void _playAsset(String? assetPath, int volume, String tag) {
    if (assetPath == null || assetPath.isEmpty) return;
    _flashTag(tag);
    final play = ref.read(settingsPlaySfxAssetProvider);
    if (play != null) {
      unawaited(play(assetPath, volume));
    }
  }

  void _previewSingle(String? path, int volume, String tag) {
    _previewTimer?.cancel();
    _playAsset(path, volume, tag);
  }

  void _previewCombination(DictationSfxSettings sfx) {
    _previewTimer?.cancel();
    final sounds = [
      (sfx.keyAssetPath, 'k-${sfx.keySfxId}'),
      (sfx.errorAssetPath, 'e-${sfx.errorSfxId}'),
      (sfx.correctAssetPath, 'c-${sfx.correctSfxId}'),
      (sfx.deleteAssetPath, 'd-${sfx.deleteSfxId}'),
    ].where((sound) => sound.$1 != null).iterator;
    void playNext() {
      if (!mounted ||
          !ref.read(settingsDictationSfxProvider).enabled ||
          !sounds.moveNext()) {
        return;
      }
      final (path, tag) = sounds.current;
      _playAsset(path, sfx.volume, tag);
      _previewTimer = Timer(
          Duration(milliseconds: tag.startsWith('c-') ? 550 : 240), playNext);
    }

    playNext();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final sfx = ref.watch(settingsDictationSfxProvider);
    final controlsEnabled = sfx.enabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EchoSectionCard(
          child: Column(
            children: <Widget>[
              SwitchListTile(
                key: const ValueKey<String>('settings_sfx_enabled_switch'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                title: Text(
                  '启用听写音效',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '有效输入播放按键音，拼写校验失败播放错误音',
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
                value: sfx.enabled,
                onChanged: (value) => _save(sfx.copyWith(enabled: value)),
              ),
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          '音效音量',
                          style: TextStyle(
                            color: controlsEnabled
                                ? tokens.textPrimary
                                : tokens.textTertiary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${sfx.volume}%',
                          style: TextStyle(
                            color: controlsEnabled
                                ? tokens.accentPrimary
                                : tokens.textTertiary,
                            fontFamily: tokens.monoFontFamily,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      key: const ValueKey<String>('settings_sfx_volume_slider'),
                      value: sfx.volume.toDouble(),
                      min: 0,
                      max: 100,
                      divisions: 20,
                      onChanged: controlsEnabled
                          ? (value) =>
                              _save(sfx.copyWith(volume: value.round()))
                          : null,
                    ),
                  ],
                ),
              ),
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '当前组合：${sfx.summaryLabel}',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    EchoPillButton(
                      key: const ValueKey<String>(
                          'settings_sfx_preview_pair_btn'),
                      label: '试听当前组合',
                      primary: controlsEnabled,
                      compact: true,
                      icon: EchoV6IconKind.play,
                      onTap: controlsEnabled
                          ? () => _previewCombination(sfx)
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const EchoSectionHeader(title: '六套音效风格（点击卡片整套选用并试听）'),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 560 ? 3 : 2;
            const gap = 10.0;
            final itemWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                for (final set in kDictationSfxSets)
                  SizedBox(
                    width: itemWidth,
                    child: _SfxSetCard(
                      key: ValueKey<String>('settings_sfx_card_${set.id}'),
                      set: set,
                      selected: sfx.keySfxId == set.id &&
                          sfx.errorSfxId == set.id &&
                          sfx.correctSfxId == set.id &&
                          sfx.deleteSfxId == set.id,
                      enabled: controlsEnabled,
                      playingKey: _playingTag == 'k-${set.id}',
                      playingError: _playingTag == 'e-${set.id}',
                      playingCorrect: _playingTag == 'c-${set.id}',
                      playingDelete: _playingTag == 'd-${set.id}',
                      onSelectSet: () {
                        final next = sfx.copyWith(
                          enabled: true,
                          keySfxId: set.id,
                          errorSfxId: set.id,
                          correctSfxId: set.id,
                          deleteSfxId: set.id,
                        );
                        _save(next);
                        _previewCombination(next);
                      },
                      onPlayKey: () => _previewSingle(
                        set.keyAssetPath,
                        sfx.volume,
                        'k-${set.id}',
                      ),
                      onPlayError: () => _previewSingle(
                        set.errorAssetPath,
                        sfx.volume,
                        'e-${set.id}',
                      ),
                      onPlayCorrect: () => _previewSingle(
                        set.correctAssetPath,
                        sfx.volume,
                        'c-${set.id}',
                      ),
                      onPlayDelete: () => _previewSingle(
                        set.deleteAssetPath,
                        sfx.volume,
                        'd-${set.id}',
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        const EchoSectionHeader(title: '自由混搭'),
        EchoSectionCard(
          child: Column(
            children: <Widget>[
              _SfxMixDropdownRow(
                key: const ValueKey<String>('settings_sfx_key_dropdown'),
                label: '按键音',
                value: sfx.keySfxId,
                enabled: controlsEnabled,
                onChanged: (nextId) {
                  if (nextId == null) return;
                  final next = sfx.copyWith(keySfxId: nextId);
                  _save(next);
                  final found = DictationSfxSettings.findSet(nextId);
                  if (found != null) {
                    _playAsset(found.keyAssetPath, sfx.volume, 'k-${found.id}');
                  }
                },
              ),
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              _SfxMixDropdownRow(
                key: const ValueKey<String>('settings_sfx_err_dropdown'),
                label: '错误音',
                value: sfx.errorSfxId,
                enabled: controlsEnabled,
                onChanged: (nextId) {
                  if (nextId == null) return;
                  final next = sfx.copyWith(errorSfxId: nextId);
                  _save(next);
                  final found = DictationSfxSettings.findSet(nextId);
                  if (found != null) {
                    _playAsset(
                        found.errorAssetPath, sfx.volume, 'e-${found.id}');
                  }
                },
              ),
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              _SfxMixDropdownRow(
                key: const ValueKey<String>('settings_sfx_correct_dropdown'),
                label: '正确音',
                value: sfx.correctSfxId,
                enabled: controlsEnabled,
                onChanged: (id) {
                  if (id == null) return;
                  final next = sfx.copyWith(correctSfxId: id);
                  _save(next);
                  _playAsset(next.correctAssetPath, next.volume, 'c-$id');
                },
              ),
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              _SfxMixDropdownRow(
                key: const ValueKey<String>('settings_sfx_delete_dropdown'),
                label: '删除音',
                value: sfx.deleteSfxId,
                enabled: controlsEnabled,
                onChanged: (id) {
                  if (id == null) return;
                  final next = sfx.copyWith(deleteSfxId: id);
                  _save(next);
                  _playAsset(next.deleteAssetPath, next.volume, 'd-$id');
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SfxSetCard extends StatelessWidget {
  const _SfxSetCard({
    super.key,
    required this.set,
    required this.selected,
    required this.enabled,
    required this.playingKey,
    required this.playingError,
    required this.playingCorrect,
    required this.playingDelete,
    required this.onSelectSet,
    required this.onPlayKey,
    required this.onPlayError,
    required this.onPlayCorrect,
    required this.onPlayDelete,
  });

  final DictationSfxSet set;
  final bool selected;
  final bool enabled;
  final bool playingKey;
  final bool playingError;
  final bool playingCorrect;
  final bool playingDelete;
  final VoidCallback onSelectSet;
  final VoidCallback onPlayKey;
  final VoidCallback onPlayError;
  final VoidCallback onPlayCorrect;
  final VoidCallback onPlayDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final radius = BorderRadius.circular(tokens.cardRadius);
    return Material(
      color: selected && enabled ? tokens.accentPrimarySoft : tokens.bgSurface,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onSelectSet : null,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: selected && enabled
                  ? tokens.accentPrimary
                  : tokens.borderSubtle,
              width: selected && enabled ? 1.5 : tokens.borderWidth,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    set.id,
                    style: TextStyle(
                      color: selected && enabled
                          ? tokens.accentPrimary
                          : tokens.textTertiary,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      set.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (selected && enabled)
                    Icon(
                      Icons.check_circle,
                      size: 15,
                      color: tokens.accentPrimary,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '按键：${set.keyDescription} (${set.keyDurationMs}ms)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '错误：${set.errorDescription} (${set.errorDurationMs}ms)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '正确：${set.correctDescription} (${set.correctDurationMs}ms)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '删除：${set.deleteDescription} (${set.deleteDurationMs}ms)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _SfxMiniPlayButton(
                      key: ValueKey<String>('settings_sfx_play_key_${set.id}'),
                      label: '按键',
                      playing: playingKey,
                      isError: false,
                      onTap: enabled ? onPlayKey : null,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _SfxMiniPlayButton(
                      key: ValueKey<String>('settings_sfx_play_err_${set.id}'),
                      label: '错误',
                      playing: playingError,
                      isError: true,
                      onTap: enabled ? onPlayError : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _SfxMiniPlayButton(
                      key: ValueKey<String>(
                          'settings_sfx_play_correct_${set.id}'),
                      label: '正确',
                      playing: playingCorrect,
                      isError: false,
                      onTap: enabled ? onPlayCorrect : null,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _SfxMiniPlayButton(
                      key: ValueKey<String>(
                          'settings_sfx_play_delete_${set.id}'),
                      label: '删除',
                      playing: playingDelete,
                      isError: false,
                      onTap: enabled ? onPlayDelete : null,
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

class _SfxMiniPlayButton extends StatelessWidget {
  const _SfxMiniPlayButton({
    super.key,
    required this.label,
    required this.playing,
    required this.isError,
    required this.onTap,
  });

  final String label;
  final bool playing;
  final bool isError;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final activeBg = isError ? tokens.danger : tokens.accentPrimary;
    final fg = playing ? tokens.onAccentPrimary : tokens.textSecondary;
    final radius = BorderRadius.circular(tokens.controlRadius - 2);
    return Material(
      color: playing ? activeBg : tokens.bgElevated,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: playing ? activeBg : tokens.borderSubtle,
              width: tokens.borderWidth,
            ),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EchoV6Icon(
                EchoV6IconKind.play,
                size: 10,
                color: fg,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SfxMixDropdownRow extends StatelessWidget {
  const _SfxMixDropdownRow({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final String value;
  final bool enabled;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: enabled ? tokens.textPrimary : tokens.textTertiary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: tokens.bgElevated,
              borderRadius: BorderRadius.circular(tokens.controlRadius),
              border: Border.fromBorderSide(tokens.subtleBorderSide),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isDense: true,
                dropdownColor: tokens.bgSurface,
                borderRadius: BorderRadius.circular(tokens.controlRadius),
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
                items: <DropdownMenuItem<String>>[
                  for (final set in kDictationSfxSets)
                    DropdownMenuItem<String>(
                      value: set.id,
                      child: Text('${set.id} · ${set.name}'),
                    ),
                  const DropdownMenuItem<String>(
                    value: kDictationSfxNoneId,
                    child: Text('静音'),
                  ),
                ],
                onChanged: enabled ? onChanged : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
