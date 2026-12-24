/// Thrown when a port `Provider` placeholder is read without being overridden
/// in the composition root (`apps/echo_app`, ADR-0007).
final class UnboundPortError extends StateError {
  UnboundPortError({
    required this.portName,
    this.moduleName,
  }) : super(_formatMessage(portName, moduleName));

  final String portName;
  final String? moduleName;

  static String _formatMessage(String portName, String? moduleName) {
    final origin =
        moduleName == null || moduleName.trim().isEmpty ? '' : ' (from $moduleName)';
    return 'Port "$portName"$origin is not bound. '
        'Override its Provider in apps/echo_app ProviderScope.';
  }
}

/// Fail-fast placeholder helper used by port `Provider` declarations (ADR-0007).
///
/// Guarantees no usable default or fallback implementation exists outside the
/// composition root (`apps/echo_app`).
Never requirePortOverride(String portName, {String? moduleName}) {
  throw UnboundPortError(portName: portName, moduleName: moduleName);
}
