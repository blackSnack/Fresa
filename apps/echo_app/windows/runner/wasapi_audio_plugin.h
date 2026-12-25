#ifndef RUNNER_WASAPI_AUDIO_PLUGIN_H_
#define RUNNER_WASAPI_AUDIO_PLUGIN_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

struct IMMDeviceEnumerator;
struct IMMNotificationClient;

// Native Windows WASAPI audio device enumeration, Anti-HFP routing guard,
// endpoint change/disconnect notification, and real-time 16kHz mono PCM16
// microphone capture.
class WasapiAudioPlugin {
 public:
  using UiTaskPoster = std::function<void(std::function<void()>)>;

  explicit WasapiAudioPlugin(flutter::BinaryMessenger* messenger,
                             UiTaskPoster ui_task_poster = nullptr);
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

  void RegisterDeviceNotifications();
  void UnregisterDeviceNotifications();
  void SetCaptureDisconnectedError(const std::string& message);
  bool ConsumeCaptureDisconnectedError(std::string* out_message);

  bool StartCapture(const std::string& requested_input_id,
                    const std::string& requested_input_name,
                    std::string* error_message);
  std::vector<uint8_t> DrainCapturedPcmBytes();
  std::vector<uint8_t> StopCapture();

  struct NotificationState {
    std::mutex mutex;
    bool alive = true;
    bool capturing = false;
    std::string active_capture_device_id;
    UiTaskPoster ui_task_poster;
    flutter::MethodChannel<flutter::EncodableValue>* session_channel = nullptr;
    flutter::MethodChannel<flutter::EncodableValue>* recorder_channel = nullptr;
    std::string capture_error;
    bool capture_disconnected = false;
  };

  static void PostSessionEvent(const std::shared_ptr<NotificationState>& state,
                               const std::string& kind,
                               const std::string& route_reason,
                               const std::string& code,
                               const std::string& message);
  static void PostRecorderDisconnect(
      const std::shared_ptr<NotificationState>& state,
      const std::string& message);

  std::shared_ptr<NotificationState> notify_state_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      session_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      recorder_channel_;
  std::string preferred_input_id_;
  std::string preferred_input_name_;
  std::string preferred_output_id_;
  std::string preferred_output_name_;

  IMMDeviceEnumerator* notify_enumerator_ = nullptr;
  IMMNotificationClient* notify_client_ = nullptr;
  bool notify_com_initialized_ = false;

  std::mutex pcm_mutex_;
  std::vector<int16_t> pcm_samples_;
  std::atomic<bool> capturing_{false};
  std::thread capture_thread_;
};

#endif  // RUNNER_WASAPI_AUDIO_PLUGIN_H_
