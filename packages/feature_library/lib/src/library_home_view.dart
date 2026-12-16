import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'library_models.dart';
import 'library_providers.dart';

/// Callback triggered when tapping a media card in Unified Media Library.
typedef OpenMediaCallback = void Function(LibraryEntry entry);

/// Unified Media Library home screen (Tab 1 · 资料库).
class LibraryHomeView extends ConsumerStatefulWidget {
  const LibraryHomeView({
    super.key,
    required this.onOpenMedia,
    this.onNavigateImport,
  });

  final OpenMediaCallback onOpenMedia;
  final VoidCallback? onNavigateImport;

  @override
  ConsumerState<LibraryHomeView> createState() => _LibraryHomeViewState();
}

class _LibraryHomeViewState extends ConsumerState<LibraryHomeView> {
  final TextEditingController _searchController = TextEditingController();
  bool _showSearch = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final filter = ref.watch(libraryFilterProvider);
    final selectedGroup = ref.watch(librarySelectedGroupIdProvider);
    final sort = ref.watch(librarySortProvider);
    final isGrid = ref.watch(libraryIsGridViewProvider);
    final groupsAsync = ref.watch(libraryCustomGroupsProvider);
    final entriesAsync = ref.watch(libraryEntriesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '资料库',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '统一影音库 · 自动随主字幕切换学习语种',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 4,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  IconButton(
                    key: const ValueKey<String>('library_search_toggle'),
                    tooltip: '搜索标题与字幕',
                    onPressed: () {
                      setState(() => _showSearch = !_showSearch);
                      if (!_showSearch) {
                        _searchController.clear();
                        ref.read(librarySearchQueryProvider.notifier).state =
                            '';
                      }
                    },
                    icon: Icon(
                      _showSearch ? Icons.close : Icons.search,
                      color: tokens.textPrimary,
                    ),
                  ),
                  PopupMenuButton<String>(
                    key: const ValueKey<String>('library_overflow_menu'),
                    icon: Icon(Icons.more_horiz, color: tokens.textPrimary),
                    onSelected: (value) {
                      if (value == 'toggle_view') {
                        ref.read(libraryIsGridViewProvider.notifier).state =
                            !isGrid;
                      } else if (value == 'sort_recent') {
                        ref.read(librarySortProvider.notifier).state =
                            LibrarySort.recent;
                      } else if (value == 'sort_added') {
                        ref.read(librarySortProvider.notifier).state =
                            LibrarySort.added;
                      } else if (value == 'sort_title') {
                        ref.read(librarySortProvider.notifier).state =
                            LibrarySort.title;
                      }
                    },
                    itemBuilder: (_) => <PopupMenuEntry<String>>[
                      PopupMenuItem<String>(
                        value: 'toggle_view',
                        child: Text(isGrid ? '切换列表视图' : '切换网格视图'),
                      ),
                      const PopupMenuDivider(),
                      PopupMenuItem<String>(
                        value: 'sort_recent',
                        child: Text(
                          sort == LibrarySort.recent ? '✓ 最近学习' : '最近学习',
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'sort_added',
                        child: Text(
                          sort == LibrarySort.added ? '✓ 添加时间' : '添加时间',
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'sort_title',
                        child: Text(
                          sort == LibrarySort.title ? '✓ 名称' : '名称',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton(
                    key: const ValueKey<String>('library_new_group_btn'),
                    onPressed: () => _openCreateGroupDialog(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.textPrimary,
                      side: BorderSide(
                        color: tokens.borderSubtle,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: const Text('+ 新建分组'),
                  ),
                  if (widget.onNavigateImport != null) ...<Widget>[
                    const SizedBox(width: 6),
                    FilledButton(
                      key: const ValueKey<String>('library_import_cta'),
                      onPressed: widget.onNavigateImport,
                      child: const Text('+ 导入资源'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (_showSearch)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: TextField(
              key: const ValueKey<String>('library_search_input'),
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索影片标题或字幕全文关键词...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: tokens.bgSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(tokens.cardRadius),
                  borderSide: BorderSide(color: tokens.borderSubtle),
                ),
              ),
              onChanged: (val) =>
                  ref.read(librarySearchQueryProvider.notifier).state = val,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              for (final item in const <(MediaFilter, String)>[
                (MediaFilter.all, '全部'),
                (MediaFilter.series, '剧集'),
                (MediaFilter.video, '视频'),
                (MediaFilter.audio, '音频'),
              ])
                _FilterPill(
                  label: item.$2,
                  selected: filter == item.$1,
                  onTap: () =>
                      ref.read(libraryFilterProvider.notifier).state = item.$1,
                ),
            ],
          ),
        ),
        groupsAsync.when(
          data: (groups) {
            if (groups.isEmpty) return const SizedBox(height: 10);
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    _FilterPill(
                      label: '全部资源',
                      selected: selectedGroup == null,
                      onTap: () => ref
                          .read(librarySelectedGroupIdProvider.notifier)
                          .state = null,
                    ),
                    for (final g in groups) ...<Widget>[
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: g.title,
                        icon: Icons.folder_outlined,
                        selected: selectedGroup == g.id,
                        onTap: () => ref
                            .read(librarySelectedGroupIdProvider.notifier)
                            .state = g.id,
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
          loading: () => const SizedBox(height: 10),
          error: (_, __) => const SizedBox(height: 10),
        ),
        Expanded(
          child: entriesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Text(
                '加载资料库失败: $err',
                style: TextStyle(color: tokens.danger),
              ),
            ),
            data: (entries) {
              if (entries.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '当前筛选条件下暂无资源',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                      if (widget.onNavigateImport != null) ...<Widget>[
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: widget.onNavigateImport,
                          child: const Text('前往导入中心'),
                        ),
                      ],
                    ],
                  ),
                );
              }
              if (!isGrid) {
                return ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: entries.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) => _LibraryListTile(
                    entry: entries[idx],
                    onTap: () => widget.onOpenMedia(entries[idx]),
                  ),
                );
              }
              return LayoutBuilder(
                builder: (context, constraints) {
                  final gridDelegate = constraints.maxWidth < 600
                      ? const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 1,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 1.25,
                        )
                      : const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 260,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 1.25,
                        );
                  return GridView.builder(
                    padding: const EdgeInsets.all(20),
                    gridDelegate: gridDelegate,
                    itemCount: entries.length,
                    itemBuilder: (_, idx) => _LibraryGridCard(
                      entry: entries[idx],
                      onTap: () => widget.onOpenMedia(entries[idx]),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openCreateGroupDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _NewCustomGroupDialog(),
    );
  }
}

class _NewCustomGroupDialog extends ConsumerStatefulWidget {
  const _NewCustomGroupDialog();

  @override
  ConsumerState<_NewCustomGroupDialog> createState() =>
      _NewCustomGroupDialogState();
}

class _NewCustomGroupDialogState extends ConsumerState<_NewCustomGroupDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _errText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建自定义分组'),
      content: TextField(
        key: const ValueKey<String>('new_group_name_input'),
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: '输入分组名称（如：美剧精听）',
          errorText: _errText,
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey<String>('confirm_new_group_btn'),
          onPressed: () async {
            final repo = ref.read(libraryRepositoryProvider);
            final res = await repo.createCustomGroup(_controller.text);
            if (!mounted) return;
            if (res.isErr) {
              setState(() => _errText = res.errorOrNull!.message);
              return;
            }
            ref.read(librarySelectedGroupIdProvider.notifier).state =
                res.valueOrNull!.id;
            ref.read(libraryRefreshTickProvider.notifier).state++;
            Navigator.of(context).pop();
          },
          child: const Text('创建'),
        ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: selected ? tokens.accentPrimary : tokens.bgSurface,
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            border: Border.all(
              color: selected ? tokens.accentPrimary : tokens.borderSubtle,
              width: tokens.borderWidth,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(
                  icon,
                  size: 14,
                  color: selected ? tokens.onAccentPrimary : tokens.textPrimary,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  color: selected ? tokens.onAccentPrimary : tokens.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryGridCard extends StatelessWidget {
  const _LibraryGridCard({
    required this.entry,
    required this.onTap,
  });

  final LibraryEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Card(
      key: ValueKey<String>('library_card_${entry.id}'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              height: 118,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          tokens.bgElevated,
                          tokens.accentPrimarySoft,
                        ],
                      ),
                      border: Border.all(
                        color: tokens.borderSubtle,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: ExcludeSemantics(
                          child: RichText(
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            text: TextSpan(
                              text: entry.title,
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (entry.isContainer)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: _CornerBadge(
                        text: '共 ${entry.episodeCount} 集',
                        bgColor: tokens.accentPrimary,
                        fgColor: tokens.onAccentPrimary,
                      ),
                    ),
                  if (entry.sourceStatus != MediaSourceStatus.available)
                    Positioned(
                      bottom: 8,
                      left: 8,
                      child: _CornerBadge(
                        text: entry.sourceStatus == MediaSourceStatus.missing
                            ? '文件缺失'
                            : '离线',
                        bgColor: tokens.danger,
                        fgColor: tokens.onAccentPrimary,
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          entry.sourceLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(entry.progressFraction * 100).round()}%',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontFamily: tokens.monoFontFamily,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            LinearProgressIndicator(
              value: entry.progressFraction,
              minHeight: 3,
              backgroundColor: tokens.bgElevated,
              valueColor: AlwaysStoppedAnimation<Color>(tokens.accentPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryListTile extends StatelessWidget {
  const _LibraryListTile({
    required this.entry,
    required this.onTap,
  });

  final LibraryEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Card(
      key: ValueKey<String>('library_row_${entry.id}'),
      child: ListTile(
        onTap: onTap,
        leading: Icon(
          entry.isContainer
              ? Icons.collections_bookmark_outlined
              : (entry.mediaType == 'audio'
                  ? Icons.headphones_outlined
                  : Icons.play_circle_outline),
          color: tokens.accentPrimary,
        ),
        title: Text(
          entry.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          entry.isContainer
              ? '${entry.sourceLabel} · 共 ${entry.episodeCount} 集'
              : entry.sourceLabel,
        ),
        trailing: entry.sourceStatus != MediaSourceStatus.available
            ? _CornerBadge(
                text: entry.sourceStatus == MediaSourceStatus.missing
                    ? '文件缺失'
                    : '离线',
                bgColor: tokens.danger,
                fgColor: tokens.onAccentPrimary,
              )
            : Text(
                '${(entry.progressFraction * 100).round()}%',
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontFamily: tokens.monoFontFamily,
                  fontSize: 12,
                ),
              ),
      ),
    );
  }
}

class _CornerBadge extends StatelessWidget {
  const _CornerBadge({
    required this.text,
    required this.bgColor,
    required this.fgColor,
  });

  final String text;
  final Color bgColor;
  final Color fgColor;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: fgColor,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
