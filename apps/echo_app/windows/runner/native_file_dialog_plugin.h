#ifndef RUNNER_NATIVE_FILE_DIALOG_PLUGIN_H_
#define RUNNER_NATIVE_FILE_DIALOG_PLUGIN_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <atomic>
#include <functional>
#include <memory>

// Native Windows Explorer file/folder picker running `IFileOpenDialog::Show` on
// a dedicated STA worker thread so it never deadlocks Flutter's main Win32 UI
// message pump alongside `media_kit_video` / ANGLE window subclassing.
// Bound to MethodChannel "app.echospeak/native_file_dialog".
class NativeFileDialogPlugin {
 public:
  using UiTaskPoster = std::function<void(std::function<void()>)>;

  NativeFileDialogPlugin(flutter::BinaryMessenger* messenger,
                         UiTaskPoster ui_poster);
  ~NativeFileDialogPlugin();

  NativeFileDialogPlugin(const NativeFileDialogPlugin&) = delete;
  NativeFileDialogPlugin& operator=(const NativeFileDialogPlugin&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  UiTaskPoster ui_poster_;
  std::shared_ptr<std::atomic<bool>> alive_;
  std::shared_ptr<std::atomic<bool>> dialog_open_;
};

#endif  // RUNNER_NATIVE_FILE_DIALOG_PLUGIN_H_
