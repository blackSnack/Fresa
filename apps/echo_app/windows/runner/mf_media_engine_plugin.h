#ifndef RUNNER_MF_MEDIA_ENGINE_PLUGIN_H_
#define RUNNER_MF_MEDIA_ENGINE_PLUGIN_H_

#include <d3d11.h>
#include <dxgi.h>
#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/texture_registrar.h>
#include <mfapi.h>
#include <mfmediaengine.h>
#include <wrl/client.h>

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

// Disposable Windows Media Foundation (`IMFMediaEngine` + D3D11 + Flutter
// PixelBufferTexture) plugin for Issue #156 Spike verification.
// SPIKE ONLY - MUST NOT BE MERGED TO `master`.
class MfMediaEnginePlugin {
 public:
  using UiTaskPoster = std::function<void(std::function<void()>)>;

  MfMediaEnginePlugin(flutter::BinaryMessenger* messenger,
                      flutter::TextureRegistrar* texture_registrar,
                      UiTaskPoster ui_poster);
  ~MfMediaEnginePlugin();

  MfMediaEnginePlugin(const MfMediaEnginePlugin&) = delete;
  MfMediaEnginePlugin& operator=(const MfMediaEnginePlugin&) = delete;

 private:
  class EngineNotify;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  bool InitializeEngine(std::string* error_message);
  bool EnsureTexturesLocked(uint32_t width, uint32_t height);
  bool TransferVideoFrame(bool force_transfer);
  void FrameLoop();
  void OnMediaEngineEvent(DWORD event, DWORD_PTR param1, DWORD param2);
  void EmitSnapshotToDart();
  flutter::EncodableMap BuildSnapshotMap();
  void ShutdownEngine();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  flutter::TextureRegistrar* texture_registrar_ = nullptr;
  UiTaskPoster ui_poster_;

  bool mf_started_ = false;
  std::unique_ptr<flutter::TextureVariant> texture_;
  int64_t texture_id_ = -1;

  std::mutex engine_mutex_;
  Microsoft::WRL::ComPtr<ID3D11Device> d3d_device_;
  Microsoft::WRL::ComPtr<ID3D11DeviceContext> d3d_ctx_;
  Microsoft::WRL::ComPtr<IMFDXGIDeviceManager> dxgi_manager_;
  Microsoft::WRL::ComPtr<IMFMediaEngine> media_engine_;
  Microsoft::WRL::ComPtr<EngineNotify> notify_;
  Microsoft::WRL::ComPtr<ID3D11Texture2D> render_tex_;
  Microsoft::WRL::ComPtr<ID3D11Texture2D> staging_tex_;
  uint32_t tex_width_ = 0;
  uint32_t tex_height_ = 0;

  std::mutex buffer_mutex_;
  std::vector<uint8_t> rgba_front_;
  size_t buf_width_ = 0;
  size_t buf_height_ = 0;

  std::atomic<bool> alive_{true};
  std::atomic<bool> initialized_{false};
  std::atomic<bool> playing_{false};
  std::atomic<bool> force_render_{false};
  std::atomic<int> seek_repaint_countdown_{0};
  std::atomic<bool> repause_after_seek_{false};
  std::atomic<bool> restore_unmute_after_seek_{false};
  std::atomic<int64_t> frames_transferred_{0};
  std::atomic<uint32_t> video_width_{0};
  std::atomic<uint32_t> video_height_{0};
  std::atomic<DWORD> last_event_{0};
  std::atomic<long> last_tick_hr_{0};
  std::atomic<long> last_xfer_hr_{0};
  std::atomic<int64_t> seek_event_count_{0};
  std::mutex events_mutex_;
  std::vector<int64_t> recent_events_;

  std::mutex error_mutex_;
  std::string last_error_;

  std::mutex loop_mutex_;
  std::condition_variable loop_cv_;
  std::thread frame_thread_;
};

#endif  // RUNNER_MF_MEDIA_ENGINE_PLUGIN_H_
