import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import 'smart_delete_service.dart';

/// Displays the non-destructive Smart Delete confirmation dialog.
///
/// The original source is never removed from disk. The primary action keeps
/// learning records, while the secondary action can purge associated records.
Future<SmartDeleteMode?> showSmartDeleteDialog(
  BuildContext context, {
  required String title,
  required SmartDeleteImpact impact,
  bool isSeries = false,
}) {
  return showDialog<SmartDeleteMode>(
    context: context,
    builder: (dialogContext) => _SmartDeleteDialog(
      title: title,
      impact: impact,
      isSeries: isSeries,
    ),
  );
}

class _SmartDeleteDialog extends StatelessWidget {
  const _SmartDeleteDialog({
    required this.title,
    required this.impact,
    required this.isSeries,
  });

  final String title;
  final SmartDeleteImpact impact;
  final bool isSeries;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final kindLabel = isSeries ? '剧集' : '媒体';
    final keepAction = FilledButton(
      key: ValueKey<String>(
        impact.hasLearningRecords
            ? 'smart_delete_keep_btn'
            : 'smart_delete_confirm_btn',
      ),
      style: FilledButton.styleFrom(
        backgroundColor: tokens.accentPrimary,
        foregroundColor: tokens.onAccentPrimary,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.controlRadius),
        ),
      ),
      onPressed: () => Navigator.of(context).pop(
        impact.hasLearningRecords
            ? SmartDeleteMode.keepLearningRecords
            : SmartDeleteMode.deleteWithRecords,
      ),
      child: const Text('仅移除原资源，保留学习记录'),
    );

    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '从资料库移除',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '不会删除设备上的原文件',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 14),
              if (impact.hasLearningRecords) ...<Widget>[
                Text(
                  '「$title」有 ${impact.clipCount} 条精听切片、${impact.flashcardCount} 张闪卡、${impact.dictationCount} 条听写句子。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                '原始视频/音频文件绝不会被从磁盘删除。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 16),
              KeyedSubtree(
                key: impact.hasLearningRecords
                    ? null
                    : const ValueKey<String>('smart_delete_keep_btn'),
                child: keepAction,
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  key: const ValueKey<String>('smart_delete_purge_btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.danger,
                    side: BorderSide(color: tokens.danger),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(tokens.controlRadius),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(
                    SmartDeleteMode.deleteWithRecords,
                  ),
                  child: const Text('同时删除关联学习记录'),
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                key: const ValueKey<String>('smart_delete_cancel_btn'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  '取消$kindLabel移除',
                  style: TextStyle(color: tokens.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
