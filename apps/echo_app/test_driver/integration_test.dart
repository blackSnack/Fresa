import 'package:integration_test/integration_test_driver.dart';

/// Host-side driver for executing prebuilt iOS Simulator `integration_test`
/// bundles via `flutter drive --use-application-binary=.../Runner.app` (Ref #313).
///
/// Running `flutter build ios --simulator --debug --target=<test>` once and
/// then invoking `flutter drive --use-application-binary=...` separates the
/// Xcode compile budget from the business test runtime budget with zero
/// duplicate `xcodebuild` invocation (unlike `flutter test`, which always
/// rebuilds on iOS Simulator).
///
/// Preserves the exact `IntegrationTestWidgetsFlutterBinding` pass/fail result,
/// prints full failure details on error, writes `integration_response_data.json`
/// on both pass and failure, and exits 0 only when `allTestsPassed == true`.
Future<void> main() => integrationDriver(writeResponseOnFailure: true);
