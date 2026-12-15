import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import 'smart_delete_service.dart';

/// Displays the two-case non-destructive Smart Delete confirmation dialog.
///
/// Case A (no learning records): simple confirmation.
/// Case B (clips/flashcards/dictation exist): defaults to primary
/// `仅移除原资源，保留学习记录` and offers secondary red `同时删除关联学习记录`.
Future<SmartDeleteMode?> showSmartDeleteDialog(
  BuildContext context, {
  required String title,
  required SmartDeleteImpact impact,
  bool isSeries = false,
}) {
  final tokens = EchoStyleTokens.of(context);
  final kindLabel = isSeries ? '剧集' : '媒体';

  if (!impact.hasLearningRecords) {
    return showDialog<SmartDeleteMode>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('移除$kindLabel'),
        content: Text(
          '确认从资料库移除「$title」吗？磁盘中的原始本地文件不会被删除。',
          style: TextStyle(color: tokens.textSecondary),
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('smart_delete_cancel_btn'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('smart_delete_confirm_btn'),
            style: FilledButton.styleFrom(backgroundColor: tokens.danger),
            onPressed: () =>
                Navigator.of(dialogContext).pop(SmartDeleteMode.deleteWithRecords),
            child: const Text('仅从资料库移除'),
          ),
        ],
      ),
    );
  }

  return showDialog<SmartDeleteMode>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('移除$kindLabel「$title」'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '检测到关联学习记录：${impact.clipCount} 条精听切片、'
            '${impact.flashcardCount} 张闪卡、${impact.dictationCount} 条听写句子。',
            style: TextStyle(color: tokens.textPrimary, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Text(
            '原始视频/音频文件绝不会被从磁盘删除。',
            style: TextStyle(color: tokens.textSecondary, fontSize: 12),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.end,
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('smart_delete_cancel_btn'),
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          key: const ValueKey<String>('smart_delete_purge_btn'),
          style: TextButton.styleFrom(foregroundColor: tokens.danger),
          onPressed: () =>
              Navigator.of(dialogContext).pop(SmartDeleteMode.deleteWithRecords),
          child: const Text('同时删除关联学习记录'),
        ),
        FilledButton(
          key: const ValueKey<String>('smart_delete_keep_btn'),
          onPressed: () =>
              Navigator.of(dialogContext).pop(SmartDeleteMode.keepLearningRecords),
          child: const Text('仅移除原资源，保留学习记录'),
        ),
      ],
    ),
  );
}
