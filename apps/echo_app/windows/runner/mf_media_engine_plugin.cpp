#include "mf_media_engine_plugin.h"

#include <flutter/standard_method_codec.h>
#include <oleauto.h>
#include <windows.h>

#include <algorithm>
#include <cmath>
#include <sstream>

namespace {

std::wstring Utf8ToWide(const std::string& input) {
  if (input.empty()) return std::wstring();
  int needed = MultiByteToWideChar(CP_UTF8, 0, input.c_str(),
                                   static_cast<int>(input.size()), nullptr, 0);
  if (needed <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, input.c_str(),
                      static_cast<int>(input.size()), out.data(), needed);
  return out;
}

std::wstring NormalizeToMediaUrl(const std::string& raw_uri) {
  std::wstring wide = Utf8ToWide(raw_uri);
  if (wide.empty()) return wide;
  if (wide.rfind(L"file://", 0) == 0 || wide.rfind(L"http://", 0) == 0 ||
      wide.rfind(L"https://", 0) == 0) {
    return wide;
  }
  std::replace(wide.begin(), wide.end(), L'\\', L'/');
  std::wstring encoded;
  encoded.reserve(wide.size() + 16);
  for (wchar_t ch : wide) {
    if (ch == L' ') {
      encoded += L"%20";
    } else if (ch == L'#') {
      encoded += L"%23";
    } else {
      encoded.push_back(ch);
    }
  }
  if (encoded.size() >= 2 && encoded[1] == L':') {
    return L"file:///" + encoded;
  }
  return encoded;
}

std::string FormatHr(const char* stage, HRESULT hr) {
  std::ostringstream oss;
  oss << stage << " failed (0x" << std::hex << static_cast<unsigned long>(hr)
      << ")";
  return oss.str();
}

struct OwnedPixelFrame {
  FlutterDesktopPixelBuffer buffer{};
  std::vector<uint8_t> pixels;
};

void ReleaseOwnedPixelFrame(void* release_context) {
  delete static_cast<OwnedPixelFrame*>(release_context);
}

}  // namespace

class MfMediaEnginePlugin::EngineNotify : public IMFMediaEngineNotify {
 public:
  explicit EngineNotify(MfMediaEnginePlugin* owner) : owner_(owner) {}

  void Detach() {
    std::lock_guard<std::mutex> lock(mutex_);
    owner_ = nullptr;
  }

  STDMETHODIMP QueryInterface(REFIID riid, void** ppv) override {
    if (!ppv) return E_POINTER;
    if (riid == __uuidof(IUnknown) || riid == __uuidof(IMFMediaEngineNotify)) {
      *ppv = static_cast<IMFMediaEngineNotify*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  STDMETHODIMP_(ULONG) AddRef() override {
    return static_cast<ULONG>(InterlockedIncrement(&ref_count_));
  }

  STDMETHODIMP_(ULONG) Release() override {
    LONG count = InterlockedDecrement(&ref_count_);
    if (count == 0) {
      delete this;
    }
    return static_cast<ULONG>(count);
  }

  STDMETHODIMP EventNotify(DWORD event, DWORD_PTR param1,
                           DWORD param2) override {
    MfMediaEnginePlugin* owner = nullptr;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      owner = owner_;
    }
    if (owner) {
      owner->OnMediaEngineEvent(event, param1, param2);
    }
    return S_OK;
  }

 private:
  ~EngineNotify() = default;
  LONG ref_count_ = 1;
  std::mutex mutex_;
  MfMediaEnginePlugin* owner_ = nullptr;
};

MfMediaEnginePlugin::MfMediaEnginePlugin(
    flutter::BinaryMessenger* messenger,
    flutter::TextureRegistrar* texture_registrar,
    UiTaskPoster ui_poster)
    : texture_registrar_(texture_registrar), ui_poster_(std::move(ui_poster)) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "app.echospeak/mf_media_engine",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
}

MfMediaEnginePlugin::~MfMediaEnginePlugin() {
  ShutdownEngine();
}

void MfMediaEnginePlugin::ShutdownEngine() {
  if (!alive_.exchange(false)) return;
  loop_cv_.notify_all();
  if (frame_thread_.joinable()) {
    frame_thread_.join();
  }
  {
    std::lock_guard<std::mutex> lock(engine_mutex_);
    if (notify_) {
      notify_->Detach();
    }
    if (media_engine_) {
      media_engine_->Shutdown();
      media_engine_.Reset();
    }
    notify_.Reset();
    staging_tex_.Reset();
    render_tex_.Reset();
    dxgi_manager_.Reset();
    d3d_ctx_.Reset();
    d3d_device_.Reset();
  }
  if (texture_registrar_ && texture_id_ >= 0) {
    texture_registrar_->UnregisterTexture(texture_id_);
    texture_id_ = -1;
  }
  texture_.reset();
  if (mf_started_) {
    MFShutdown();
    mf_started_ = false;
  }
}

bool MfMediaEnginePlugin::InitializeEngine(std::string* error_message) {
  if (initialized_.load()) return true;
  if (!texture_registrar_) {
    if (error_message) *error_message = "TextureRegistrar is unavailable";
    return false;
  }

  HRESULT hr = MFStartup(MF_VERSION, MFSTARTUP_FULL);
  if (FAILED(hr)) {
    if (error_message) *error_message = FormatHr("MFStartup", hr);
    return false;
  }
  mf_started_ = true;

  std::lock_guard<std::mutex> lock(engine_mutex_);
  D3D_FEATURE_LEVEL levels[] = {
      D3D_FEATURE_LEVEL_11_1,
      D3D_FEATURE_LEVEL_11_0,
      D3D_FEATURE_LEVEL_10_1,
      D3D_FEATURE_LEVEL_10_0,
  };
  D3D_FEATURE_LEVEL out_level = D3D_FEATURE_LEVEL_11_0;
  UINT flags =
      D3D11_CREATE_DEVICE_BGRA_SUPPORT | D3D11_CREATE_DEVICE_VIDEO_SUPPORT;
  hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags,
                         levels, ARRAYSIZE(levels), D3D11_SDK_VERSION,
                         &d3d_device_, &out_level, &d3d_ctx_);
  if (FAILED(hr)) {
    hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr,
                           D3D11_CREATE_DEVICE_BGRA_SUPPORT, levels,
                           ARRAYSIZE(levels), D3D11_SDK_VERSION, &d3d_device_,
                           &out_level, &d3d_ctx_);
  }
  if (FAILED(hr)) {
    if (error_message) *error_message = FormatHr("D3D11CreateDevice", hr);
    return false;
  }

  Microsoft::WRL::ComPtr<ID3D10Multithread> multithread;
  if (SUCCEEDED(d3d_device_.As(&multithread)) && multithread) {
    multithread->SetMultithreadProtected(TRUE);
  }

  UINT reset_token = 0;
  hr = MFCreateDXGIDeviceManager(&reset_token, &dxgi_manager_);
  if (FAILED(hr)) {
    if (error_message) {
      *error_message = FormatHr("MFCreateDXGIDeviceManager", hr);
    }
    return false;
  }
  hr = dxgi_manager_->ResetDevice(d3d_device_.Get(), reset_token);
  if (FAILED(hr)) {
    if (error_message) *error_message = FormatHr("ResetDevice", hr);
    return false;
  }

  Microsoft::WRL::ComPtr<IMFMediaEngineClassFactory> factory;
  hr = CoCreateInstance(CLSID_MFMediaEngineClassFactory, nullptr,
                        CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory));
  if (FAILED(hr)) {
    if (error_message) {
      *error_message = FormatHr("CoCreateInstance(MFMediaEngineClassFactory)", hr);
    }
    return false;
  }

  Microsoft::WRL::ComPtr<IMFAttributes> attrs;
  hr = MFCreateAttributes(&attrs, 4);
  if (FAILED(hr)) {
    if (error_message) *error_message = FormatHr("MFCreateAttributes", hr);
    return false;
  }

  notify_.Attach(new EngineNotify(this));
  hr = attrs->SetUnknown(MF_MEDIA_ENGINE_CALLBACK, notify_.Get());
  if (SUCCEEDED(hr)) {
    hr = attrs->SetUnknown(MF_MEDIA_ENGINE_DXGI_MANAGER, dxgi_manager_.Get());
  }
  if (SUCCEEDED(hr)) {
    hr = attrs->SetUINT32(MF_MEDIA_ENGINE_VIDEO_OUTPUT_FORMAT,
                          DXGI_FORMAT_B8G8R8A8_UNORM);
  }
  if (FAILED(hr)) {
    if (error_message) *error_message = FormatHr("SetAttributes", hr);
    return false;
  }

  hr = factory->CreateInstance(0, attrs.Get(), &media_engine_);
  if (FAILED(hr)) {
    if (error_message) *error_message = FormatHr("CreateInstance", hr);
    return false;
  }

  texture_ = std::make_unique<flutter::TextureVariant>(
      flutter::PixelBufferTexture(
          [this](size_t /*width*/, size_t /*height*/)
              -> const FlutterDesktopPixelBuffer* {
            std::lock_guard<std::mutex> buf_lock(buffer_mutex_);
            if (rgba_front_.empty() || buf_width_ == 0 || buf_height_ == 0) {
              return nullptr;
            }
            auto* owned = new OwnedPixelFrame();
            owned->pixels = rgba_front_;
            owned->buffer.buffer = owned->pixels.data();
            owned->buffer.width = buf_width_;
            owned->buffer.height = buf_height_;
            owned->buffer.release_callback = ReleaseOwnedPixelFrame;
            owned->buffer.release_context = owned;
            return &owned->buffer;
          }));
  texture_id_ = texture_registrar_->RegisterTexture(texture_.get());
  if (texture_id_ < 0) {
    if (error_message) *error_message = "RegisterTexture returned invalid id";
    return false;
  }

  initialized_.store(true);
  frame_thread_ = std::thread(&MfMediaEnginePlugin::FrameLoop, this);
  return true;
}

bool MfMediaEnginePlugin::EnsureTexturesLocked(uint32_t width, uint32_t height) {
  if (width == 0 || height == 0) return false;
  if (render_tex_ && staging_tex_ && tex_width_ == width &&
      tex_height_ == height) {
    return true;
  }
  render_tex_.Reset();
  staging_tex_.Reset();

  D3D11_TEXTURE2D_DESC desc{};
  desc.Width = width;
  desc.Height = height;
  desc.MipLevels = 1;
  desc.ArraySize = 1;
  desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
  desc.SampleDesc.Count = 1;
  desc.Usage = D3D11_USAGE_DEFAULT;
  desc.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;

  HRESULT hr = d3d_device_->CreateTexture2D(&desc, nullptr, &render_tex_);
  if (FAILED(hr)) return false;

  desc.Usage = D3D11_USAGE_STAGING;
  desc.BindFlags = 0;
  desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
  hr = d3d_device_->CreateTexture2D(&desc, nullptr, &staging_tex_);
  if (FAILED(hr)) {
    render_tex_.Reset();
    return false;
  }

  tex_width_ = width;
  tex_height_ = height;
  video_width_.store(width);
  video_height_.store(height);
  return true;
}

bool MfMediaEnginePlugin::TransferVideoFrame(bool force_transfer) {
  uint32_t width = 0;
  uint32_t height = 0;
  std::vector<uint8_t> rgba_frame;

  {
    std::lock_guard<std::mutex> lock(engine_mutex_);
    if (!media_engine_ || !d3d_ctx_) return false;
    if (!media_engine_->HasVideo()) return false;

    LONGLONG pts = 0;
    HRESULT tick_hr = media_engine_->OnVideoStreamTick(&pts);
    last_tick_hr_.store(static_cast<long>(tick_hr));
    const bool is_seeking = (media_engine_->IsSeeking() == TRUE);
    const WORD ready_state = media_engine_->GetReadyState();
    if (ready_state < MF_MEDIA_ENGINE_READY_HAVE_CURRENT_DATA) {
      return false;
    }
    if (tick_hr != S_OK && (!force_transfer || is_seeking)) {
      return false;
    }

    DWORD vw = 0;
    DWORD vh = 0;
    if (FAILED(media_engine_->GetNativeVideoSize(&vw, &vh)) || vw == 0 ||
        vh == 0) {
      return false;
    }
    width = static_cast<uint32_t>(vw);
    height = static_cast<uint32_t>(vh);
    if (!EnsureTexturesLocked(width, height)) return false;

    MFVideoNormalizedRect src = {0.0f, 0.0f, 1.0f, 1.0f};
    RECT dst = {0, 0, static_cast<LONG>(width), static_cast<LONG>(height)};
    MFARGB border = {0, 0, 0, 255};
    HRESULT xfer_hr = media_engine_->TransferVideoFrame(
        render_tex_.Get(), &src, &dst, &border);
    last_xfer_hr_.store(static_cast<long>(xfer_hr));
    if (FAILED(xfer_hr)) {
      return false;
    }

    d3d_ctx_->CopyResource(staging_tex_.Get(), render_tex_.Get());
    D3D11_MAPPED_SUBRESOURCE mapped{};
    if (FAILED(d3d_ctx_->Map(staging_tex_.Get(), 0, D3D11_MAP_READ, 0,
                             &mapped))) {
      return false;
    }

    rgba_frame.resize(static_cast<size_t>(width) * height * 4);
    const auto* src_bytes = static_cast<const uint8_t*>(mapped.pData);
    for (uint32_t y = 0; y < height; ++y) {
      const uint8_t* src_row = src_bytes + static_cast<size_t>(y) * mapped.RowPitch;
      uint8_t* dst_row = rgba_frame.data() + static_cast<size_t>(y) * width * 4;
      for (uint32_t x = 0; x < width; ++x) {
        const size_t i = static_cast<size_t>(x) * 4;
        dst_row[i + 0] = src_row[i + 2];  // R <- B
        dst_row[i + 1] = src_row[i + 1];  // G <- G
        dst_row[i + 2] = src_row[i + 0];  // B <- R
        dst_row[i + 3] = 255;             // Opaque A
      }
    }
    d3d_ctx_->Unmap(staging_tex_.Get(), 0);
  }

  {
    std::lock_guard<std::mutex> buf_lock(buffer_mutex_);
    rgba_front_.swap(rgba_frame);
    buf_width_ = width;
    buf_height_ = height;
  }
  frames_transferred_.fetch_add(1);
  if (texture_registrar_ && texture_id_ >= 0) {
    texture_registrar_->MarkTextureFrameAvailable(texture_id_);
  }
  return true;
}

void MfMediaEnginePlugin::FrameLoop() {
  while (alive_.load()) {
    const bool need_force = force_render_.load();
    const int seek_ticks = seek_repaint_countdown_.load();
    const bool is_playing = playing_.load();
    if (need_force || seek_ticks > 0 || is_playing) {
      const bool transferred = TransferVideoFrame(need_force || seek_ticks > 0);
      if (transferred && need_force) {
        force_render_.store(false);
        EmitSnapshotToDart();
      }
      if (seek_ticks > 0) {
        seek_repaint_countdown_.fetch_sub(1);
        if (transferred) {
          if (repause_after_seek_.exchange(false)) {
            std::lock_guard<std::mutex> lock(engine_mutex_);
            if (media_engine_) {
              media_engine_->Pause();
              if (restore_unmute_after_seek_.exchange(false)) {
                media_engine_->SetMuted(FALSE);
              }
            }
            playing_.store(false);
          }
          EmitSnapshotToDart();
        }
      }
    }
    std::unique_lock<std::mutex> lk(loop_mutex_);
    loop_cv_.wait_for(
        lk,
        std::chrono::milliseconds((is_playing || seek_ticks > 0) ? 33 : 40),
        [this]() {
          return !alive_.load() || force_render_.load() ||
                 seek_repaint_countdown_.load() > 0;
        });
  }
}

void MfMediaEnginePlugin::OnMediaEngineEvent(DWORD event, DWORD_PTR param1,
                                             DWORD /*param2*/) {
  last_event_.store(event);
  {
    std::lock_guard<std::mutex> lock(events_mutex_);
    recent_events_.push_back(static_cast<int64_t>(event));
    if (recent_events_.size() > 24) {
      recent_events_.erase(recent_events_.begin());
    }
  }
  switch (event) {
    case MF_MEDIA_ENGINE_EVENT_PLAYING:
      playing_.store(true);
      force_render_.store(true);
      loop_cv_.notify_all();
      break;
    case MF_MEDIA_ENGINE_EVENT_PAUSE:
    case MF_MEDIA_ENGINE_EVENT_ENDED:
      playing_.store(false);
      break;
    case MF_MEDIA_ENGINE_EVENT_LOADEDDATA:
    case MF_MEDIA_ENGINE_EVENT_CANPLAY:
    case MF_MEDIA_ENGINE_EVENT_CANPLAYTHROUGH:
      seek_repaint_countdown_.store(8);
      loop_cv_.notify_all();
      break;
    case MF_MEDIA_ENGINE_EVENT_SEEKED:
      seek_event_count_.fetch_add(1);
      // After SEEKED fires, transfer decoded target frame(s) and repause if
      // this seek temporarily nudged a paused frame-server clock.
      seek_repaint_countdown_.store(12);
      force_render_.store(true);
      loop_cv_.notify_all();
      break;
    case MF_MEDIA_ENGINE_EVENT_TIMEUPDATE:
      if (playing_.load()) {
        force_render_.store(true);
        loop_cv_.notify_all();
      }
      break;
    case MF_MEDIA_ENGINE_EVENT_ERROR: {
      std::lock_guard<std::mutex> lock(error_mutex_);
      std::ostringstream oss;
      oss << "MF_MEDIA_ENGINE_EVENT_ERROR code=" << param1;
      last_error_ = oss.str();
      break;
    }
    default:
      break;
  }
  EmitSnapshotToDart();
}

flutter::EncodableMap MfMediaEnginePlugin::BuildSnapshotMap() {
  double pos_sec = 0.0;
  double dur_sec = 0.0;
  double rate = 1.0;
  bool is_playing = playing_.load();
  bool is_seeking = false;
  int64_t ready_state = 0;

  {
    std::lock_guard<std::mutex> lock(engine_mutex_);
    if (media_engine_) {
      pos_sec = media_engine_->GetCurrentTime();
      dur_sec = media_engine_->GetDuration();
      rate = media_engine_->GetPlaybackRate();
      is_playing = (media_engine_->IsPaused() == FALSE);
      is_seeking = (media_engine_->IsSeeking() == TRUE);
      ready_state = static_cast<int64_t>(media_engine_->GetReadyState());
      playing_.store(is_playing);
    }
  }
  int64_t pos_ms =
      std::isfinite(pos_sec) && pos_sec > 0.0 ? static_cast<int64_t>(pos_sec * 1000.0) : 0;
  int64_t dur_ms =
      std::isfinite(dur_sec) && dur_sec > 0.0 ? static_cast<int64_t>(dur_sec * 1000.0) : 0;

  std::string err_copy;
  {
    std::lock_guard<std::mutex> lock(error_mutex_);
    err_copy = last_error_;
  }

  std::vector<int64_t> ev_copy;
  {
    std::lock_guard<std::mutex> lock(events_mutex_);
    ev_copy = recent_events_;
  }
  flutter::EncodableList ev_list;
  for (int64_t ev : ev_copy) {
    ev_list.emplace_back(ev);
  }

  return flutter::EncodableMap{
      {flutter::EncodableValue("positionMs"), flutter::EncodableValue(pos_ms)},
      {flutter::EncodableValue("nativePosMs"), flutter::EncodableValue(pos_ms)},
      {flutter::EncodableValue("durationMs"), flutter::EncodableValue(dur_ms)},
      {flutter::EncodableValue("isPlaying"), flutter::EncodableValue(is_playing)},
      {flutter::EncodableValue("rate"), flutter::EncodableValue(rate)},
      {flutter::EncodableValue("videoWidth"),
       flutter::EncodableValue(static_cast<int64_t>(video_width_.load()))},
      {flutter::EncodableValue("videoHeight"),
       flutter::EncodableValue(static_cast<int64_t>(video_height_.load()))},
      {flutter::EncodableValue("framesTransferred"),
       flutter::EncodableValue(frames_transferred_.load())},
      {flutter::EncodableValue("isSeeking"),
       flutter::EncodableValue(is_seeking)},
      {flutter::EncodableValue("readyState"),
       flutter::EncodableValue(ready_state)},
      {flutter::EncodableValue("lastEvent"),
       flutter::EncodableValue(static_cast<int64_t>(last_event_.load()))},
      {flutter::EncodableValue("seekEventCount"),
       flutter::EncodableValue(seek_event_count_.load())},
      {flutter::EncodableValue("recentEvents"),
       flutter::EncodableValue(ev_list)},
      {flutter::EncodableValue("lastTickHr"),
       flutter::EncodableValue(static_cast<int64_t>(last_tick_hr_.load()))},
      {flutter::EncodableValue("lastXferHr"),
       flutter::EncodableValue(static_cast<int64_t>(last_xfer_hr_.load()))},
      {flutter::EncodableValue("errorMessage"), flutter::EncodableValue(err_copy)},
  };
}

void MfMediaEnginePlugin::EmitSnapshotToDart() {
  if (!alive_.load() || !ui_poster_) return;
  ui_poster_([this]() {
    if (!alive_.load() || !channel_) return;
    channel_->InvokeMethod(
        "onEvent",
        std::make_unique<flutter::EncodableValue>(BuildSnapshotMap()));
  });
}

void MfMediaEnginePlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto& method = call.method_name();
  if (method == "initialize") {
    std::string err;
    if (!InitializeEngine(&err)) {
      result->Error("mf_init_failed", err);
      return;
    }
    result->Success(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("textureId"),
         flutter::EncodableValue(texture_id_)},
    }));
    return;
  }

  if (method == "open") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args) {
      result->Error("bad_args", "Expected map arguments");
      return;
    }
    auto uri_it = args->find(flutter::EncodableValue("uri"));
    if (uri_it == args->end() || !std::holds_alternative<std::string>(uri_it->second)) {
      result->Error("bad_args", "Missing uri");
      return;
    }
    int64_t init_pos_ms = 0;
    auto pos_it = args->find(flutter::EncodableValue("initialPositionMs"));
    if (pos_it != args->end() && std::holds_alternative<int64_t>(pos_it->second)) {
      init_pos_ms = std::get<int64_t>(pos_it->second);
    } else if (pos_it != args->end() && std::holds_alternative<int32_t>(pos_it->second)) {
      init_pos_ms = std::get<int32_t>(pos_it->second);
    }

    {
      std::lock_guard<std::mutex> lock(error_mutex_);
      last_error_.clear();
    }

    std::wstring url = NormalizeToMediaUrl(std::get<std::string>(uri_it->second));
    BSTR bstr = SysAllocString(url.c_str());
    HRESULT hr = E_FAIL;
    {
      std::lock_guard<std::mutex> lock(engine_mutex_);
      if (media_engine_) {
        hr = media_engine_->SetSource(bstr);
        if (SUCCEEDED(hr)) {
          media_engine_->Load();
          if (init_pos_ms > 0) {
            media_engine_->SetCurrentTime(static_cast<double>(init_pos_ms) / 1000.0);
          }
        }
      }
    }
    SysFreeString(bstr);
    if (FAILED(hr)) {
      result->Error("mf_open_failed", FormatHr("SetSource", hr));
      return;
    }
    force_render_.store(true);
    loop_cv_.notify_all();
    result->Success();
    return;
  }

  if (method == "play") {
    HRESULT hr = E_FAIL;
    {
      std::lock_guard<std::mutex> lock(engine_mutex_);
      if (media_engine_) hr = media_engine_->Play();
    }
    if (FAILED(hr)) {
      result->Error("mf_play_failed", FormatHr("Play", hr));
      return;
    }
    playing_.store(true);
    force_render_.store(true);
    loop_cv_.notify_all();
    result->Success();
    return;
  }

  if (method == "pause") {
    HRESULT hr = E_FAIL;
    {
      std::lock_guard<std::mutex> lock(engine_mutex_);
      if (media_engine_) hr = media_engine_->Pause();
    }
    if (FAILED(hr)) {
      result->Error("mf_pause_failed", FormatHr("Pause", hr));
      return;
    }
    playing_.store(false);
    result->Success();
    return;
  }

  if (method == "seek") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args) {
      result->Error("bad_args", "Expected map arguments");
      return;
    }
    double target_sec = 0.0;
    auto pos_it = args->find(flutter::EncodableValue("positionMs"));
    if (pos_it != args->end()) {
      if (std::holds_alternative<int64_t>(pos_it->second)) {
        target_sec = static_cast<double>(std::get<int64_t>(pos_it->second)) / 1000.0;
      } else if (std::holds_alternative<int32_t>(pos_it->second)) {
        target_sec = static_cast<double>(std::get<int32_t>(pos_it->second)) / 1000.0;
      }
    }
    HRESULT hr = E_FAIL;
    {
      std::lock_guard<std::mutex> lock(engine_mutex_);
      if (media_engine_) {
        const bool was_paused = (media_engine_->IsPaused() == TRUE);
        hr = media_engine_->SetCurrentTime(target_sec);
        if (SUCCEEDED(hr) && was_paused) {
          // On Windows IMFMediaEngine frame-server mode, a paused clock can
          // leave SetCurrentTime stuck in IsSeeking()==TRUE indefinitely.
          // Briefly mute & nudge Play() until SEEKED renders the target frame.
          const bool was_muted = (media_engine_->GetMuted() == TRUE);
          restore_unmute_after_seek_.store(!was_muted);
          repause_after_seek_.store(true);
          media_engine_->SetMuted(TRUE);
          media_engine_->Play();
        }
      }
    }
    if (FAILED(hr)) {
      result->Error("mf_seek_failed", FormatHr("SetCurrentTime", hr));
      return;
    }
    loop_cv_.notify_all();
    result->Success();
    return;
  }

  if (method == "setRate") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    double rate = 1.0;
    if (args) {
      auto it = args->find(flutter::EncodableValue("rate"));
      if (it != args->end() && std::holds_alternative<double>(it->second)) {
        rate = std::get<double>(it->second);
      }
    }
    HRESULT hr = E_FAIL;
    {
      std::lock_guard<std::mutex> lock(engine_mutex_);
      if (media_engine_) {
        hr = media_engine_->SetDefaultPlaybackRate(rate);
        if (SUCCEEDED(hr)) {
          hr = media_engine_->SetPlaybackRate(rate);
        }
      }
    }
    if (FAILED(hr)) {
      result->Error("mf_rate_failed", FormatHr("SetPlaybackRate", hr));
      return;
    }
    result->Success();
    return;
  }

  if (method == "getState") {
    result->Success(flutter::EncodableValue(BuildSnapshotMap()));
    return;
  }

  if (method == "dispose") {
    ShutdownEngine();
    result->Success();
    return;
  }

  result->NotImplemented();
}
