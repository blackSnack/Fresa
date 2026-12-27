import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'echo_modal.dart';
import 'echo_style_tokens.dart';
import 'echo_v6_icons.dart';

/// Unified circular navigation/close button used across all pages, dialogs,
/// and sheets so back/close controls share identical geometry, hit target,
/// hover/focus feedback, and disabled states.
class EchoNavButton extends StatelessWidget {
  const EchoNavButton({
    super.key,
    required this.kind,
    required this.onPressed,
    this.tooltip,
    this.size = 34,
    this.iconSize = 16,
  });

  const EchoNavButton.back({
    super.key,
    required this.onPressed,
    this.tooltip = '返回',
    this.size = 34,
    this.iconSize = 16,
  }) : kind = EchoV6IconKind.back;

  const EchoNavButton.close({
    super.key,
    required this.onPressed,
    this.tooltip = '关闭',
    this.size = 34,
    this.iconSize = 16,
  }) : kind = EchoV6IconKind.close;

  final EchoV6IconKind kind;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final enabled = onPressed != null;
    final button = Semantics(
      button: true,
      enabled: enabled,
      label: tooltip ?? (kind == EchoV6IconKind.back ? '返回' : '关闭'),
      child: Material(
        color: tokens.bgElevated,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: EchoV6Icon(
                kind,
                size: iconSize,
                color: enabled ? tokens.textPrimary : tokens.textTertiary,
              ),
            ),
          ),
        ),
      ),
    );
    if (tooltip == null || tooltip!.isEmpty) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// Standardized top header bar for sibling secondary/detail pages (Level 2/3)
/// enforcing consistent height, typography, horizontal padding, horizontal
/// safe-area insets, and [EchoNavButton.back] alignment across features.
///
/// Intentionally distinct from Level 1 tab headers, [EchoModalHeader] (40px
/// modal chrome), compact player chrome, and dictation Zen Mode.
class EchoPageHeader extends StatelessWidget {
  const EchoPageHeader({
    super.key,
    required this.title,
    this.titleWidget,
    this.leadingKey,
    this.onBack,
    this.backTooltip = '返回',
    this.trailing,
    this.centered = true,
    this.showSurface = true,
    this.showBottomBorder = true,
    this.respectSafeAreaHorizontal = true,
  });

  static const double defaultHeight = 52.0;
  static const double horizontalPadding = 16.0;
  static const double backSlotWidth = 34.0;
  static const double titleFontSize = 15.0;
  static const FontWeight titleFontWeight = FontWeight.w600;

  final String title;
  final Widget? titleWidget;
  final Key? leadingKey;
  final VoidCallback? onBack;
  final String backTooltip;
  final Widget? trailing;
  final bool centered;
  final bool showSurface;
  final bool showBottomBorder;
  final bool respectSafeAreaHorizontal;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final effectiveTitle = titleWidget ??
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: TextStyle(
            color: tokens.textPrimary,
            fontSize: titleFontSize,
            fontWeight: titleFontWeight,
            height: 1.2,
          ),
        );

    final leadingWidget = onBack != null
        ? Center(
            widthFactor: 1.0,
            child: EchoNavButton.back(
              key: leadingKey,
              tooltip: backTooltip,
              onPressed: onBack,
            ),
          )
        : (centered ? const SizedBox(width: backSlotWidth) : null);

    final scaledTitleHeight = MediaQuery.textScalerOf(context).scale(
      titleWidget != null ? 32.0 : titleFontSize * 1.25,
    );
    final barHeight = math.max(
      defaultHeight,
      math.max(backSlotWidth, scaledTitleHeight) + 18.0,
    );

    final inner = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: titleWidget != null ? 6 : 8,
      ),
      child: centered
          ? NavigationToolbar(
              centerMiddle: true,
              middleSpacing: 12,
              leading: leadingWidget,
              middle: effectiveTitle,
              trailing: trailing != null
                  ? Center(widthFactor: 1.0, child: trailing)
                  : (onBack != null
                      ? const SizedBox(width: backSlotWidth)
                      : null),
            )
          : Row(
              children: <Widget>[
                if (leadingWidget != null) ...<Widget>[
                  leadingWidget,
                  const SizedBox(width: 10),
                ],
                Expanded(child: effectiveTitle),
                if (trailing != null) ...<Widget>[
                  const SizedBox(width: 10),
                  trailing!,
                ],
              ],
            ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: showSurface ? tokens.bgSurface : Colors.transparent,
        border: showBottomBorder
            ? Border(bottom: tokens.subtleBorderSide)
            : null,
      ),
      child: SizedBox(
        height: barHeight,
        child: respectSafeAreaHorizontal
            ? SafeArea(top: false, bottom: false, child: inner)
            : inner,
      ),
    );
  }
}

/// Standardized top bar for dialogs and bottom sheets.
class EchoModalHeader extends StatelessWidget {
  const EchoModalHeader({
    super.key,
    required this.title,
    this.leadingKey,
    this.onBack,
    this.closeKey,
    this.onClose,
    this.trailing,
    this.centered = true,
  });

  final String title;
  final Key? leadingKey;
  final VoidCallback? onBack;
  final Key? closeKey;
  final VoidCallback? onClose;
  final Widget? trailing;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (!centered) {
      return SizedBox(
        height: 40,
        child: Row(
          children: <Widget>[
            if (onBack != null) ...<Widget>[
              EchoNavButton.back(key: leadingKey, onPressed: onBack),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              trailing!,
            ],
            if (onClose != null) ...<Widget>[
              const SizedBox(width: 8),
              EchoNavButton.close(key: closeKey, onPressed: onClose),
            ],
          ],
        ),
      );
    }

    return SizedBox(
      height: 40,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 44),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onBack != null)
            Align(
              alignment: Alignment.centerLeft,
              child: EchoNavButton.back(key: leadingKey, onPressed: onBack),
            )
          else if (onClose != null && trailing == null)
            Align(
              alignment: Alignment.centerLeft,
              child: EchoNavButton.close(key: closeKey, onPressed: onClose),
            ),
          if (trailing != null)
            Align(
              alignment: Alignment.centerRight,
              child: trailing!,
            )
          else if (onBack != null && onClose != null)
            Align(
              alignment: Alignment.centerRight,
              child: EchoNavButton.close(key: closeKey, onPressed: onClose),
            ),
        ],
      ),
    );
  }
}

/// Consistent section header with tight bottom spacing and restrained typography.
class EchoSectionHeader extends StatelessWidget {
  const EchoSectionHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Single-layer surface card for grouped list rows. Never nest inside another card.
class EchoSectionCard extends StatelessWidget {
  const EchoSectionCard({
    super.key,
    required this.child,
    this.padding,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: padding == null
          ? child
          : Padding(padding: padding!, child: child),
    );
  }
}

/// Reusable V6 pill / compact action button enforcing consistent typography,
/// border/elevation tokens, and disabled feedback across feature packages.
class EchoPillButton extends StatelessWidget {
  const EchoPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.compact = false,
    this.destructive = false,
    this.loading = false,
    this.icon,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final bool compact;
  final bool destructive;
  final bool loading;
  final EchoV6IconKind? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final enabled = onTap != null && !loading;
    final radius = compact ? tokens.controlRadius : tokens.pillRadius;

    final Color bg;
    final Color fg;
    Border? border;
    if (!enabled) {
      bg = tokens.bgElevated;
      fg = tokens.textTertiary;
      border = Border.fromBorderSide(tokens.subtleBorderSide);
    } else if (destructive) {
      bg = primary ? tokens.danger : tokens.dangerSoft;
      fg = primary ? tokens.onAccentPrimary : tokens.danger;
      border = null;
    } else if (primary) {
      bg = tokens.accentPrimary;
      fg = tokens.onAccentPrimary;
      border = null;
    } else {
      bg = compact ? tokens.bgElevated : tokens.bgSurface;
      fg = tokens.textPrimary;
      border = Border.fromBorderSide(tokens.subtleBorderSide);
    }

    final pad = compact
        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
        : const EdgeInsets.symmetric(horizontal: 13, vertical: 7);
    final fontSize = compact ? 11.5 : 12.0;

    final row = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (loading) ...<Widget>[
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 1.8,
              color: fg,
            ),
          ),
          const SizedBox(width: 6),
        ] else if (icon != null) ...<Widget>[
          EchoV6Icon(icon!, size: compact ? 12 : 13, color: fg),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              height: 1.1,
            ),
          ),
        ),
      ],
    );

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          width: expand ? double.infinity : null,
          padding: pad,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: border,
          ),
          child: row,
        ),
      ),
    );
  }
}

/// Compact `− value +` stepper with real disabled visuals and non-interactive
/// buttons when [enabled] is false.
class EchoStepperControl extends StatelessWidget {
  const EchoStepperControl({
    super.key,
    required this.valueText,
    required this.onDecrement,
    required this.onIncrement,
    this.enabled = true,
    this.decrementKey,
    this.incrementKey,
    this.valueKey,
    this.valueWidth = 56,
  });

  final String valueText;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;
  final bool enabled;
  final Key? decrementKey;
  final Key? incrementKey;
  final Key? valueKey;
  final double valueWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final canDec = enabled && onDecrement != null;
    final canInc = enabled && onIncrement != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _StepperBtn(
          key: decrementKey,
          label: '−',
          enabled: canDec,
          onTap: canDec ? onDecrement : null,
        ),
        SizedBox(
          width: valueWidth,
          child: Text(
            valueText,
            key: valueKey,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: enabled ? tokens.textPrimary : tokens.textTertiary,
              fontFamily: tokens.monoFontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        _StepperBtn(
          key: incrementKey,
          label: '+',
          enabled: canInc,
          onTap: canInc ? onIncrement : null,
        ),
      ],
    );
  }
}

class _StepperBtn extends StatelessWidget {
  const _StepperBtn({
    super.key,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: enabled ? tokens.bgElevated : tokens.bgCanvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        side: tokens.subtleBorderSide,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: SizedBox(
          width: 30,
          height: 28,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: enabled ? tokens.textPrimary : tokens.textTertiary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Visual tone for [showEchoToast].
enum EchoToastTone {
  success,
  warning,
  error,
}

OverlayEntry? _activeEchoToastEntry;
OverlayState? _activeEchoToastOverlay;
bool _activeEchoToastInserted = false;

void _removeActiveEchoToast() {
  final prev = _activeEchoToastEntry;
  final prevOverlay = _activeEchoToastOverlay;
  final wasInserted = _activeEchoToastInserted;
  _activeEchoToastEntry = null;
  _activeEchoToastOverlay = null;
  _activeEchoToastInserted = false;
  if (prev == null) return;
  final overlayAlive = prevOverlay == null || prevOverlay.mounted;
  if (overlayAlive && (prev.mounted || wasInserted)) {
    try {
      prev.remove();
    } on AssertionError {
      // Overlay may already be tearing down during Navigator unmount.
    }
  }
}

void _removeEchoToastEntry(OverlayEntry entry, {OverlayState? overlay}) {
  final isActive = identical(_activeEchoToastEntry, entry);
  final resolvedOverlay =
      overlay ?? (isActive ? _activeEchoToastOverlay : null);
  final wasInserted = isActive && _activeEchoToastInserted;
  if (isActive) {
    _activeEchoToastEntry = null;
    _activeEchoToastOverlay = null;
    _activeEchoToastInserted = false;
  }
  final overlayAlive = resolvedOverlay == null || resolvedOverlay.mounted;
  if (overlayAlive && (entry.mounted || wasInserted)) {
    try {
      entry.remove();
    } on AssertionError {
      // Overlay may already be tearing down during Navigator unmount.
    }
  }
}

({Color bg, Color fg, Color iconColor, BorderSide? borderSide, IconData icon})
    _resolveEchoToastStyle(EchoStyleTokens tokens, EchoToastTone tone) {
  return switch (tone) {
    EchoToastTone.error => (
        bg: tokens.danger,
        fg: tokens.onAccentPrimary,
        iconColor: tokens.onAccentPrimary,
        borderSide: null,
        icon: Icons.error_outline_rounded,
      ),
    EchoToastTone.warning => (
        bg: tokens.bgSurface,
        fg: tokens.textPrimary,
        iconColor: tokens.danger,
        borderSide: BorderSide(
          color: tokens.danger.withValues(alpha: 0.45),
          width: tokens.borderWidth,
        ),
        icon: Icons.warning_amber_rounded,
      ),
    EchoToastTone.success => (
        bg: tokens.bgSurface,
        fg: tokens.textPrimary,
        iconColor: tokens.accentAcoustic,
        borderSide: tokens.subtleBorderSide,
        icon: Icons.check_circle_outline_rounded,
      ),
  };
}

/// Shows a lightweight, non-blocking floating toast mounted on the root
/// [Overlay] so it stays visible above modal bottom sheets and dialogs.
///
/// Falls back to [ScaffoldMessenger] when no [Overlay] ancestor exists.
/// When both [tone] and [isError] are passed, [tone] takes precedence.
/// Returns a safe dismiss callback that only removes the toast it created.
VoidCallback? showEchoToast(
  BuildContext context,
  String message, {
  bool isError = false,
  EchoToastTone? tone,
  Duration? duration,
}) {
  final effectiveTone =
      tone ?? (isError ? EchoToastTone.error : EchoToastTone.success);
  final effectiveDuration = duration ??
      (effectiveTone == EchoToastTone.success
          ? const Duration(seconds: 4)
          : const Duration(seconds: 5));
  final tokens = EchoStyleTokens.of(context);
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay != null) {
    _removeActiveEchoToast();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _EchoOverlayToast(
        entry: entry,
        message: message,
        tone: effectiveTone,
        duration: effectiveDuration,
        tokens: tokens,
      ),
    );
    _activeEchoToastEntry = entry;
    _activeEchoToastOverlay = overlay;
    _activeEchoToastInserted = true;
    overlay.insert(entry);
    return () => _removeEchoToastEntry(entry, overlay: overlay);
  }

  _removeActiveEchoToast();
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;
  final style = _resolveEchoToastStyle(tokens, effectiveTone);
  messenger.hideCurrentSnackBar();
  final controller = messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: effectiveDuration,
      backgroundColor: style.bg,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        side: style.borderSide ?? BorderSide.none,
      ),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(style.icon, size: 18, color: style.iconColor),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message,
              style: TextStyle(
                color: style.fg,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    ),
  );
  return controller.close;
}

class _EchoOverlayToast extends StatefulWidget {
  const _EchoOverlayToast({
    required this.entry,
    required this.message,
    required this.tone,
    required this.duration,
    required this.tokens,
  });

  final OverlayEntry entry;
  final String message;
  final EchoToastTone tone;
  final Duration duration;
  final EchoStyleTokens tokens;

  @override
  State<_EchoOverlayToast> createState() => _EchoOverlayToastState();
}

class _EchoOverlayToastState extends State<_EchoOverlayToast> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, _dismiss);
  }

  void _dismiss() {
    _timer?.cancel();
    _timer = null;
    _removeEchoToastEntry(widget.entry);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    if (identical(_activeEchoToastEntry, widget.entry)) {
      _activeEchoToastEntry = null;
      _activeEchoToastOverlay = null;
      _activeEchoToastInserted = false;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final style = _resolveEchoToastStyle(tokens, widget.tone);
    final topInset = MediaQuery.paddingOf(context).top + 14;

    return Positioned(
      top: topInset,
      left: 16,
      right: 16,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Semantics(
            container: true,
            liveRegion: true,
            label: widget.message,
            child: Material(
              color: Colors.transparent,
              child: Container(
                key: const ValueKey<String>('echo_overlay_toast'),
                padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                decoration: BoxDecoration(
                  color: style.bg,
                  borderRadius: BorderRadius.circular(tokens.controlRadius),
                  border: style.borderSide == null
                      ? null
                      : Border.fromBorderSide(style.borderSide!),
                  boxShadow: <BoxShadow>[
                    ...tokens.cardShadows,
                    BoxShadow(
                      color: tokens.overlayScrim.withValues(alpha: 0.18),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    ExcludeSemantics(
                      child: Icon(
                        style.icon,
                        size: 18,
                        color: style.iconColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.message,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: style.fg,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: '关闭',
                      child: Semantics(
                        button: true,
                        label: '关闭提示',
                        child: InkWell(
                          key: const ValueKey<String>('echo_overlay_toast_close'),
                          onTap: _dismiss,
                          borderRadius:
                              BorderRadius.circular(tokens.controlRadius),
                          child: SizedBox.square(
                            dimension: 32,
                            child: Center(
                              child: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: style.fg.withValues(alpha: 0.85),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Option descriptor for [EchoSegmentedControl].
final class EchoSegmentOption<T> {
  const EchoSegmentOption({
    required this.value,
    required this.label,
    this.key,
  });

  final T value;
  final String label;
  final Key? key;
}

/// V6-style segmented pill selector replacing native dropdowns for small fixed
/// option sets (2–4 items).
class EchoSegmentedControl<T> extends StatelessWidget {
  const EchoSegmentedControl({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.label,
  });

  final List<EchoSegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final control = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: Row(
        children: <Widget>[
          for (final option in options)
            Expanded(
              child: _SegmentPillItem(
                key: option.key,
                label: option.label,
                selected: option.value == value,
                onTap: () => onChanged(option.value),
              ),
            ),
        ],
      ),
    );
    if (label == null || label!.isEmpty) return control;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label!,
            style: TextStyle(
              color: tokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        control,
      ],
    );
  }
}

class _SegmentPillItem extends StatelessWidget {
  const _SegmentPillItem({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final innerRadius = (tokens.controlRadius - 3).clamp(4.0, 20.0);
    return Material(
      color: selected ? tokens.accentPrimary : Colors.transparent,
      borderRadius: BorderRadius.circular(innerRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(innerRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? tokens.onAccentPrimary : tokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// Option descriptor for [EchoSelectField].
final class EchoSelectOption<T> {
  const EchoSelectOption({
    required this.value,
    required this.label,
    this.subtitle,
  });

  final T value;
  final String label;
  final String? subtitle;
}

/// V6-style select row opening a clean modal option list instead of native OS
/// comboboxes / dropdown menus.
class EchoSelectField<T> extends StatelessWidget {
  const EchoSelectField({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.label,
    this.dialogTitle,
    this.placeholder = '请选择',
    this.fieldKey,
  });

  final List<EchoSelectOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String? label;
  final String? dialogTitle;
  final String placeholder;
  final Key? fieldKey;

  EchoSelectOption<T>? get _selectedOption {
    for (final option in options) {
      if (option.value == value) return option;
    }
    return null;
  }

  Future<void> _openPicker(BuildContext context) async {
    final picked = await showEchoModal<({T value})>(
      context: context,
      maxWidth: 400,
      maxHeightFactor: 0.72,
      contentPadding: const EdgeInsets.all(18),
      builder: (dialogContext) {
        final tokens = EchoStyleTokens.of(dialogContext);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            EchoModalHeader(
              title: dialogTitle ?? label ?? placeholder,
              centered: false,
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: EchoSectionCard(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (var i = 0; i < options.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: tokens.borderSubtle,
                          ),
                        _SelectDialogOptionRow(
                          label: options[i].label,
                          subtitle: options[i].subtitle,
                          selected: options[i].value == value,
                          onTap: () => Navigator.of(dialogContext)
                              .pop((value: options[i].value)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (picked != null) {
      onChanged(picked.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final current = _selectedOption;
    final hasSelection = current != null;

    return Material(
      key: fieldKey,
      color: tokens.bgElevated,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        side: tokens.subtleBorderSide,
      ),
      child: InkWell(
        onTap: options.isEmpty ? null : () => _openPicker(context),
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: <Widget>[
              if (label != null && label!.isNotEmpty) ...<Widget>[
                Text(
                  label!,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  current?.label ?? placeholder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: label != null && label!.isNotEmpty
                      ? TextAlign.end
                      : TextAlign.start,
                  style: TextStyle(
                    color: hasSelection
                        ? tokens.textPrimary
                        : tokens.textTertiary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                size: 16,
                color: tokens.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectDialogOptionRow extends StatelessWidget {
  const _SelectDialogOptionRow({
    required this.label,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: selected ? tokens.accentPrimarySoft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? tokens.accentPrimary : Colors.transparent,
                  border: Border.all(
                    color: selected
                        ? tokens.accentPrimary
                        : tokens.borderSubtle,
                  ),
                ),
                child: selected
                    ? Icon(
                        Icons.check,
                        size: 12,
                        color: tokens.onAccentPrimary,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
