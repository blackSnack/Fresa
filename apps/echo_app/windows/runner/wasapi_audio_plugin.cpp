#include "wasapi_audio_plugin.h"

#include <windows.h>
#include <initguid.h>
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <functiondiscoverykeys_devpkey.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <utility>
#include <vector>

namespace {

template <typename T>
class ComScopedPtr {
 public:
  ComScopedPtr() = default;
  ~ComScopedPtr() { Reset(); }
  ComScopedPtr(const ComScopedPtr&) = delete;
  ComScopedPtr& operator=(const ComScopedPtr&) = delete;

  T** Put() {
    Reset();
    return &ptr_;
  }
  T* Get() const { return ptr_; }
  T* operator->() const { return ptr_; }
  explicit operator bool() const { return ptr_ != nullptr; }

  void Reset() {
    if (ptr_ != nullptr) {
      ptr_->Release();
      ptr_ = nullptr;
    }
  }

 private:
  T* ptr_ = nullptr;
};

struct WasapiEndpointRecord {
  std::string id;
  std::string name;
  bool is_input = false;
  bool is_bluetooth = false;
  bool is_hands_free = false;
  bool is_default = false;
};

std::string WideToUtf8(const wchar_t* wide) {
  if (wide == nullptr || wide[0] == L'\0') return std::string();
  const int size =
      WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0, nullptr, nullptr);
  if (size <= 1) return std::string();
  std::string out(static_cast<size_t>(size - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide, -1, &out[0], size, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int size = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (size <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(size), L'\0');
  MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), &out[0], size);
  return out;
}

std::string ToLowerAscii(std::string text) {
  std::transform(text.begin(), text.end(), text.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return text;
}

bool ContainsAny(const std::string& haystack,
                 const std::vector<const char*>& needles) {
  for (const char* needle : needles) {
    if (haystack.find(needle) != std::string::npos) return true;
  }
  return false;
}

bool DetectHandsFree(const std::string& name) {
  const auto lower = ToLowerAscii(name);
  return ContainsAny(
      lower, {"hands-free", "handsfree", "ag audio", "headset ag", "hfp", "sco"});
}

bool DetectBluetooth(const std::string& name) {
  const auto lower = ToLowerAscii(name);
  return ContainsAny(
      lower, {"bluetooth", "a2dp", "airpods", "buds", "stereo", "hands-free", "hfp"});
}

std::string FormatHresult(HRESULT hr) {
  char buf[32];
  std::snprintf(buf, sizeof(buf), "0x%08lX", static_cast<unsigned long>(hr));
  return std::string(buf);
}

std::string DescribeCaptureFailure(HRESULT hr) {
  if (hr == AUDCLNT_E_DEVICE_INVALIDATED ||
      hr == AUDCLNT_E_RESOURCES_INVALIDATED ||
      hr == AUDCLNT_E_ENDPOINT_CREATE_FAILED) {
    return "Microphone input device disconnected (AUDCLNT_E_DEVICE_INVALIDATED)";
  }
  if (hr == AUDCLNT_E_SERVICE_NOT_RUNNING) {
    return "Windows audio service stopped (AUDCLNT_E_SERVICE_NOT_RUNNING)";
  }
  return "WASAPI microphone capture failed (" + FormatHresult(hr) + ")";
}

std::string GetDefaultDeviceId(IMMDeviceEnumerator* enumerator, EDataFlow flow) {
  ComScopedPtr<IMMDevice> def_device;
  if (FAILED(enumerator->GetDefaultAudioEndpoint(flow, eMultimedia, def_device.Put())) ||
      !def_device) {
    return std::string();
  }
  LPWSTR raw_id = nullptr;
  if (FAILED(def_device->GetId(&raw_id)) || raw_id == nullptr) {
    return std::string();
  }
  std::string id = WideToUtf8(raw_id);
  CoTaskMemFree(raw_id);
  return id;
}

bool EnumerateWasapiEndpoints(std::vector<WasapiEndpointRecord>* out_devices,
                              std::string* out_error) {
  out_devices->clear();
  const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const bool should_uninit = (co_hr == S_OK || co_hr == S_FALSE);

  ComScopedPtr<IMMDeviceEnumerator> enumerator;
  const HRESULT enum_hr = CoCreateInstance(
      __uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
      __uuidof(IMMDeviceEnumerator),
      reinterpret_cast<void**>(enumerator.Put()));
  if (FAILED(enum_hr) || !enumerator) {
    if (out_error != nullptr) {
      *out_error = "Failed to initialize MMDeviceEnumerator (" +
                   FormatHresult(enum_hr) + ")";
    }
    if (should_uninit) CoUninitialize();
    return false;
  }

  for (const auto flow : {eCapture, eRender}) {
    const bool is_input = (flow == eCapture);
    const std::string default_id = GetDefaultDeviceId(enumerator.Get(), flow);
    ComScopedPtr<IMMDeviceCollection> collection;
    const HRESULT col_hr = enumerator->EnumAudioEndpoints(
        flow, DEVICE_STATE_ACTIVE, collection.Put());
    if (FAILED(col_hr) || !collection) {
      if (out_error != nullptr) {
        *out_error = "Failed to enumerate WASAPI endpoints (" +
                     FormatHresult(col_hr) + ")";
      }
      if (should_uninit) CoUninitialize();
      return false;
    }

    UINT count = 0;
    if (FAILED(collection->GetCount(&count))) continue;
    for (UINT i = 0; i < count; ++i) {
      ComScopedPtr<IMMDevice> dev;
      if (FAILED(collection->Item(i, dev.Put())) || !dev) continue;

      LPWSTR raw_id = nullptr;
      if (FAILED(dev->GetId(&raw_id)) || raw_id == nullptr) continue;
      const std::string id = WideToUtf8(raw_id);
      CoTaskMemFree(raw_id);

      std::string friendly = is_input ? "Default Microphone" : "Default Output";
      ComScopedPtr<IPropertyStore> props;
      if (SUCCEEDED(dev->OpenPropertyStore(STGM_READ, props.Put())) && props) {
        PROPVARIANT var_name;
        PropVariantInit(&var_name);
        if (SUCCEEDED(props->GetValue(PKEY_Device_FriendlyName, &var_name)) &&
            var_name.vt == VT_LPWSTR && var_name.pwszVal != nullptr) {
          friendly = WideToUtf8(var_name.pwszVal);
        }
        PropVariantClear(&var_name);
      }

      WasapiEndpointRecord rec;
      rec.id = id;
      rec.name = friendly;
      rec.is_input = is_input;
      rec.is_hands_free = DetectHandsFree(friendly);
      rec.is_bluetooth = DetectBluetooth(friendly);
      rec.is_default = (id == default_id);
      out_devices->push_back(std::move(rec));
    }
  }

  if (should_uninit) CoUninitialize();
  return true;
}

const WasapiEndpointRecord* FindExplicitEndpoint(
    const std::vector<WasapiEndpointRecord>& all,
    bool is_input,
    const std::string& preferred_id,
    const std::string& preferred_name) {
  if (!preferred_id.empty()) {
    for (const auto& d : all) {
      if (d.is_input == is_input && d.id == preferred_id) return &d;
    }
  }
  if (!preferred_name.empty()) {
    const std::string target = ToLowerAscii(preferred_name);
    for (const auto& d : all) {
      if (d.is_input != is_input) continue;
      const std::string candidate = ToLowerAscii(d.name);
      if (candidate == target) return &d;
    }
    for (const auto& d : all) {
      if (d.is_input != is_input) continue;
      const std::string candidate = ToLowerAscii(d.name);
      if (candidate.find(target) != std::string::npos ||
          target.find(candidate) != std::string::npos) {
        return &d;
      }
    }
  }
  return nullptr;
}

const WasapiEndpointRecord* ResolveEndpoint(
    const std::vector<WasapiEndpointRecord>& all,
    bool is_input,
    const std::string& preferred_id,
    const std::string& preferred_name,
    bool avoid_hfp) {
  const auto* explicit_match =
      FindExplicitEndpoint(all, is_input, preferred_id, preferred_name);
  if (explicit_match != nullptr) return explicit_match;

  if (avoid_hfp) {
    for (const auto& d : all) {
      if (d.is_input == is_input && !d.is_hands_free && d.is_default) return &d;
    }
    for (const auto& d : all) {
      if (d.is_input == is_input && !d.is_hands_free) return &d;
    }
  }
  for (const auto& d : all) {
    if (d.is_input == is_input && d.is_default) return &d;
  }
  for (const auto& d : all) {
    if (d.is_input == is_input) return &d;
  }
  return nullptr;
}

flutter::EncodableMap BuildRouteMap(
    const std::vector<WasapiEndpointRecord>& devices,
    const std::string& preferred_input_id,
    const std::string& preferred_input_name,
    const std::string& preferred_output_id,
    const std::string& preferred_output_name,
    const std::string& requested_mode,
    bool avoid_hfp) {
  const auto* in_dev = ResolveEndpoint(
      devices, true, preferred_input_id, preferred_input_name, avoid_hfp);
  const auto* out_dev = ResolveEndpoint(
      devices, false, preferred_output_id, preferred_output_name, false);
  const bool in_hfp = (in_dev != nullptr && in_dev->is_hands_free);
  const bool out_bt = (out_dev != nullptr && out_dev->is_bluetooth);

  flutter::EncodableMap map;
  map[flutter::EncodableValue("mode")] =
      flutter::EncodableValue(in_hfp ? "handsFreeCall" : requested_mode);
  map[flutter::EncodableValue("isHfpProtected")] =
      flutter::EncodableValue(!in_hfp);
  map[flutter::EncodableValue("isBluetoothOutput")] =
      flutter::EncodableValue(out_bt);
  map[flutter::EncodableValue("inputDeviceId")] =
      flutter::EncodableValue(in_dev ? in_dev->id : "builtin_mic");
  map[flutter::EncodableValue("inputDeviceName")] =
      flutter::EncodableValue(in_dev ? in_dev->name : "System Default Microphone");
  map[flutter::EncodableValue("outputDeviceId")] =
      flutter::EncodableValue(out_dev ? out_dev->id : "default_out");
  map[flutter::EncodableValue("outputDeviceName")] =
      flutter::EncodableValue(out_dev ? out_dev->name : "System Default Output");
  map[flutter::EncodableValue("hasHfpWarning")] =
      flutter::EncodableValue(in_hfp);
  return map;
}

std::string ReadOptionalStringArg(const flutter::EncodableValue* args,
                                  const char* key) {
  if (args == nullptr) return std::string();
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return std::string();
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return std::string();
  const auto* str = std::get_if<std::string>(&it->second);
  return str != nullptr ? *str : std::string();
}

bool OpenCaptureEndpoint(IMMDeviceEnumerator* enumerator,
                         const std::string& requested_id,
                         const std::string& requested_name,
                         IMMDevice** out_device,
                         std::string* out_active_id) {
  std::vector<WasapiEndpointRecord> devices;
  std::string enum_err;
  const bool have_devices = EnumerateWasapiEndpoints(&devices, &enum_err);

  if ((!requested_id.empty() && requested_id != "builtin_mic") ||
      !requested_name.empty()) {
    if (!requested_id.empty() && requested_id != "builtin_mic") {
      const std::wstring wid = Utf8ToWide(requested_id);
      if (!wid.empty() &&
          SUCCEEDED(enumerator->GetDevice(wid.c_str(), out_device)) &&
          *out_device != nullptr) {
        if (out_active_id != nullptr) *out_active_id = requested_id;
        return true;
      }
    }
    if (have_devices) {
      const auto* by_name =
          FindExplicitEndpoint(devices, true, requested_id, requested_name);
      if (by_name != nullptr) {
        const std::wstring wid = Utf8ToWide(by_name->id);
        if (!wid.empty() &&
            SUCCEEDED(enumerator->GetDevice(wid.c_str(), out_device)) &&
            *out_device != nullptr) {
          if (out_active_id != nullptr) *out_active_id = by_name->id;
          return true;
        }
      }
    }
    return false;
  }

  // Prefer Windows' actual default capture device unless it is a Bluetooth
  // Hands-Free (HFP) endpoint that would degrade playback quality.
  if (have_devices) {
    const WasapiEndpointRecord* default_in = nullptr;
    for (const auto& d : devices) {
      if (d.is_input && d.is_default) {
        default_in = &d;
        break;
      }
    }
    if (default_in != nullptr && !default_in->is_hands_free) {
      const std::wstring wid = Utf8ToWide(default_in->id);
      if (!wid.empty() &&
          SUCCEEDED(enumerator->GetDevice(wid.c_str(), out_device)) &&
          *out_device != nullptr) {
        if (out_active_id != nullptr) *out_active_id = default_in->id;
        return true;
      }
    }

    const auto* safe = ResolveEndpoint(devices, true, "", "", true);
    if (safe != nullptr) {
      const std::wstring wid = Utf8ToWide(safe->id);
      if (!wid.empty() &&
          SUCCEEDED(enumerator->GetDevice(wid.c_str(), out_device)) &&
          *out_device != nullptr) {
        if (out_active_id != nullptr) *out_active_id = safe->id;
        return true;
      }
    }
  }
  if (SUCCEEDED(
          enumerator->GetDefaultAudioEndpoint(eCapture, eMultimedia, out_device)) &&
      *out_device != nullptr) {
    LPWSTR raw_id = nullptr;
    if (SUCCEEDED((*out_device)->GetId(&raw_id)) && raw_id != nullptr) {
      if (out_active_id != nullptr) *out_active_id = WideToUtf8(raw_id);
      CoTaskMemFree(raw_id);
    }
    return true;
  }
  return false;
}

class EchoDeviceNotificationClient final : public IMMNotificationClient {
 public:
  using EventCallback = std::function<void(const std::string& kind,
                                           const std::string& route_reason,
                                           const std::string& code,
                                           const std::string& device_id,
                                           const std::string& message)>;

  explicit EchoDeviceNotificationClient(EventCallback callback)
      : callback_(std::move(callback)) {}

  ULONG STDMETHODCALLTYPE AddRef() override {
    return InterlockedIncrement(&ref_count_);
  }

  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG count = InterlockedDecrement(&ref_count_);
    if (count == 0) delete this;
    return count;
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
    if (ppv == nullptr) return E_POINTER;
    if (riid == __uuidof(IUnknown) || riid == __uuidof(IMMNotificationClient)) {
      *ppv = static_cast<IMMNotificationClient*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR pwstrDeviceId,
                                                 DWORD dwNewState) override {
    const std::string id = WideToUtf8(pwstrDeviceId);
    if (dwNewState != DEVICE_STATE_ACTIVE) {
      callback_("routeChanged", "oldDeviceUnavailable", "", id,
                "Audio device disconnected");
    } else {
      callback_("routeChanged", "newDeviceAvailable", "", id,
                "Audio device connected");
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR pwstrDeviceId) override {
    callback_("routeChanged", "newDeviceAvailable", "",
              WideToUtf8(pwstrDeviceId), "Audio device added");
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR pwstrDeviceId) override {
    callback_("routeChanged", "oldDeviceUnavailable", "",
              WideToUtf8(pwstrDeviceId), "Audio device removed");
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(
      EDataFlow flow, ERole role, LPCWSTR pwstrDefaultDeviceId) override {
    if (role != eMultimedia) return S_OK;
    callback_("routeChanged", "configurationChanged", "",
              WideToUtf8(pwstrDefaultDeviceId),
              flow == eCapture ? "Default microphone changed"
                               : "Default output device changed");
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE
  OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override {
    return S_OK;
  }

 private:
  LONG ref_count_ = 1;
  EventCallback callback_;
};

int16_t FloatToInt16(float v) {
  if (v > 1.0f) v = 1.0f;
  if (v < -1.0f) v = -1.0f;
  return static_cast<int16_t>(std::lrintf(v * 32767.0f));
}

void AppendResampledTo16kMono(const BYTE* data,
                              UINT32 num_frames,
                              const WAVEFORMATEX* fmt,
                              bool is_float,
                              std::vector<int16_t>* out) {
  if (num_frames == 0 || fmt == nullptr || fmt->nChannels == 0) return;
  const UINT32 ch = fmt->nChannels;
  const UINT32 rate = fmt->nSamplesPerSec == 0 ? 16000 : fmt->nSamplesPerSec;

  if (rate == 16000 && ch == 1 && !is_float && fmt->wBitsPerSample == 16) {
    const auto* pcm = reinterpret_cast<const int16_t*>(data);
    out->insert(out->end(), pcm, pcm + num_frames);
    return;
  }

  std::vector<float> mono(num_frames, 0.0f);
  if (is_float && fmt->wBitsPerSample == 32) {
    const auto* samples = reinterpret_cast<const float*>(data);
    for (UINT32 f = 0; f < num_frames; ++f) {
      float sum = 0.0f;
      for (UINT32 c = 0; c < ch; ++c) sum += samples[f * ch + c];
      mono[f] = sum / static_cast<float>(ch);
    }
  } else if (!is_float && fmt->wBitsPerSample == 16) {
    const auto* samples = reinterpret_cast<const int16_t*>(data);
    for (UINT32 f = 0; f < num_frames; ++f) {
      float sum = 0.0f;
      for (UINT32 c = 0; c < ch; ++c) {
        sum += static_cast<float>(samples[f * ch + c]) / 32768.0f;
      }
      mono[f] = sum / static_cast<float>(ch);
    }
  } else if (!is_float && fmt->wBitsPerSample == 24) {
    for (UINT32 f = 0; f < num_frames; ++f) {
      float sum = 0.0f;
      for (UINT32 c = 0; c < ch; ++c) {
        const size_t offset = (static_cast<size_t>(f) * ch + c) * 3;
        int32_t sample = (static_cast<int32_t>(data[offset])) |
                         (static_cast<int32_t>(data[offset + 1]) << 8) |
                         (static_cast<int32_t>(data[offset + 2]) << 16);
        if ((sample & 0x800000) != 0) sample |= ~0xFFFFFF;
        sum += static_cast<float>(sample) / 8388608.0f;
      }
      mono[f] = sum / static_cast<float>(ch);
    }
  } else if (!is_float && fmt->wBitsPerSample == 32) {
    const auto* samples = reinterpret_cast<const int32_t*>(data);
    for (UINT32 f = 0; f < num_frames; ++f) {
      float sum = 0.0f;
      for (UINT32 c = 0; c < ch; ++c) {
        sum += static_cast<float>(
            static_cast<double>(samples[f * ch + c]) / 2147483648.0);
      }
      mono[f] = sum / static_cast<float>(ch);
    }
  } else {
    return;
  }

  if (rate == 16000) {
    for (float s : mono) out->push_back(FloatToInt16(s));
    return;
  }

  const double ratio = static_cast<double>(rate) / 16000.0;
  const size_t out_frames = static_cast<size_t>(
      std::max(1.0, static_cast<double>(num_frames) / ratio));
  for (size_t i = 0; i < out_frames; ++i) {
    const double src_pos = static_cast<double>(i) * ratio;
    const size_t idx = static_cast<size_t>(src_pos);
    const size_t next = std::min(idx + 1, static_cast<size_t>(num_frames - 1));
    const double frac = src_pos - static_cast<double>(idx);
    const float interpolated = static_cast<float>(
        mono[idx] * (1.0 - frac) + mono[next] * frac);
    out->push_back(FloatToInt16(interpolated));
  }
}

bool IsFloatFormat(const WAVEFORMATEX* fmt) {
  if (fmt == nullptr) return false;
  if (fmt->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) return true;
  if (fmt->wFormatTag == WAVE_FORMAT_EXTENSIBLE && fmt->cbSize >= 22) {
    const auto* ext = reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(fmt);
    return IsEqualGUID(ext->SubFormat, KSDATAFORMAT_SUBTYPE_IEEE_FLOAT);
  }
  return false;
}

std::vector<uint8_t> EncodeInt16LittleEndian(
    const std::vector<int16_t>& samples) {
  std::vector<uint8_t> bytes(samples.size() * 2);
  if (!samples.empty()) {
    std::memcpy(bytes.data(), samples.data(), bytes.size());
  }
  return bytes;
}

}  // namespace

WasapiAudioPlugin::WasapiAudioPlugin(flutter::BinaryMessenger* messenger,
                                     UiTaskPoster ui_task_poster)
    : notify_state_(std::make_shared<NotificationState>()) {
  notify_state_->ui_task_poster = std::move(ui_task_poster);
  session_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "app.echospeak/audio_session",
          &flutter::StandardMethodCodec::GetInstance());
  session_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleSessionMethodCall(call, std::move(result));
  });

  recorder_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "app.echospeak/shadow_recorder",
          &flutter::StandardMethodCodec::GetInstance());
  recorder_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleRecorderMethodCall(call, std::move(result));
      });

  {
    std::lock_guard<std::mutex> lock(notify_state_->mutex);
    notify_state_->session_channel = session_channel_.get();
    notify_state_->recorder_channel = recorder_channel_.get();
  }
  RegisterDeviceNotifications();
}

WasapiAudioPlugin::~WasapiAudioPlugin() {
  {
    std::lock_guard<std::mutex> lock(notify_state_->mutex);
    notify_state_->alive = false;
    notify_state_->capturing = false;
    notify_state_->active_capture_device_id.clear();
    notify_state_->session_channel = nullptr;
    notify_state_->recorder_channel = nullptr;
  }
  UnregisterDeviceNotifications();
  StopCapture();
  if (recorder_channel_) {
    recorder_channel_->SetMethodCallHandler(nullptr);
  }
  if (session_channel_) {
    session_channel_->SetMethodCallHandler(nullptr);
  }
  if (notify_com_initialized_) {
    CoUninitialize();
    notify_com_initialized_ = false;
  }
}

void WasapiAudioPlugin::RegisterDeviceNotifications() {
  const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  if (co_hr == S_OK || co_hr == S_FALSE) {
    notify_com_initialized_ = true;
  } else if (co_hr != RPC_E_CHANGED_MODE) {
    return;
  }
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                              __uuidof(IMMDeviceEnumerator),
                              reinterpret_cast<void**>(&notify_enumerator_))) ||
      notify_enumerator_ == nullptr) {
    notify_enumerator_ = nullptr;
    return;
  }
  auto state = notify_state_;
  auto* client = new EchoDeviceNotificationClient(
      [state](const std::string& kind, const std::string& route_reason,
              const std::string& code, const std::string& device_id,
              const std::string& message) {
        bool is_active_capture = false;
        {
          std::lock_guard<std::mutex> lock(state->mutex);
          if (!state->alive) return;
          is_active_capture = state->capturing && !device_id.empty() &&
                              device_id == state->active_capture_device_id;
          if (route_reason == "oldDeviceUnavailable" && is_active_capture) {
            state->capture_error = message;
            state->capture_disconnected = true;
            state->capturing = false;
          }
        }
        if (route_reason == "oldDeviceUnavailable" && is_active_capture) {
          PostRecorderDisconnect(state, message);
          PostSessionEvent(state, "captureDeviceDisconnected", route_reason,
                           "AUDIO_DEVICE_DISCONNECTED", message);
          return;
        }
        PostSessionEvent(state, kind, route_reason, code, message);
      });
  if (FAILED(notify_enumerator_->RegisterEndpointNotificationCallback(client))) {
    client->Release();
    notify_enumerator_->Release();
    notify_enumerator_ = nullptr;
    return;
  }
  notify_client_ = client;
}

void WasapiAudioPlugin::UnregisterDeviceNotifications() {
  if (notify_enumerator_ != nullptr && notify_client_ != nullptr) {
    notify_enumerator_->UnregisterEndpointNotificationCallback(notify_client_);
  }
  if (notify_client_ != nullptr) {
    notify_client_->Release();
    notify_client_ = nullptr;
  }
  if (notify_enumerator_ != nullptr) {
    notify_enumerator_->Release();
    notify_enumerator_ = nullptr;
  }
}

void WasapiAudioPlugin::PostSessionEvent(
    const std::shared_ptr<NotificationState>& state,
    const std::string& kind,
    const std::string& route_reason,
    const std::string& code,
    const std::string& message) {
  UiTaskPoster poster;
  {
    std::lock_guard<std::mutex> lock(state->mutex);
    if (!state->alive) return;
    poster = state->ui_task_poster;
  }
  if (!poster) return;
  poster([state, kind, route_reason, code, message]() {
    flutter::MethodChannel<flutter::EncodableValue>* channel = nullptr;
    {
      std::lock_guard<std::mutex> lock(state->mutex);
      if (!state->alive || state->session_channel == nullptr) return;
      channel = state->session_channel;
    }
    flutter::EncodableMap payload;
    payload[flutter::EncodableValue("kind")] = flutter::EncodableValue(kind);
    if (!route_reason.empty()) {
      payload[flutter::EncodableValue("routeReason")] =
          flutter::EncodableValue(route_reason);
    }
    if (!code.empty()) {
      payload[flutter::EncodableValue("code")] = flutter::EncodableValue(code);
    }
    if (!message.empty()) {
      payload[flutter::EncodableValue("message")] =
          flutter::EncodableValue(message);
    }
    channel->InvokeMethod(
        "onAudioSessionEvent",
        std::make_unique<flutter::EncodableValue>(std::move(payload)));
  });
}

void WasapiAudioPlugin::PostRecorderDisconnect(
    const std::shared_ptr<NotificationState>& state,
    const std::string& message) {
  UiTaskPoster poster;
  {
    std::lock_guard<std::mutex> lock(state->mutex);
    if (!state->alive) return;
    poster = state->ui_task_poster;
  }
  if (!poster) return;
  poster([state, message]() {
    flutter::MethodChannel<flutter::EncodableValue>* channel = nullptr;
    {
      std::lock_guard<std::mutex> lock(state->mutex);
      if (!state->alive || state->recorder_channel == nullptr) return;
      channel = state->recorder_channel;
    }
    flutter::EncodableMap payload;
    payload[flutter::EncodableValue("kind")] =
        flutter::EncodableValue("captureDisconnected");
    payload[flutter::EncodableValue("message")] =
        flutter::EncodableValue(message);
    channel->InvokeMethod(
        "onRecorderEvent",
        std::make_unique<flutter::EncodableValue>(std::move(payload)));
  });
}

void WasapiAudioPlugin::SetCaptureDisconnectedError(
    const std::string& message) {
  std::lock_guard<std::mutex> lock(notify_state_->mutex);
  notify_state_->capture_error = message;
  notify_state_->capture_disconnected = true;
}

bool WasapiAudioPlugin::ConsumeCaptureDisconnectedError(
    std::string* out_message) {
  std::lock_guard<std::mutex> lock(notify_state_->mutex);
  if (!notify_state_->capture_disconnected) return false;
  notify_state_->capture_disconnected = false;
  if (out_message != nullptr) *out_message = notify_state_->capture_error;
  notify_state_->capture_error.clear();
  return true;
}

void WasapiAudioPlugin::HandleSessionMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "listAudioDevices") {
    std::vector<WasapiEndpointRecord> devices;
    std::string error;
    if (!EnumerateWasapiEndpoints(&devices, &error)) {
      result->Error("ENUM_DEVICES_FAILED", error);
      return;
    }
    flutter::EncodableList list;
    list.reserve(devices.size());
    for (const auto& d : devices) {
      flutter::EncodableMap entry;
      entry[flutter::EncodableValue("id")] = flutter::EncodableValue(d.id);
      entry[flutter::EncodableValue("name")] = flutter::EncodableValue(d.name);
      entry[flutter::EncodableValue("isInput")] =
          flutter::EncodableValue(d.is_input);
      entry[flutter::EncodableValue("isBluetooth")] =
          flutter::EncodableValue(d.is_bluetooth);
      entry[flutter::EncodableValue("isHandsFree")] =
          flutter::EncodableValue(d.is_hands_free);
      entry[flutter::EncodableValue("isBuiltIn")] =
          flutter::EncodableValue(!d.is_bluetooth && !d.is_hands_free);
      entry[flutter::EncodableValue("isDefault")] =
          flutter::EncodableValue(d.is_default);
      list.push_back(flutter::EncodableValue(std::move(entry)));
    }
    result->Success(flutter::EncodableValue(std::move(list)));
    return;
  }

  if (method == "selectWindowsDevices") {
    const std::string in_id =
        ReadOptionalStringArg(call.arguments(), "inputDeviceId");
    const std::string in_name =
        ReadOptionalStringArg(call.arguments(), "inputDeviceName");
    const std::string out_id =
        ReadOptionalStringArg(call.arguments(), "outputDeviceId");
    const std::string out_name =
        ReadOptionalStringArg(call.arguments(), "outputDeviceName");

    std::vector<WasapiEndpointRecord> devices;
    std::string error;
    if (!EnumerateWasapiEndpoints(&devices, &error)) {
      result->Error("ENUM_DEVICES_FAILED", error);
      return;
    }
    if (!in_id.empty() || !in_name.empty()) {
      const auto* match_in = FindExplicitEndpoint(devices, true, in_id, in_name);
      if (match_in == nullptr) {
        result->Error("DEVICE_NOT_FOUND",
                      "Audio input device not found: " +
                          (!in_name.empty() ? in_name : in_id));
        return;
      }
      preferred_input_id_ = match_in->id;
      preferred_input_name_ = match_in->name;
    } else {
      preferred_input_id_.clear();
      preferred_input_name_.clear();
    }
    if (!out_id.empty() || !out_name.empty()) {
      const auto* match_out =
          FindExplicitEndpoint(devices, false, out_id, out_name);
      if (match_out == nullptr) {
        result->Error("DEVICE_NOT_FOUND",
                      "Audio output device not found: " +
                          (!out_name.empty() ? out_name : out_id));
        return;
      }
      preferred_output_id_ = match_out->id;
      preferred_output_name_ = match_out->name;
    } else {
      preferred_output_id_.clear();
      preferred_output_name_.clear();
    }
    result->Success(flutter::EncodableValue(BuildRouteMap(
        devices, preferred_input_id_, preferred_input_name_,
        preferred_output_id_, preferred_output_name_, "playbackA2dp", false)));
    return;
  }

  if (method == "configurePlaybackA2dp" ||
      method == "exitShadowingToPlayback") {
    std::vector<WasapiEndpointRecord> devices;
    std::string error;
    if (!EnumerateWasapiEndpoints(&devices, &error)) {
      result->Error("AUDIO_SESSION_ERROR", error);
      return;
    }
    result->Success(flutter::EncodableValue(BuildRouteMap(
        devices, preferred_input_id_, preferred_input_name_,
        preferred_output_id_, preferred_output_name_, "playbackA2dp", true)));
    return;
  }

  if (method == "enterShadowingAntiHfp") {
    const std::string arg_in =
        ReadOptionalStringArg(call.arguments(), "inputDeviceId");
    const std::string arg_in_name =
        ReadOptionalStringArg(call.arguments(), "inputDeviceName");
    const std::string arg_out =
        ReadOptionalStringArg(call.arguments(), "outputDeviceId");
    const std::string arg_out_name =
        ReadOptionalStringArg(call.arguments(), "outputDeviceName");
    const std::string eff_in = arg_in.empty() ? preferred_input_id_ : arg_in;
    const std::string eff_in_name =
        arg_in_name.empty() ? preferred_input_name_ : arg_in_name;
    const std::string eff_out = arg_out.empty() ? preferred_output_id_ : arg_out;
    const std::string eff_out_name =
        arg_out_name.empty() ? preferred_output_name_ : arg_out_name;

    std::vector<WasapiEndpointRecord> devices;
    std::string error;
    if (!EnumerateWasapiEndpoints(&devices, &error)) {
      result->Error("ANTI_HFP_SESSION_ERROR", error);
      return;
    }
    if ((!eff_in.empty() || !eff_in_name.empty()) &&
        FindExplicitEndpoint(devices, true, eff_in, eff_in_name) == nullptr) {
      result->Error("DEVICE_NOT_FOUND",
                    "Requested microphone input device not found: " +
                        (!eff_in_name.empty() ? eff_in_name : eff_in));
      return;
    }
    if ((!eff_out.empty() || !eff_out_name.empty()) &&
        FindExplicitEndpoint(devices, false, eff_out, eff_out_name) == nullptr) {
      result->Error("DEVICE_NOT_FOUND",
                    "Requested audio output device not found: " +
                        (!eff_out_name.empty() ? eff_out_name : eff_out));
      return;
    }
    bool has_input = false;
    for (const auto& d : devices) {
      if (d.is_input) {
        has_input = true;
        break;
      }
    }
    if (!has_input) {
      result->Error("NO_CAPTURE_DEVICE", "No active microphone input device found");
      return;
    }
    result->Success(flutter::EncodableValue(BuildRouteMap(
        devices, eff_in, eff_in_name, eff_out, eff_out_name, "shadowingAntiHfp",
        eff_in.empty() && eff_in_name.empty())));
    return;
  }

  if (method == "ensureMicrophonePermission") {
    result->Success(flutter::EncodableValue(true));
    return;
  }

  result->NotImplemented();
}

void WasapiAudioPlugin::HandleRecorderMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "startPcmCapture") {
    const std::string input_id =
        ReadOptionalStringArg(call.arguments(), "inputDeviceId");
    const std::string input_name =
        ReadOptionalStringArg(call.arguments(), "inputDeviceName");
    std::string error_message;
    if (!StartCapture(input_id, input_name, &error_message)) {
      result->Error("CAPTURE_ERROR", error_message);
      return;
    }
    flutter::EncodableMap payload;
    payload[flutter::EncodableValue("sampleRateHz")] =
        flutter::EncodableValue(16000);
    result->Success(flutter::EncodableValue(std::move(payload)));
    return;
  }

  if (method == "pollPcmCapture") {
    std::string disconnect_error;
    if (ConsumeCaptureDisconnectedError(&disconnect_error)) {
      StopCapture();
      result->Error("AUDIO_DEVICE_DISCONNECTED", disconnect_error);
      return;
    }
    result->Success(flutter::EncodableValue(DrainCapturedPcmBytes()));
    return;
  }

  if (method == "stopPcmCapture") {
    result->Success(flutter::EncodableValue(StopCapture()));
    return;
  }

  result->NotImplemented();
}

bool WasapiAudioPlugin::StartCapture(const std::string& requested_input_id,
                                     const std::string& requested_input_name,
                                     std::string* error_message) {
  StopCapture();
  {
    std::lock_guard<std::mutex> lock(notify_state_->mutex);
    notify_state_->capture_disconnected = false;
    notify_state_->capture_error.clear();
    notify_state_->capturing = false;
    notify_state_->active_capture_device_id.clear();
  }
  {
    std::lock_guard<std::mutex> lock(pcm_mutex_);
    pcm_samples_.clear();
  }

  const std::string effective_id =
      requested_input_id.empty() ? preferred_input_id_ : requested_input_id;
  const std::string effective_name = requested_input_name.empty()
                                         ? preferred_input_name_
                                         : requested_input_name;

  std::mutex init_mutex;
  std::condition_variable init_cv;
  bool init_done = false;
  bool init_ok = false;
  std::string init_error;

  capturing_.store(true);
  capture_thread_ = std::thread([this, effective_id, effective_name, &init_mutex,
                                 &init_cv, &init_done, &init_ok, &init_error]() {
    const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool should_uninit = (co_hr == S_OK || co_hr == S_FALSE);

    auto notify_init = [&](bool ok, const std::string& err) {
      std::lock_guard<std::mutex> lk(init_mutex);
      init_ok = ok;
      init_error = err;
      init_done = true;
      init_cv.notify_one();
    };

    ComScopedPtr<IMMDeviceEnumerator> enumerator;
    if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(enumerator.Put()))) ||
        !enumerator) {
      notify_init(false, "Failed to initialize Windows audio device enumerator");
      if (should_uninit) CoUninitialize();
      return;
    }

    ComScopedPtr<IMMDevice> device;
    std::string active_id;
    if (!OpenCaptureEndpoint(enumerator.Get(), effective_id, effective_name,
                             device.Put(), &active_id) ||
        !device) {
      notify_init(false, "No active microphone input device found");
      if (should_uninit) CoUninitialize();
      return;
    }
    {
      std::lock_guard<std::mutex> lock(notify_state_->mutex);
      notify_state_->active_capture_device_id = active_id;
      notify_state_->capturing = true;
    }

    ComScopedPtr<IAudioClient> audio_client;
    if (FAILED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                                reinterpret_cast<void**>(audio_client.Put()))) ||
        !audio_client) {
      notify_init(false, "Failed to activate microphone audio client");
      if (should_uninit) CoUninitialize();
      return;
    }

    WAVEFORMATEX target_fmt = {};
    target_fmt.wFormatTag = WAVE_FORMAT_PCM;
    target_fmt.nChannels = 1;
    target_fmt.nSamplesPerSec = 16000;
    target_fmt.wBitsPerSample = 16;
    target_fmt.nBlockAlign = 2;
    target_fmt.nAvgBytesPerSec = 32000;
    target_fmt.cbSize = 0;

    WAVEFORMATEX* mix_fmt = nullptr;
    const WAVEFORMATEX* active_fmt = &target_fmt;
    bool active_is_float = false;

    HRESULT hr = audio_client->Initialize(
        AUDCLNT_SHAREMODE_SHARED,
        AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
            AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
        10000000, 0, &target_fmt, nullptr);
    if (FAILED(hr)) {
      if (SUCCEEDED(audio_client->GetMixFormat(&mix_fmt)) && mix_fmt != nullptr) {
        hr = audio_client->Initialize(
            AUDCLNT_SHAREMODE_SHARED, 0, 10000000, 0, mix_fmt, nullptr);
        active_fmt = mix_fmt;
        active_is_float = IsFloatFormat(mix_fmt);
      }
    }

    if (FAILED(hr)) {
      if (mix_fmt != nullptr) CoTaskMemFree(mix_fmt);
      notify_init(false, "Failed to initialize WASAPI microphone stream (" +
                             FormatHresult(hr) + ")");
      if (should_uninit) CoUninitialize();
      return;
    }

    ComScopedPtr<IAudioCaptureClient> capture_client;
    if (FAILED(audio_client->GetService(
            __uuidof(IAudioCaptureClient),
            reinterpret_cast<void**>(capture_client.Put()))) ||
        !capture_client) {
      if (mix_fmt != nullptr) CoTaskMemFree(mix_fmt);
      notify_init(false, "Failed to acquire WASAPI capture service");
      if (should_uninit) CoUninitialize();
      return;
    }

    if (FAILED(audio_client->Start())) {
      if (mix_fmt != nullptr) CoTaskMemFree(mix_fmt);
      notify_init(false, "Failed to start microphone capture");
      if (should_uninit) CoUninitialize();
      return;
    }

    std::vector<int16_t> local_chunk;
    auto drain_available_packets = [&](bool skip_silent_preroll,
                                       HRESULT* out_hr) -> bool {
      UINT32 packet_len = 0;
      HRESULT drain_hr = capture_client->GetNextPacketSize(&packet_len);
      if (FAILED(drain_hr)) {
        if (out_hr != nullptr) *out_hr = drain_hr;
        return false;
      }
      while (packet_len > 0) {
        BYTE* data = nullptr;
        UINT32 num_frames = 0;
        DWORD flags = 0;
        drain_hr = capture_client->GetBuffer(&data, &num_frames, &flags, nullptr,
                                             nullptr);
        if (FAILED(drain_hr)) {
          if (out_hr != nullptr) *out_hr = drain_hr;
          return false;
        }
        const bool is_silent =
            (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || data == nullptr;
        local_chunk.clear();
        if (is_silent) {
          if (!skip_silent_preroll) {
            const UINT32 rate = active_fmt->nSamplesPerSec == 0
                                    ? 16000
                                    : active_fmt->nSamplesPerSec;
            const size_t silent_16k = static_cast<size_t>(std::max<double>(
                1.0, (static_cast<double>(num_frames) * 16000.0) /
                         static_cast<double>(rate)));
            local_chunk.assign(silent_16k, 0);
          }
        } else {
          AppendResampledTo16kMono(data, num_frames, active_fmt,
                                   active_is_float, &local_chunk);
        }
        capture_client->ReleaseBuffer(num_frames);

        if (!local_chunk.empty()) {
          std::lock_guard<std::mutex> lock(pcm_mutex_);
          pcm_samples_.insert(pcm_samples_.end(), local_chunk.begin(),
                              local_chunk.end());
        }
        drain_hr = capture_client->GetNextPacketSize(&packet_len);
        if (FAILED(drain_hr)) {
          if (out_hr != nullptr) *out_hr = drain_hr;
          return false;
        }
      }
      if (out_hr != nullptr) *out_hr = S_OK;
      return true;
    };

    const ULONGLONG warmup_deadline = GetTickCount64() + 180;
    while (capturing_.load() && GetTickCount64() < warmup_deadline) {
      UINT32 first_packet_len = 0;
      const HRESULT warm_hr =
          capture_client->GetNextPacketSize(&first_packet_len);
      if (FAILED(warm_hr)) {
        audio_client->Stop();
        if (mix_fmt != nullptr) CoTaskMemFree(mix_fmt);
        notify_init(false, DescribeCaptureFailure(warm_hr));
        if (should_uninit) CoUninitialize();
        return;
      }
      if (first_packet_len > 0) {
        HRESULT drain_hr = S_OK;
        if (!drain_available_packets(true, &drain_hr) && FAILED(drain_hr)) {
          audio_client->Stop();
          if (mix_fmt != nullptr) CoTaskMemFree(mix_fmt);
          notify_init(false, DescribeCaptureFailure(drain_hr));
          if (should_uninit) CoUninitialize();
          return;
        }
        break;
      }
      Sleep(5);
    }

    notify_init(true, "");

    while (capturing_.load()) {
      Sleep(8);
      {
        std::lock_guard<std::mutex> lock(notify_state_->mutex);
        if (notify_state_->capture_disconnected) {
          capturing_.store(false);
          break;
        }
      }
      HRESULT loop_hr = S_OK;
      if (!drain_available_packets(false, &loop_hr)) {
        if (capturing_.load() && FAILED(loop_hr)) {
          const std::string err = DescribeCaptureFailure(loop_hr);
          SetCaptureDisconnectedError(err);
          capturing_.store(false);
          {
            std::lock_guard<std::mutex> lock(notify_state_->mutex);
            notify_state_->capturing = false;
          }
          PostRecorderDisconnect(notify_state_, err);
          PostSessionEvent(notify_state_, "captureDeviceDisconnected",
                           "oldDeviceUnavailable", "AUDIO_DEVICE_DISCONNECTED",
                           err);
        }
        break;
      }
    }

    bool disconnected = false;
    {
      std::lock_guard<std::mutex> lock(notify_state_->mutex);
      disconnected = notify_state_->capture_disconnected;
    }
    if (!disconnected) {
      HRESULT flush_hr = S_OK;
      drain_available_packets(false, &flush_hr);
    }
    audio_client->Stop();
    {
      std::lock_guard<std::mutex> lock(notify_state_->mutex);
      notify_state_->capturing = false;
      notify_state_->active_capture_device_id.clear();
    }
    if (mix_fmt != nullptr) CoTaskMemFree(mix_fmt);
    if (should_uninit) CoUninitialize();
  });

  {
    std::unique_lock<std::mutex> lk(init_mutex);
    init_cv.wait(lk, [&init_done] { return init_done; });
  }

  if (!init_ok) {
    capturing_.store(false);
    if (capture_thread_.joinable()) {
      capture_thread_.join();
    }
    {
      std::lock_guard<std::mutex> lock(notify_state_->mutex);
      notify_state_->capturing = false;
      notify_state_->active_capture_device_id.clear();
    }
    if (error_message != nullptr) {
      *error_message = init_error;
    }
    return false;
  }
  return true;
}

std::vector<uint8_t> WasapiAudioPlugin::DrainCapturedPcmBytes() {
  std::vector<int16_t> drained;
  {
    std::lock_guard<std::mutex> lock(pcm_mutex_);
    drained.swap(pcm_samples_);
  }
  return EncodeInt16LittleEndian(drained);
}

std::vector<uint8_t> WasapiAudioPlugin::StopCapture() {
  capturing_.store(false);
  if (capture_thread_.joinable()) {
    capture_thread_.join();
  }
  {
    std::lock_guard<std::mutex> lock(notify_state_->mutex);
    notify_state_->capturing = false;
    notify_state_->active_capture_device_id.clear();
  }
  return DrainCapturedPcmBytes();
}
