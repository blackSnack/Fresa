import 'package:meta/meta.dart';

/// Host operating systems targeted by Echo Speak (ADR-0005).
enum HostOperatingSystem {
  windows,
  macos,
  ios,
}

/// Physical device form factor independent of window width (ADR-0005).
enum DeviceFormFactor {
  desktop,
  tablet,
  phone,
}

/// Screen orientation without depending on `dart:ui` or colliding with
/// Flutter's `DeviceOrientation` enum.
enum ScreenOrientation {
  portrait,
  landscape,
}

/// Pure-Dart device identity produced solely by the composition root's single
/// signal source (ADR-0005).
///
/// Intentionally carries NO platform capability flags, pixel breakpoints, or
/// widget layout parameters.
@immutable
final class DeviceClass {
  const DeviceClass({
    required this.os,
    required this.formFactor,
    required this.orientation,
  });

  final HostOperatingSystem os;
  final DeviceFormFactor formFactor;
  final ScreenOrientation orientation;

  DeviceClass copyWith({
    HostOperatingSystem? os,
    DeviceFormFactor? formFactor,
    ScreenOrientation? orientation,
  }) {
    return DeviceClass(
      os: os ?? this.os,
      formFactor: formFactor ?? this.formFactor,
      orientation: orientation ?? this.orientation,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeviceClass &&
          runtimeType == other.runtimeType &&
          os == other.os &&
          formFactor == other.formFactor &&
          orientation == other.orientation;

  @override
  int get hashCode => Object.hash(os, formFactor, orientation);

  @override
  String toString() =>
      'DeviceClass(os: ${os.name}, formFactor: ${formFactor.name}, orientation: ${orientation.name})';
}
