import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Fail-fast default timeout for `testWidgets` (Ref #306).
///
/// `AutomatedTestWidgetsFlutterBinding.defaultTestTimeout` defaults to 10m,
/// overriding `dart_test.yaml` and `flutter test --timeout`. Setting it here
/// bounds hanging `testWidgets` tests to 30s portably while preserving explicit
/// per-test `timeout:` overrides.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  if (binding is AutomatedTestWidgetsFlutterBinding) {
    binding.defaultTestTimeout = const Timeout(Duration(seconds: 30));
  }
  await testMain();
}
