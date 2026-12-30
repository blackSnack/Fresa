import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/library_backfill_controller.dart';
import '../application/library_providers.dart';
import '../application/library_view_models.dart';

/// Callback triggered when tapping a media card in Unified Media Library.
typedef OpenMediaCallback = void Function(LibraryEntryVm entry);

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
  bool _menuOpen = false;
  String? _renderedLangCode;

  void _scheduleBackfillIfNeeded(
    List<LibraryEntryVm> entries,
    String activeLibraryCode,
  ) {
    if (!ref.read(libraryUiActionsProvider).hasBackfiller) return;
    final hasCandidate = entries.any(
      LibraryBackfillController.isEligibleForBackfill,
    );
    if (!hasCandidate) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(libraryBackfillStateProvider.notifier).scheduleForEntries(
            entries,
            libraryCode: activeLibraryCode,
          );
    });
  }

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
    final searchQuery = ref.watch(librarySearchQueryProvider);
    final sort = ref.watch(librarySortProvider);
    final isGrid = ref.watch(libraryIsGridViewProvider);
    final activeLangCode = ref.watch(libraryActiveLanguageCodeProvider);
    final activeLangName = ref.watch(libraryActiveLanguageNameProvider);
    final activeLevelLabel = ref.watch(libraryActiveLevelLabelProvider);
    final groupsAsync = ref.watch(libraryCustomGroupsProvider);
    final entriesAsync = ref.watch(libraryEntriesProvider);
    final isUnfilteredLibrary = filter == MediaFilter.all &&
        selectedGroup == null &&
        searchQuery.trim().isEmpty;
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: tokens.subtleBorderSide,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final searchWidth =
                      constraints.maxWidth >= 600 ? 192.0 : 144.0;
                  return Row(
                    children: <Widget>[
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              '资料库',
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontFamily: tokens.uiFontFamily,
                                fontFamilyFallback: tokens.uiFontFamilyFallback,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Container(
                                key: const ValueKey<String>(
                                  'library_active_library_badge',
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.bgElevated,
                                  borderRadius: BorderRadius.circular(
                                    tokens.pillRadius,
                                  ),
                                  border: Border.fromBorderSide(
                                    tokens.subtleBorderSide,
                                  ),
                                ),
                                child: Text(
                                  '$activeLangName · $activeLevelLabel',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: tokens.textSecondary,
                                    fontFamily: tokens.monoFontFamily,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: searchWidth,
                        height: 34,
                        child: TextField(
                          key: const ValueKey<String>('library_search_input'),
                          controller: _searchController,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontFamily: tokens.uiFontFamily,
                            fontFamilyFallback: tokens.uiFontFamilyFallback,
                            fontSize: 12,
                          ),
                          decoration: InputDecoration(
                            hintText: '搜索标题...',
                            hintStyle: TextStyle(
                              color: tokens.textSecondary,
                              fontFamily: tokens.uiFontFamily,
                              fontFamilyFallback: tokens.uiFontFamilyFallback,
                              fontSize: 12,
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: tokens.bgSurface,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            border: inputBorder,
                            enabledBorder: inputBorder,
                            focusedBorder: inputBorder.copyWith(
                              borderSide: BorderSide(
                                color: tokens.accentPrimary,
                                width: tokens.borderWidth + 0.5,
                              ),
                            ),
                          ),
                          onChanged: (value) => ref
                              .read(librarySearchQueryProvider.notifier)
                              .state = value,
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        key: const ValueKey<String>('library_overflow_menu'),
                        width: 32,
                        height: 32,
                        child: Tooltip(
                          message: '更多',
                          child: Material(
                            key:
                                const ValueKey<String>('library_more_menu_btn'),
                            color: tokens.bgSurface,
                            shape: CircleBorder(
                              side: tokens.subtleBorderSide,
                            ),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              hoverColor: tokens.bgElevated,
                              splashColor: tokens.accentPrimarySoft,
                              onTap: () => setState(
                                () => _menuOpen = !_menuOpen,
                              ),
                              child: Center(
                                child: EchoV6Icon(
                                  EchoV6IconKind.more,
                                  size: 16,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: groupsAsync.when(
                skipLoadingOnReload: true,
                data: (groups) => _LibraryFilterRow(
                  filter: filter,
                  selectedGroup: selectedGroup,
                  groups: groups,
                  onFilter: (value) {
                    ref.read(librarySelectedGroupIdProvider.notifier).state =
                        null;
                    ref.read(libraryFilterProvider.notifier).state = value;
                  },
                  onGroup: (id) {
                    ref.read(libraryFilterProvider.notifier).state =
                        MediaFilter.all;
                    ref.read(librarySelectedGroupIdProvider.notifier).state =
                        id;
                  },
                ),
                loading: () => _LibraryFilterRow(
                  filter: filter,
                  selectedGroup: selectedGroup,
                  groups: const <LibraryCustomGroupVm>[],
                  onFilter: (value) {
                    ref.read(librarySelectedGroupIdProvider.notifier).state =
                        null;
                    ref.read(libraryFilterProvider.notifier).state = value;
                  },
                  onGroup: (_) {},
                ),
                error: (_, __) => _LibraryFilterRow(
                  filter: filter,
                  selectedGroup: selectedGroup,
                  groups: const <LibraryCustomGroupVm>[],
                  onFilter: (value) {
                    ref.read(librarySelectedGroupIdProvider.notifier).state =
                        null;
                    ref.read(libraryFilterProvider.notifier).state = value;
                  },
                  onGroup: (_) {},
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: entriesAsync.when(
                skipLoadingOnReload: _renderedLangCode == activeLangCode,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, _) => Center(
                  child: Text(
                    '加载资料库失败: $err',
                    style: TextStyle(color: tokens.danger),
                  ),
                ),
                data: (entries) {
                  if (!entriesAsync.isLoading) {
                    _renderedLangCode = activeLangCode;
                    _scheduleBackfillIfNeeded(entries, activeLangCode);
                  }
                  if (entries.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          key: isUnfilteredLibrary
                              ? const ValueKey<String>(
                                  'library_empty_onboarding',
                                )
                              : null,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              isUnfilteredLibrary
                                  ? '当前$activeLangName学习语库暂无资源'
                                  : '当前筛选条件下暂无资源',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: isUnfilteredLibrary
                                    ? tokens.textPrimary
                                    : tokens.textSecondary,
                                fontSize: isUnfilteredLibrary ? 15 : 14,
                                fontWeight: isUnfilteredLibrary
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                            if (isUnfilteredLibrary) ...<Widget>[
                              const SizedBox(height: 8),
                              Text(
                                '可导入视频、音频、剧集，或通过 SMB、WebDAV、RSS 播客、在线视频链接添加。',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 12.5,
                                  height: 1.45,
                                ),
                              ),
                            ],
                            if (widget.onNavigateImport != null) ...<Widget>[
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: widget.onNavigateImport,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: tokens.textPrimary,
                                  side: tokens.subtleBorderSide,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                        tokens.controlRadius),
                                  ),
                                ),
                                child: const Text('前往导入中心'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }

                  if (!isGrid) {
                    return _LibraryListView(
                      entries: entries,
                      onOpen: widget.onOpenMedia,
                      onMore: (entry) => _openEntryActions(context, entry),
                    );
                  }

                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth > 1024
                          ? 4
                          : constraints.maxWidth >= 600
                              ? 3
                              : 2;
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          mainAxisExtent: 188,
                        ),
                        itemCount: entries.length,
                        itemBuilder: (_, idx) => _LibraryGridCard(
                          key: ValueKey<String>(
                            'library_grid_item_${entries[idx].id}',
                          ),
                          entry: entries[idx],
                          coverIndex: idx,
                          onTap: () => widget.onOpenMedia(entries[idx]),
                          onMore: () =>
                              _openEntryActions(context, entries[idx]),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
        if (_menuOpen) ...<Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _closeMenu,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            top: 58,
            right: 16,
            child: _LibraryMorePopover(
              isGrid: isGrid,
              sort: sort,
              onToggleView: () {
                _closeMenu();
                ref.read(libraryIsGridViewProvider.notifier).state = !isGrid;
              },
              onToggleSort: () {
                _closeMenu();
                ref.read(librarySortProvider.notifier).state =
                    sort == LibrarySort.title
                        ? LibrarySort.recent
                        : LibrarySort.title;
              },
              onNewGroup: () {
                _closeMenu();
                unawaited(_openCreateGroupDialog(context));
              },
            ),
          ),
        ],
      ],
    );
  }

  void _closeMenu() {
    if (_menuOpen && mounted) {
      setState(() => _menuOpen = false);
    }
  }

  Future<void> _openCreateGroupDialog(BuildContext context) async {
    await showEchoModal<void>(
      context: context,
      maxWidth: 360,
      builder: (_) => const _NewCustomGroupDialog(),
    );
  }

  void _openEntryActions(BuildContext context, LibraryEntryVm entry) {
    unawaited(_showEntryActions(context, entry));
  }

  Future<void> _showEntryActions(
    BuildContext context,
    LibraryEntryVm entry,
  ) async {
    final action = await showEchoModal<String>(
      context: context,
      maxWidth: 320,
      contentPadding: const EdgeInsets.all(8),
      builder: (modalContext) {
        final tokens = EchoStyleTokens.of(modalContext);
        return ListTile(
          key: ValueKey<String>('library_rename_action_${entry.id}'),
          leading: EchoV6Icon(
            EchoV6IconKind.more,
            size: 18,
            color: tokens.textSecondary,
          ),
          title: Text(
            '重命名',
            style: TextStyle(color: tokens.textPrimary),
          ),
          onTap: () => Navigator.of(modalContext).pop('rename'),
        );
      },
    );
    if (!mounted || action != 'rename') return;
    await _openRenameSheet(context, entry);
  }

  Future<void> _openRenameSheet(
    BuildContext context,
    LibraryEntryVm entry,
  ) async {
    await showEchoModal<void>(
      context: context,
      maxWidth: 360,
      barrierDismissible: true,
      builder: (_) => _LibraryRenameDialog(entry: entry),
    );
  }
}

class _LibraryRenameDialog extends ConsumerStatefulWidget {
  const _LibraryRenameDialog({required this.entry});

  final LibraryEntryVm entry;

  @override
  ConsumerState<_LibraryRenameDialog> createState() =>
      _LibraryRenameDialogState();
}

class _LibraryRenameDialogState extends ConsumerState<_LibraryRenameDialog> {
  late final TextEditingController _controller;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.entry.title);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _controller.text.trim();
    if (title.isEmpty) {
      setState(() => _errorText = '名称不能为空');
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    final result = await ref.read(libraryUiActionsProvider).renameEntry(
          entryId: widget.entry.id,
          isContainer: widget.entry.isContainer,
          title: title,
        );
    if (!mounted) return;
    if (result.isErr) {
      setState(() {
        _saving = false;
        _errorText = result.errorOrNull!.message;
      });
      return;
    }
    ref.read(libraryRefreshTickProvider.notifier).state++;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      borderSide: tokens.subtleBorderSide,
    );
    return SingleChildScrollView(
      key: const ValueKey<String>('library_rename_sheet'),
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '重命名',
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey<String>('library_rename_input'),
            controller: _controller,
            autofocus: true,
            enabled: !_saving,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              errorText: _errorText,
              filled: true,
              fillColor: tokens.bgElevated,
              border: fieldBorder,
              enabledBorder: fieldBorder,
              focusedBorder: fieldBorder.copyWith(
                borderSide: BorderSide(color: tokens.accentPrimary),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const ValueKey<String>('library_rename_save'),
              style: FilledButton.styleFrom(
                backgroundColor: tokens.accentPrimary,
                foregroundColor: tokens.onAccentPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(tokens.controlRadius),
                ),
              ),
              onPressed: _saving ? null : _save,
              child: const Text('保存'),
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryMorePopover extends StatelessWidget {
  const _LibraryMorePopover({
    required this.isGrid,
    required this.sort,
    required this.onToggleView,
    required this.onToggleSort,
    required this.onNewGroup,
  });

  final bool isGrid;
  final LibrarySort sort;
  final VoidCallback onToggleView;
  final VoidCallback onToggleSort;
  final VoidCallback onNewGroup;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return SizedBox(
      width: 176,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.fromBorderSide(tokens.subtleBorderSide),
          boxShadow: tokens.popupShadows,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _LibraryMenuItem(
                  key: const ValueKey<String>('library_menu_toggle_view'),
                  label: isGrid ? '切换列表视图' : '切换网格视图',
                  onTap: onToggleView,
                ),
                const SizedBox(height: 2),
                _LibraryMenuItem(
                  key: const ValueKey<String>('library_menu_toggle_sort'),
                  label: sort == LibrarySort.title ? '按最近学习排序' : '按名称排序',
                  onTap: onToggleSort,
                ),
                const SizedBox(height: 2),
                KeyedSubtree(
                  key: const ValueKey<String>('library_new_group_btn'),
                  child: _LibraryMenuItem(
                    key: const ValueKey<String>('library_menu_new_group'),
                    label: '+ 新建分组',
                    onTap: onNewGroup,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryMenuItem extends StatelessWidget {
  const _LibraryMenuItem({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return SizedBox(
      width: double.infinity,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        hoverColor: tokens.bgElevated,
        splashColor: tokens.accentPrimarySoft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              style: TextStyle(
                color: tokens.textPrimary,
                fontFamily: tokens.uiFontFamily,
                fontFamilyFallback: tokens.uiFontFamilyFallback,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryFilterRow extends StatelessWidget {
  const _LibraryFilterRow({
    required this.filter,
    required this.selectedGroup,
    required this.groups,
    required this.onFilter,
    required this.onGroup,
  });

  final MediaFilter filter;
  final String? selectedGroup;
  final List<LibraryCustomGroupVm> groups;
  final ValueChanged<MediaFilter> onFilter;
  final ValueChanged<String> onGroup;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final item in const <(MediaFilter, String)>[
            (MediaFilter.all, '全部'),
            (MediaFilter.series, '剧集'),
            (MediaFilter.video, '视频'),
            (MediaFilter.audio, '音频'),
          ]) ...<Widget>[
            _FilterPill(
              label: item.$2,
              selected: selectedGroup == null && filter == item.$1,
              onTap: () => onFilter(item.$1),
            ),
            const SizedBox(width: 6),
          ],
          for (final group in groups) ...<Widget>[
            _FilterPill(
              label: group.title,
              selected: selectedGroup == group.id,
              onTap: () => onGroup(group.id),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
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
    final tokens = EchoStyleTokens.of(context);
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      borderSide: tokens.subtleBorderSide,
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '新建自定义分组',
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey<String>('new_group_name_input'),
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              hintText: '输入分组名称（如：美剧精听）',
              errorText: _errText,
              filled: true,
              fillColor: tokens.bgElevated,
              border: fieldBorder,
              enabledBorder: fieldBorder,
              focusedBorder: fieldBorder.copyWith(
                borderSide: BorderSide(color: tokens.accentPrimary),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey<String>('confirm_new_group_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.accentPrimary,
                  foregroundColor: tokens.onAccentPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(tokens.controlRadius),
                  ),
                ),
                onPressed: () async {
                  final res = await ref
                      .read(libraryUiActionsProvider)
                      .createCustomGroup(_controller.text);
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
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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
    final bg = selected ? tokens.textPrimary : tokens.bgSurface;
    final fg = selected ? tokens.bgSurface : tokens.textSecondary;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            border: Border.fromBorderSide(
              selected
                  ? BorderSide(color: tokens.textPrimary)
                  : tokens.subtleBorderSide,
            ),
          ),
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

class _LibraryGridCard extends ConsumerWidget {
  const _LibraryGridCard({
    super.key,
    required this.entry,
    required this.coverIndex,
    required this.onTap,
    required this.onMore,
  });

  final LibraryEntryVm entry;
  final int coverIndex;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final coverHash = entry.coverBlobHash;
    final coverBytes = coverHash == null
        ? null
        : ref.watch(libraryCoverBytesProvider(coverHash)).valueOrNull;
    final backfillPhase = ref.watch(
      libraryBackfillStateProvider.select((s) => s.phaseFor(entry.id)),
    );
    final isCollection = entry.isContainer ||
        entry.mediaType == 'series' ||
        entry.mediaType == 'podcast';
    final status = _statusLabel(entry.sourceStatus);
    final radius = BorderRadius.circular(tokens.cardRadius);

    return Material(
      key: ValueKey<String>('library_card_${entry.id}'),
      color: tokens.bgSurface,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onMore,
        onSecondaryTap: onMore,
        borderRadius: radius,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.fromBorderSide(tokens.subtleBorderSide),
            boxShadow: tokens.cardShadows,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: EchoV6Palettes.coverGradient(coverIndex),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (coverBytes != null)
                        Positioned.fill(
                          child: Image.memory(
                            coverBytes,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: _OverlayPill(
                          text: _typeLabel(entry.mediaType),
                        ),
                      ),
                      if (isCollection)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: _OverlayPill(
                            text: '${entry.episodeCount} 集',
                          ),
                        ),
                      if (backfillPhase == LibraryBackfillPhase.processing)
                        Positioned(
                          left: 8,
                          bottom: 10,
                          child: _ScanningCoverBadge(
                            key: ValueKey<String>(
                              'library_card_scanning_${entry.id}',
                            ),
                          ),
                        ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: SizedBox(
                          height: 4,
                          child: Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              ColoredBox(color: tokens.mediaOverlayTrack),
                              FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: entry.progressFraction,
                                child: ColoredBox(
                                  color: tokens.mediaOverlayForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (entry.isHostedOnRemotePeer)
                      const _StatusPill(text: '位于电脑端')
                    else if (status == null)
                      Text(
                        '${entry.sourceLabel} · ${_formatDurationOrBackfill(entry.durationMs, backfillPhase)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 11,
                        ),
                      )
                    else
                      _StatusPill(text: status),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryListView extends StatelessWidget {
  const _LibraryListView({
    required this.entries,
    required this.onOpen,
    required this.onMore,
  });

  final List<LibraryEntryVm> entries;
  final OpenMediaCallback onOpen;
  final ValueChanged<LibraryEntryVm> onMore;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final radius = BorderRadius.circular(tokens.cardRadius);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: <Widget>[
        Container(
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: radius,
            border: Border.fromBorderSide(tokens.subtleBorderSide),
            boxShadow: tokens.cardShadows,
          ),
          child: Column(
            children: <Widget>[
              for (var idx = 0; idx < entries.length; idx++) ...<Widget>[
                _LibraryListTile(
                  key: ValueKey<String>(
                    'library_list_item_${entries[idx].id}',
                  ),
                  entry: entries[idx],
                  onTap: () => onOpen(entries[idx]),
                  onMore: () => onMore(entries[idx]),
                ),
                if (idx < entries.length - 1)
                  Divider(height: 1, color: tokens.borderSubtle),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _LibraryListTile extends ConsumerWidget {
  const _LibraryListTile({
    super.key,
    required this.entry,
    required this.onTap,
    required this.onMore,
  });

  final LibraryEntryVm entry;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final status = _statusLabel(entry.sourceStatus);
    final backfillPhase = ref.watch(
      libraryBackfillStateProvider.select((s) => s.phaseFor(entry.id)),
    );
    return Material(
      key: ValueKey<String>('library_row_${entry.id}'),
      color: tokens.bgSurface,
      child: InkWell(
        onTap: onTap,
        onLongPress: onMore,
        onSecondaryTap: onMore,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (status == null)
                      Text(
                        '${_typeLabel(entry.mediaType)} · ${entry.sourceLabel} · ${_formatDurationOrBackfill(entry.durationMs, backfillPhase)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 11,
                        ),
                      )
                    else
                      Row(
                        children: <Widget>[
                          Text(
                            '${_typeLabel(entry.mediaType)} · ${entry.sourceLabel}',
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _StatusPill(text: status),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              EchoV6Icon(
                EchoV6IconKind.chev,
                size: 14,
                color: tokens.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanningCoverBadge extends StatelessWidget {
  const _ScanningCoverBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.overlayScrim,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 10,
            height: 10,
            child: CircularProgressIndicator(
              strokeWidth: 1.5,
              color: tokens.mediaOverlayForeground,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            '解析中',
            style: TextStyle(
              color: tokens.mediaOverlayForeground,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayPill extends StatelessWidget {
  const _OverlayPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.overlayScrim,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: tokens.mediaOverlayForeground,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.dangerSoft,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: tokens.danger,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

String _typeLabel(String mediaType) => switch (mediaType) {
      'series' => '剧集',
      'podcast' => '播客',
      'audio' => '音频',
      _ => '视频',
    };

String? _statusLabel(LibrarySourceStatusVm status) => switch (status) {
      LibrarySourceStatusVm.available => null,
      LibrarySourceStatusVm.missing => '文件缺失',
      LibrarySourceStatusVm.offline => '离线',
      LibrarySourceStatusVm.sourceUnavailable => '来源不可用',
    };

String _formatDurationOrBackfill(
  int durationMs,
  LibraryBackfillPhase phase,
) {
  if (durationMs > 0) return _formatDuration(durationMs);
  return switch (phase) {
    LibraryBackfillPhase.processing => '解析中...',
    LibraryBackfillPhase.failed => '解析失败',
    LibraryBackfillPhase.idle || LibraryBackfillPhase.completed => '--:--',
  };
}

String _formatDuration(int durationMs) {
  if (durationMs <= 0) return '--:--';
  final totalSeconds = durationMs ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
