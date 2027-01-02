#include "media_extractor_core.h"

#include <windows.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace echo_media {
namespace {

constexpr int64_t kMinDelayMs = -10000;
constexpr int64_t kMaxDelayMs = 10000;
constexpr int64_t kMinGainDb = -20;
constexpr int64_t kMaxGainDb = 20;
constexpr double kSoftKneeThreshold = 0.80;
constexpr double kLimiterCeiling = 0.95;
constexpr double kLimiterHeadroom = kLimiterCeiling - kSoftKneeThreshold;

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

class ScopedFileDelete {
 public:
  explicit ScopedFileDelete(std::wstring path) : path_(std::move(path)) {}
  ~ScopedFileDelete() {
    if (!path_.empty()) {
      DeleteFileW(path_.c_str());
    }
  }
  void Dismiss() { path_.clear(); }

 private:
  std::wstring path_;
};

std::string StripCrLf(const std::string& input) {
  std::string out;
  out.reserve(input.size());
  for (char c : input) {
    if (c != '\r' && c != '\n') {
      out.push_back(c);
    }
  }
  return out;
}

std::string SanitizeTrackId(const std::string& raw) {
  if (raw.empty() || raw == "auto" || raw == "no") return std::string();
  for (char c : raw) {
    const bool ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                    (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-';
    if (!ok) return std::string();
  }
  return raw;
}

std::wstring MakeTempSiblingPath(const std::wstring& base_path,
                                 const wchar_t* suffix) {
  static std::atomic<uint64_t> seq{0};
  const uint64_t id = seq.fetch_add(1, std::memory_order_relaxed);
  return base_path + L"." + std::to_wstring(GetCurrentProcessId()) + L"." +
         std::to_wstring(GetTickCount64()) + L"." + std::to_wstring(id) +
         suffix;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                                       static_cast<int>(wide.size()), nullptr,
                                       0, nullptr, nullptr);
  if (size <= 0) return std::string();
  std::string out(static_cast<size_t>(size), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      &out[0], size, nullptr, nullptr);
  return out;
}

bool HasAnyPositiveHeader(
    const std::vector<std::pair<std::string, std::string>>& headers) {
  for (const auto& kv : headers) {
    if (!StripCrLf(kv.first).empty()) return true;
  }
  return false;
}

// Binary-compatible subset of mpv/client.h for dynamic libmpv-2.dll loading.
struct MpvEvent {
  int event_id;
  int error;
  uint64_t reply_userdata;
  void* data;
};

struct MpvEventEndFile {
  int reason;  // 0 = EOF, 2 = STOP, 3 = QUIT, 4 = ERROR, 5 = REDIRECT
  int error;
};

struct MpvEventProperty {
  const char* name;
  int format;
  void* data;
};

struct MpvNode;
struct MpvNodeList {
  int num;
  MpvNode* values;
  char** keys;
};

struct MpvNode {
  union {
    char* string;
    int flag;
    int64_t int64;
    double double_;
    MpvNodeList* list;
    void* ba;
  } u;
  int format;
};

constexpr int kMpvEventShutdown = 1;
constexpr int kMpvEventEndFile = 7;
constexpr int kMpvEventFileLoaded = 8;
constexpr int kMpvEventPlaybackRestart = 21;
constexpr int kMpvEventPropertyChange = 22;
constexpr int kMpvEndFileReasonError = 4;
constexpr int kMpvErrorAoInitFailed = -14;
constexpr int kMpvErrorNothingToPlay = -16;
constexpr int kMpvFormatString = 1;
constexpr int kMpvFormatInt64 = 4;
constexpr int kMpvFormatDouble = 5;
constexpr int kMpvFormatNode = 6;
constexpr int kMpvFormatNodeArray = 7;
constexpr int kMpvFormatNodeMap = 8;

struct LibmpvApi {
  HMODULE module = nullptr;
  bool owns_module = false;

  void* (*create)() = nullptr;
  int (*set_option_string)(void*, const char*, const char*) = nullptr;
  int (*set_option)(void*, const char*, int, void*) = nullptr;
  int (*initialize)(void*) = nullptr;
  int (*command)(void*, const char**) = nullptr;
  MpvEvent* (*wait_event)(void*, double) = nullptr;
  void (*terminate_destroy)(void*) = nullptr;
  int (*get_property)(void*, const char*, int, void*) = nullptr;
  int (*observe_property)(void*, uint64_t, const char*, int) = nullptr;
  void (*wakeup)(void*) = nullptr;

  ~LibmpvApi() {
    if (owns_module && module != nullptr) {
      FreeLibrary(module);
    }
  }
};

bool LoadLibmpv(const std::wstring& override_path,
                LibmpvApi* api,
                std::string* error_code,
                std::string* error_message) {
  if (!override_path.empty()) {
    api->module = LoadLibraryW(override_path.c_str());
    api->owns_module = (api->module != nullptr);
  } else {
    if (GetModuleHandleExW(0, L"libmpv-2.dll", &api->module) &&
        api->module != nullptr) {
      api->owns_module = true;
    } else {
      api->module = LoadLibraryW(L"libmpv-2.dll");
      api->owns_module = (api->module != nullptr);
    }
  }
  if (api->module == nullptr) {
    *error_code = "MPV_NOT_FOUND";
    *error_message = "libmpv-2.dll is unavailable";
    return false;
  }

  api->create =
      reinterpret_cast<void* (*)()>(GetProcAddress(api->module, "mpv_create"));
  api->set_option_string =
      reinterpret_cast<int (*)(void*, const char*, const char*)>(
          GetProcAddress(api->module, "mpv_set_option_string"));
  api->set_option = reinterpret_cast<int (*)(void*, const char*, int, void*)>(
      GetProcAddress(api->module, "mpv_set_option"));
  api->initialize = reinterpret_cast<int (*)(void*)>(
      GetProcAddress(api->module, "mpv_initialize"));
  api->command = reinterpret_cast<int (*)(void*, const char**)>(
      GetProcAddress(api->module, "mpv_command"));
  api->wait_event = reinterpret_cast<MpvEvent* (*)(void*, double)>(
      GetProcAddress(api->module, "mpv_wait_event"));
  api->terminate_destroy = reinterpret_cast<void (*)(void*)>(
      GetProcAddress(api->module, "mpv_terminate_destroy"));
  api->get_property =
      reinterpret_cast<int (*)(void*, const char*, int, void*)>(
          GetProcAddress(api->module, "mpv_get_property"));
  api->observe_property =
      reinterpret_cast<int (*)(void*, uint64_t, const char*, int)>(
          GetProcAddress(api->module, "mpv_observe_property"));
  api->wakeup = reinterpret_cast<void (*)(void*)>(
      GetProcAddress(api->module, "mpv_wakeup"));

  if (!api->create || !api->set_option_string || !api->set_option ||
      !api->initialize || !api->command || !api->wait_event ||
      !api->terminate_destroy) {
    *error_code = "MPV_SYMBOL_MISSING";
    *error_message = "Required libmpv symbols are missing";
    return false;
  }
  return true;
}

int SendMpvCommand(const LibmpvApi& api,
                   void* handle,
                   const std::vector<std::string>& arguments) {
  std::vector<const char*> argv;
  argv.reserve(arguments.size() + 1);
  for (const auto& argument : arguments) {
    argv.push_back(argument.c_str());
  }
  argv.push_back(nullptr);
  return api.command(handle, argv.data());
}

void ApplyHttpHeaders(const LibmpvApi& api,
                      void* handle,
                      const std::vector<std::pair<std::string, std::string>>&
                          headers) {
  if (!HasAnyPositiveHeader(headers)) return;
  std::vector<std::string> formatted;
  formatted.reserve(headers.size());
  for (const auto& kv : headers) {
    const std::string key = StripCrLf(kv.first);
    if (key.empty() || key.find(':') != std::string::npos) continue;
    const std::string val = StripCrLf(kv.second);
    formatted.push_back(key + ": " + val);
  }
  if (formatted.empty()) return;

  std::vector<MpvNode> nodes(formatted.size());
  for (size_t i = 0; i < formatted.size(); ++i) {
    nodes[i].format = kMpvFormatString;
    nodes[i].u.string = const_cast<char*>(formatted[i].c_str());
  }
  MpvNodeList list{};
  list.num = static_cast<int>(nodes.size());
  list.values = nodes.data();
  list.keys = nullptr;

  MpvNode root{};
  root.format = kMpvFormatNodeArray;
  root.u.list = &list;
  api.set_option(handle, "http-header-fields", kMpvFormatNode, &root);
}

struct MpvDecodeParams {
  std::string source_path;
  std::string pcm_output_path;
  int64_t sample_rate_hz = 44100;
  int64_t channels = 1;
  int64_t start_ms = 0;
  int64_t end_ms = 0;  // 0 = decode until EOF
  bool coarse_seek = false;
  bool probe_audio_start_pts = false;
  bool lavc_downmix_to_mono = false;
  std::string audio_track_id;
  std::vector<std::pair<std::string, std::string>> http_headers;
  std::wstring libmpv_path;
};

struct MpvDecodeTimings {
  int64_t open_ms = 0;
  int64_t seek_ms = 0;
  int64_t decode_ms = 0;
  int64_t first_time_pos_ms = -1;
  int64_t audio_track_count = 0;
};

bool DecodeRangeToRawPcmWithLibmpv(
    const MpvDecodeParams& params,
    const std::shared_ptr<std::atomic<bool>>& alive,
    int64_t* out_byte_length,
    std::string* error_code,
    std::string* error_message,
    int64_t* out_actual_start_ms = nullptr,
    MpvDecodeTimings* out_timings = nullptr) {
  LibmpvApi api;
  if (!LoadLibmpv(params.libmpv_path, &api, error_code, error_message)) {
    return false;
  }

  void* handle = api.create();
  if (handle == nullptr) {
    *error_code = "MPV_CREATE_FAILED";
    *error_message = "Failed to create libmpv decoder handle";
    return false;
  }

  const std::string sr_str = std::to_string(params.sample_rate_hz);
  const std::string ch_str = (params.channels == 2) ? "stereo" : "mono";
  api.set_option_string(handle, "config", "no");
  api.set_option_string(handle, "load-scripts", "no");
  api.set_option_string(handle, "ytdl", "no");
  api.set_option_string(handle, "terminal", "no");
  api.set_option_string(handle, "pause", "yes");
  api.set_option_string(handle, "idle", "once");
  api.set_option_string(handle, "keep-open", "no");
  api.set_option_string(handle, "network-timeout", "15");
  api.set_option_string(handle, "vid", "auto");
  api.set_option_string(handle, "vd", "no");
  api.set_option_string(handle, "vo", "null");
  api.set_option_string(handle, "sub", "no");
  api.set_option_string(handle, "ao", "pcm");
  api.set_option_string(handle, "audio-fallback-to-null", "no");
  api.set_option_string(handle, "ao-pcm-file", params.pcm_output_path.c_str());
  api.set_option_string(handle, "ao-pcm-waveheader", "no");
  api.set_option_string(handle, "ao-pcm-append", "no");
  api.set_option_string(handle, "untimed", "yes");
  api.set_option_string(handle, "cache", "no");
  api.set_option_string(handle, "cache-on-disk", "no");
  if (params.end_ms > 0) {
    // Bound demuxer packet readahead on windowed/clip decodes so libmpv does
    // not over-fetch 150+ MiB past end_ms over SMB/HTTP loopback (#263/#131).
    api.set_option_string(handle, "demuxer-max-bytes", "4MiB");
    api.set_option_string(handle, "demuxer-readahead-secs", "2");
  }
  api.set_option_string(handle, "hr-seek", params.coarse_seek ? "no" : "yes");
  api.set_option_string(handle, "audio-samplerate", sr_str.c_str());
  api.set_option_string(handle, "audio-channels", ch_str.c_str());
  api.set_option_string(handle, "audio-format", "s16");
  api.set_option_string(handle, "audio-normalize-downmix", "yes");
  if (params.lavc_downmix_to_mono && params.channels == 1) {
    api.set_option_string(handle, "ad-lavc-downmix", "yes");
  }

  const std::string safe_aid = SanitizeTrackId(params.audio_track_id);
  if (!safe_aid.empty()) {
    api.set_option_string(handle, "aid", safe_aid.c_str());
  }

  if (params.start_ms > 0) {
    const std::string start_str =
        std::to_string(static_cast<double>(params.start_ms) / 1000.0);
    api.set_option_string(handle, "start", start_str.c_str());
  }

  if (params.end_ms > 0) {
    const std::string end_str =
        std::to_string(static_cast<double>(params.end_ms) / 1000.0);
    api.set_option_string(handle, "end", end_str.c_str());
  }

  ApplyHttpHeaders(api, handle, params.http_headers);

  if (api.initialize(handle) < 0) {
    api.terminate_destroy(handle);
    *error_code = "MPV_INIT_FAILED";
    *error_message = "Failed to initialize libmpv decoder";
    return false;
  }

  if (api.observe_property != nullptr) {
    api.observe_property(handle, 1, "track-list", kMpvFormatNode);
    api.observe_property(handle, 2, "time-pos", kMpvFormatDouble);
  }

  const char* cmd[] = {"loadfile", params.source_path.c_str(), nullptr};
  if (api.command(handle, cmd) < 0) {
    api.terminate_destroy(handle);
    *error_code = "MPV_LOAD_FAILED";
    *error_message = "libmpv failed to open media source";
    return false;
  }

  bool file_loaded = false;
  bool saw_non_empty_track_list = false;
  int64_t audio_track_count = 0;
  bool requested_track_found = safe_aid.empty();
  bool end_file_error = false;
  int mpv_err = 0;
  bool timed_out_open = false;
  bool timed_out_stall = false;
  const bool is_remote =
      params.source_path.rfind("http://", 0) == 0 ||
      params.source_path.rfind("https://", 0) == 0;
  const int64_t open_timeout_ms = is_remote ? 20000 : 15000;
  const int64_t stall_timeout_ms = 25000;
  const ULONGLONG decode_start_tick = GetTickCount64();
  ULONGLONG file_loaded_tick = decode_start_tick;
  ULONGLONG last_progress_tick = decode_start_tick;
  ULONGLONG last_check_tick = decode_start_tick;
  double first_time_pos = -1.0;
  double last_time_pos = -1.0;
  double verified_audio_start_pts = -1.0;
  bool has_verified_audio_start_pts = false;
  bool waiting_for_audio_restart = false;
  ULONGLONG vid_drop_tick = decode_start_tick;
  int64_t last_observed_bytes = 0;
  bool post_load_command_failed = false;
  const std::wstring w_out_progress = Utf8ToWide(params.pcm_output_path);

  auto is_video_disabled = [&]() -> bool {
    if (api.get_property == nullptr) return true;
    int64_t cur_vid = 0;
    return api.get_property(handle, "vid", kMpvFormatInt64, &cur_vid) != 0 ||
           cur_vid <= 0;
  };

  auto try_read_verified_paused_audio_pts = [&]() -> bool {
    if (api.get_property == nullptr) return false;
    double pts = -1.0;
    if (api.get_property(handle, "audio-pts", kMpvFormatDouble, &pts) == 0 &&
        std::isfinite(pts)) {
      verified_audio_start_pts = std::max(0.0, pts);
      has_verified_audio_start_pts = true;
      return true;
    }
    return false;
  };

  while (alive->load()) {
    MpvEvent* ev = api.wait_event(handle, 0.15);
    if (ev != nullptr) {
      if (ev->event_id == kMpvEventPropertyChange && ev->reply_userdata == 2 &&
          ev->data != nullptr) {
        const auto* prop = static_cast<const MpvEventProperty*>(ev->data);
        if (prop->format == kMpvFormatDouble && prop->data != nullptr) {
          const double cur_pos = *static_cast<const double*>(prop->data);
          if (std::isfinite(cur_pos) && cur_pos >= 0.0) {
            if (first_time_pos < 0.0) {
              first_time_pos = cur_pos;
            }
            if (cur_pos > last_time_pos + 0.001) {
              last_time_pos = cur_pos;
              last_progress_tick = GetTickCount64();
            }
          }
        }
      } else if (ev->event_id == kMpvEventPropertyChange &&
                 ev->reply_userdata == 1 && ev->data != nullptr) {
        const auto* prop = static_cast<const MpvEventProperty*>(ev->data);
        if (prop->format == kMpvFormatNode && prop->data != nullptr) {
          const auto* node = static_cast<const MpvNode*>(prop->data);
          if (node->format == kMpvFormatNodeArray && node->u.list != nullptr &&
              node->u.list->num > 0 && node->u.list->values != nullptr) {
            saw_non_empty_track_list = true;
            int64_t count_in_snapshot = 0;
            for (int i = 0; i < node->u.list->num; ++i) {
              const MpvNode& item = node->u.list->values[i];
              if (item.format != kMpvFormatNodeMap || item.u.list == nullptr ||
                  item.u.list->keys == nullptr ||
                  item.u.list->values == nullptr) {
                continue;
              }
              bool is_audio = false;
              std::string id_str;
              for (int j = 0; j < item.u.list->num; ++j) {
                const char* key = item.u.list->keys[j];
                if (key == nullptr) continue;
                const MpvNode& val = item.u.list->values[j];
                if (std::strcmp(key, "type") == 0 &&
                    val.format == kMpvFormatString && val.u.string != nullptr) {
                  if (std::strcmp(val.u.string, "audio") == 0) {
                    is_audio = true;
                  }
                } else if (std::strcmp(key, "id") == 0) {
                  if (val.format == kMpvFormatInt64) {
                    id_str = std::to_string(val.u.int64);
                  } else if (val.format == kMpvFormatString &&
                             val.u.string != nullptr) {
                    id_str = val.u.string;
                  }
                }
              }
              if (is_audio) {
                ++count_in_snapshot;
                if (!safe_aid.empty() && id_str == safe_aid) {
                  requested_track_found = true;
                }
              }
            }
            if (count_in_snapshot > audio_track_count) {
              audio_track_count = count_in_snapshot;
            }
          }
        }
      } else if (ev->event_id == kMpvEventFileLoaded) {
        file_loaded = true;
        file_loaded_tick = GetTickCount64();
        last_progress_tick = file_loaded_tick;
        // --start positions the demuxer via video Cues during open (vd=no),
        // avoiding the post-load seek/vid=no race that caused Matroska to
        // fall back to full-file linear scans from byte 0 (#131/#263).
        bool has_active_video = false;
        bool has_active_audio = true;
        if (params.probe_audio_start_pts && api.get_property != nullptr) {
          int64_t vid_id = 0;
          if (api.get_property(handle, "vid", kMpvFormatInt64, &vid_id) == 0 &&
              vid_id > 0) {
            has_active_video = true;
          }
          int64_t aid_id = 0;
          if (api.get_property(handle, "aid", kMpvFormatInt64, &aid_id) != 0 ||
              aid_id <= 0) {
            has_active_audio = false;
          }
        }
        const int video_status = SendMpvCommand(
            api, handle, {"set", "vid", "no"});
        if (video_status < 0) {
          post_load_command_failed = true;
        } else if (params.probe_audio_start_pts && has_active_video &&
                   has_active_audio && api.get_property != nullptr) {
          // Wait briefly while paused for libmpv's post-vid=no audio-only
          // PLAYBACK_RESTART so we read the exact first decoded audio frame's
          // `audio-pts` (preserving MP4 elst edit lists & MKV audio-to-video
          // stream offsets, #263). Clip extraction keeps `probe_audio_start_pts
          // = false` so #131/#356 unpause behavior stays untouched.
          waiting_for_audio_restart = true;
          vid_drop_tick = file_loaded_tick;
        } else {
          if (params.probe_audio_start_pts && is_video_disabled()) {
            try_read_verified_paused_audio_pts();
          }
          const int pause_status = SendMpvCommand(
              api, handle, {"set", "pause", "no"});
          post_load_command_failed = pause_status < 0;
        }
      } else if (ev->event_id == kMpvEventPlaybackRestart &&
                 waiting_for_audio_restart) {
        // Ignore any stale pre-vid=no PLAYBACK_RESTART queued before `set vid
        // no` disabled the video track.
        if (!is_video_disabled()) {
          continue;
        }
        waiting_for_audio_restart = false;
        // Only mark verified if libmpv actually reports finite `audio-pts`
        // while paused; never promote a `time-pos` fallback as verified.
        try_read_verified_paused_audio_pts();
        const int pause_status = SendMpvCommand(
            api, handle, {"set", "pause", "no"});
        post_load_command_failed = pause_status < 0;
      } else if (ev->event_id == kMpvEventEndFile) {
        if (ev->data != nullptr) {
          const auto* ef = static_cast<const MpvEventEndFile*>(ev->data);
          if (ef->reason == kMpvEndFileReasonError) {
            end_file_error = true;
            mpv_err = ef->error;
          }
        }
        break;
      } else if (ev->event_id == kMpvEventShutdown) {
        break;
      }
    }

    if (post_load_command_failed) {
      break;
    }

    const ULONGLONG now_tick = GetTickCount64();
    if (waiting_for_audio_restart &&
        static_cast<int64_t>(now_tick - vid_drop_tick) >= 1500) {
      waiting_for_audio_restart = false;
      // Timeout fallback: deliberately do NOT set has_verified_audio_start_pts
      // so actual_start_ms falls back explicitly as unverified to start_ms.
      const int pause_status = SendMpvCommand(
          api, handle, {"set", "pause", "no"});
      if (pause_status < 0) {
        post_load_command_failed = true;
        break;
      }
    }
    if (!file_loaded) {
      if (static_cast<int64_t>(now_tick - decode_start_tick) >=
          open_timeout_ms) {
        timed_out_open = true;
        break;
      }
    } else if (now_tick - last_check_tick >= 1000) {
      last_check_tick = now_tick;
      int64_t cur_bytes = 0;
      HANDLE probe_h = CreateFileW(
          w_out_progress.c_str(), FILE_READ_ATTRIBUTES,
          FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
          OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
      if (probe_h != INVALID_HANDLE_VALUE) {
        LARGE_INTEGER sz{};
        if (GetFileSizeEx(probe_h, &sz)) {
          cur_bytes = static_cast<int64_t>(sz.QuadPart);
        }
        CloseHandle(probe_h);
      }
      if (cur_bytes > last_observed_bytes) {
        last_observed_bytes = cur_bytes;
        last_progress_tick = now_tick;
      } else if (static_cast<int64_t>(now_tick - last_progress_tick) >=
                 stall_timeout_ms) {
        timed_out_stall = true;
        break;
      }
    }
  }
  api.terminate_destroy(handle);

  if (!alive->load()) {
    *error_code = "CANCELLED";
    *error_message = "Audio extraction cancelled";
    return false;
  }

  if (timed_out_open) {
    *error_code = "OPEN_TIMEOUT";
    *error_message = "Timed out while opening media source for audio decode";
    return false;
  }

  if (post_load_command_failed) {
    *error_code = "MPV_SEEK_FAILED";
    *error_message = "Failed to seek to the requested audio clip position";
    return false;
  }

  if (timed_out_stall) {
    *error_code = "READ_TIMEOUT";
    *error_message = "Audio decode stalled with no output progress";
    return false;
  }

  if (end_file_error) {
    if (mpv_err == kMpvErrorAoInitFailed) {
      *error_code = "AUDIO_OUTPUT_UNAVAILABLE";
      *error_message = "libmpv PCM audio output failed to initialize";
      return false;
    }
    const bool nothing_to_play = (mpv_err == kMpvErrorNothingToPlay);
    if ((saw_non_empty_track_list || nothing_to_play) &&
        audio_track_count == 0) {
      *error_code = "NO_AUDIO_STREAM";
      *error_message = "Media source contains no audio stream";
      return false;
    }
    if ((saw_non_empty_track_list || nothing_to_play) && !safe_aid.empty() &&
        !requested_track_found) {
      *error_code = "NO_AUDIO_STREAM";
      *error_message = "Requested audio track not found: " + safe_aid;
      return false;
    }
    if (nothing_to_play && audio_track_count > 0) {
      *error_code = "DECODE_TYPE_FAILED";
      *error_message = "Audio track present but produced no decodable frames";
      return false;
    }
    *error_code = file_loaded ? "READ_FAILED" : "SOURCE_OPEN_FAILED";
    *error_message =
        std::string(file_loaded
                        ? "libmpv failed while reading audio track (error="
                        : "libmpv failed while opening media source (error=") +
        std::to_string(mpv_err) + ")";
    return false;
  }

  const ULONGLONG decode_end_tick = GetTickCount64();
  const int64_t verified_start_ms = has_verified_audio_start_pts
      ? static_cast<int64_t>(std::llround(verified_audio_start_pts * 1000.0))
      : -1;
  if (out_timings != nullptr) {
    out_timings->open_ms = file_loaded
        ? static_cast<int64_t>(file_loaded_tick - decode_start_tick)
        : static_cast<int64_t>(decode_end_tick - decode_start_tick);
    out_timings->seek_ms = 0;
    out_timings->decode_ms = file_loaded
        ? static_cast<int64_t>(decode_end_tick - file_loaded_tick)
        : 0;
    out_timings->first_time_pos_ms = verified_start_ms >= 0
        ? verified_start_ms
        : (first_time_pos >= 0.0
               ? static_cast<int64_t>(std::llround(first_time_pos * 1000.0))
               : -1);
    out_timings->audio_track_count = audio_track_count;
  }

  WIN32_FILE_ATTRIBUTE_DATA info{};
  const std::wstring w_out = Utf8ToWide(params.pcm_output_path);
  int64_t decoded_bytes = 0;
  if (GetFileAttributesExW(w_out.c_str(), GetFileExInfoStandard, &info)) {
    LARGE_INTEGER sz{};
    sz.HighPart = static_cast<LONG>(info.nFileSizeHigh);
    sz.LowPart = info.nFileSizeLow;
    decoded_bytes = static_cast<int64_t>(sz.QuadPart);
  }
  if (decoded_bytes > 0) {
    *out_byte_length = decoded_bytes;
    if (out_actual_start_ms != nullptr) {
      if (verified_start_ms >= 0) {
        *out_actual_start_ms = verified_start_ms;
      } else if (params.coarse_seek && first_time_pos >= 0.0) {
        *out_actual_start_ms =
            static_cast<int64_t>(std::llround(first_time_pos * 1000.0));
      } else {
        *out_actual_start_ms = params.start_ms;
      }
    }
    return true;
  }
  if ((file_loaded || saw_non_empty_track_list) && audio_track_count == 0) {
    *error_code = "NO_AUDIO_STREAM";
    *error_message = "Media source contains no audio stream";
    return false;
  }
  if ((file_loaded || saw_non_empty_track_list) && !safe_aid.empty() &&
      !requested_track_found) {
    *error_code = "NO_AUDIO_STREAM";
    *error_message = "Requested audio track not found: " + safe_aid;
    return false;
  }
  if ((file_loaded || saw_non_empty_track_list) && audio_track_count > 0) {
    *error_code = "DECODE_TYPE_FAILED";
    *error_message = "Audio track present but produced no decodable frames";
    return false;
  }
  if (!file_loaded) {
    *error_code = "SOURCE_OPEN_FAILED";
    *error_message = "libmpv could not open media source";
    return false;
  }
  *error_code = "EMPTY_PCM";
  *error_message = "libmpv produced no PCM output";
  return false;
}

void ApplyGainAndLimiter(int16_t* samples,
                         size_t count,
                         int64_t gain_db,
                         bool prevent_clipping,
                         bool* peak_limited) {
  const int64_t clamped_gain = std::clamp(gain_db, kMinGainDb, kMaxGainDb);
  if (clamped_gain == 0) return;
  const bool should_limit = prevent_clipping && clamped_gain > 0;
  const double linear_gain =
      std::pow(10.0, static_cast<double>(clamped_gain) / 20.0);
  for (size_t i = 0; i < count; ++i) {
    double x = (static_cast<double>(samples[i]) / 32768.0) * linear_gain;
    if (should_limit) {
      const double ax = std::abs(x);
      if (ax > kSoftKneeThreshold) {
        const double compressed =
            kSoftKneeThreshold +
            kLimiterHeadroom *
                std::tanh((ax - kSoftKneeThreshold) / kLimiterHeadroom);
        x = (x < 0.0) ? -compressed : compressed;
        if (peak_limited != nullptr) {
          *peak_limited = true;
        }
      }
    }
    const double clamped = std::clamp(x, -1.0, 1.0);
    samples[i] = static_cast<int16_t>(std::lround(clamped * 32767.0));
  }
}

bool WritePcmChunkToMf(IMFSinkWriter* writer,
                       DWORD stream_idx,
                       const int16_t* samples,
                       size_t sample_count,
                       UINT32 sample_rate,
                       UINT32 channels,
                       LONGLONG* cursor_frames) {
  if (sample_count == 0) return true;
  const DWORD byte_len = static_cast<DWORD>(sample_count * sizeof(int16_t));
  ComScopedPtr<IMFMediaBuffer> buf;
  HRESULT hr = MFCreateMemoryBuffer(byte_len, buf.Put());
  if (FAILED(hr) || !buf) return false;
  BYTE* dst = nullptr;
  hr = buf->Lock(&dst, nullptr, nullptr);
  if (FAILED(hr) || dst == nullptr) return false;
  std::memcpy(dst, samples, byte_len);
  buf->Unlock();
  buf->SetCurrentLength(byte_len);

  ComScopedPtr<IMFSample> sample;
  hr = MFCreateSample(sample.Put());
  if (FAILED(hr) || !sample) return false;
  hr = sample->AddBuffer(buf.Get());
  if (FAILED(hr)) return false;

  const LONGLONG frame_count =
      static_cast<LONGLONG>(sample_count / static_cast<size_t>(channels));
  const LONGLONG sample_time_hns =
      (*cursor_frames * 10000000LL) / static_cast<LONGLONG>(sample_rate);
  const LONGLONG next_cursor = *cursor_frames + frame_count;
  const LONGLONG end_time_hns =
      (next_cursor * 10000000LL) / static_cast<LONGLONG>(sample_rate);
  sample->SetSampleTime(sample_time_hns);
  sample->SetSampleDuration(std::max<LONGLONG>(1, end_time_hns - sample_time_hns));
  *cursor_frames = next_cursor;

  hr = writer->WriteSample(stream_idx, sample.Get());
  return SUCCEEDED(hr);
}

bool EncodePcmFileToM4aWithMf(const std::wstring& raw_pcm_path,
                              bool read_pcm_file,
                              int64_t leading_silence_frames,
                              int64_t max_total_frames,
                              const std::wstring& dst_path,
                              UINT32 sample_rate,
                              UINT32 channels,
                              UINT32 target_bitrate_bps,
                              int64_t gain_db,
                              bool prevent_clipping,
                              const std::shared_ptr<std::atomic<bool>>& alive,
                              int64_t* actual_duration_ms,
                              bool* peak_limited,
                              std::string* error_code,
                              std::string* error_message) {
  const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool should_uninit = (co_hr == S_OK || co_hr == S_FALSE);
  if (FAILED(MFStartup(MF_VERSION))) {
    if (should_uninit) CoUninitialize();
    *error_code = "MF_INIT_FAILED";
    *error_message = "Failed to initialize Windows Media Foundation";
    return false;
  }
  auto cleanup_mf = [&]() {
    MFShutdown();
    if (should_uninit) CoUninitialize();
  };

  ComScopedPtr<IMFAttributes> sink_attrs;
  if (SUCCEEDED(MFCreateAttributes(sink_attrs.Put(), 1)) && sink_attrs) {
    sink_attrs->SetGUID(MF_TRANSCODE_CONTAINERTYPE,
                        MFTranscodeContainerType_MPEG4);
  }

  ComScopedPtr<IMFSinkWriter> writer;
  HRESULT hr = MFCreateSinkWriterFromURL(dst_path.c_str(), nullptr,
                                         sink_attrs.Get(), writer.Put());
  if (FAILED(hr) || !writer) {
    cleanup_mf();
    *error_code = "SINK_OPEN_FAILED";
    *error_message = "Failed to create M4A output sink writer";
    return false;
  }

  // Prefer the requested bitrate (default 64kbps = 8000 B/s, ~80KB per 10s),
  // trying nearby standard AAC-LC bitrates only if the OS encoder rejects it.
  const UINT32 requested_bps = std::clamp<UINT32>(target_bitrate_bps / 8u, 4000u, 24000u);
  std::vector<UINT32> bitrate_candidates;
  bitrate_candidates.push_back(requested_bps);
  for (const UINT32 candidate : {8000u, 12000u, 16000u}) {
    if (std::find(bitrate_candidates.begin(), bitrate_candidates.end(),
                  candidate) == bitrate_candidates.end()) {
      bitrate_candidates.push_back(candidate);
    }
  }

  DWORD out_stream_idx = 0;
  HRESULT add_hr = E_FAIL;
  for (const UINT32 avg_bps : bitrate_candidates) {
    ComScopedPtr<IMFMediaType> aac_type;
    if (FAILED(MFCreateMediaType(aac_type.Put())) || !aac_type) continue;
    aac_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    aac_type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
    aac_type->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    aac_type->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, sample_rate);
    aac_type->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, channels);
    aac_type->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, avg_bps);
    aac_type->SetUINT32(MF_MT_AAC_PAYLOAD_TYPE, 0);
    aac_type->SetUINT32(MF_MT_AAC_AUDIO_PROFILE_LEVEL_INDICATION, 0x29);
    add_hr = writer->AddStream(aac_type.Get(), &out_stream_idx);
    if (SUCCEEDED(add_hr)) break;
  }

  if (FAILED(add_hr)) {
    writer.Reset();
    DeleteFileW(dst_path.c_str());
    cleanup_mf();
    *error_code = "AAC_STREAM_FAILED";
    *error_message = "Failed to configure AAC-LC output stream";
    return false;
  }

  ComScopedPtr<IMFMediaType> pcm_in;
  hr = MFCreateMediaType(pcm_in.Put());
  if (SUCCEEDED(hr) && pcm_in) {
    pcm_in->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    pcm_in->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
    pcm_in->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    pcm_in->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, sample_rate);
    pcm_in->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, channels);
    pcm_in->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, channels * 2);
    pcm_in->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND,
                      sample_rate * channels * 2);
    hr = writer->SetInputMediaType(out_stream_idx, pcm_in.Get(), nullptr);
  }
  if (FAILED(hr)) {
    writer.Reset();
    DeleteFileW(dst_path.c_str());
    cleanup_mf();
    *error_code = "INPUT_TYPE_FAILED";
    *error_message = "Failed to set AAC encoder input format";
    return false;
  }

  hr = writer->BeginWriting();
  if (FAILED(hr)) {
    writer.Reset();
    DeleteFileW(dst_path.c_str());
    cleanup_mf();
    *error_code = "BEGIN_WRITE_FAILED";
    *error_message = "Failed to begin writing M4A segment";
    return false;
  }

  constexpr size_t kChunkFrames = 32768;
  std::vector<int16_t> chunk(kChunkFrames * static_cast<size_t>(channels), 0);
  LONGLONG cursor_frames = 0;
  bool write_ok = true;

  int64_t silence_remaining = std::max<int64_t>(0, leading_silence_frames);
  if (max_total_frames > 0) {
    silence_remaining = std::min(silence_remaining, max_total_frames);
  }
  while (silence_remaining > 0 && alive->load() && write_ok) {
    const size_t frames_now = static_cast<size_t>(
        std::min<int64_t>(static_cast<int64_t>(kChunkFrames), silence_remaining));
    const size_t sample_count = frames_now * static_cast<size_t>(channels);
    std::fill_n(chunk.begin(), sample_count, static_cast<int16_t>(0));
    write_ok = WritePcmChunkToMf(writer.Get(), out_stream_idx, chunk.data(),
                                 sample_count, sample_rate, channels,
                                 &cursor_frames);
    silence_remaining -= static_cast<int64_t>(frames_now);
  }

  if (read_pcm_file && write_ok && alive->load()) {
    HANDLE in_file =
        CreateFileW(raw_pcm_path.c_str(), GENERIC_READ, FILE_SHARE_READ,
                    nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (in_file == INVALID_HANDLE_VALUE) {
      write_ok = false;
      *error_code = "EMPTY_PCM";
      *error_message = "Decoded PCM temporary file could not be opened";
    } else {
      const size_t frame_bytes = static_cast<size_t>(channels) * sizeof(int16_t);
      std::vector<uint8_t> carry;
      std::vector<uint8_t> raw;
      raw.reserve(kChunkFrames * frame_bytes + frame_bytes);
      while (alive->load() && write_ok) {
        int64_t frames_cap = static_cast<int64_t>(kChunkFrames);
        if (max_total_frames > 0) {
          const int64_t left = max_total_frames - cursor_frames;
          if (left <= 0) break;
          frames_cap = std::min(frames_cap, left);
        }
        const DWORD bytes_to_read =
            static_cast<DWORD>(static_cast<size_t>(frames_cap) * frame_bytes);
        DWORD bytes_read = 0;
        const size_t carry_size = carry.size();
        raw.resize(carry_size + bytes_to_read);
        if (carry_size > 0) {
          std::memcpy(raw.data(), carry.data(), carry_size);
        }
        if (!ReadFile(in_file, raw.data() + carry_size, bytes_to_read,
                      &bytes_read, nullptr)) {
          break;
        }
        if (bytes_read == 0) break;
        const size_t total_bytes = carry_size + bytes_read;
        const size_t usable_frames = total_bytes / frame_bytes;
        const size_t usable_bytes = usable_frames * frame_bytes;
        carry.assign(raw.begin() + usable_bytes, raw.begin() + total_bytes);
        if (usable_frames == 0) continue;

        const size_t sample_count = usable_frames * static_cast<size_t>(channels);
        std::memcpy(chunk.data(), raw.data(), usable_bytes);
        ApplyGainAndLimiter(chunk.data(), sample_count, gain_db,
                            prevent_clipping, peak_limited);
        write_ok = WritePcmChunkToMf(writer.Get(), out_stream_idx, chunk.data(),
                                     sample_count, sample_rate, channels,
                                     &cursor_frames);
      }
      CloseHandle(in_file);
    }
  }

  if (!alive->load()) {
    writer.Reset();
    DeleteFileW(dst_path.c_str());
    cleanup_mf();
    *error_code = "CANCELLED";
    *error_message = "Audio extraction cancelled";
    return false;
  }

  if (!write_ok || cursor_frames <= 0) {
    writer.Reset();
    DeleteFileW(dst_path.c_str());
    cleanup_mf();
    if (error_code->empty()) {
      *error_code = "EMPTY_SEGMENT";
      *error_message = "No audio frames extracted in requested range";
    }
    return false;
  }

  hr = writer->Finalize();
  writer.Reset();
  cleanup_mf();

  if (FAILED(hr)) {
    DeleteFileW(dst_path.c_str());
    *error_code = "FINALIZE_FAILED";
    *error_message = "Failed to finalize M4A container";
    return false;
  }

  *actual_duration_ms = std::max<int64_t>(
      1, (cursor_frames * 1000LL) / static_cast<int64_t>(sample_rate));
  return true;
}

bool RewritePcmFileWithDsp(const std::wstring& src_pcm_path,
                           const std::wstring& dst_pcm_path,
                           int64_t leading_silence_frames,
                           int64_t max_total_frames,
                           int64_t gain_db,
                           bool prevent_clipping,
                           const std::shared_ptr<std::atomic<bool>>& alive,
                           int64_t* out_byte_length,
                           bool* peak_limited,
                           std::string* error_code,
                           std::string* error_message) {
  HANDLE out_file = CreateFileW(dst_pcm_path.c_str(), GENERIC_WRITE, 0, nullptr,
                                CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (out_file == INVALID_HANDLE_VALUE) {
    *error_code = "OUTPUT_OPEN_FAILED";
    *error_message = "Failed to create PCM output file";
    return false;
  }

  constexpr size_t kChunkFrames = 4096;
  std::vector<int16_t> chunk(kChunkFrames, 0);
  int64_t written_frames = 0;
  bool ok = true;

  int64_t silence_remaining = std::max<int64_t>(0, leading_silence_frames);
  if (max_total_frames > 0) {
    silence_remaining = std::min(silence_remaining, max_total_frames);
  }
  while (silence_remaining > 0 && alive->load() && ok) {
    const size_t n = static_cast<size_t>(
        std::min<int64_t>(static_cast<int64_t>(kChunkFrames), silence_remaining));
    std::fill_n(chunk.begin(), n, static_cast<int16_t>(0));
    DWORD written = 0;
    const DWORD bytes = static_cast<DWORD>(n * sizeof(int16_t));
    ok = WriteFile(out_file, chunk.data(), bytes, &written, nullptr) != FALSE;
    written_frames += static_cast<int64_t>(written / sizeof(int16_t));
    silence_remaining -= static_cast<int64_t>(n);
  }

  if (!src_pcm_path.empty() && ok && alive->load()) {
    HANDLE in_file =
        CreateFileW(src_pcm_path.c_str(), GENERIC_READ, FILE_SHARE_READ,
                    nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (in_file == INVALID_HANDLE_VALUE) {
      ok = false;
      *error_code = "EMPTY_PCM";
      *error_message = "Failed to open decoded PCM file";
    } else {
      while (alive->load() && ok) {
        int64_t frames_cap = static_cast<int64_t>(kChunkFrames);
        if (max_total_frames > 0) {
          const int64_t left = max_total_frames - written_frames;
          if (left <= 0) break;
          frames_cap = std::min(frames_cap, left);
        }
        DWORD bytes_read = 0;
        const DWORD bytes_to_read =
            static_cast<DWORD>(static_cast<size_t>(frames_cap) * sizeof(int16_t));
        if (!ReadFile(in_file, chunk.data(), bytes_to_read, &bytes_read,
                      nullptr)) {
          break;
        }
        const size_t n = bytes_read / sizeof(int16_t);
        if (n == 0) break;
        ApplyGainAndLimiter(chunk.data(), n, gain_db, prevent_clipping,
                            peak_limited);
        DWORD written = 0;
        const DWORD out_bytes = static_cast<DWORD>(n * sizeof(int16_t));
        ok = WriteFile(out_file, chunk.data(), out_bytes, &written, nullptr) !=
             FALSE;
        written_frames += static_cast<int64_t>(written / sizeof(int16_t));
      }
      CloseHandle(in_file);
    }
  }

  CloseHandle(out_file);
  if (!alive->load()) {
    DeleteFileW(dst_pcm_path.c_str());
    *error_code = "CANCELLED";
    *error_message = "Audio extraction cancelled";
    return false;
  }
  if (!ok || written_frames <= 0) {
    DeleteFileW(dst_pcm_path.c_str());
    if (error_code->empty()) {
      *error_code = "EMPTY_PCM";
      *error_message = "No PCM frames written";
    }
    return false;
  }
  *out_byte_length = written_frames * static_cast<int64_t>(sizeof(int16_t));
  return true;
}

}  // namespace

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int size = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (size <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(size), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      &out[0], size);
  return out;
}

ClipExtractionResult ExtractClipViaLibmpvAndMf(
    const ClipExtractionRequest& req,
    const std::shared_ptr<std::atomic<bool>>& alive) {
  ClipExtractionResult result;
  if (req.source_path.empty() || req.output_path.empty() ||
      req.end_ms <= req.start_ms) {
    result.error_code = "INVALID_ARGS";
    result.error_message = "Invalid audio extraction arguments";
    return result;
  }

  const UINT32 sample_rate =
      static_cast<UINT32>(std::clamp<int64_t>(req.sample_rate_hz, 8000, 48000));
  const UINT32 channels =
      static_cast<UINT32>(std::clamp<int64_t>(req.channels, 1, 2));
  const UINT32 bitrate_bps = static_cast<UINT32>(
      std::clamp<int64_t>(req.target_bitrate_bps, 32000, 192000));
  const int64_t clamped_delay_ms =
      std::clamp<int64_t>(req.delay_ms, kMinDelayMs, kMaxDelayMs);
  const int64_t clamped_gain_db =
      std::clamp<int64_t>(req.gain_db, kMinGainDb, kMaxGainDb);

  const int64_t clip_duration_ms = req.end_ms - req.start_ms;
  const int64_t shifted_start_ms = req.start_ms - clamped_delay_ms;
  const int64_t shifted_end_ms = req.end_ms - clamped_delay_ms;

  int64_t leading_silence_ms = 0;
  int64_t decode_start_ms = 0;
  int64_t decode_end_ms = 0;
  bool should_decode = true;
  if (shifted_end_ms <= 0) {
    leading_silence_ms = clip_duration_ms;
    should_decode = false;
  } else if (shifted_start_ms < 0) {
    leading_silence_ms = std::min(clip_duration_ms, -shifted_start_ms);
    decode_start_ms = 0;
    decode_end_ms = shifted_end_ms;
  } else {
    decode_start_ms = shifted_start_ms;
    decode_end_ms = shifted_end_ms;
  }

  const std::wstring w_dst = Utf8ToWide(req.output_path);
  const std::wstring w_temp_pcm = MakeTempSiblingPath(w_dst, L".pcm");
  ScopedFileDelete temp_pcm_cleanup(w_temp_pcm);

  if (should_decode) {
    MpvDecodeParams decode_params;
    decode_params.source_path = req.source_path;
    decode_params.pcm_output_path = WideToUtf8(w_temp_pcm);
    decode_params.sample_rate_hz = static_cast<int64_t>(sample_rate);
    decode_params.channels = static_cast<int64_t>(channels);
    decode_params.start_ms = decode_start_ms;
    decode_params.end_ms = decode_end_ms;
    decode_params.audio_track_id = req.audio_track_id;
    decode_params.http_headers = req.http_headers;
    decode_params.libmpv_path = req.libmpv_path;

    int64_t decoded_bytes = 0;
    MpvDecodeTimings timings;
    if (!DecodeRangeToRawPcmWithLibmpv(decode_params, alive, &decoded_bytes,
                                       &result.error_code,
                                       &result.error_message, nullptr,
                                       &timings)) {
      return result;
    }
    result.open_ms = timings.open_ms;
    result.seek_ms = timings.seek_ms;
    result.decode_ms = timings.decode_ms;
    result.pcm_bytes = decoded_bytes;
  }

  const int64_t leading_silence_frames =
      (leading_silence_ms * static_cast<int64_t>(sample_rate)) / 1000LL;
  const int64_t max_total_frames =
      (clip_duration_ms * static_cast<int64_t>(sample_rate)) / 1000LL;

  const ULONGLONG encode_start_tick = GetTickCount64();
  result.ok = EncodePcmFileToM4aWithMf(
      w_temp_pcm, should_decode, leading_silence_frames, max_total_frames,
      w_dst, sample_rate, channels, bitrate_bps, clamped_gain_db,
      req.prevent_clipping, alive, &result.actual_duration_ms,
      &result.peak_limited, &result.error_code, &result.error_message);
  result.encode_ms = static_cast<int64_t>(GetTickCount64() - encode_start_tick);
  return result;
}

PcmExtractionResult ExtractPcm16ViaLibmpv(
    const PcmExtractionRequest& req,
    const std::shared_ptr<std::atomic<bool>>& alive) {
  PcmExtractionResult result;
  if (req.source_path.empty() || req.output_path.empty()) {
    result.error_code = "INVALID_ARGS";
    result.error_message = "Invalid PCM extraction arguments";
    return result;
  }

  const int64_t sample_rate =
      std::clamp<int64_t>(req.sample_rate_hz, 8000, 48000);
  const int64_t clamped_start_ms = std::max<int64_t>(0, req.start_ms);
  const int64_t clamped_delay_ms =
      std::clamp<int64_t>(req.delay_ms, kMinDelayMs, kMaxDelayMs);
  const int64_t clamped_gain_db =
      std::clamp<int64_t>(req.gain_db, kMinGainDb, kMaxGainDb);
  const bool needs_dsp =
      (clamped_delay_ms != 0) || (clamped_gain_db != 0);

  if (!needs_dsp) {
    MpvDecodeParams decode_params;
    decode_params.source_path = req.source_path;
    decode_params.pcm_output_path = req.output_path;
    decode_params.sample_rate_hz = sample_rate;
    decode_params.channels = 1;
    decode_params.start_ms = clamped_start_ms;
    decode_params.end_ms =
        req.max_duration_ms > 0 ? (clamped_start_ms + req.max_duration_ms) : 0;
    decode_params.coarse_seek = req.coarse_seek;
    decode_params.probe_audio_start_pts = true;
    decode_params.lavc_downmix_to_mono = true;
    decode_params.audio_track_id = req.audio_track_id;
    decode_params.http_headers = req.http_headers;
    decode_params.libmpv_path = req.libmpv_path;
    MpvDecodeTimings timings;
    result.ok = DecodeRangeToRawPcmWithLibmpv(
        decode_params, alive, &result.byte_length, &result.error_code,
        &result.error_message, &result.actual_start_ms, &timings);
    result.first_time_pos_ms = timings.first_time_pos_ms;
    result.audio_track_count = timings.audio_track_count;
    result.open_ms = timings.open_ms;
    result.decode_ms = timings.decode_ms;
    return result;
  }

  const std::wstring w_dst = Utf8ToWide(req.output_path);
  const std::wstring w_temp_pcm = MakeTempSiblingPath(w_dst, L".raw.pcm");
  ScopedFileDelete temp_cleanup(w_temp_pcm);

  int64_t leading_silence_ms = 0;
  int64_t decode_start_ms = 0;
  int64_t decode_end_ms = 0;
  bool should_decode = true;
  const int64_t shifted_start_ms = clamped_start_ms - clamped_delay_ms;
  const bool has_duration_cap = req.max_duration_ms > 0;
  const int64_t shifted_end_ms = has_duration_cap
                                     ? (clamped_start_ms + req.max_duration_ms -
                                        clamped_delay_ms)
                                     : 0;
  if (has_duration_cap && shifted_end_ms <= 0) {
    leading_silence_ms = req.max_duration_ms;
    should_decode = false;
  } else if (shifted_start_ms < 0) {
    leading_silence_ms = has_duration_cap
                             ? std::min(req.max_duration_ms, -shifted_start_ms)
                             : -shifted_start_ms;
    decode_start_ms = 0;
    decode_end_ms = has_duration_cap ? shifted_end_ms : 0;
  } else {
    decode_start_ms = shifted_start_ms;
    decode_end_ms = has_duration_cap ? shifted_end_ms : 0;
  }

  int64_t decoded_actual_start_ms = decode_start_ms;
  MpvDecodeTimings timings;
  if (should_decode) {
    MpvDecodeParams decode_params;
    decode_params.source_path = req.source_path;
    decode_params.pcm_output_path = WideToUtf8(w_temp_pcm);
    decode_params.sample_rate_hz = sample_rate;
    decode_params.channels = 1;
    decode_params.start_ms = decode_start_ms;
    decode_params.end_ms = decode_end_ms;
    decode_params.coarse_seek = req.coarse_seek;
    decode_params.probe_audio_start_pts = true;
    decode_params.lavc_downmix_to_mono = true;
    decode_params.audio_track_id = req.audio_track_id;
    decode_params.http_headers = req.http_headers;
    decode_params.libmpv_path = req.libmpv_path;
    int64_t decoded_bytes = 0;
    if (!DecodeRangeToRawPcmWithLibmpv(decode_params, alive, &decoded_bytes,
                                       &result.error_code,
                                       &result.error_message,
                                       &decoded_actual_start_ms, &timings)) {
      return result;
    }
    result.first_time_pos_ms = timings.first_time_pos_ms;
    result.audio_track_count = timings.audio_track_count;
    result.open_ms = timings.open_ms;
    result.decode_ms = timings.decode_ms;
  }

  const int64_t leading_frames = (leading_silence_ms * sample_rate) / 1000LL;
  const int64_t max_frames =
      (has_duration_cap && !req.coarse_seek)
          ? (req.max_duration_ms * sample_rate) / 1000LL
          : 0;
  result.ok = RewritePcmFileWithDsp(
      should_decode ? w_temp_pcm : std::wstring(), w_dst, leading_frames,
      max_frames, clamped_gain_db, req.prevent_clipping, alive,
      &result.byte_length, &result.peak_limited, &result.error_code,
      &result.error_message);
  if (result.ok) {
    result.actual_start_ms = should_decode
        ? std::max<int64_t>(
              0, decoded_actual_start_ms + clamped_delay_ms - leading_silence_ms)
        : clamped_start_ms;
  }
  return result;
}

bool ExtractAudioEnvelopeWithMf(const std::wstring& src_path,
                                int64_t frame_ms,
                                int64_t max_duration_ms,
                                std::vector<uint8_t>* out_levels,
                                std::string* error_code,
                                std::string* error_message) {
  const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool should_uninit = (co_hr == S_OK || co_hr == S_FALSE);
  if (FAILED(MFStartup(MF_VERSION))) {
    if (should_uninit) CoUninitialize();
    *error_code = "MF_INIT_FAILED";
    *error_message = "Failed to initialize Windows Media Foundation";
    return false;
  }

  auto cleanup_mf = [&]() {
    MFShutdown();
    if (should_uninit) CoUninitialize();
  };

  ComScopedPtr<IMFSourceReader> reader;
  HRESULT hr =
      MFCreateSourceReaderFromURL(src_path.c_str(), nullptr, reader.Put());
  if (FAILED(hr) || !reader) {
    cleanup_mf();
    *error_code = "SOURCE_OPEN_FAILED";
    *error_message = "Failed to open media source for envelope extraction";
    return false;
  }

  hr = reader->SetStreamSelection(
      static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
  if (SUCCEEDED(hr)) {
    hr = reader->SetStreamSelection(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), TRUE);
  }
  if (FAILED(hr)) {
    cleanup_mf();
    *error_code = "NO_AUDIO_STREAM";
    *error_message = "Media source does not contain an audio stream";
    return false;
  }

  ComScopedPtr<IMFMediaType> pcm_req;
  hr = MFCreateMediaType(pcm_req.Put());
  if (SUCCEEDED(hr) && pcm_req) {
    pcm_req->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    pcm_req->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
    pcm_req->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    pcm_req->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, 16000);
    pcm_req->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 1);
    pcm_req->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, 2);
    pcm_req->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 32000);
    hr = reader->SetCurrentMediaType(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr,
        pcm_req.Get());
  }
  if (FAILED(hr)) {
    ComScopedPtr<IMFMediaType> fallback_pcm;
    if (SUCCEEDED(MFCreateMediaType(fallback_pcm.Put())) && fallback_pcm) {
      fallback_pcm->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
      fallback_pcm->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
      fallback_pcm->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
      hr = reader->SetCurrentMediaType(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr,
          fallback_pcm.Get());
    }
  }
  if (FAILED(hr)) {
    ComScopedPtr<IMFMediaType> fallback_float;
    if (SUCCEEDED(MFCreateMediaType(fallback_float.Put())) && fallback_float) {
      fallback_float->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
      fallback_float->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_Float);
      fallback_float->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 32);
      hr = reader->SetCurrentMediaType(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr,
          fallback_float.Get());
    }
  }
  if (FAILED(hr)) {
    cleanup_mf();
    *error_code = "DECODE_TYPE_FAILED";
    *error_message = "Failed to configure PCM decoder for audio envelope";
    return false;
  }

  constexpr double kTwoPi = 6.28318530717958647692;
  constexpr double kHighPassCutoffHz = 250.0;
  constexpr double kDbFloor = -60.0;

  UINT32 sample_rate = 16000;
  UINT32 channels = 1;
  UINT32 bits_per_sample = 16;
  bool is_float_32 = false;
  double hp_alpha = 0.9107;

  auto refresh_format = [&]() -> bool {
    ComScopedPtr<IMFMediaType> actual;
    if (FAILED(reader->GetCurrentMediaType(
            static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM),
            actual.Put())) ||
        !actual) {
      return false;
    }
    UINT32 sr = 16000;
    UINT32 ch = 1;
    UINT32 bps = 16;
    actual->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &sr);
    actual->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &ch);
    actual->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, &bps);
    GUID subtype = GUID_NULL;
    actual->GetGUID(MF_MT_SUBTYPE, &subtype);
    sample_rate = sr > 0 ? sr : 16000;
    channels = ch > 0 ? ch : 1;
    bits_per_sample = (bps == 32) ? 32 : 16;
    is_float_32 = (subtype == MFAudioFormat_Float && bits_per_sample == 32);
    const double rc = 1.0 / (kTwoPi * kHighPassCutoffHz);
    const double dt = 1.0 / static_cast<double>(sample_rate);
    hp_alpha = rc / (rc + dt);
    return true;
  };

  if (!refresh_format()) {
    cleanup_mf();
    *error_code = "DECODE_TYPE_FAILED";
    *error_message = "Failed to inspect PCM output format";
    return false;
  }

  const size_t safe_frame_ms =
      static_cast<size_t>(std::max<int64_t>(20, frame_ms));
  const size_t max_frames =
      std::max<size_t>(1, static_cast<size_t>(max_duration_ms) / safe_frame_ms);

  std::vector<double> bucket_sum_sq(max_frames, 0.0);
  std::vector<size_t> bucket_count(max_frames, 0);
  std::vector<size_t> bucket_zc(max_frames, 0);
  size_t max_bucket = 0;
  bool has_any_sample = false;
  double fallback_clock_ms = 0.0;
  double hp_y = 0.0;
  double hp_prev_x = 0.0;
  double prev_hp = 0.0;

  while (true) {
    DWORD stream_idx = 0;
    DWORD flags = 0;
    LONGLONG timestamp = 0;
    ComScopedPtr<IMFSample> sample;
    hr = reader->ReadSample(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0, &stream_idx,
        &flags, &timestamp, sample.Put());
    if (FAILED(hr) || (flags & MF_SOURCE_READERF_ENDOFSTREAM) != 0) break;
    if ((flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED) != 0) {
      refresh_format();
    }
    if (!sample) continue;

    const double base_ms = (timestamp >= 0)
                               ? (static_cast<double>(timestamp) / 10000.0)
                               : fallback_clock_ms;
    if (base_ms >= static_cast<double>(max_duration_ms)) break;

    ComScopedPtr<IMFMediaBuffer> buf;
    if (FAILED(sample->ConvertToContiguousBuffer(buf.Put())) || !buf) continue;
    BYTE* data = nullptr;
    DWORD max_len = 0;
    DWORD cur_len = 0;
    if (FAILED(buf->Lock(&data, &max_len, &cur_len)) || data == nullptr) {
      continue;
    }

    const size_t bytes_per_sample = (bits_per_sample == 32) ? 4 : 2;
    const size_t frame_stride = bytes_per_sample * static_cast<size_t>(channels);
    const size_t num_frames = frame_stride > 0 ? (cur_len / frame_stride) : 0;

    auto read_ch = [&](size_t frame_idx, UINT32 ch) -> double {
      const size_t off = frame_idx * static_cast<size_t>(channels) + ch;
      if (is_float_32) {
        return std::clamp(
            static_cast<double>(reinterpret_cast<const float*>(data)[off]),
            -1.0, 1.0);
      }
      if (bits_per_sample == 32) {
        return static_cast<double>(
                   reinterpret_cast<const int32_t*>(data)[off]) /
               2147483648.0;
      }
      return static_cast<double>(reinterpret_cast<const int16_t*>(data)[off]) /
             32768.0;
    };

    for (size_t k = 0; k < num_frames; ++k) {
      const double t_ms =
          base_ms +
          (static_cast<double>(k) * 1000.0) / static_cast<double>(sample_rate);
      if (t_ms < 0.0) continue;
      const size_t bucket =
          static_cast<size_t>(t_ms / static_cast<double>(safe_frame_ms));
      if (bucket >= max_frames) break;

      double mono = 0.0;
      if (channels == 1) {
        mono = read_ch(k, 0);
      } else if (channels >= 5) {
        mono = 0.75 * read_ch(k, 2) + 0.125 * read_ch(k, 0) +
               0.125 * read_ch(k, 1);
      } else {
        for (UINT32 ch = 0; ch < channels; ++ch) {
          mono += read_ch(k, ch);
        }
        mono /= static_cast<double>(channels);
      }

      hp_y = hp_alpha * (hp_y + mono - hp_prev_x);
      hp_prev_x = mono;
      bucket_sum_sq[bucket] += hp_y * hp_y;
      ++bucket_count[bucket];
      if ((hp_y >= 0.0 && prev_hp < 0.0) || (hp_y < 0.0 && prev_hp >= 0.0)) {
        ++bucket_zc[bucket];
      }
      prev_hp = hp_y;
      if (bucket > max_bucket) max_bucket = bucket;
      has_any_sample = true;
    }

    fallback_clock_ms =
        base_ms + (static_cast<double>(num_frames) * 1000.0) /
                      static_cast<double>(sample_rate);
    buf->Unlock();
  }

  reader.Reset();
  cleanup_mf();

  if (!has_any_sample) {
    *error_code = "EMPTY_ENVELOPE";
    *error_message = "No audio frames decoded for alignment";
    return false;
  }

  const size_t total_buckets = max_bucket + 1;
  out_levels->assign(total_buckets, 0);
  for (size_t b = 0; b < total_buckets; ++b) {
    if (bucket_count[b] == 0) continue;
    const double rms =
        std::sqrt(bucket_sum_sq[b] / static_cast<double>(bucket_count[b]));
    const double zcr =
        static_cast<double>(bucket_zc[b]) / static_cast<double>(bucket_count[b]);
    const double voice_w = zcr > 0.35 ? 0.45 : 1.0;
    const double energy = rms * voice_w;
    const double db = 20.0 * std::log10(energy + 1e-5);
    const double scaled =
        std::clamp((db - kDbFloor) / (-kDbFloor) * 255.0, 0.0, 255.0);
    (*out_levels)[b] = static_cast<uint8_t>(std::lround(scaled));
  }
  return true;
}

bool ExtractPcm16WithMf(const std::wstring& src_path,
                        const std::wstring& dst_path,
                        int64_t target_sample_rate,
                        int64_t max_duration_ms,
                        const std::shared_ptr<std::atomic<bool>>& alive,
                        int64_t* out_byte_length,
                        std::string* error_code,
                        std::string* error_message) {
  const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool should_uninit = (co_hr == S_OK || co_hr == S_FALSE);
  if (FAILED(MFStartup(MF_VERSION))) {
    if (should_uninit) CoUninitialize();
    *error_code = "MF_INIT_FAILED";
    *error_message = "Failed to initialize Windows Media Foundation";
    return false;
  }
  auto cleanup_mf = [&]() {
    MFShutdown();
    if (should_uninit) CoUninitialize();
  };

  ComScopedPtr<IMFSourceReader> reader;
  HRESULT hr =
      MFCreateSourceReaderFromURL(src_path.c_str(), nullptr, reader.Put());
  if (FAILED(hr) || !reader) {
    cleanup_mf();
    *error_code = "SOURCE_OPEN_FAILED";
    *error_message = "Failed to open media source for PCM extraction";
    return false;
  }
  hr = reader->SetStreamSelection(
      static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
  if (SUCCEEDED(hr)) {
    hr = reader->SetStreamSelection(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), TRUE);
  }
  if (FAILED(hr)) {
    cleanup_mf();
    *error_code = "NO_AUDIO_STREAM";
    *error_message = "Media source does not contain an audio stream";
    return false;
  }

  const UINT32 req_sr =
      static_cast<UINT32>(std::max<int64_t>(8000, target_sample_rate));
  ComScopedPtr<IMFMediaType> pcm_req;
  hr = MFCreateMediaType(pcm_req.Put());
  if (SUCCEEDED(hr) && pcm_req) {
    pcm_req->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    pcm_req->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
    pcm_req->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    pcm_req->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, req_sr);
    pcm_req->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 1);
    pcm_req->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, 2);
    pcm_req->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, req_sr * 2);
    hr = reader->SetCurrentMediaType(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr,
        pcm_req.Get());
  }
  if (FAILED(hr)) {
    ComScopedPtr<IMFMediaType> fallback_pcm;
    if (SUCCEEDED(MFCreateMediaType(fallback_pcm.Put())) && fallback_pcm) {
      fallback_pcm->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
      fallback_pcm->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
      fallback_pcm->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
      hr = reader->SetCurrentMediaType(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr,
          fallback_pcm.Get());
    }
  }
  if (FAILED(hr)) {
    ComScopedPtr<IMFMediaType> fallback_float;
    if (SUCCEEDED(MFCreateMediaType(fallback_float.Put())) && fallback_float) {
      fallback_float->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
      fallback_float->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_Float);
      fallback_float->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 32);
      hr = reader->SetCurrentMediaType(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr,
          fallback_float.Get());
    }
  }
  if (FAILED(hr)) {
    cleanup_mf();
    *error_code = "DECODE_TYPE_FAILED";
    *error_message = "Failed to configure PCM decoder";
    return false;
  }

  HANDLE out_file = CreateFileW(dst_path.c_str(), GENERIC_WRITE, 0, nullptr,
                                CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (out_file == INVALID_HANDLE_VALUE) {
    cleanup_mf();
    *error_code = "OUTPUT_OPEN_FAILED";
    *error_message = "Failed to create temporary PCM file";
    return false;
  }

  UINT32 sample_rate = req_sr;
  UINT32 channels = 1;
  UINT32 bits_per_sample = 16;
  bool is_float_32 = false;
  auto refresh_format = [&]() -> bool {
    ComScopedPtr<IMFMediaType> actual;
    if (FAILED(reader->GetCurrentMediaType(
            static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM),
            actual.Put())) ||
        !actual) {
      return false;
    }
    UINT32 sr = req_sr, ch = 1, bps = 16;
    actual->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &sr);
    actual->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &ch);
    actual->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, &bps);
    GUID subtype = GUID_NULL;
    actual->GetGUID(MF_MT_SUBTYPE, &subtype);
    sample_rate = sr > 0 ? sr : req_sr;
    channels = ch > 0 ? ch : 1;
    bits_per_sample = (bps == 32) ? 32 : 16;
    is_float_32 = (subtype == MFAudioFormat_Float && bits_per_sample == 32);
    return true;
  };
  refresh_format();

  int64_t total_written = 0;
  double resample_pos = 0.0;
  std::vector<int16_t> chunk;
  chunk.reserve(16384);

  while (alive->load()) {
    DWORD stream_idx = 0;
    DWORD flags = 0;
    LONGLONG timestamp = 0;
    ComScopedPtr<IMFSample> sample;
    hr = reader->ReadSample(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0, &stream_idx,
        &flags, &timestamp, sample.Put());
    if (FAILED(hr) || (flags & MF_SOURCE_READERF_ENDOFSTREAM) != 0) break;
    if ((flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED) != 0) {
      refresh_format();
    }
    if (!sample) continue;
    if (max_duration_ms > 0 && timestamp >= 0 &&
        static_cast<double>(timestamp) / 10000.0 >=
            static_cast<double>(max_duration_ms)) {
      break;
    }

    ComScopedPtr<IMFMediaBuffer> buf;
    if (FAILED(sample->ConvertToContiguousBuffer(buf.Put())) || !buf) continue;
    BYTE* data = nullptr;
    DWORD max_len = 0, cur_len = 0;
    if (FAILED(buf->Lock(&data, &max_len, &cur_len)) || data == nullptr) {
      continue;
    }

    const size_t bps_bytes = (bits_per_sample == 32) ? 4 : 2;
    const size_t stride = bps_bytes * static_cast<size_t>(channels);
    const size_t num_frames = stride > 0 ? (cur_len / stride) : 0;

    auto read_mono = [&](size_t idx) -> double {
      auto read_ch = [&](UINT32 ch) -> double {
        const size_t off = idx * static_cast<size_t>(channels) + ch;
        if (is_float_32) {
          return std::clamp(
              static_cast<double>(reinterpret_cast<const float*>(data)[off]),
              -1.0, 1.0);
        }
        if (bits_per_sample == 32) {
          return static_cast<double>(
                     reinterpret_cast<const int32_t*>(data)[off]) /
                 2147483648.0;
        }
        return static_cast<double>(
                   reinterpret_cast<const int16_t*>(data)[off]) /
               32768.0;
      };
      if (channels == 1) return read_ch(0);
      if (channels >= 5) {
        return 0.75 * read_ch(2) + 0.125 * read_ch(0) + 0.125 * read_ch(1);
      }
      double sum = 0.0;
      for (UINT32 ch = 0; ch < channels; ++ch) sum += read_ch(ch);
      return sum / static_cast<double>(channels);
    };

    chunk.clear();
    if (sample_rate == req_sr) {
      for (size_t k = 0; k < num_frames; ++k) {
        const double v = std::clamp(read_mono(k) * 32767.0, -32768.0, 32767.0);
        chunk.push_back(static_cast<int16_t>(std::lround(v)));
      }
    } else if (num_frames > 0) {
      const double step =
          static_cast<double>(sample_rate) / static_cast<double>(req_sr);
      while (resample_pos < static_cast<double>(num_frames)) {
        const size_t i0 = static_cast<size_t>(resample_pos);
        const double v =
            std::clamp(read_mono(i0) * 32767.0, -32768.0, 32767.0);
        chunk.push_back(static_cast<int16_t>(std::lround(v)));
        resample_pos += step;
      }
      resample_pos -= static_cast<double>(num_frames);
    }

    if (!chunk.empty()) {
      DWORD written = 0;
      const DWORD bytes_to_write =
          static_cast<DWORD>(chunk.size() * sizeof(int16_t));
      WriteFile(out_file, chunk.data(), bytes_to_write, &written, nullptr);
      total_written += static_cast<int64_t>(written);
    }
    buf->Unlock();
  }

  CloseHandle(out_file);
  reader.Reset();
  cleanup_mf();

  if (total_written <= 0) {
    *error_code = "EMPTY_PCM";
    *error_message = "No audio frames decoded for alignment";
    return false;
  }
  *out_byte_length = total_written;
  return true;
}

}  // namespace echo_media
