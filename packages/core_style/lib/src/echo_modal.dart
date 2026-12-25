import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'echo_device_class_scope.dart';
import 'echo_style_tokens.dart';

/// Displays a unified responsive modal matching ADR-0005 device identity:
/// - Phone ([DeviceFormFactor.phone]): bottom-aligned rounded sheet with safe bottom inset.
/// - Tablet & Desktop: centered dialog clamped to available width with `sheetRadius` & subtle border.
Future<T?> showEchoModal<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = 440,
  double maxHeightFactor = 0.88,
  double sheetMaxHeightFactor = 0.90,
  bool barrierDismissible = true,
  bool useRootNavigator = false,
  EdgeInsetsGeometry? contentPadding,
  bool clipScrollContent = false,
  Color? backgroundColor,
}) {
  final deviceClass = EchoDeviceClassScope.of(context);
  final useBottomSheet = deviceClass.formFactor == DeviceFormFactor.phone;
  final tokens = EchoStyleTokens.of(context);

  if (useBottomSheet) {
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: useRootNavigator,
      isDismissible: barrierDismissible,
      enableDrag: barrierDismissible,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: tokens.overlayScrim,
      builder: (sheetContext) {
        final sheetTokens = EchoStyleTokens.of(sheetContext);
        final media = MediaQuery.of(sheetContext);
        final bottomInset = media.viewInsets.bottom;
        final safeBottom = media.padding.bottom;
        final maxHeight = media.size.height * sheetMaxHeightFactor;

        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Container(
            width: double.infinity,
            constraints: BoxConstraints(maxHeight: maxHeight),
            decoration: BoxDecoration(
              color: backgroundColor ?? sheetTokens.bgSurface,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(sheetTokens.sheetRadius),
              ),
              border: Border(
                top: sheetTokens.subtleBorderSide,
                left: sheetTokens.subtleBorderSide,
                right: sheetTokens.subtleBorderSide,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: Padding(
                padding: contentPadding ??
                    EdgeInsets.only(bottom: clipScrollContent ? 0 : safeBottom),
                child: builder(sheetContext),
              ),
            ),
          ),
        );
      },
    );
  }

  return showDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    barrierColor: tokens.overlayScrim,
    builder: (dialogContext) {
      final dialogTokens = EchoStyleTokens.of(dialogContext);
      final media = MediaQuery.of(dialogContext);
      final maxHeight = media.size.height * maxHeightFactor;
      final clampedMaxWidth = math.min(
        maxWidth,
        math.max(220.0, media.size.width - 36.0),
      );

      return Dialog(
        backgroundColor: backgroundColor ?? dialogTokens.bgSurface,
        elevation: 0,
        insetPadding: const EdgeInsets.all(18),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dialogTokens.sheetRadius),
          side: dialogTokens.subtleBorderSide,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: clampedMaxWidth,
            maxHeight: maxHeight,
          ),
          child: contentPadding == null
              ? builder(dialogContext)
              : Padding(
                  padding: contentPadding,
                  child: builder(dialogContext),
                ),
        ),
      );
    },
  );
}
