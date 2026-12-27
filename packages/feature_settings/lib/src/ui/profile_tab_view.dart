import 'package:core_style/core_style.dart';
import 'package:material_ui/material_ui.dart';

import 'profile_home_view.dart';
import 'settings_view.dart';
import 'task_center_view.dart';

enum _ProfileSubPage { home, settings, taskCenter }

/// Host container for Tab 5 (`我的`), switching between [ProfileHomeView],
/// [SettingsView], and the secondary [TaskCenterView] (D22–D24).
class ProfileTabView extends StatefulWidget {
  const ProfileTabView({
    super.key,
    this.initialShowSettings = false,
  });

  final bool initialShowSettings;

  @override
  State<ProfileTabView> createState() => _ProfileTabViewState();
}

class _ProfileTabViewState extends State<ProfileTabView> {
  late _ProfileSubPage _page = widget.initialShowSettings
      ? _ProfileSubPage.settings
      : _ProfileSubPage.home;

  @override
  void didUpdateWidget(covariant ProfileTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialShowSettings != widget.initialShowSettings) {
      _page = widget.initialShowSettings
          ? _ProfileSubPage.settings
          : _ProfileSubPage.home;
    }
  }

  void _backToHome() {
    if (!mounted) return;
    setState(() => _page = _ProfileSubPage.home);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <EchoNavPage>[
      EchoNavPage(
        key: const ValueKey<String>('profile_route_home'),
        name: '/profile',
        child: ProfileHomeView(
          onOpenSettings: () =>
              setState(() => _page = _ProfileSubPage.settings),
          onOpenTaskCenter: () =>
              setState(() => _page = _ProfileSubPage.taskCenter),
        ),
      ),
      if (_page == _ProfileSubPage.settings)
        EchoNavPage(
          key: const ValueKey<String>('profile_route_settings'),
          name: '/profile/settings',
          onPop: _backToHome,
          child: SettingsView(onBack: _backToHome),
        ),
      if (_page == _ProfileSubPage.taskCenter)
        EchoNavPage(
          key: const ValueKey<String>('profile_route_task_center'),
          name: '/profile/task-center',
          onPop: _backToHome,
          child: TaskCenterView(onBack: _backToHome),
        ),
    ];

    return EchoNavigationStack(pages: pages);
  }
}
