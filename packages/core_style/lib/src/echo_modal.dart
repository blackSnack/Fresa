import 'package:material_ui/material_ui.dart';

import 'echo_style_tokens.dart';

/// Width below which modals present as bottom-aligned rounded sheets (iPhone),
/// matching the finalized Echo Speak V7 `导入剧集弹窗` rule.
const double kEchoModalSheetBreakpoint = 600.0;

/// Displays a unified responsive modal matching the finalized V7 `导入剧集弹窗`
/// geometry across all platforms:
/// - Width < 600 (iPhone): bottom-aligned rounded sheet with safe bottom inset.
/// - Width >= 600 (PC / iPad): centered dialog with `sheetRadius` & subtle border.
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
}) {
  final screenSize = MediaQuery.sizeOf(context);
  final isPhone = screenSize.width < kEchoModalSheetBreakpoint;
  final tokens = EchoStyleTokens.of(context);

  if (isPhone) {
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
              color: sheetTokens.bgSurface,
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

      return Dialog(
        backgroundColor: dialogTokens.bgSurface,
        elevation: 0,
        insetPadding: const EdgeInsets.all(18),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dialogTokens.sheetRadius),
          side: dialogTokens.subtleBorderSide,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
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
