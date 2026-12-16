#include "native_tts_plugin.h"

#include <windows.h>
#include <sapi.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cctype>
#include <cwctype>
#include <string>
#include <vector>

namespace {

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

std::string ReadStringArg(const flutter::EncodableValue* args, const char* key) {
  if (args == nullptr) return std::string();
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return std::string();
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return std::string();
  const auto* str = std::get_if<std::string>(&it->second);
  return str != nullptr ? *str : std::string();
}

std::wstring ToLowerWide(std::wstring s) {
  std::transform(s.begin(), s.end(), s.begin(), [](wchar_t c) {
    return static_cast<wchar_t>(std::towlower(c));
  });
  return s;
}

bool ContainsLangCode(const std::wstring& lang_attr, const wchar_t* target_hex) {
  const std::wstring lower = ToLowerWide(lang_attr);
  if (lower == target_hex) return true;
  // SAPI Language attribute may be semicolon-separated hex LCIDs like "809;409".
  size_t pos = 0;
  while (pos < lower.size()) {
    const size_t sep = lower.find(L';', pos);
    const std::wstring token =
        sep == std::wstring::npos ? lower.substr(pos) : lower.substr(pos, sep - pos);
    std::wstring trimmed = token;
    while (!trimmed.empty() && trimmed.front() == L'0') {
      trimmed.erase(trimmed.begin());
    }
    if (trimmed == target_hex) return true;
    if (sep == std::wstring::npos) break;
    pos = sep + 1;
  }
  return false;
}

bool IsAnyEnglishVoice(const std::wstring& lang_attr) {
  const std::wstring lower = ToLowerWide(lang_attr);
  // English primary language ID is 0x09 -> LCIDs ending in "09" (e.g. 409, 809, c09, 1009).
  size_t pos = 0;
  while (pos < lower.size()) {
    const size_t sep = lower.find(L';', pos);
    const std::wstring token =
        sep == std::wstring::npos ? lower.substr(pos) : lower.substr(pos, sep - pos);
    if (token.size() >= 2 && token.substr(token.size() - 2) == L"09") {
      return true;
    }
    if (sep == std::wstring::npos) break;
    pos = sep + 1;
  }
  return false;
}

}  // namespace

NativeTtsPlugin::NativeTtsPlugin(flutter::BinaryMessenger* messenger) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "app.echospeak/tts",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
}

NativeTtsPlugin::~NativeTtsPlugin() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
  if (voice_ != nullptr) {
    voice_->Speak(nullptr, SPF_ASYNC | SPF_PURGEBEFORESPEAK, nullptr);
    voice_->Release();
    voice_ = nullptr;
  }
  if (com_initialized_) {
    CoUninitialize();
    com_initialized_ = false;
  }
}

bool NativeTtsPlugin::EnsureVoice(std::string* error_message) {
  if (voice_ != nullptr) return true;
  if (!com_initialized_) {
    const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (co_hr == S_OK || co_hr == S_FALSE) {
      com_initialized_ = true;
    }
  }
  const HRESULT hr = CoCreateInstance(
      CLSID_SpVoice, nullptr, CLSCTX_ALL, IID_ISpVoice,
      reinterpret_cast<void**>(&voice_));
  if (FAILED(hr) || voice_ == nullptr) {
    voice_ = nullptr;
    if (error_message != nullptr) {
      *error_message = "Failed to initialize Windows SAPI speech engine";
    }
    return false;
  }
  return true;
}

void NativeTtsPlugin::SelectBestVoiceForLocale(const std::string& locale_tag) {
  if (voice_ == nullptr) return;
  if (current_locale_tag_ == locale_tag) return;

  ISpObjectTokenCategory* category = nullptr;
  if (FAILED(CoCreateInstance(CLSID_SpObjectTokenCategory, nullptr, CLSCTX_ALL,
                              IID_ISpObjectTokenCategory,
                              reinterpret_cast<void**>(&category))) ||
      category == nullptr) {
    return;
  }

  ISpObjectToken* exact_match = nullptr;
  ISpObjectToken* secondary_en_match = nullptr;
  ISpObjectToken* any_en_match = nullptr;

  const wchar_t* preferred_lcid = (locale_tag == "en-GB") ? L"809" : L"409";
  const wchar_t* fallback_lcid = (locale_tag == "en-GB") ? L"409" : L"809";

  if (SUCCEEDED(category->SetId(SPCAT_VOICES, FALSE))) {
    IEnumSpObjectTokens* enum_tokens = nullptr;
    if (SUCCEEDED(category->EnumTokens(nullptr, nullptr, &enum_tokens)) &&
        enum_tokens != nullptr) {
      ULONG count = 0;
      enum_tokens->GetCount(&count);
      for (ULONG i = 0; i < count; ++i) {
        ISpObjectToken* tok = nullptr;
        if (FAILED(enum_tokens->Next(1, &tok, nullptr)) || tok == nullptr) {
          continue;
        }
        bool keep = false;
        ISpDataKey* attrs = nullptr;
        if (SUCCEEDED(tok->OpenKey(L"Attributes", &attrs)) && attrs != nullptr) {
          LPWSTR lang = nullptr;
          if (SUCCEEDED(attrs->GetStringValue(L"Language", &lang)) &&
              lang != nullptr) {
            const std::wstring lang_str(lang);
            if (exact_match == nullptr &&
                ContainsLangCode(lang_str, preferred_lcid)) {
              exact_match = tok;
              keep = true;
            } else if (secondary_en_match == nullptr &&
                       ContainsLangCode(lang_str, fallback_lcid)) {
              secondary_en_match = tok;
              keep = true;
            } else if (any_en_match == nullptr && IsAnyEnglishVoice(lang_str)) {
              any_en_match = tok;
              keep = true;
            }
            CoTaskMemFree(lang);
          }
          attrs->Release();
        }
        if (!keep) {
          tok->Release();
        }
      }
      enum_tokens->Release();
    }
  }
  category->Release();

  ISpObjectToken* chosen =
      exact_match ? exact_match : (secondary_en_match ? secondary_en_match : any_en_match);
  if (chosen != nullptr) {
    voice_->SetVoice(chosen);
  }
  if (exact_match) exact_match->Release();
  if (secondary_en_match) secondary_en_match->Release();
  if (any_en_match) any_en_match->Release();

  current_locale_tag_ = locale_tag;
}

void NativeTtsPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "speak") {
    const std::string text = ReadStringArg(call.arguments(), "text");
    const std::string locale_tag = ReadStringArg(call.arguments(), "localeTag");
    if (text.empty()) {
      result->Success();
      return;
    }

    std::string error_message;
    if (!EnsureVoice(&error_message)) {
      result->Error("TTS_INIT_FAILED", error_message);
      return;
    }

    SelectBestVoiceForLocale(locale_tag.empty() ? "en-US" : locale_tag);
    const std::wstring wide_text = Utf8ToWide(text);
    if (wide_text.empty()) {
      result->Success();
      return;
    }

    const HRESULT hr = voice_->Speak(
        wide_text.c_str(), SPF_ASYNC | SPF_PURGEBEFORESPEAK, nullptr);
    if (FAILED(hr)) {
      result->Error("TTS_SPEAK_FAILED", "Windows SAPI speech call failed");
      return;
    }
    result->Success();
    return;
  }

  if (method == "stop") {
    if (voice_ != nullptr) {
      voice_->Speak(nullptr, SPF_ASYNC | SPF_PURGEBEFORESPEAK, nullptr);
    }
    result->Success();
    return;
  }

  result->NotImplemented();
}
