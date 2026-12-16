#include "wasapi_audio_plugin.h"

#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <functiondiscoverykeys_devpkey.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cctype>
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
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0, nullptr, nullptr);
  if (size <= 1) return std::string();
  std::string out(static_cast<size_t>(size - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide, -1, &out[0], size, nullptr, nullptr);
  return out;
}

std::string ToLowerAscii(std::string text) {
  std::transform(text.begin(), text.end(), text.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return text;
}

bool ContainsAny(const std::string& haystack, const std::vector<const char*>& needles) {
  for (const char* needle : needles) {
    if (haystack.find(needle) != std::string::npos) return true;
  }
  return false;
}

bool DetectHandsFree(const std::string& name) {
  const auto lower = ToLowerAscii(name);
  return ContainsAny(lower, {"hands-free", "handsfree", "ag audio", "headset ag", "hfp", "sco"});
}

bool DetectBluetooth(const std::string& name) {
  const auto lower = ToLowerAscii(name);
  return ContainsAny(lower, {"bluetooth", "a2dp", "airpods", "buds", "stereo", "hands-free", "hfp"});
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

std::vector<WasapiEndpointRecord> EnumerateWasapiEndpoints() {
  std::vector<WasapiEndpointRecord> devices;
  const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const bool should_uninit = SUCCEEDED(co_hr);

  ComScopedPtr<IMMDeviceEnumerator> enumerator;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                              __uuidof(IMMDeviceEnumerator),
                              reinterpret_cast<void**>(enumerator.Put()))) ||
      !enumerator) {
    if (should_uninit) CoUninitialize();
    return devices;
  }

  for (const auto flow : {eCapture, eRender}) {
    const bool is_input = (flow == eCapture);
    const std::string default_id = GetDefaultDeviceId(enumerator.Get(), flow);
    ComScopedPtr<IMMDeviceCollection> collection;
    if (FAILED(enumerator->EnumAudioEndpoints(flow, DEVICE_STATE_ACTIVE, collection.Put())) ||
        !collection) {
      continue;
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
      devices.push_back(std::move(rec));
    }
  }

  if (should_uninit) CoUninitialize();
  return devices;
}

const WasapiEndpointRecord* ResolveEndpoint(
    const std::vector<WasapiEndpointRecord>& all,
    bool is_input,
    const std::string& preferred_id,
    bool avoid_hfp) {
  if (!preferred_id.empty()) {
    for (const auto& d : all) {
      if (d.is_input == is_input && d.id == preferred_id) return &d;
    }
  }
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
    const std::string& preferred_output_id,
    const std::string& requested_mode,
    bool avoid_hfp) {
  const auto* in_dev = ResolveEndpoint(devices, true, preferred_input_id, avoid_hfp);
  const auto* out_dev = ResolveEndpoint(devices, false, preferred_output_id, false);
  const bool in_hfp = (in_dev != nullptr && in_dev->is_hands_free);
  const bool out_bt = (out_dev != nullptr && out_dev->is_bluetooth);

  flutter::EncodableMap map;
  map[flutter::EncodableValue("mode")] =
      flutter::EncodableValue(in_hfp ? "handsFreeCall" : requested_mode);
  map[flutter::EncodableValue("isHfpProtected")] = flutter::EncodableValue(!in_hfp);
  map[flutter::EncodableValue("isBluetoothOutput")] = flutter::EncodableValue(out_bt);
  map[flutter::EncodableValue("inputDeviceId")] =
      flutter::EncodableValue(in_dev ? in_dev->id : "builtin_mic");
  map[flutter::EncodableValue("inputDeviceName")] =
      flutter::EncodableValue(in_dev ? in_dev->name : "System Default Microphone");
  map[flutter::EncodableValue("outputDeviceId")] =
      flutter::EncodableValue(out_dev ? out_dev->id : "default_out");
  map[flutter::EncodableValue("outputDeviceName")] =
      flutter::EncodableValue(out_dev ? out_dev->name : "System Default Output");
  map[flutter::EncodableValue("hasHfpWarning")] = flutter::EncodableValue(in_hfp);
  return map;
}

std::string ReadOptionalStringArg(const flutter::EncodableValue* args, const char* key) {
  if (args == nullptr) return std::string();
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return std::string();
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return std::string();
  const auto* str = std::get_if<std::string>(&it->second);
  return str != nullptr ? *str : std::string();
}

}  // namespace

WasapiAudioPlugin::WasapiAudioPlugin(flutter::BinaryMessenger* messenger) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "app.echospeak/audio_session",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
}

WasapiAudioPlugin::~WasapiAudioPlugin() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
}

void WasapiAudioPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "listAudioDevices") {
    const auto devices = EnumerateWasapiEndpoints();
    flutter::EncodableList list;
    list.reserve(devices.size());
    for (const auto& d : devices) {
      flutter::EncodableMap entry;
      entry[flutter::EncodableValue("id")] = flutter::EncodableValue(d.id);
      entry[flutter::EncodableValue("name")] = flutter::EncodableValue(d.name);
      entry[flutter::EncodableValue("isInput")] = flutter::EncodableValue(d.is_input);
      entry[flutter::EncodableValue("isBluetooth")] = flutter::EncodableValue(d.is_bluetooth);
      entry[flutter::EncodableValue("isHandsFree")] = flutter::EncodableValue(d.is_hands_free);
      entry[flutter::EncodableValue("isBuiltIn")] =
          flutter::EncodableValue(!d.is_bluetooth && !d.is_hands_free);
      entry[flutter::EncodableValue("isDefault")] = flutter::EncodableValue(d.is_default);
      list.push_back(flutter::EncodableValue(std::move(entry)));
    }
    result->Success(flutter::EncodableValue(std::move(list)));
    return;
  }

  if (method == "selectWindowsDevices") {
    preferred_input_id_ = ReadOptionalStringArg(call.arguments(), "inputDeviceId");
    preferred_output_id_ = ReadOptionalStringArg(call.arguments(), "outputDeviceId");
    const auto devices = EnumerateWasapiEndpoints();
    result->Success(flutter::EncodableValue(BuildRouteMap(
        devices, preferred_input_id_, preferred_output_id_, "playbackA2dp", false)));
    return;
  }

  if (method == "configurePlaybackA2dp" || method == "exitShadowingToPlayback") {
    const auto devices = EnumerateWasapiEndpoints();
    result->Success(flutter::EncodableValue(BuildRouteMap(
        devices, preferred_input_id_, preferred_output_id_, "playbackA2dp", true)));
    return;
  }

  if (method == "enterShadowingAntiHfp") {
    const std::string arg_in = ReadOptionalStringArg(call.arguments(), "inputDeviceId");
    const std::string arg_out = ReadOptionalStringArg(call.arguments(), "outputDeviceId");
    const std::string eff_in = arg_in.empty() ? preferred_input_id_ : arg_in;
    const std::string eff_out = arg_out.empty() ? preferred_output_id_ : arg_out;
    const auto devices = EnumerateWasapiEndpoints();
    result->Success(flutter::EncodableValue(BuildRouteMap(
        devices, eff_in, eff_out, "shadowingAntiHfp", eff_in.empty())));
    return;
  }

  if (method == "ensureMicrophonePermission") {
    result->Success(flutter::EncodableValue(true));
    return;
  }

  result->NotImplemented();
}
