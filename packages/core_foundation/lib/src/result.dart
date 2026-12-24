/// Canonical error codes exchanged across Echo Speak package boundaries.
enum EchoErrorCode {
  fileMoved,
  duplicatePath,
  duplicateSeriesName,
  unsupportedImageTrack,
  unsupportedFormat,
  peerOffline,
  permissionDenied,
  invalidInput,
  storageError,
  networkError,
  authFailed,
  notFound,
  staleTarget,
  resourceUnavailable,
  cancelled,
  unknown,
}

/// Structured error payload returned inside [Err].
final class EchoError {
  const EchoError({
    required this.code,
    required this.message,
    this.cause,
  });

  final EchoErrorCode code;
  final String message;
  final Object? cause;

  @override
  String toString() => 'EchoError(${code.name}: $message)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EchoError &&
          runtimeType == other.runtimeType &&
          code == other.code &&
          message == other.message;

  @override
  int get hashCode => Object.hash(code, message);
}

/// Cross-package Result contract replacing uncaught exceptions across modules.
sealed class Result<T, E> {
  const Result();

  bool get isOk => this is Ok<T, E>;
  bool get isErr => this is Err<T, E>;

  T? get valueOrNull => switch (this) {
        Ok<T, E>(:final value) => value,
        Err<T, E>() => null,
      };

  E? get errorOrNull => switch (this) {
        Ok<T, E>() => null,
        Err<T, E>(:final error) => error,
      };

  Result<U, E> map<U>(U Function(T value) transform) => switch (this) {
        Ok<T, E>(:final value) => Ok<U, E>(transform(value)),
        Err<T, E>(:final error) => Err<U, E>(error),
      };

  R fold<R>({
    required R Function(T value) onOk,
    required R Function(E error) onErr,
  }) =>
      switch (this) {
        Ok<T, E>(:final value) => onOk(value),
        Err<T, E>(:final error) => onErr(error),
      };
}

/// Success variant of [Result].
final class Ok<T, E> extends Result<T, E> {
  const Ok(this.value);

  final T value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Ok<T, E> && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// Failure variant of [Result].
final class Err<T, E> extends Result<T, E> {
  const Err(this.error);

  final E error;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Err<T, E> && other.error == error;

  @override
  int get hashCode => error.hashCode;
}
