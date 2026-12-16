#ifndef RUNNER_WASAPI_AUDIO_PLUGIN_H_
#define RUNNER_WASAPI_AUDIO_PLUGIN_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

// Native Windows WASAPI audio device enumeration and Anti-HFP routing guard
// bound to MethodChannel "app.echospeak/audio_session".
class WasapiAudioPlugin {
 public:
  explicit WasapiAudioPlugin(flutter::BinaryMessenger* messenger);
  ~WasapiAudioPlugin();

  WasapiAudioPlugin(const WasapiAudioPlugin&) = delete;
  WasapiAudioPlugin& operator=(const WasapiAudioPlugin&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::string preferred_input_id_;
  std::string preferred_output_id_;
};

#endif  // RUNNER_WASAPI_AUDIO_PLUGIN_H_
