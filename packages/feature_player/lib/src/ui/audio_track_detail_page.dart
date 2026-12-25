import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import '../application/track_and_skip_models.dart';

/// Secondary settings view for a single audio track (D32, D33, D35–D37).
///
/// Header displays ONLY the track name. Controls are strictly limited to:
/// - Delay (`-10000 ms` to `+10000 ms`, `50 ms` step) + independent reset
/// - Gain (`-20 dB` to `+20 dB`, `1 dB` step) + independent reset
///
/// Changes apply live for the active track and auto-save immediately without a
/// Save/Confirm button. For inactive tracks, changes only persist and take
/// effect once that track is selected.
class AudioTrackDetailPage extends StatelessWidget {
  const AudioTrackDetailPage({
    super.key,
    required this.track,
    required this.config,
    required this.isActiveTrack,
    required this.onDelayChanged,
    required this.onGainChanged,
    required this.onResetDelay,
    required this.onResetGain,
  });

  final AudioTrackDescriptor track;
  final AudioTrackConfig config;
  final bool isActiveTrack;
  final ValueChanged<int> onDelayChanged;
  final ValueChanged<int> onGainChanged;
  final VoidCallback onResetDelay;
  final VoidCallback onResetGain;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final delayMs = AudioTrackConfig.clampDelayMs(config.delayMs);
    final gainDb = AudioTrackConfig.clampGainDb(config.gainDb);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const EchoSectionHeader(title: '音轨延迟'),
        EchoSectionCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '延迟',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  EchoStepperControl(
                    valueText: AudioTrackAdjustmentRules.formatDelayMs(delayMs),
                    valueWidth: 82,
                    decrementKey:
                        const ValueKey<String>('audio_delay_minus_btn'),
                    valueKey: const ValueKey<String>('audio_delay_value'),
                    incrementKey:
                        const ValueKey<String>('audio_delay_plus_btn'),
                    onDecrement: delayMs > AudioTrackConfig.minDelayMs
                        ? () => onDelayChanged(
                              AudioTrackAdjustmentRules.stepDelayMs(
                                delayMs,
                                -1,
                              ),
                            )
                        : null,
                    onIncrement: delayMs < AudioTrackConfig.maxDelayMs
                        ? () => onDelayChanged(
                              AudioTrackAdjustmentRules.stepDelayMs(delayMs, 1),
                            )
                        : null,
                  ),
                  const SizedBox(width: 8),
                  EchoPillButton(
                    key: const ValueKey<String>('audio_delay_reset_btn'),
                    label: '重置',
                    compact: true,
                    onTap: delayMs == 0 ? null : onResetDelay,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: tokens.accentPrimary,
                  inactiveTrackColor: tokens.borderSubtle,
                  thumbColor: tokens.accentPrimary,
                  overlayColor: tokens.accentPrimarySoft,
                  trackHeight: 3,
                ),
                child: Slider(
                  key: const ValueKey<String>('audio_delay_slider'),
                  value: delayMs.toDouble(),
                  min: AudioTrackConfig.minDelayMs.toDouble(),
                  max: AudioTrackConfig.maxDelayMs.toDouble(),
                  divisions: (AudioTrackConfig.maxDelayMs -
                          AudioTrackConfig.minDelayMs) ~/
                      AudioTrackConfig.delayStepMs,
                  onChanged: (raw) => onDelayChanged(
                    AudioTrackAdjustmentRules.snapAndClampDelayMs(raw.round()),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    '-10 s',
                    style: TextStyle(
                      color: tokens.textTertiary,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 10.5,
                    ),
                  ),
                  Text(
                    '正值延后，负值提前',
                    style: TextStyle(
                      color: tokens.textTertiary,
                      fontSize: 11,
                    ),
                  ),
                  Text(
                    '+10 s',
                    style: TextStyle(
                      color: tokens.textTertiary,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const EchoSectionHeader(title: '音轨增益'),
        EchoSectionCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '增益',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  EchoStepperControl(
                    valueText: AudioTrackAdjustmentRules.formatGainDb(gainDb),
                    valueWidth: 72,
                    decrementKey:
                        const ValueKey<String>('audio_gain_minus_btn'),
                    valueKey: const ValueKey<String>('audio_gain_value'),
                    incrementKey: const ValueKey<String>('audio_gain_plus_btn'),
                    onDecrement: gainDb > AudioTrackConfig.minGainDb
                        ? () => onGainChanged(
                              AudioTrackAdjustmentRules.stepGainDb(gainDb, -1),
                            )
                        : null,
                    onIncrement: gainDb < AudioTrackConfig.maxGainDb
                        ? () => onGainChanged(
                              AudioTrackAdjustmentRules.stepGainDb(gainDb, 1),
                            )
                        : null,
                  ),
                  const SizedBox(width: 8),
                  EchoPillButton(
                    key: const ValueKey<String>('audio_gain_reset_btn'),
                    label: '重置',
                    compact: true,
                    onTap: gainDb == 0 ? null : onResetGain,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: tokens.accentPrimary,
                  inactiveTrackColor: tokens.borderSubtle,
                  thumbColor: tokens.accentPrimary,
                  overlayColor: tokens.accentPrimarySoft,
                  trackHeight: 3,
                ),
                child: Slider(
                  key: const ValueKey<String>('audio_gain_slider'),
                  value: gainDb.toDouble(),
                  min: AudioTrackConfig.minGainDb.toDouble(),
                  max: AudioTrackConfig.maxGainDb.toDouble(),
                  divisions: (AudioTrackConfig.maxGainDb -
                          AudioTrackConfig.minGainDb) ~/
                      AudioTrackConfig.gainStepDb,
                  onChanged: (raw) => onGainChanged(
                    AudioTrackAdjustmentRules.clampGainDb(raw.round()),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    '-20 dB',
                    style: TextStyle(
                      color: tokens.textTertiary,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 10.5,
                    ),
                  ),
                  Text(
                    '启用防削波保护',
                    style: TextStyle(
                      color: tokens.textTertiary,
                      fontSize: 11,
                    ),
                  ),
                  Text(
                    '+20 dB',
                    style: TextStyle(
                      color: tokens.textTertiary,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (!isActiveTrack) ...<Widget>[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              '当前未启用此音轨，调整会自动保存并在切换至该音轨后生效。',
              key: const ValueKey<String>('audio_inactive_track_hint'),
              style: TextStyle(
                color: tokens.textTertiary,
                fontSize: 11.5,
                height: 1.45,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
