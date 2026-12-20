#include "native_file_dialog_plugin.h"

#include <windows.h>
#include <shobjidl.h>
#include <flutter/standard_method_codec.h>

#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace {

template <typename T>
class ComPtr {
 public:
  ComPtr() = default;
  ~ComPtr() { Reset(); }
  ComPtr(const ComPtr&) = delete;
  ComPtr& operator=(const ComPtr&) = delete;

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

std::string WideToUtf8(const wchar_t* wide) {
  if (wide == nullptr || wide[0] == L'\0') return std::string();
  const int size = WideCharToMultiByte(
      CP_UTF8, 0, wide, -1, nullptr, 0, nullptr, nullptr);
  if (size <= 1) return std::string();
  std::string out(static_cast<size_t>(size - 1), '\0');
  WideCharToMultiByte(
      CP_UTF8, 0, wide, -1, &out[0], size, nullptr, nullptr);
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

std::string ReadStringArg(const flutter::EncodableValue* args,
                          const char* key) {
  if (args == nullptr) return std::string();
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return std::string();
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return std::string();
  const auto* str = std::get_if<std::string>(&it->second);
  return str != nullptr ? *str : std::string();
}

bool ReadBoolArg(const flutter::EncodableValue* args,
                 const char* key,
                 bool fallback) {
  if (args == nullptr) return fallback;
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return fallback;
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return fallback;
  const auto* flag = std::get_if<bool>(&it->second);
  return flag != nullptr ? *flag : fallback;
}

std::vector<std::string> ReadStringListArg(const flutter::EncodableValue* args,
                                           const char* key) {
  std::vector<std::string> out;
  if (args == nullptr) return out;
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return out;
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return out;
  const auto* list = std::get_if<flutter::EncodableList>(&it->second);
  if (list == nullptr) return out;
  out.reserve(list->size());
  for (const auto& item : *list) {
    if (const auto* str = std::get_if<std::string>(&item)) {
      if (!str->empty()) out.push_back(*str);
    }
  }
  return out;
}

std::string PathFromShellItem(IShellItem* item) {
  if (item == nullptr) return std::string();
  wchar_t* wide_path = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &wide_path)) ||
      wide_path == nullptr) {
    return std::string();
  }
  std::string utf8 = WideToUtf8(wide_path);
  CoTaskMemFree(wide_path);
  return utf8;
}

struct DialogOutcome {
  bool ok = true;
  HRESULT hr = S_OK;
  std::vector<std::string> paths;
};

DialogOutcome RunOpenDialogSta(bool pick_directory,
                               bool allow_multiple,
                               const std::string& label,
                               const std::vector<std::string>& extensions) {
  DialogOutcome outcome;
  const HRESULT co_hr = CoInitializeEx(
      nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
  const bool should_uninit = (co_hr == S_OK || co_hr == S_FALSE);
  if (FAILED(co_hr) && co_hr != RPC_E_CHANGED_MODE) {
    outcome.ok = false;
    outcome.hr = co_hr;
    return outcome;
  }

  {
    ComPtr<IFileOpenDialog> dialog;
    HRESULT hr = CoCreateInstance(
        CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER,
        IID_PPV_ARGS(dialog.Put()));
    if (FAILED(hr) || !dialog) {
      outcome.ok = false;
      outcome.hr = hr;
    } else {
      DWORD options = 0;
      dialog->GetOptions(&options);
      options |= FOS_FORCEFILESYSTEM;
      if (pick_directory) {
        options |= FOS_PICKFOLDERS;
      } else {
        options |= FOS_FILEMUSTEXIST;
        if (allow_multiple) {
          options |= FOS_ALLOWMULTISELECT;
        }
      }
      dialog->SetOptions(options);

      std::wstring wide_label;
      std::wstring wide_spec;
      if (!pick_directory && !extensions.empty()) {
        wide_label = label.empty() ? L"Files" : Utf8ToWide(label);
        for (const auto& ext : extensions) {
          if (!wide_spec.empty()) wide_spec += L";";
          if (ext[0] == '.') {
            wide_spec += L"*" + Utf8ToWide(ext);
          } else {
            wide_spec += L"*." + Utf8ToWide(ext);
          }
        }
        COMDLG_FILTERSPEC spec[1] = {{wide_label.c_str(), wide_spec.c_str()}};
        dialog->SetFileTypes(1, spec);
        dialog->SetFileTypeIndex(1);
      }

      // Pass nullptr owner so Windows presents the Explorer dialog cleanly from
      // this dedicated STA thread without cross-thread AttachThreadInput
      // deadlocks against Flutter/ANGLE's main Win32 message loop.
      hr = dialog->Show(nullptr);
      if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
        outcome.ok = true;
        outcome.hr = S_OK;
      } else if (FAILED(hr)) {
        outcome.ok = false;
        outcome.hr = hr;
      } else if (!pick_directory && allow_multiple) {
        ComPtr<IShellItemArray> items;
        if (SUCCEEDED(dialog->GetResults(items.Put())) && items) {
          DWORD count = 0;
          if (SUCCEEDED(items->GetCount(&count))) {
            outcome.paths.reserve(count);
            for (DWORD i = 0; i < count; ++i) {
              ComPtr<IShellItem> item;
              if (SUCCEEDED(items->GetItemAt(i, item.Put())) && item) {
                std::string path = PathFromShellItem(item.Get());
                if (!path.empty()) outcome.paths.push_back(std::move(path));
              }
            }
          }
        }
      } else {
        ComPtr<IShellItem> item;
        if (SUCCEEDED(dialog->GetResult(item.Put())) && item) {
          std::string path = PathFromShellItem(item.Get());
          if (!path.empty()) outcome.paths.push_back(std::move(path));
        }
      }
    }
  }

  if (should_uninit) {
    CoUninitialize();
  }
  return outcome;
}

}  // namespace

NativeFileDialogPlugin::NativeFileDialogPlugin(
    flutter::BinaryMessenger* messenger,
    UiTaskPoster ui_poster)
    : ui_poster_(std::move(ui_poster)),
      alive_(std::make_shared<std::atomic<bool>>(true)),
      dialog_open_(std::make_shared<std::atomic<bool>>(false)) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "app.echospeak/native_file_dialog",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
}

NativeFileDialogPlugin::~NativeFileDialogPlugin() {
  alive_->store(false);
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
}

void NativeFileDialogPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const bool pick_files = (method == "pickFiles");
  const bool pick_dir = (method == "pickDirectory");
  if (!pick_files && !pick_dir) {
    result->NotImplemented();
    return;
  }

  bool expected = false;
  if (!dialog_open_->compare_exchange_strong(expected, true)) {
    if (pick_dir) {
      result->Success(flutter::EncodableValue());
    } else {
      result->Success(flutter::EncodableValue(flutter::EncodableList()));
    }
    return;
  }

  const std::string label = ReadStringArg(call.arguments(), "label");
  const bool allow_multiple =
      ReadBoolArg(call.arguments(), "allowMultiple", false);
  const std::vector<std::string> extensions =
      ReadStringListArg(call.arguments(), "extensions");

  auto alive = alive_;
  auto dialog_open = dialog_open_;
  auto ui_poster = ui_poster_;
  auto shared_result =
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
          std::move(result));

  std::thread([alive, dialog_open, ui_poster, shared_result, pick_dir,
               allow_multiple, label, extensions]() {
    DialogOutcome outcome =
        RunOpenDialogSta(pick_dir, allow_multiple, label, extensions);
    dialog_open->store(false);

    if (!alive->load()) return;
    ui_poster([alive, shared_result, pick_dir,
               outcome = std::move(outcome)]() {
      if (!alive->load()) return;
      if (!outcome.ok) {
        shared_result->Error(
            "DIALOG_ERROR", "Failed to display Windows file dialog",
            flutter::EncodableValue(static_cast<int32_t>(outcome.hr)));
        return;
      }
      if (pick_dir) {
        if (outcome.paths.empty()) {
          shared_result->Success(flutter::EncodableValue());
        } else {
          shared_result->Success(flutter::EncodableValue(outcome.paths.front()));
        }
        return;
      }
      flutter::EncodableList list;
      list.reserve(outcome.paths.size());
      for (const auto& path : outcome.paths) {
        list.push_back(flutter::EncodableValue(path));
      }
      shared_result->Success(flutter::EncodableValue(std::move(list)));
    });
  }).detach();
}
