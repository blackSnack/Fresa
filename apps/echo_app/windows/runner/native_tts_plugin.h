#ifndef RUNNER_NATIVE_TTS_PLUGIN_H_
#define RUNNER_NATIVE_TTS_PLUGIN_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

struct ISpVoice;

// Native Windows SAPI5 COM text-to-speech bridge supporting UK (en-GB) & US
// (en-US) voice selection over MethodChannel "app.echospeak/tts".
class NativeTtsPlugin {
 public:
  explicit NativeTtsPlugin(flutter::BinaryMessenger* messenger);
  ~NativeTtsPlugin();

  NativeTtsPlugin(const NativeTtsPlugin&) = delete;
  NativeTtsPlugin& operator=(const NativeTtsPlugin&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  bool EnsureVoice(std::string* error_message);
  void SelectBestVoiceForLocale(const std::string& locale_tag);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  ISpVoice* voice_ = nullptr;
  bool com_initialized_ = false;
  std::string current_locale_tag_;
};

#endif  // RUNNER_NATIVE_TTS_PLUGIN_H_
