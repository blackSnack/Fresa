import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import '../application/track_and_skip_models.dart';

/// Primary tab list for audio tracks inside unified Track Manager (D30, D31).
///
/// Intentionally hides delay/gain values, controls, language tags, codecs,
/// channels, and sample rates at level 1. Tapping a track radio/row switches
/// playback immediately; tapping the settings icon opens level 2 without
/// switching the active track.
class AudioTrackTabView extends StatelessWidget {
  const AudioTrackTabView({
    super.key,
    required this.tracks,
    required this.activeTrackId,
    required this.onSelectTrack,
    required this.onOpenTrackSettings,
    this.isSeriesEpisode = false,
    this.isApplyingBatch = false,
    this.onApplyToSeries,
  });

  final List<AudioTrackDescriptor> tracks;
  final String? activeTrackId;
  final ValueChanged<String> onSelectTrack;
  final ValueChanged<AudioTrackDescriptor> onOpenTrackSettings;
  final bool isSeriesEpisode;
  final bool isApplyingBatch;
  final VoidCallback? onApplyToSeries;

  Future<void> _confirmAndApplyToSeries(BuildContext context) async {
    final onApply = onApplyToSeries;
    if (onApply == null) return;
    final confirmed = await showEchoApplyTrackToSeriesDialog(context);
    if (confirmed && context.mounted) {
      onApply();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const EchoSectionHeader(title: '已探测音轨'),
        if (tracks.isEmpty)
          EchoSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Text(
              '暂未检测到可选音轨',
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 12.5,
              ),
            ),
          )
        else
          EchoSectionCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (var i = 0; i < tracks.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: tokens.borderSubtle,
                    ),
                  _AudioTrackRow(
                    track: tracks[i],
                    selected: tracks[i].id == activeTrackId,
                    onSelect: () => onSelectTrack(tracks[i].id),
                    onOpenSettings: () => onOpenTrackSettings(tracks[i]),
                  ),
                ],
              ],
            ),
          ),
        if (isSeriesEpisode && onApplyToSeries != null && tracks.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          EchoSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '应用到整个剧集',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '默认仅对当前集生效，同步选轨、延迟与增益',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                EchoPillButton(
                  key: const ValueKey<String>('audio_apply_series_btn'),
                  label: '应用到整个剧集',
                  compact: true,
                  loading: isApplyingBatch,
                  onTap: isApplyingBatch
                      ? null
                      : () => _confirmAndApplyToSeries(context),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            '点选即刻切换播放音轨；点击右侧设置图标可调整延迟与增益，不影响当前选轨。',
            style: TextStyle(
              color: tokens.textTertiary,
              fontSize: 11.5,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}

class _AudioTrackRow extends StatelessWidget {
  const _AudioTrackRow({
    required this.track,
    required this.selected,
    required this.onSelect,
    required this.onOpenSettings,
  });

  final AudioTrackDescriptor track;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Semantics(
              inMutuallyExclusiveGroup: true,
              checked: selected,
              button: true,
              label: track.title,
              child: InkWell(
                key: ValueKey<String>('audio_track_select_${track.id}'),
                borderRadius: BorderRadius.circular(tokens.controlRadius),
                onTap: onSelect,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  child: Row(
                    children: <Widget>[
                      _TrackRadioIndicator(selected: selected),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected
                                ? tokens.accentPrimary
                                : tokens.textPrimary,
                            fontSize: 13.5,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '音轨设置',
            child: Material(
              color: tokens.bgElevated,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey<String>('audio_track_settings_${track.id}'),
                customBorder: const CircleBorder(),
                onTap: onOpenSettings,
                child: SizedBox.square(
                  dimension: 32,
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: '设置 ${track.title}',
                      child: Icon(
                        Icons.settings_outlined,
                        size: 16,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackRadioIndicator extends StatelessWidget {
  const _TrackRadioIndicator({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? tokens.accentPrimary : tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tokens.accentPrimary,
                ),
              ),
            )
          : null,
    );
  }
}

/// Shared explicit confirmation dialog for series-wide batch apply actions
/// (D38 audio tracks and D39 skip intro/outro). Contains no extra checkboxes.
Future<bool> showEchoConfirmSeriesApplyDialog({
  required BuildContext context,
  required String message,
  required Key cancelKey,
  required Key confirmKey,
  String title = '应用到整个剧集',
  String confirmLabel = '确认应用',
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      final tokens = EchoStyleTokens.of(dialogContext);
      return Dialog(
        backgroundColor: tokens.bgSurface,
        elevation: 0,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.sheetRadius),
          side: tokens.subtleBorderSide,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    EchoPillButton(
                      key: cancelKey,
                      label: '取消',
                      onTap: () => Navigator.of(dialogContext).pop(false),
                    ),
                    const SizedBox(width: 10),
                    EchoPillButton(
                      key: confirmKey,
                      label: confirmLabel,
                      primary: true,
                      onTap: () => Navigator.of(dialogContext).pop(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return result ?? false;
}

/// Explicit confirmation dialog for batch-applying the current episode's
/// audio track selection, delay, and gain across the series (D38).
///
/// Contains no extra checkboxes: all three values apply together to matching
/// episodes, while unmatched episodes keep their original settings.
Future<bool> showEchoApplyTrackToSeriesDialog(BuildContext context) {
  return showEchoConfirmSeriesApplyDialog(
    context: context,
    message: '将当前集的音轨选择、延迟与增益一起应用到本剧集其他分集。按语言规则匹配对应音轨，未匹配的分集将保留原有配置。',
    cancelKey: const ValueKey<String>('audio_apply_series_cancel_btn'),
    confirmKey: const ValueKey<String>('audio_apply_series_confirm_btn'),
  );
}
