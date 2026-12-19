import 'package:material_ui/material_ui.dart';

import 'profile_home_view.dart';
import 'settings_view.dart';

/// Host container for Tab 5 (`我的`), switching between [ProfileHomeView] and [SettingsView].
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
  late bool _showSettings = widget.initialShowSettings;

  @override
  void didUpdateWidget(covariant ProfileTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialShowSettings != widget.initialShowSettings) {
      _showSettings = widget.initialShowSettings;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_showSettings) {
      return SettingsView(
        onBack: () => setState(() => _showSettings = false),
      );
    }
    return ProfileHomeView(
      onOpenSettings: () => setState(() => _showSettings = true),
    );
  }
}
