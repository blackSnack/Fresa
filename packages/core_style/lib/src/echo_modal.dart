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
  bool showDragHandle = true,
  bool useRootNavigator = true,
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
      useSafeArea: true,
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
        final safeTop = math.max(media.padding.top, media.viewPadding.top);
        final safeBottom = media.padding.bottom;
        final effectiveSafeBottom = bottomInset > 0 ? 0.0 : safeBottom;
        final availableHeight = math.max(
          120.0,
          media.size.height - bottomInset - safeTop,
        );
        final maxHeight = math.min(
          media.size.height * sheetMaxHeightFactor,
          availableHeight,
        );
        final clampedMaxWidth =
            deviceClass.orientation == ScreenOrientation.landscape
                ? math.min(maxWidth, media.size.width)
                : media.size.width;

        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1.0,
            child: Container(
              key: const ValueKey<String>('echo_modal_sheet_surface'),
              width: double.infinity,
              constraints: BoxConstraints(
                maxWidth: clampedMaxWidth,
                maxHeight: maxHeight,
              ),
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (showDragHandle && barrierDismissible)
                      ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 4),
                          child: Center(
                            child: Container(
                              key: const ValueKey<String>(
                                'echo_modal_drag_handle',
                              ),
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: sheetTokens.textTertiary.withValues(
                                  alpha: 0.45,
                                ),
                                borderRadius: BorderRadius.circular(
                                  sheetTokens.pillRadius,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Flexible(
                      child: Padding(
                        padding: contentPadding ??
                            EdgeInsets.only(
                              bottom: clipScrollContent
                                  ? 0
                                  : effectiveSafeBottom,
                            ),
                        // Always keep the MediaQuery -> Builder wrapper in place
                        // so transitioning viewInsets.bottom (0 <-> >0) never
                        // changes the child element type and unmounts focused
                        // form fields or dismisses the iOS software keyboard (#296).
                        child: MediaQuery.removePadding(
                          context: sheetContext,
                          removeBottom:
                              contentPadding == null && !clipScrollContent,
                          child: Builder(builder: builder),
                        ),
                      ),
                    ),
                  ],
                ),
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
