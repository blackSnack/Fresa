#include "media_extractor_plugin.h"

#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mferror.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <string>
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
  HRESULT hr = MFCreateSourceReaderFromURL(src_path.c_str(), nullptr, reader.Put());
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

  const size_t safe_frame_ms = static_cast<size_t>(std::max<int64_t>(20, frame_ms));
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
    if (FAILED(buf->Lock(&data, &max_len, &cur_len)) || data == nullptr) continue;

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
        return static_cast<double>(reinterpret_cast<const int32_t*>(data)[off]) /
               2147483648.0;
      }
      return static_cast<double>(reinterpret_cast<const int16_t*>(data)[off]) /
             32768.0;
    };

    for (size_t k = 0; k < num_frames; ++k) {
      const double t_ms =
          base_ms + (static_cast<double>(k) * 1000.0) / static_cast<double>(sample_rate);
      if (t_ms < 0.0) continue;
      const size_t bucket =
          static_cast<size_t>(t_ms / static_cast<double>(safe_frame_ms));
      if (bucket >= max_frames) break;

      double mono = 0.0;
      if (channels == 1) {
        mono = read_ch(k, 0);
      } else if (channels >= 5) {
        // SMPTE 5.1/7.1 layout: FL(0), FR(1), FC(2), LFE(3), BL(4)...
        // Prioritize Center channel dialogue while excluding LFE & surrounds.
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
        base_ms +
        (static_cast<double>(num_frames) * 1000.0) / static_cast<double>(sample_rate);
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
  if (call.method_name() == "extractAudioEnvelope") {
    const std::string source_path = ReadStringArg(call.arguments(), "sourcePath");
    int64_t frame_ms = 100;
    int64_t max_duration_ms = 600000;
    ReadInt64Arg(call.arguments(), "frameMs", &frame_ms);
    ReadInt64Arg(call.arguments(), "maxDurationMs", &max_duration_ms);
    if (source_path.empty()) {
      result->Error("INVALID_ARGS", "Invalid audio envelope arguments");
      return;
    }
    const std::wstring w_src = Utf8ToWide(source_path);
    auto shared_result =
        std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
            std::move(result));
    auto alive = alive_;
    auto poster = ui_poster_;
    std::lock_guard<std::mutex> lock(workers_mutex_);
    workers_.emplace_back([w_src, frame_ms, max_duration_ms, shared_result,
                           alive, poster]() {
      std::vector<uint8_t> levels;
      std::string err_code;
      std::string err_msg;
      const bool ok = ExtractAudioEnvelopeWithMf(
          w_src, frame_ms, max_duration_ms, &levels, &err_code, &err_msg);
      if (!alive->load()) return;
      poster([alive, shared_result, ok, frame_ms, levels = std::move(levels),
              err_code, err_msg]() mutable {
        if (!alive->load()) return;
        if (ok) {
          flutter::EncodableMap payload;
          payload[flutter::EncodableValue("frameMs")] =
              flutter::EncodableValue(frame_ms);
          payload[flutter::EncodableValue("levels")] =
              flutter::EncodableValue(std::move(levels));
          shared_result->Success(flutter::EncodableValue(std::move(payload)));
        } else {
          shared_result->Error(err_code, err_msg);
        }
      });
    });
    return;
  }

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
