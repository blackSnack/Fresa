import 'package:material_ui/material_ui.dart';

import 'profile_home_view.dart';
import 'settings_view.dart';
import 'ui/task_center_view.dart';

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

  @override
  Widget build(BuildContext context) {
    return switch (_page) {
      _ProfileSubPage.settings => SettingsView(
          onBack: () => setState(() => _page = _ProfileSubPage.home),
        ),
      _ProfileSubPage.taskCenter => TaskCenterView(
          onBack: () => setState(() => _page = _ProfileSubPage.home),
        ),
      _ProfileSubPage.home => ProfileHomeView(
          onOpenSettings: () =>
              setState(() => _page = _ProfileSubPage.settings),
          onOpenTaskCenter: () =>
              setState(() => _page = _ProfileSubPage.taskCenter),
        ),
    };
  }
}
