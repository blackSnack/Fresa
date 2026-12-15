import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'providers.dart';

/// Responsive primary navigation shell enforcing Frozen Invariant DEC-01:
/// - `width <= 1024` (iPhone & iPad Portrait): bottom 5-Tab bar
/// - `width > 1024` (Windows Desktop & iPad Landscape): fixed left sidebar
class EchoShell extends ConsumerWidget {
  const EchoShell({super.key});

  static const double desktopBreakpoint = 1024.0;
  static const double sidebarWidth = 224.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tokens = EchoStyleTokens.of(context);
    final activeTab = ref.watch(activeTabProvider);
    final themeMode = ref.watch(themeModeProvider);

    final destinations = <_NavDestination>[
      _NavDestination(
        tab: EchoNavTab.library,
        label: l10n.tabLibrary,
        icon: Icons.video_library_outlined,
        selectedIcon: Icons.video_library,
      ),
      _NavDestination(
        tab: EchoNavTab.dictation,
        label: l10n.tabDictation,
        icon: Icons.edit_note_outlined,
        selectedIcon: Icons.edit_note,
      ),
      _NavDestination(
        tab: EchoNavTab.flashcards,
        label: l10n.tabFlashcards,
        icon: Icons.style_outlined,
        selectedIcon: Icons.style,
      ),
      _NavDestination(
        tab: EchoNavTab.importCenter,
        label: l10n.tabImport,
        icon: Icons.download_for_offline_outlined,
        selectedIcon: Icons.download_for_offline,
      ),
      _NavDestination(
        tab: EchoNavTab.profile,
        label: l10n.tabProfile,
        icon: Icons.person_outline,
        selectedIcon: Icons.person,
      ),
    ];

    final content = IndexedStack(
      key: const ValueKey<String>('echo_tab_stack'),
      index: activeTab.index,
      children: const <Widget>[
        _LibraryStagePlaceholder(),
        _DictationStagePlaceholder(),
        _FlashcardsStagePlaceholder(),
        ImportCenterView(),
        _ProfileStagePlaceholder(),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWideDesktop = constraints.maxWidth > desktopBreakpoint;

        if (isWideDesktop) {
          return Scaffold(
            backgroundColor: tokens.bgCanvas,
            body: Row(
              children: <Widget>[
                _DesktopSidebar(
                  key: const ValueKey<String>('echo_desktop_sidebar'),
                  destinations: destinations,
                  activeTab: activeTab,
                  themeMode: themeMode,
                  onSelectTab: (tab) =>
                      ref.read(activeTabProvider.notifier).state = tab,
                  onToggleTheme: () => _toggleTheme(ref, themeMode),
                ),
                Expanded(child: content),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: tokens.bgCanvas,
          body: SafeArea(bottom: false, child: content),
          bottomNavigationBar: NavigationBar(
            key: const ValueKey<String>('echo_bottom_nav'),
            selectedIndex: activeTab.index,
            onDestinationSelected: (idx) {
              ref.read(activeTabProvider.notifier).state =
                  EchoNavTab.values[idx];
            },
            destinations: destinations
                .map(
                  (d) => NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: d.label,
                  ),
                )
                .toList(growable: false),
          ),
        );
      },
    );
  }

  void _toggleTheme(WidgetRef ref, ThemeMode current) {
    ref.read(themeModeProvider.notifier).state =
        current == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
  }
}

final class _NavDestination {
  const _NavDestination({
    required this.tab,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final EchoNavTab tab;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    super.key,
    required this.destinations,
    required this.activeTab,
    required this.themeMode,
    required this.onSelectTab,
    required this.onToggleTheme,
  });

  final List<_NavDestination> destinations;
  final EchoNavTab activeTab;
  final ThemeMode themeMode;
  final ValueChanged<EchoNavTab> onSelectTab;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final l10n = AppLocalizations.of(context);

    return Container(
      width: EchoShell.sidebarWidth,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(
          right: BorderSide(
            color: tokens.borderSubtle,
            width: tokens.borderWidth,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: tokens.accentPrimary,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Text(
                  'E',
                  style: TextStyle(
                    color: tokens.onAccentPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.appTitle,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.bgElevated,
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              border: Border.all(
                color: tokens.borderSubtle,
                width: tokens.borderWidth,
              ),
            ),
            child: Text(
              l10n.currentLanguageLevel,
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 16),
          for (final item in destinations.take(4))
            _SidebarItem(
              destination: item,
              selected: item.tab == activeTab,
              onTap: () => onSelectTab(item.tab),
            ),
          const Spacer(),
          _SidebarItem(
            destination: destinations.last,
            selected: destinations.last.tab == activeTab,
            onTap: () => onSelectTab(destinations.last.tab),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey<String>('sidebar_theme_toggle'),
            onPressed: onToggleTheme,
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.textPrimary,
              side: BorderSide(
                color: tokens.borderSubtle,
                width: tokens.borderWidth,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(tokens.cardRadius),
              ),
            ),
            icon: Icon(
              themeMode == ThemeMode.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 16,
            ),
            label: Text(
              l10n.themeToggleLabel,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _NavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? tokens.accentPrimarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  selected ? destination.selectedIcon : destination.icon,
                  size: 18,
                  color:
                      selected ? tokens.accentPrimary : tokens.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    destination.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:
                          selected ? tokens.accentPrimary : tokens.textPrimary,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 14,
                    ),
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

class _LibraryStagePlaceholder extends ConsumerStatefulWidget {
  const _LibraryStagePlaceholder();

  @override
  ConsumerState<_LibraryStagePlaceholder> createState() =>
      _LibraryStagePlaceholderState();
}

class _LibraryStagePlaceholderState
    extends ConsumerState<_LibraryStagePlaceholder> {
  String? _selectedContainerId;
  String? _selectedMediaId;
  PlayerLaunchRequest? _activePlayerRequest;
  StreamSubscription<MediaLibraryChangedEvent>? _libraryEventSub;
  StreamSubscription<ClipCreatedEvent>? _clipEventSub;
  StreamSubscription<MediaDetachedEvent>? _detachedEventSub;

  @override
  void initState() {
    super.initState();
    final bus = ref.read(domainEventBusProvider);
    _libraryEventSub = bus.on<MediaLibraryChangedEvent>().listen((_) {
      if (mounted) ref.read(libraryRefreshTickProvider.notifier).state++;
    });
    _clipEventSub = bus.on<ClipCreatedEvent>().listen((_) {
      if (mounted) ref.read(libraryRefreshTickProvider.notifier).state++;
    });
    _detachedEventSub = bus.on<MediaDetachedEvent>().listen((_) {
      if (mounted) ref.read(libraryRefreshTickProvider.notifier).state++;
    });
  }

  @override
  void dispose() {
    unawaited(_libraryEventSub?.cancel());
    unawaited(_clipEventSub?.cancel());
    unawaited(_detachedEventSub?.cancel());
    super.dispose();
  }

  Future<void> _relinkMediaSource(String mediaId) async {
    final picker = ref.read(localMediaPickerProvider);
    final picked = await picker(mediaType: 'video', allowMultiple: false);
    if (picked == null || picked.filePaths.isEmpty || !mounted) return;

    final repo = ref.read(importRepositoryProvider);
    final res = await repo.relinkMissingMedia(
      mediaId: mediaId,
      newFilePath: picked.filePaths.first,
    );
    if (!mounted) return;
    res.fold(
      onOk: (_) => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已重新定位原文件，所有字幕、切片与闪卡已保留')),
      ),
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  Future<void> _openAddEpisodes(String containerId) async {
    await showDialog<void>(
      context: context,
      builder: (_) => AddEpisodesSheet(containerId: containerId),
    );
  }

  Future<void> _handleSmartDeleteMedia(String mediaId) async {
    final service = ref.read(smartDeleteServiceProvider);
    final impactRes = await service.inspectMediaReferences(mediaId);
    if (!mounted) return;
    if (impactRes.isErr) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(impactRes.errorOrNull!.message)),
      );
      return;
    }
    final detailRes = await ref.read(libraryRepositoryProvider).loadMediaDetail(mediaId);
    if (!mounted) return;
    final title = detailRes.valueOrNull?.title ?? '媒体';
    final mode = await showSmartDeleteDialog(
      context,
      title: title,
      impact: impactRes.valueOrNull!,
    );
    if (mode == null || !mounted) return;

    final delRes = await service.deleteMedia(mediaId: mediaId, mode: mode);
    if (!mounted) return;
    delRes.fold(
      onOk: (report) {
        setState(() => _selectedMediaId = null);
        ref.read(libraryRefreshTickProvider.notifier).state++;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              mode == SmartDeleteMode.keepLearningRecords &&
                      report.detachedClipCount > 0
                  ? '已移除原资源并保留 ${report.detachedClipCount} 条切片学习记录'
                  : '已从资料库移除（原始本地文件未受影响）',
            ),
          ),
        );
      },
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  Future<void> _handleSmartDeleteSeries(String containerId) async {
    final service = ref.read(smartDeleteServiceProvider);
    final impactRes = await service.inspectSeriesReferences(containerId);
    if (!mounted) return;
    if (impactRes.isErr) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(impactRes.errorOrNull!.message)),
      );
      return;
    }
    final detailRes =
        await ref.read(libraryRepositoryProvider).loadSeriesDetail(containerId);
    if (!mounted) return;
    final title = detailRes.valueOrNull?.title ?? '剧集';
    final mode = await showSmartDeleteDialog(
      context,
      title: title,
      impact: impactRes.valueOrNull!,
      isSeries: true,
    );
    if (mode == null || !mounted) return;

    final delRes =
        await service.deleteSeries(containerId: containerId, mode: mode);
    if (!mounted) return;
    delRes.fold(
      onOk: (_) {
        setState(() => _selectedContainerId = null);
        ref.read(libraryRefreshTickProvider.notifier).state++;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已移除剧集（原始本地文件未受影响）')),
        );
      },
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_activePlayerRequest != null) {
      return IntensivePlayerView(
        request: _activePlayerRequest!,
        onBack: () => setState(() => _activePlayerRequest = null),
        onTrackUpdated: (_) =>
            ref.read(libraryRefreshTickProvider.notifier).state++,
      );
    }

    if (_selectedMediaId != null) {
      return MediaDetailView(
        mediaId: _selectedMediaId!,
        onBack: () => setState(() => _selectedMediaId = null),
        onRelinkSource: _relinkMediaSource,
        onSmartDelete: _handleSmartDeleteMedia,
        onOpenPlayer: (mediaId, {initialPositionMs = 0}) async {
          final detailRes =
              await ref.read(mediaDetailProvider(mediaId).future);
          if (!mounted) return;
          detailRes.fold(
            onOk: (detail) {
              setState(() {
                _activePlayerRequest = PlayerLaunchRequest(
                  mediaId: detail.id,
                  title: detail.title,
                  sourceScheme: detail.sourceScheme,
                  sourceUri: detail.sourceUri,
                  initialPositionMs: initialPositionMs,
                  primaryLanguageCode: detail.primaryLanguageCode,
                  primarySlotLabel: detail.primaryLanguageCode != null
                      ? '主字幕 · ${detail.primaryLanguageCode}'
                      : '未绑定主字幕',
                  cues: detail.cues
                      .map(
                        (c) => PlayerCueItem(
                          index: c.index,
                          startMs: c.startMs,
                          endMs: c.endMs,
                          text: c.text,
                          translation: c.translation,
                        ),
                      )
                      .toList(growable: false),
                );
              });
            },
            onErr: (err) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(err.message)),
              );
            },
          );
        },
      );
    }

    if (_selectedContainerId != null) {
      return SeriesDetailView(
        containerId: _selectedContainerId!,
        onBack: () => setState(() => _selectedContainerId = null),
        onOpenEpisode: (epId) => setState(() => _selectedMediaId = epId),
        onAddEpisodes: () => _openAddEpisodes(_selectedContainerId!),
        onSmartDelete: _handleSmartDeleteSeries,
      );
    }

    return LibraryHomeView(
      onOpenMedia: (entry) {
        if (entry.isContainer) {
          setState(() => _selectedContainerId = entry.id);
        } else {
          setState(() => _selectedMediaId = entry.id);
        }
      },
      onNavigateImport: () =>
          ref.read(activeTabProvider.notifier).state = EchoNavTab.importCenter,
    );
  }
}

class _DictationStagePlaceholder extends StatelessWidget {
  const _DictationStagePlaceholder();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _StagePlaceholderFrame(
      title: l10n.tabDictation,
      subtitle: l10n.dictationSubtitle,
    );
  }
}

class _FlashcardsStagePlaceholder extends StatelessWidget {
  const _FlashcardsStagePlaceholder();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _StagePlaceholderFrame(
      title: l10n.tabFlashcards,
      subtitle: l10n.flashcardsSubtitle,
    );
  }
}

class _ProfileStagePlaceholder extends ConsumerWidget {
  const _ProfileStagePlaceholder();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final mode = ref.watch(themeModeProvider);
    return _StagePlaceholderFrame(
      title: l10n.tabProfile,
      subtitle: l10n.profileSubtitle,
      extra: FilledButton(
        key: const ValueKey<String>('profile_theme_toggle'),
        onPressed: () {
          ref.read(themeModeProvider.notifier).state =
              mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
        },
        child: Text(l10n.themeToggleLabel),
      ),
    );
  }
}

class _StagePlaceholderFrame extends StatelessWidget {
  const _StagePlaceholderFrame({
    required this.title,
    required this.subtitle,
    this.extra,
  });

  final String title;
  final String subtitle;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: TextStyle(
              color: tokens.textSecondary,
              fontSize: 13,
            ),
          ),
          if (extra != null) ...<Widget>[
            const SizedBox(height: 16),
            Card(
              key: ValueKey<String>('stage_card_$title'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: extra,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
