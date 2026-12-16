/// Silent feature flags reserving commercial and multi-stage extension hooks.
final class FeatureFlags {
  const FeatureFlags({
    required this.paywallEnabled,
    required this.cloudRelayEnabled,
    required this.onlineSubtitleGatewayEnabled,
    required this.unlimitedLocalLibrary,
  });

  /// Stage 1 baseline: zero paywall or feature gates on local learning loops.
  const FeatureFlags.stage1Defaults()
      : paywallEnabled = false,
        cloudRelayEnabled = false,
        onlineSubtitleGatewayEnabled = false,
        unlimitedLocalLibrary = true;

  final bool paywallEnabled;
  final bool cloudRelayEnabled;
  final bool onlineSubtitleGatewayEnabled;
  final bool unlimitedLocalLibrary;
}
