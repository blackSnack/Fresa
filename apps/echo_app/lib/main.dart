import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'src/echo_app.dart';
import 'src/providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(
    ProviderScope(
      overrides: buildRootProviderOverrides(),
      child: const EchoApp(),
    ),
  );
}
