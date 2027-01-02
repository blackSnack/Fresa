/// Concrete media playback, opaque render surface, frame thumbnail pool, and
/// audio extraction adapters (ADR-0007, #124 §1).
library;

export 'package:media_kit_video/media_kit_video.dart'
    show PlatformVideoController, VideoController;

export 'src/media_kit_audio_extraction_adapter.dart';
export 'src/media_kit_engine_adapter.dart';
export 'src/media_kit_frame_thumbnail_adapter.dart';
export 'src/media_kit_render_surface.dart';
export 'src/mpv_audio_filter_builder.dart';
