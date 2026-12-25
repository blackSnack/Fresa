import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import 'application/track_and_skip_models.dart';

enum _PlayerMoreMenuAction {
  skipIntroOutro,
}

/// Icon-only header overflow button (`更多`) exposing ONLY `跳过片头片尾`
/// along with its current compact duration summary (D41, V7 variant B).
class PlayerMoreMenuButton extends StatelessWidget {
  const PlayerMoreMenuButton({
    super.key,
    required this.skipConfig,
    required this.onOpenSkipIntroOutro,
    this.iconColor,
    this.backgroundColor,
    this.showBorder = true,
  });

  final SkipIntroOutroConfig skipConfig;
  final VoidCallback onOpenSkipIntroOutro;
  final Color? iconColor;
  final Color? backgroundColor;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final summary = SkipIntroOutroRules.formatCompactSummary(skipConfig);

    return Tooltip(
      message: '更多',
      child: PopupMenuButton<_PlayerMoreMenuAction>(
        key: const ValueKey<String>('player_more_menu_btn'),
        tooltip: '',
        offset: const Offset(0, 38),
        color: tokens.bgSurface,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.controlRadius),
          side: tokens.subtleBorderSide,
        ),
        onSelected: (action) {
          if (action == _PlayerMoreMenuAction.skipIntroOutro) {
            onOpenSkipIntroOutro();
          }
        },
        itemBuilder: (menuContext) => <PopupMenuEntry<_PlayerMoreMenuAction>>[
          PopupMenuItem<_PlayerMoreMenuAction>(
            key: const ValueKey<String>('player_more_skip_item'),
            value: _PlayerMoreMenuAction.skipIntroOutro,
            height: 40,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 196),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.skip_next_outlined,
                    size: 16,
                    color: skipConfig.isEnabled
                        ? tokens.accentPrimary
                        : tokens.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '跳过片头片尾',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (summary.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 10),
                    Text(
                      summary,
                      key: const ValueKey<String>('player_more_skip_summary'),
                      style: TextStyle(
                        color: tokens.accentPrimary,
                        fontFamily: tokens.monoFontFamily,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: backgroundColor ?? tokens.bgElevated,
            border: showBorder
                ? Border.fromBorderSide(tokens.subtleBorderSide)
                : null,
          ),
          alignment: Alignment.center,
          child: EchoV6Icon(
            EchoV6IconKind.more,
            size: 16,
            color: iconColor ?? tokens.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// Opens the V7 Variant B centered modal dialog for configuring per-episode
/// intro/outro skip durations and optionally applying both durations across
/// the series after explicit confirmation (D39, D41, D42).
Future<void> showSkipIntroOutroDialog({
  required BuildContext context,
  required SkipIntroOutroConfig initialConfig,
  required int currentPositionMs,
  required int totalDurationMs,
  required ValueChanged<SkipIntroOutroConfig> onSaveCurrentEpisode,
  int Function()? readCurrentPositionMs,
  int Function()? readTotalDurationMs,
  bool isSeriesEpisode = false,
  Future<int?> Function(SkipIntroOutroConfig config)? onApplyToSeries,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => SkipIntroOutroDialog(
      initialConfig: initialConfig,
      currentPositionMs: currentPositionMs,
      totalDurationMs: totalDurationMs,
      readCurrentPositionMs: readCurrentPositionMs,
      readTotalDurationMs: readTotalDurationMs,
      isSeriesEpisode: isSeriesEpisode,
      onSaveCurrentEpisode: onSaveCurrentEpisode,
      onApplyToSeries: onApplyToSeries,
    ),
  );
}

/// Centered Variant B modal dialog for intro/outro skip configuration.
class SkipIntroOutroDialog extends StatefulWidget {
  const SkipIntroOutroDialog({
    super.key,
    required this.initialConfig,
    required this.currentPositionMs,
    required this.totalDurationMs,
    required this.onSaveCurrentEpisode,
    this.readCurrentPositionMs,
    this.readTotalDurationMs,
    this.isSeriesEpisode = false,
    this.onApplyToSeries,
  });

  final SkipIntroOutroConfig initialConfig;
  final int currentPositionMs;
  final int totalDurationMs;
  final int Function()? readCurrentPositionMs;
  final int Function()? readTotalDurationMs;
  final bool isSeriesEpisode;
  final ValueChanged<SkipIntroOutroConfig> onSaveCurrentEpisode;
  final Future<int?> Function(SkipIntroOutroConfig config)? onApplyToSeries;

  @override
  State<SkipIntroOutroDialog> createState() => _SkipIntroOutroDialogState();
}

class _SkipIntroOutroDialogState extends State<SkipIntroOutroDialog> {
  static const int _stepperDeltaMs = 10000;

  late SkipIntroOutroConfig _config;
  late final TextEditingController _introController;
  late final TextEditingController _outroController;
  String? _introError;
  String? _outroError;
  bool _applyingBatch = false;
  bool _appliedToSeries = false;

  @override
  void initState() {
    super.initState();
    _config = widget.initialConfig;
    _introController = TextEditingController(
      text: SkipIntroOutroRules.formatMmSs(_config.introDurationMs),
    );
    _outroController = TextEditingController(
      text: SkipIntroOutroRules.formatMmSs(_config.outroDurationMs),
    );
  }

  @override
  void dispose() {
    _introController.dispose();
    _outroController.dispose();
    super.dispose();
  }

  int get _effectiveCurrentPositionMs =>
      widget.readCurrentPositionMs?.call() ?? widget.currentPositionMs;

  int get _effectiveTotalDurationMs =>
      widget.readTotalDurationMs?.call() ?? widget.totalDurationMs;

  int? get _maxAllowedDurationMs {
    final total = _effectiveTotalDurationMs;
    return total > 0 ? total : null;
  }

  void _commitIntroMs(int rawMs) {
    final next = SkipIntroOutroRules.stepDurationMs(
      rawMs,
      0,
      maxMs: _maxAllowedDurationMs,
    );
    setState(() {
      _config = _config.copyWith(introDurationMs: next);
      _introError = null;
      _appliedToSeries = false;
      final formatted = SkipIntroOutroRules.formatMmSs(next);
      _introController.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    });
    widget.onSaveCurrentEpisode(_config);
  }

  void _commitOutroMs(int rawMs) {
    final next = SkipIntroOutroRules.stepDurationMs(
      rawMs,
      0,
      maxMs: _maxAllowedDurationMs,
    );
    setState(() {
      _config = _config.copyWith(outroDurationMs: next);
      _outroError = null;
      _appliedToSeries = false;
      final formatted = SkipIntroOutroRules.formatMmSs(next);
      _outroController.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    });
    widget.onSaveCurrentEpisode(_config);
  }

  void _submitIntroText(String raw) {
    final parsed = SkipIntroOutroRules.parseMmSs(raw);
    parsed.fold(
      onOk: _commitIntroMs,
      onErr: (_) => setState(() => _introError = '请输入有效 MM:SS 格式（如 01:30）'),
    );
  }

  void _submitOutroText(String raw) {
    final parsed = SkipIntroOutroRules.parseMmSs(raw);
    parsed.fold(
      onOk: _commitOutroMs,
      onErr: (_) => setState(() => _outroError = '请输入有效 MM:SS 格式（如 02:00）'),
    );
  }

  bool _validatePendingFields() {
    var ok = true;
    final introParsed = SkipIntroOutroRules.parseMmSs(_introController.text);
    introParsed.fold(
      onOk: (ms) {
        if (ms != _config.introDurationMs) {
          _commitIntroMs(ms);
        }
      },
      onErr: (_) {
        ok = false;
        setState(() => _introError = '请输入有效 MM:SS 格式（如 01:30）');
      },
    );
    final outroParsed = SkipIntroOutroRules.parseMmSs(_outroController.text);
    outroParsed.fold(
      onOk: (ms) {
        if (ms != _config.outroDurationMs) {
          _commitOutroMs(ms);
        }
      },
      onErr: (_) {
        ok = false;
        setState(() => _outroError = '请输入有效 MM:SS 格式（如 02:00）');
      },
    );
    return ok;
  }

  Future<void> _confirmApplyToSeries() async {
    final apply = widget.onApplyToSeries;
    if (apply == null || !_validatePendingFields()) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (confirmContext) {
        final tokens = EchoStyleTokens.of(confirmContext);
        final introLabel =
            SkipIntroOutroRules.formatMmSs(_config.introDurationMs);
        final outroLabel =
            SkipIntroOutroRules.formatMmSs(_config.outroDurationMs);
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
                    '应用到整个剧集',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '将片头 $introLabel 与片尾 $outroLabel 一起应用到本剧集其他分集。各集将按自身总时长计算片尾起点，取消则仅保留当前集修改。',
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
                        key: const ValueKey<String>(
                          'skip_apply_series_cancel_btn',
                        ),
                        label: '取消',
                        onTap: () => Navigator.of(confirmContext).pop(false),
                      ),
                      const SizedBox(width: 10),
                      EchoPillButton(
                        key: const ValueKey<String>(
                          'skip_apply_series_confirm_btn',
                        ),
                        label: '确认应用',
                        primary: true,
                        onTap: () => Navigator.of(confirmContext).pop(true),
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
    if (confirmed != true || !mounted) return;
    setState(() => _applyingBatch = true);
    final updatedCount = await apply(_config);
    if (!mounted) return;
    setState(() {
      _applyingBatch = false;
      if (updatedCount != null) {
        _appliedToSeries = true;
      }
    });
    if (updatedCount != null) {
      showEchoToast(context, '已应用到 $updatedCount 集');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final media = MediaQuery.of(context);
    final clampedWidth = math.min(430.0, math.max(260.0, media.size.width - 36));
    final canUseCurrentForOutro = _effectiveTotalDurationMs > 0;

    return Dialog(
      key: const ValueKey<String>('skip_intro_outro_dialog'),
      backgroundColor: tokens.bgCanvas,
      elevation: 0,
      insetPadding: const EdgeInsets.all(18),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.sheetRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: clampedWidth,
          maxHeight: media.size.height * 0.88,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoModalHeader(
                title: '跳过片头片尾',
                centered: true,
                closeKey: const ValueKey<String>('skip_dialog_close_btn'),
                onClose: () {
                  if (_validatePendingFields()) {
                    Navigator.of(context).pop();
                  }
                },
              ),
              const SizedBox(height: 12),
              _SkipDurationSection(
                header: '片头时长',
                label: '片头',
                controller: _introController,
                errorText: _introError,
                inputKey: const ValueKey<String>('skip_intro_input'),
                decrementKey: const ValueKey<String>('skip_intro_minus_btn'),
                incrementKey: const ValueKey<String>('skip_intro_plus_btn'),
                useCurrentKey:
                    const ValueKey<String>('skip_intro_use_current_btn'),
                onDecrement: () => _commitIntroMs(
                  _config.introDurationMs - _stepperDeltaMs,
                ),
                onIncrement: () => _commitIntroMs(
                  _config.introDurationMs + _stepperDeltaMs,
                ),
                onSubmitted: _submitIntroText,
                onUseCurrentPosition: () => _commitIntroMs(
                  SkipIntroOutroRules.introFromCurrentPosition(
                    _effectiveCurrentPositionMs,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _SkipDurationSection(
                header: '片尾时长',
                label: '片尾',
                controller: _outroController,
                errorText: _outroError,
                inputKey: const ValueKey<String>('skip_outro_input'),
                decrementKey: const ValueKey<String>('skip_outro_minus_btn'),
                incrementKey: const ValueKey<String>('skip_outro_plus_btn'),
                useCurrentKey:
                    const ValueKey<String>('skip_outro_use_current_btn'),
                onDecrement: () => _commitOutroMs(
                  _config.outroDurationMs - _stepperDeltaMs,
                ),
                onIncrement: () => _commitOutroMs(
                  _config.outroDurationMs + _stepperDeltaMs,
                ),
                onSubmitted: _submitOutroText,
                onUseCurrentPosition: canUseCurrentForOutro
                    ? () => _commitOutroMs(
                          SkipIntroOutroRules.outroFromCurrentPosition(
                            positionMs: _effectiveCurrentPositionMs,
                            totalDurationMs: _effectiveTotalDurationMs,
                          ),
                        )
                    : null,
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  '输入 00:00 即关闭对应跳过项。仅正常连续播放时自动跳过。',
                  style: TextStyle(
                    color: tokens.textTertiary,
                    fontSize: 11.5,
                  ),
                ),
              ),
              if (widget.isSeriesEpisode &&
                  widget.onApplyToSeries != null) ...<Widget>[
                const SizedBox(height: 14),
                const EchoSectionHeader(title: '作用范围'),
                EchoSectionCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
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
                              _appliedToSeries
                                  ? '已应用到本剧集其他分集'
                                  : '默认仅对当前集生效',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      EchoPillButton(
                        key: const ValueKey<String>('skip_apply_series_btn'),
                        label: '应用到整个剧集',
                        compact: true,
                        loading: _applyingBatch,
                        onTap: _applyingBatch ? null : _confirmApplyToSeries,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              EchoPillButton(
                key: const ValueKey<String>('skip_dialog_done_btn'),
                label: '完成',
                primary: true,
                expand: true,
                onTap: () {
                  if (_validatePendingFields()) {
                    Navigator.of(context).pop();
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkipDurationSection extends StatelessWidget {
  const _SkipDurationSection({
    required this.header,
    required this.label,
    required this.controller,
    required this.inputKey,
    required this.decrementKey,
    required this.incrementKey,
    required this.useCurrentKey,
    required this.onDecrement,
    required this.onIncrement,
    required this.onSubmitted,
    required this.onUseCurrentPosition,
    this.errorText,
  });

  final String header;
  final String label;
  final TextEditingController controller;
  final Key inputKey;
  final Key decrementKey;
  final Key incrementKey;
  final Key useCurrentKey;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final ValueChanged<String> onSubmitted;
  final VoidCallback? onUseCurrentPosition;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EchoSectionHeader(title: header),
        EchoSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  Text(
                    label,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      _MmSsStepperField(
                        controller: controller,
                        inputKey: inputKey,
                        decrementKey: decrementKey,
                        incrementKey: incrementKey,
                        onDecrement: onDecrement,
                        onIncrement: onIncrement,
                        onSubmitted: onSubmitted,
                      ),
                      EchoPillButton(
                        key: useCurrentKey,
                        label: '使用当前播放位置',
                        compact: true,
                        onTap: onUseCurrentPosition,
                      ),
                    ],
                  ),
                ],
              ),
              if (errorText != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  errorText!,
                  style: TextStyle(
                    color: tokens.danger,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MmSsStepperField extends StatelessWidget {
  const _MmSsStepperField({
    required this.controller,
    required this.inputKey,
    required this.decrementKey,
    required this.incrementKey,
    required this.onDecrement,
    required this.onIncrement,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final Key inputKey;
  final Key decrementKey;
  final Key incrementKey;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InkWell(
            key: decrementKey,
            onTap: onDecrement,
            child: SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: Text(
                  '−',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 64,
            height: 28,
            child: Focus(
              onFocusChange: (focused) {
                if (!focused) onSubmitted(controller.text);
              },
              child: TextField(
                key: inputKey,
                controller: controller,
                keyboardType: TextInputType.datetime,
                textAlign: TextAlign.center,
                textInputAction: TextInputAction.done,
                onSubmitted: onSubmitted,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontFamily: tokens.monoFontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 6),
                ),
              ),
            ),
          ),
          InkWell(
            key: incrementKey,
            onTap: onIncrement,
            child: SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: Text(
                  '+',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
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
