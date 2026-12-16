import 'dart:async';
import 'dart:io' show Platform;

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'providers.dart';

/// Responsive primary navigation shell enforcing Frozen Invariants:
/// - `width <= 1024` (iPhone & iPad Portrait): bottom 5-Tab bar
/// - `width > 1024` (Windows Desktop & iPad Landscape): fixed left sidebar
/// - Dictation Zen Mode: hides BOTH bottom bar and desktop sidebar.
class EchoShell extends ConsumerStatefulWidget {
  const EchoShell({super.key});

  static const double desktopBreakpoint = 1024.0;
  static const double sidebarWidth = 208.0;

  @override
  ConsumerState<EchoShell> createState() => _EchoShellState();
}

class _EchoShellState extends ConsumerState<EchoShell> {
  StreamSubscription<LanguageChangedEvent>? _langSub;
  StreamSubscription<ClipCreatedEvent>? _clipSub;
  StreamSubscription<MediaDetachedEvent>? _detachSub;
  StreamSubscription<FlashcardReviewedEvent>? _reviewSub;
  StreamSubscription<MediaLibraryChangedEvent>? _libSub;

  @override
  void initState() {
    super.initState();
    final bus = ref.read(domainEventBusProvider);
    _langSub = bus.on<LanguageChangedEvent>().listen((event) {
      if (!mounted) return;
      final level = CefrLevel.parse(event.cefrLevel);
      ref.read(activeCefrLevelProvider.notifier).state = level;
      ref.read(dictationCefrLevelProvider.notifier).state = level;
      ref.read(settingsCefrLevelProvider.notifier).state = level;
      ref.read(dictationRefreshTickProvider.notifier).state++;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
    });
    _clipSub = bus.on<ClipCreatedEvent>().listen((_) {
      if (!mounted) return;
      ref.read(libraryRefreshTickProvider.notifier).state++;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
      ref.read(dictationRefreshTickProvider.notifier).state++;
    });
    _detachSub = bus.on<MediaDetachedEvent>().listen((_) {
      if (!mounted) return;
      ref.read(libraryRefreshTickProvider.notifier).state++;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
      ref.read(dictationRefreshTickProvider.notifier).state++;
      ref.read(settingsRefreshTickProvider.notifier).state++;
    });
    _reviewSub = bus.on<FlashcardReviewedEvent>().listen((_) {
      if (!mounted) return;
      ref.read(flashcardRefreshTickProvider.notifier).state++;
      ref.read(dictationRefreshTickProvider.notifier).state++;
    });
    _libSub = bus.on<MediaLibraryChangedEvent>().listen((_) {
      if (!mounted) return;
      ref.read(libraryRefreshTickProvider.notifier).state++;
      ref.read(dictationRefreshTickProvider.notifier).state++;
      ref.read(settingsRefreshTickProvider.notifier).state++;
    });
  }

  @override
  void dispose() {
    unawaited(_langSub?.cancel());
    unawaited(_clipSub?.cancel());
    unawaited(_detachSub?.cancel());
    unawaited(_reviewSub?.cancel());
    unawaited(_libSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = EchoStyleTokens.of(context);
    final activeTab = ref.watch(activeTabProvider);
    final themeMode = ref.watch(themeModeProvider);
    final activeCefr = ref.watch(activeCefrLevelProvider);
    final isZenMode = ref.watch(dictationZenModeProvider);
    final animateBreathing = ref.watch(dictationAnimateBreathingProvider) &&
        activeTab == EchoNavTab.dictation;
    final openSettingsDirect = ref.watch(profileOpenSettingsRequestProvider);
    final onPlayAudioBytes = ref.watch(casAudioPlayBytesProvider);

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
      children: <Widget>[
        const _LibraryTabHost(),
        DictationTabView(
          animateBreathing: animateBreathing,
          onOpenLibrary: () {
            ref.read(activeTabProvider.notifier).state = EchoNavTab.library;
          },
          onOpenSettings: () {
            ref.read(profileOpenSettingsRequestProvider.notifier).state = true;
            ref.read(activeTabProvider.notifier).state = EchoNavTab.profile;
          },
          onPlayAudioBytes: onPlayAudioBytes,
        ),
        FlashcardsView(
          onJumpToSource: (mediaId, timestampMs) {
            ref.read(pendingSourceJumpProvider.notifier).state = (
              mediaId: mediaId,
              timestampMs: timestampMs,
            );
            ref.read(activeTabProvider.notifier).state = EchoNavTab.library;
          },
          onPlayAudioBytes: onPlayAudioBytes,
        ),
        const ImportCenterView(),
        ProfileTabView(initialShowSettings: openSettingsDirect),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWideDesktop = constraints.maxWidth > EchoShell.desktopBreakpoint;

        if (isWideDesktop) {
          return Scaffold(
            backgroundColor: tokens.bgCanvas,
            body: Row(
              children: <Widget>[
                if (!isZenMode)
                  _DesktopSidebar(
                    key: const ValueKey<String>('echo_desktop_sidebar'),
                    destinations: destinations,
                    activeTab: activeTab,
                    themeMode: themeMode,
                    languageBadge: '英语 · ${activeCefr.label}',
                    onSelectTab: (tab) => _selectTab(ref, tab),
                    onTapLanguageBadge: () => _openLanguageSettings(ref),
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
          bottomNavigationBar: isZenMode
              ? null
              : _EchoBottomNav(
                  key: const ValueKey<String>('echo_bottom_nav'),
                  destinations: destinations,
                  activeTab: activeTab,
                  onSelectTab: (tab) => _selectTab(ref, tab),
                ),
        );
      },
    );
  }

  void _selectTab(WidgetRef ref, EchoNavTab tab) {
    if (tab != EchoNavTab.profile) {
      ref.read(profileOpenSettingsRequestProvider.notifier).state = false;
    }
    ref.read(activeTabProvider.notifier).state = tab;
  }

  void _openLanguageSettings(WidgetRef ref) {
    final notifier = ref.read(profileOpenSettingsRequestProvider.notifier);
    if (notifier.state) {
      notifier.state = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          notifier.state = true;
        }
      });
    } else {
      notifier.state = true;
    }
    ref.read(activeTabProvider.notifier).state = EchoNavTab.profile;
  }

  void _toggleTheme(WidgetRef ref, ThemeMode current) {
    final next = current == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    ref.read(themeModeProvider.notifier).state = next;
    ref.read(settingsThemeModeProvider.notifier).state = next;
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
    required this.languageBadge,
    required this.onSelectTab,
    required this.onTapLanguageBadge,
    required this.onToggleTheme,
  });

  final List<_NavDestination> destinations;
  final EchoNavTab activeTab;
  final ThemeMode themeMode;
  final String languageBadge;
  final ValueChanged<EchoNavTab> onSelectTab;
  final VoidCallback onTapLanguageBadge;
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
          right: tokens.subtleBorderSide,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 12),
            child: Row(
              children: <Widget>[
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: tokens.accentPrimary,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'E',
                    style: TextStyle(
                      color: tokens.onAccentPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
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
          ),
          Material(
            key: const ValueKey<String>('sidebar_lang_badge'),
            color: tokens.bgElevated,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: tokens.subtleBorderSide,
            ),
            child: InkWell(
              onTap: onTapLanguageBadge,
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        languageBadge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '切换 ▾',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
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

class _EchoBottomNav extends StatelessWidget {
  const _EchoBottomNav({
    super.key,
    required this.destinations,
    required this.activeTab,
    required this.onSelectTab,
  });

  static const double barHeight = 64.0;

  final List<_NavDestination> destinations;
  final EchoNavTab activeTab;
  final ValueChanged<EchoNavTab> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgSurface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: tokens.subtleBorderSide),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: barHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final destination in destinations)
                    _BottomNavItem(
                      destination: destination,
                      selected: destination.tab == activeTab,
                      onTap: () => onSelectTab(destination.tab),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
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
    final color = selected ? tokens.accentPrimary : tokens.textSecondary;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: destination.label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(tokens.buttonRadius),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                selected ? destination.selectedIcon : destination.icon,
                size: 20,
                color: color,
              ),
              const SizedBox(height: 3),
              Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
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
                      color: selected
                          ? tokens.accentPrimary
                          : tokens.textSecondary,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      fontSize: 13.5,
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

class _LibraryTabHost extends ConsumerStatefulWidget {
  const _LibraryTabHost();

  @override
  ConsumerState<_LibraryTabHost> createState() => _LibraryTabHostState();
}

class _LibraryTabHostState extends ConsumerState<_LibraryTabHost> {
  String? _selectedContainerId;
  String? _selectedMediaId;
  PlayerLaunchRequest? _activePlayerRequest;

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
    final detailRes =
        await ref.read(libraryRepositoryProvider).loadMediaDetail(mediaId);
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

  Future<void> _openMediaInPlayer(
    String mediaId, {
    int initialPositionMs = 0,
  }) async {
    final detailRes = await ref.read(mediaDetailProvider(mediaId).future);
    if (!mounted) return;
    if (detailRes.isErr) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(detailRes.errorOrNull!.message)),
      );
      return;
    }

    final detail = detailRes.valueOrNull!;
    var effectiveUri = detail.sourceUri;
    if (detail.sourceScheme == 'local' &&
        detail.sourceUri.startsWith(SecurityBookmarkService.schemePrefix)) {
      final bookmarkRes = await ref
          .read(securityBookmarkServiceProvider)
          .resolveBookmark(detail.sourceUri);
      if (!mounted) return;
      if (bookmarkRes.isErr) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(bookmarkRes.errorOrNull!.message)),
        );
        return;
      }
      final resolved = bookmarkRes.valueOrNull!;
      effectiveUri = resolved.resolvedPath;
      if (resolved.status == BookmarkResolveStatus.staleRefreshed &&
          resolved.refreshedBookmark != null) {
        unawaited(
          ref.read(importRepositoryProvider).updateResolvedBookmark(
                mediaId: detail.id,
                refreshedBookmark: resolved.refreshedBookmark!,
              ),
        );
      }
    } else if (detail.sourceScheme == 'smb' && Platform.isWindows) {
      final smbRes = validateSmbUrl(detail.sourceUri);
      if (smbRes.isOk) {
        effectiveUri = smbRes.valueOrNull!.toUncPath('/');
      }
    }

    Map<String, String>? playbackHeaders;
    if (detail.sourceScheme == 'webdav' && detail.sourceConnId != null) {
      final credsRes = await ref
          .read(remoteConnectionRepositoryProvider)
          .loadCredentials(detail.sourceConnId!);
      if (!mounted) return;
      final creds = credsRes.valueOrNull;
      if (creds != null &&
          (creds.username.isNotEmpty || creds.password.isNotEmpty)) {
        playbackHeaders = <String, String>{
          'Authorization': creds.toBasicAuthHeader(),
        };
      }
    }

    setState(() {
      _selectedMediaId = mediaId;
      _activePlayerRequest = PlayerLaunchRequest(
        mediaId: detail.id,
        title: detail.title,
        sourceScheme: detail.sourceScheme,
        sourceUri: effectiveUri,
        initialPositionMs: initialPositionMs,
        primaryLanguageCode: detail.primaryLanguageCode,
        primarySlotLabel: detail.primaryLanguageCode != null
            ? '主字幕 · ${detail.primaryLanguageCode}'
            : '未绑定主字幕',
        httpHeaders: playbackHeaders,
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
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<({String mediaId, int timestampMs})?>(
      pendingSourceJumpProvider,
      (_, next) {
        if (next == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ref.read(pendingSourceJumpProvider.notifier).state = null;
          unawaited(
            _openMediaInPlayer(
              next.mediaId,
              initialPositionMs: next.timestampMs,
            ),
          );
        });
      },
    );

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
        onOpenPlayer: (mediaId, {initialPositionMs = 0}) => _openMediaInPlayer(
          mediaId,
          initialPositionMs: initialPositionMs,
        ),
      );
    }

    if (_selectedContainerId != null) {
      return SeriesDetailView(
        containerId: _selectedContainerId!,
        onBack: () => setState(() => _selectedContainerId = null),
        onOpenEpisode: (epId) => setState(() => _selectedMediaId = epId),
        onAddEpisodes: () => _openAddEpisodes(_selectedContainerId!),
        onRefreshPodcast: (containerId) async {
          final res = await ref
              .read(rssPodcastServiceProvider)
              .refreshPodcastContainer(containerId);
          if (!mounted) {
            return const Err<int, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: '页面已关闭'),
            );
          }
          if (res.isOk) {
            ref.read(libraryRefreshTickProvider.notifier).state++;
          }
          return res.map((r) => r.addedCount);
        },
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
