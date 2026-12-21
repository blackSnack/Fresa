import 'package:material_ui/material_ui.dart';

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

/// Shows a lightweight, non-blocking floating toast instead of persistent
/// top-of-sheet boxed status banners.
void showEchoToast(
  BuildContext context,
  String message, {
  bool isError = false,
  Duration duration = const Duration(seconds: 2),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final tokens = EchoStyleTokens.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: duration,
      backgroundColor: isError ? tokens.danger : tokens.bgSurface,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        side: isError ? BorderSide.none : tokens.subtleBorderSide,
      ),
      content: Text(
        message,
        style: TextStyle(
          color: isError ? tokens.onAccentPrimary : tokens.textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
  );
}
