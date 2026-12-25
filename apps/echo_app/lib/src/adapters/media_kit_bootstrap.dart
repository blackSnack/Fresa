import 'package:media_kit/media_kit.dart';

/// Initializes the stock prebuilt `media_kit` backend from `adapters/`
/// so `main.dart` keeps zero direct concrete media SDK imports (ADR-0007 #9).
void ensureMediaKitInitialized() {
  MediaKit.ensureInitialized();
}
