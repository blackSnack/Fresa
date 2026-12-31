#include "media_extractor_plugin.h"

#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

#include "media_extractor_core.h"

namespace {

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

bool ReadBoolArg(const flutter::EncodableValue* args,
                 const char* key,
                 bool default_val) {
  if (args == nullptr) return default_val;
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return default_val;
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return default_val;
  if (const auto* b = std::get_if<bool>(&it->second)) {
    return *b;
  }
  return default_val;
}

std::vector<std::pair<std::string, std::string>> ReadHeadersArg(
    const flutter::EncodableValue* args,
    const char* key) {
  std::vector<std::pair<std::string, std::string>> out;
  if (args == nullptr) return out;
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (map == nullptr) return out;
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return out;
  const auto* hdr_map = std::get_if<flutter::EncodableMap>(&it->second);
  if (hdr_map == nullptr) return out;
  for (const auto& entry : *hdr_map) {
    const auto* k = std::get_if<std::string>(&entry.first);
    const auto* v = std::get_if<std::string>(&entry.second);
    if (k != nullptr && v != nullptr && !k->empty()) {
      out.emplace_back(*k, *v);
    }
  }
  return out;
}

}  // namespace

MediaExtractorPlugin::MediaExtractorPlugin(flutter::BinaryMessenger* messenger,
                                           UiTaskPoster ui_poster)
    : ui_poster_(std::move(ui_poster)) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "app.echospeak/media_extractor",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
}

MediaExtractorPlugin::~MediaExtractorPlugin() {
  cancellation_registry_.Shutdown();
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
  if (call.method_name() == "cancelExtraction") {
    const std::string extraction_id =
        ReadStringArg(call.arguments(), "extractionId");
    cancellation_registry_.Cancel(extraction_id);
    result->Success();
    return;
  }

  if (call.method_name() == "extractPcm16ToFile") {
    echo_media::PcmExtractionRequest req;
    const std::string extraction_id =
        ReadStringArg(call.arguments(), "extractionId");
    req.source_path = ReadStringArg(call.arguments(), "sourcePath");
    req.output_path = ReadStringArg(call.arguments(), "outputPath");
    req.audio_track_id = ReadStringArg(call.arguments(), "audioTrackId");
    req.http_headers = ReadHeadersArg(call.arguments(), "httpHeaders");
    req.prevent_clipping =
        ReadBoolArg(call.arguments(), "preventClipping", true);
    req.coarse_seek = ReadBoolArg(call.arguments(), "coarseSeek", false);
    ReadInt64Arg(call.arguments(), "sampleRate", &req.sample_rate_hz);
    ReadInt64Arg(call.arguments(), "startMs", &req.start_ms);
    ReadInt64Arg(call.arguments(), "maxDurationMs", &req.max_duration_ms);
    ReadInt64Arg(call.arguments(), "delayMs", &req.delay_ms);
    ReadInt64Arg(call.arguments(), "gainDb", &req.gain_db);
    if (req.start_ms < 0) req.start_ms = 0;
    if (req.source_path.empty() || req.output_path.empty()) {
      result->Error("INVALID_ARGS", "Invalid PCM extraction arguments");
      return;
    }
    auto task_alive = cancellation_registry_.Register(extraction_id);
    auto shared_result =
        std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
            std::move(result));
    auto plugin_alive = cancellation_registry_.plugin_alive();
    auto poster = ui_poster_;
    std::lock_guard<std::mutex> lock(workers_mutex_);
    workers_.emplace_back([this, extraction_id, req = std::move(req),
                           shared_result, plugin_alive, task_alive, poster]() {
      auto res = echo_media::ExtractPcm16ViaLibmpv(req, task_alive);
      const bool is_http =
          req.source_path.rfind("http://", 0) == 0 ||
          req.source_path.rfind("https://", 0) == 0;
      const bool requires_libmpv_opts = !req.http_headers.empty() ||
                                        !req.audio_track_id.empty() ||
                                        req.start_ms > 0 || req.delay_ms != 0 ||
                                        req.gain_db != 0;
      const bool definitive_mpv_error =
          res.error_code == "CANCELLED" ||
          res.error_code == "NO_AUDIO_STREAM" ||
          res.error_code == "READ_FAILED" ||
          res.error_code == "OPEN_TIMEOUT" ||
          res.error_code == "READ_TIMEOUT" ||
          res.error_code == "AUDIO_OUTPUT_UNAVAILABLE" ||
          (is_http && res.error_code == "SOURCE_OPEN_FAILED");
      if (!res.ok && !requires_libmpv_opts && !definitive_mpv_error &&
          !is_http && task_alive->load() && plugin_alive->load()) {
        res.ok = echo_media::ExtractPcm16WithMf(
            echo_media::Utf8ToWide(req.source_path),
            echo_media::Utf8ToWide(req.output_path), req.sample_rate_hz,
            req.max_duration_ms, task_alive, &res.byte_length, &res.error_code,
            &res.error_message);
      }
      cancellation_registry_.Finish(extraction_id);
      if (!plugin_alive->load()) return;
      poster([plugin_alive, shared_result, output_path = req.output_path,
              sample_rate = req.sample_rate_hz, res = std::move(res)]() {
        if (!plugin_alive->load()) return;
        if (res.ok) {
          flutter::EncodableMap payload;
          payload[flutter::EncodableValue("outputPath")] =
              flutter::EncodableValue(output_path);
          payload[flutter::EncodableValue("sampleRate")] =
              flutter::EncodableValue(sample_rate);
          payload[flutter::EncodableValue("byteLength")] =
              flutter::EncodableValue(res.byte_length);
          payload[flutter::EncodableValue("actualStartMs")] =
              flutter::EncodableValue(res.actual_start_ms);
          payload[flutter::EncodableValue("firstTimePosMs")] =
              flutter::EncodableValue(res.first_time_pos_ms);
          payload[flutter::EncodableValue("audioTrackCount")] =
              flutter::EncodableValue(res.audio_track_count);
          payload[flutter::EncodableValue("openMs")] =
              flutter::EncodableValue(res.open_ms);
          payload[flutter::EncodableValue("decodeMs")] =
              flutter::EncodableValue(res.decode_ms);
          payload[flutter::EncodableValue("peakLimited")] =
              flutter::EncodableValue(res.peak_limited);
          shared_result->Success(flutter::EncodableValue(std::move(payload)));
        } else {
          shared_result->Error(res.error_code, res.error_message);
        }
      });
    });
    return;
  }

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
    const std::wstring w_src = echo_media::Utf8ToWide(source_path);
    auto shared_result =
        std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
            std::move(result));
    auto alive = cancellation_registry_.plugin_alive();
    auto poster = ui_poster_;
    std::lock_guard<std::mutex> lock(workers_mutex_);
    workers_.emplace_back([w_src, frame_ms, max_duration_ms, shared_result,
                           alive, poster]() {
      std::vector<uint8_t> levels;
      std::string err_code;
      std::string err_msg;
      const bool ok = echo_media::ExtractAudioEnvelopeWithMf(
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

  echo_media::ClipExtractionRequest req;
  const std::string extraction_id =
      ReadStringArg(call.arguments(), "extractionId");
  req.source_path = ReadStringArg(call.arguments(), "sourcePath");
  req.output_path = ReadStringArg(call.arguments(), "outputPath");
  req.audio_track_id = ReadStringArg(call.arguments(), "audioTrackId");
  req.http_headers = ReadHeadersArg(call.arguments(), "httpHeaders");
  req.prevent_clipping = ReadBoolArg(call.arguments(), "preventClipping", true);
  ReadInt64Arg(call.arguments(), "delayMs", &req.delay_ms);
  ReadInt64Arg(call.arguments(), "gainDb", &req.gain_db);
  ReadInt64Arg(call.arguments(), "sampleRateHz", &req.sample_rate_hz);
  ReadInt64Arg(call.arguments(), "channels", &req.channels);
  ReadInt64Arg(call.arguments(), "targetBitrateBps", &req.target_bitrate_bps);
  if (req.source_path.empty() || req.output_path.empty() ||
      !ReadInt64Arg(call.arguments(), "startMs", &req.start_ms) ||
      !ReadInt64Arg(call.arguments(), "endMs", &req.end_ms) ||
      req.end_ms <= req.start_ms) {
    result->Error("INVALID_ARGS", "Invalid audio extraction arguments");
    return;
  }

  auto task_alive = cancellation_registry_.Register(extraction_id);
  auto shared_result =
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
          std::move(result));
  auto plugin_alive = cancellation_registry_.plugin_alive();
  auto poster = ui_poster_;

  std::lock_guard<std::mutex> lock(workers_mutex_);
  workers_.emplace_back([this, extraction_id, req = std::move(req),
                         shared_result, plugin_alive, task_alive, poster]() {
    auto res = echo_media::ExtractClipViaLibmpvAndMf(req, task_alive);
    cancellation_registry_.Finish(extraction_id);
    if (!plugin_alive->load()) return;
    poster([plugin_alive, shared_result, output_path = req.output_path,
            res = std::move(res)]() {
      if (!plugin_alive->load()) return;
      if (res.ok) {
        flutter::EncodableMap payload;
        payload[flutter::EncodableValue("outputPath")] =
            flutter::EncodableValue(output_path);
        payload[flutter::EncodableValue("durationMs")] =
            flutter::EncodableValue(res.actual_duration_ms);
        payload[flutter::EncodableValue("peakLimited")] =
            flutter::EncodableValue(res.peak_limited);
        payload[flutter::EncodableValue("openMs")] =
            flutter::EncodableValue(res.open_ms);
        payload[flutter::EncodableValue("seekMs")] =
            flutter::EncodableValue(res.seek_ms);
        payload[flutter::EncodableValue("decodeMs")] =
            flutter::EncodableValue(res.decode_ms);
        payload[flutter::EncodableValue("encodeMs")] =
            flutter::EncodableValue(res.encode_ms);
        payload[flutter::EncodableValue("pcmBytes")] =
            flutter::EncodableValue(res.pcm_bytes);
        shared_result->Success(flutter::EncodableValue(std::move(payload)));
      } else {
        shared_result->Error(res.error_code, res.error_message);
      }
    });
  });
}
