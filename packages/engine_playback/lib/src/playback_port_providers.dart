import 'package:core_foundation/core_foundation.dart';
import 'package:riverpod/riverpod.dart';

import 'playback_ports.dart';

/// Fail-fast composition-root placeholder for [PlaybackTransportPort].
final playbackTransportPortProvider = Provider<PlaybackTransportPort>(
  (ref) => requirePortOverride(
    'playbackTransportPort',
    moduleName: 'engine_playback',
  ),
);

/// Fail-fast composition-root placeholder for [FrameThumbnailPort].
final frameThumbnailPortProvider = Provider<FrameThumbnailPort>(
  (ref) => requirePortOverride(
    'frameThumbnailPort',
    moduleName: 'engine_playback',
  ),
);

/// Fail-fast composition-root placeholder for [AudioExtractionPort].
final audioExtractionPortProvider = Provider<AudioExtractionPort>(
  (ref) => requirePortOverride(
    'audioExtractionPort',
    moduleName: 'engine_playback',
  ),
);

/// Fail-fast composition-root placeholder for [DeviceMediaControlPort].
final deviceMediaControlPortProvider = Provider<DeviceMediaControlPort>(
  (ref) => requirePortOverride(
    'deviceMediaControlPort',
    moduleName: 'engine_playback',
  ),
);
