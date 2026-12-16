#ifndef RUNNER_WASAPI_AUDIO_PLUGIN_H_
#define RUNNER_WASAPI_AUDIO_PLUGIN_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

// Native Windows WASAPI audio device enumeration, Anti-HFP routing guard, and
// real-time 16kHz mono PCM16 microphone capture.
class WasapiAudioPlugin {
 public:
  explicit WasapiAudioPlugin(flutter::BinaryMessenger* messenger);
  ~WasapiAudioPlugin();

  WasapiAudioPlugin(const WasapiAudioPlugin&) = delete;
  WasapiAudioPlugin& operator=(const WasapiAudioPlugin&) = delete;

 private:
  void HandleSessionMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void HandleRecorderMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  bool StartCapture(const std::string& requested_input_id,
                    std::string* error_message);
  std::vector<uint8_t> DrainCapturedPcmBytes();
  std::vector<uint8_t> StopCapture();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      session_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      recorder_channel_;
  std::string preferred_input_id_;
  std::string preferred_output_id_;

  std::mutex pcm_mutex_;
  std::vector<int16_t> pcm_samples_;
  std::atomic<bool> capturing_{false};
  std::thread capture_thread_;
};

#endif  // RUNNER_WASAPI_AUDIO_PLUGIN_H_
