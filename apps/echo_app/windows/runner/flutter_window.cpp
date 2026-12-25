#include "flutter_window.h"
#include <flutter/plugin_registrar_windows.h>

#include <functional>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "media_extractor_plugin.h"
#include "mf_media_engine_plugin.h"
#include "native_file_dialog_plugin.h"
#include "native_tts_plugin.h"
#include "wasapi_audio_plugin.h"

namespace {
constexpr UINT kWmEchoRunUiTask = WM_APP + 101;
constexpr UINT kWmEchoShowWindow = WM_APP + 102;
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  auto* messenger = flutter_controller_->engine()->messenger();
  HWND hwnd = GetHandle();
  auto ui_task_poster = [hwnd](std::function<void()> task) {
    auto* heap_task = new std::function<void()>(std::move(task));
    if (!PostMessage(hwnd, kWmEchoRunUiTask, 0,
                     reinterpret_cast<LPARAM>(heap_task))) {
      delete heap_task;
    }
  };
  wasapi_audio_plugin_ =
      std::make_unique<WasapiAudioPlugin>(messenger, ui_task_poster);
  native_tts_plugin_ = std::make_unique<NativeTtsPlugin>(messenger);
  media_extractor_plugin_ =
      std::make_unique<MediaExtractorPlugin>(messenger, ui_task_poster);
  native_file_dialog_plugin_ =
      std::make_unique<NativeFileDialogPlugin>(messenger, ui_task_poster);
  auto* mf_registrar =
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(
              flutter_controller_->engine()->GetRegistrarForPlugin(
                  "MfMediaEnginePlugin"));
  mf_media_engine_plugin_ = std::make_unique<MfMediaEnginePlugin>(
      messenger, mf_registrar->texture_registrar(), ui_task_poster);
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Post the initial show to the Win32 message loop. Calling Show() inline
  // while FlutterViewController is still completing its first surface setup
  // can crash flutter_windows.dll on some Windows/Impeller combinations.
  PostMessage(GetHandle(), kWmEchoShowWindow, 0, 0);
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  mf_media_engine_plugin_.reset();
  native_file_dialog_plugin_.reset();
  media_extractor_plugin_.reset();
  native_tts_plugin_.reset();
  wasapi_audio_plugin_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == kWmEchoShowWindow) {
    Show();
    return 0;
  }
  if (message == kWmEchoRunUiTask && lparam != 0) {
    auto* task = reinterpret_cast<std::function<void()>*>(lparam);
    (*task)();
    delete task;
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
