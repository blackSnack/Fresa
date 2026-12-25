#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"

class WasapiAudioPlugin;
class NativeTtsPlugin;
class MediaExtractorPlugin;
class NativeFileDialogPlugin;
class MfMediaEnginePlugin;

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Native Windows WASAPI audio device selection, Anti-HFP & PCM capture plugin.
  std::unique_ptr<WasapiAudioPlugin> wasapi_audio_plugin_;

  // Native Windows SAPI5 UK/US TTS plugin.
  std::unique_ptr<NativeTtsPlugin> native_tts_plugin_;

  // Native Windows Media Foundation AAC/M4A clip extractor plugin.
  std::unique_ptr<MediaExtractorPlugin> media_extractor_plugin_;

  // Native Windows STA-thread file/folder dialog plugin avoiding Win32/ANGLE deadlocks.
  std::unique_ptr<NativeFileDialogPlugin> native_file_dialog_plugin_;

  // Issue #156 Spike: Windows Media Foundation IMFMediaEngine playback plugin.
  std::unique_ptr<MfMediaEnginePlugin> mf_media_engine_plugin_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
