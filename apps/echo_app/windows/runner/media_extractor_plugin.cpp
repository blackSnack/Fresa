#include "media_extractor_plugin.h"

#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mferror.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cstdint>
#include <string>
#include <utility>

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

bool ReadInt64Arg(const flutter::EncodableValue* args,
                  const char* key,
                  int64_t* out_val) {
  if (args == nullptr || out_val == nullptr) return false;
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return false;
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return false;
  if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
    *out_val = *i64;
    return true;
  }
  if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
    *out_val = static_cast<int64_t>(*i32);
    return true;
  }
  return false;
}

bool ExtractAudioClipWithMf(const std::wstring& src_path,
                            const std::wstring& dst_path,
                            int64_t start_ms,
                            int64_t end_ms,
                            int64_t* actual_duration_ms,
                            std::string* error_code,
                            std::string* error_message) {
  const HRESULT co_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool should_uninit = (co_hr == S_OK || co_hr == S_FALSE);
  const HRESULT mf_hr = MFStartup(MF_VERSION);
  if (FAILED(mf_hr)) {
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
  HRESULT hr = MFCreateSourceReaderFromURL(src_path.c_str(), nullptr, reader.Put());
  if (FAILED(hr) || !reader) {
    cleanup_mf();
    *error_code = "SOURCE_OPEN_FAILED";
    *error_message = "Failed to open media source for audio extraction";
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

  constexpr UINT32 kSampleRate = 44100;
  constexpr UINT32 kChannels = 1;
  ComScopedPtr<IMFMediaType> pcm_req;
  hr = MFCreateMediaType(pcm_req.Put());
  if (SUCCEEDED(hr) && pcm_req) {
    pcm_req->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    pcm_req->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
    pcm_req->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    pcm_req->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, kSampleRate);
    pcm_req->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, kChannels);
    pcm_req->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, kChannels * 2);
    pcm_req->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND,
                       kSampleRate * kChannels * 2);
    hr = reader->SetCurrentMediaType(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr,
        pcm_req.Get());
  }
  if (FAILED(hr)) {
    cleanup_mf();
    *error_code = "DECODE_TYPE_FAILED";
    *error_message = "Failed to configure PCM audio decoder";
    return false;
  }

  ComScopedPtr<IMFMediaType> actual_pcm;
  hr = reader->GetCurrentMediaType(
      static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), actual_pcm.Put());
  if (FAILED(hr) || !actual_pcm) {
    cleanup_mf();
    *error_code = "DECODE_TYPE_FAILED";
    *error_message = "Failed to inspect decoded PCM audio format";
    return false;
  }

  const LONGLONG start_hns = std::max<int64_t>(0, start_ms) * 10000LL;
  const LONGLONG end_hns = std::max<int64_t>(start_ms + 100, end_ms) * 10000LL;

  PROPVARIANT seek_pos;
  PropVariantInit(&seek_pos);
  seek_pos.vt = VT_I8;
  seek_pos.hVal.QuadPart = start_hns;
  reader->SetCurrentPosition(GUID_NULL, seek_pos);
  PropVariantClear(&seek_pos);

  ComScopedPtr<IMFAttributes> sink_attrs;
  if (SUCCEEDED(MFCreateAttributes(sink_attrs.Put(), 1)) && sink_attrs) {
    sink_attrs->SetGUID(MF_TRANSCODE_CONTAINERTYPE,
                        MFTranscodeContainerType_MPEG4);
  }

  ComScopedPtr<IMFSinkWriter> writer;
  hr = MFCreateSinkWriterFromURL(dst_path.c_str(), nullptr, sink_attrs.Get(),
                                 writer.Put());
  if (FAILED(hr) || !writer) {
    cleanup_mf();
    *error_code = "SINK_OPEN_FAILED";
    *error_message = "Failed to create M4A output sink writer";
    return false;
  }

  DWORD out_stream_idx = 0;
  HRESULT add_hr = E_FAIL;
  for (const UINT32 avg_bps : {8000u, 12000u, 16000u}) {
    ComScopedPtr<IMFMediaType> aac_type;
    if (FAILED(MFCreateMediaType(aac_type.Put())) || !aac_type) continue;
    aac_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    aac_type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
    aac_type->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    aac_type->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, kSampleRate);
    aac_type->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, kChannels);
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

  hr = writer->SetInputMediaType(out_stream_idx, actual_pcm.Get(), nullptr);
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

  LONGLONG first_sample_hns = -1;
  LONGLONG last_end_hns = 0;
  int sample_count = 0;

  while (true) {
    DWORD stream_idx = 0;
    DWORD flags = 0;
    LONGLONG timestamp = 0;
    ComScopedPtr<IMFSample> sample;
    hr = reader->ReadSample(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0, &stream_idx,
        &flags, &timestamp, sample.Put());
    if (FAILED(hr)) break;
    if ((flags & MF_SOURCE_READERF_ENDOFSTREAM) != 0) break;
    if (!sample) continue;

    LONGLONG dur = 0;
    sample->GetSampleDuration(&dur);
    if (timestamp + dur <= start_hns) {
      continue;
    }
    if (timestamp >= end_hns) {
      break;
    }

    if (first_sample_hns < 0) {
      first_sample_hns = timestamp;
    }
    const LONGLONG rel_time = timestamp - first_sample_hns;
    sample->SetSampleTime(rel_time);
    last_end_hns = rel_time + dur;

    hr = writer->WriteSample(out_stream_idx, sample.Get());
    if (FAILED(hr)) break;
    ++sample_count;
  }

  if (FAILED(hr) || sample_count == 0) {
    writer.Reset();
    DeleteFileW(dst_path.c_str());
    cleanup_mf();
    *error_code = "EMPTY_SEGMENT";
    *error_message = "No audio frames extracted in requested range";
    return false;
  }

  hr = writer->Finalize();
  writer.Reset();
  reader.Reset();
  cleanup_mf();

  if (FAILED(hr)) {
    DeleteFileW(dst_path.c_str());
    *error_code = "FINALIZE_FAILED";
    *error_message = "Failed to finalize M4A container";
    return false;
  }

  *actual_duration_ms = std::max<int64_t>(1, last_end_hns / 10000LL);
  return true;
}

}  // namespace

MediaExtractorPlugin::MediaExtractorPlugin(flutter::BinaryMessenger* messenger,
                                           UiTaskPoster ui_poster)
    : ui_poster_(std::move(ui_poster)),
      alive_(std::make_shared<std::atomic<bool>>(true)) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "app.echospeak/media_extractor",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
}

MediaExtractorPlugin::~MediaExtractorPlugin() {
  alive_->store(false);
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
  std::vector<std::thread> to_join;
  {
    std::lock_guard<std::mutex> lock(workers_mutex_);
    to_join.swap(workers_);
  }
  for (auto& t : to_join) {
    if (t.joinable()) {
      t.join();
    }
  }
}

void MediaExtractorPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != "extractClipToM4a") {
    result->NotImplemented();
    return;
  }

  const std::string source_path = ReadStringArg(call.arguments(), "sourcePath");
  const std::string output_path = ReadStringArg(call.arguments(), "outputPath");
  int64_t start_ms = 0;
  int64_t end_ms = 0;
  if (source_path.empty() || output_path.empty() ||
      !ReadInt64Arg(call.arguments(), "startMs", &start_ms) ||
      !ReadInt64Arg(call.arguments(), "endMs", &end_ms) || end_ms <= start_ms) {
    result->Error("INVALID_ARGS", "Invalid audio extraction arguments");
    return;
  }

  const std::wstring w_src = Utf8ToWide(source_path);
  const std::wstring w_dst = Utf8ToWide(output_path);
  auto shared_result = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
      std::move(result));
  auto alive = alive_;
  auto poster = ui_poster_;

  std::lock_guard<std::mutex> lock(workers_mutex_);
  workers_.emplace_back([w_src, w_dst, start_ms, end_ms, output_path,
                         shared_result, alive, poster]() {
    int64_t actual_dur_ms = 0;
    std::string err_code;
    std::string err_msg;
    const bool ok = ExtractAudioClipWithMf(w_src, w_dst, start_ms, end_ms,
                                           &actual_dur_ms, &err_code, &err_msg);

    if (!alive->load()) return;
    poster([alive, shared_result, ok, output_path, actual_dur_ms, err_code,
            err_msg]() {
      if (!alive->load()) return;
      if (ok) {
        flutter::EncodableMap payload;
        payload[flutter::EncodableValue("outputPath")] =
            flutter::EncodableValue(output_path);
        payload[flutter::EncodableValue("durationMs")] =
            flutter::EncodableValue(actual_dur_ms);
        shared_result->Success(flutter::EncodableValue(std::move(payload)));
      } else {
        shared_result->Error(err_code, err_msg);
      }
    });
  });
}
