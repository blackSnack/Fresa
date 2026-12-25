import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/task_center_use_case.dart';

/// Secondary Task Center page rendered under Tab 5 (`我的 → 任务中心`, D22–D24).
///
/// Groups background tasks by their immutable originating [StudyLibraryId],
/// separates active (`进行中`) and finished (`已完成`) items, and surfaces
/// start/pause/resume/retry/cancel controls without adding any top-level tab.
class TaskCenterView extends ConsumerStatefulWidget {
  const TaskCenterView({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  ConsumerState<TaskCenterView> createState() => _TaskCenterViewState();
}

enum _TaskCenterTab { active, finished }

class _TaskCenterViewState extends ConsumerState<TaskCenterView> {
  _TaskCenterTab _selectedTab = _TaskCenterTab.active;

  void _runAction(Result<void, EchoError> Function() action) {
    final res = action();
    if (res.isErr && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.errorOrNull!.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final useCase = ref.watch(taskCenterUseCaseProvider);

    return ColoredBox(
      color: tokens.bgCanvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _TaskCenterHeader(
            tokens: tokens,
            onBack: widget.onBack,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: _TaskCenterTabBar(
                  tokens: tokens,
                  selectedTab: _selectedTab,
                  onSelect: (tab) => setState(() => _selectedTab = tab),
                ),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<BackgroundTaskSnapshot>>(
              initialData: useCase.tasks,
              stream: useCase.watchTasks(),
              builder: (context, snapshot) {
                final grouped = useCase.groupByLibrary(
                  snapshot.data ?? useCase.tasks,
                  activeOnly: _selectedTab == _TaskCenterTab.active,
                );
                if (grouped.isEmpty) {
                  return Center(
                    child: Text(
                      _selectedTab == _TaskCenterTab.active
                          ? '暂无进行中的任务'
                          : '暂无已完成的任务',
                      style: TextStyle(
                        color: tokens.textTertiary,
                        fontSize: 13,
                      ),
                    ),
                  );
                }

                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (final entry in grouped.entries) ...<Widget>[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                              child: Text(
                                useCase.languageLabel(entry.key),
                                key: ValueKey<String>(
                                  'task_group_${entry.key.value}',
                                ),
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            for (final task in entry.value) ...<Widget>[
                              _TaskCard(
                                tokens: tokens,
                                task: task,
                                onStart: () =>
                                    _runAction(() => useCase.start(task.id)),
                                onPause: () =>
                                    _runAction(() => useCase.pause(task.id)),
                                onResume: () =>
                                    _runAction(() => useCase.resume(task.id)),
                                onRetry: () =>
                                    _runAction(() => useCase.retry(task.id)),
                                onCancel: () => _runAction(
                                  () => useCase.cancel(task.id, '已取消'),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskCenterHeader extends StatelessWidget {
  const _TaskCenterHeader({
    required this.tokens,
    required this.onBack,
  });

  final EchoStyleTokens tokens;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: tokens.subtleBorderSide),
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            key: const ValueKey<String>('task_center_back_btn'),
            onPressed: onBack,
            tooltip: '返回',
            icon: EchoV6Icon(
              EchoV6IconKind.back,
              size: 18,
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '任务中心',
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskCenterTabBar extends StatelessWidget {
  const _TaskCenterTabBar({
    required this.tokens,
    required this.selectedTab,
    required this.onSelect,
  });

  final EchoStyleTokens tokens;
  final _TaskCenterTab selectedTab;
  final ValueChanged<_TaskCenterTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _TabPill(
              key: const ValueKey<String>('task_center_tab_active'),
              tokens: tokens,
              label: '进行中',
              selected: selectedTab == _TaskCenterTab.active,
              onTap: () => onSelect(_TaskCenterTab.active),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabPill(
              key: const ValueKey<String>('task_center_tab_finished'),
              tokens: tokens,
              label: '已完成',
              selected: selectedTab == _TaskCenterTab.finished,
              onTap: () => onSelect(_TaskCenterTab.finished),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    super.key,
    required this.tokens,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final EchoStyleTokens tokens;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? tokens.bgSurface : tokens.bgElevated,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? tokens.textPrimary : tokens.textSecondary,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.tokens,
    required this.task,
    required this.onStart,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
    required this.onCancel,
  });

  final EchoStyleTokens tokens;
  final BackgroundTaskSnapshot task;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRetry;
  final VoidCallback onCancel;

  Color _statusFg() => switch (task.status) {
        BackgroundTaskStatus.completed => tokens.success,
        BackgroundTaskStatus.failed ||
        BackgroundTaskStatus.stale =>
          tokens.danger,
        BackgroundTaskStatus.running => tokens.accentPrimary,
        BackgroundTaskStatus.paused ||
        BackgroundTaskStatus.queued =>
          tokens.accentAcoustic,
        BackgroundTaskStatus.cancelled => tokens.textSecondary,
      };

  Color _statusBg() => switch (task.status) {
        BackgroundTaskStatus.failed ||
        BackgroundTaskStatus.stale =>
          tokens.dangerSoft,
        BackgroundTaskStatus.running => tokens.accentPrimarySoft,
        BackgroundTaskStatus.paused ||
        BackgroundTaskStatus.queued =>
          tokens.accentAcousticSoft,
        BackgroundTaskStatus.completed ||
        BackgroundTaskStatus.cancelled =>
          tokens.bgElevated,
      };

  @override
  Widget build(BuildContext context) {
    final detailText = task.errorMessage?.trim().isNotEmpty == true
        ? task.errorMessage!.trim()
        : task.stageMessage.trim();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
        boxShadow: tokens.cardShadows,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    task.title,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _statusBg(),
                    borderRadius: BorderRadius.circular(tokens.pillRadius),
                  ),
                  child: Text(
                    task.status.labelZh,
                    style: TextStyle(
                      color: _statusFg(),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(tokens.pillRadius),
              child: LinearProgressIndicator(
                value: task.status == BackgroundTaskStatus.queued
                    ? 0
                    : task.fraction,
                minHeight: 5,
                backgroundColor: tokens.bgElevated,
                valueColor: AlwaysStoppedAnimation<Color>(_statusFg()),
              ),
            ),
            if (detailText.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                detailText,
                style: TextStyle(
                  color: task.status == BackgroundTaskStatus.stale ||
                          task.status == BackgroundTaskStatus.failed
                      ? tokens.danger
                      : tokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
            if (task.canStart ||
                task.canPause ||
                task.canResume ||
                task.canRetry ||
                task.canCancel) ...<Widget>[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  if (task.canStart)
                    _TaskActionButton(
                      key: ValueKey<String>('task_start_${task.id}'),
                      tokens: tokens,
                      label: '开始',
                      primary: true,
                      onTap: onStart,
                    ),
                  if (task.canPause)
                    _TaskActionButton(
                      key: ValueKey<String>('task_pause_${task.id}'),
                      tokens: tokens,
                      label: '暂停',
                      onTap: onPause,
                    ),
                  if (task.canResume)
                    _TaskActionButton(
                      key: ValueKey<String>('task_resume_${task.id}'),
                      tokens: tokens,
                      label: '继续',
                      primary: true,
                      onTap: onResume,
                    ),
                  if (task.canRetry)
                    _TaskActionButton(
                      key: ValueKey<String>('task_retry_${task.id}'),
                      tokens: tokens,
                      label: '重试',
                      primary: true,
                      onTap: onRetry,
                    ),
                  if (task.canCancel)
                    _TaskActionButton(
                      key: ValueKey<String>('task_cancel_${task.id}'),
                      tokens: tokens,
                      label: '取消',
                      danger: true,
                      onTap: onCancel,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskActionButton extends StatelessWidget {
  const _TaskActionButton({
    super.key,
    required this.tokens,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.danger = false,
  });

  final EchoStyleTokens tokens;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final bg = primary
        ? tokens.accentPrimarySoft
        : danger
            ? tokens.dangerSoft
            : tokens.bgElevated;
    final fg = primary
        ? tokens.accentPrimary
        : danger
            ? tokens.danger
            : tokens.textPrimary;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
