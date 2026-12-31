#ifndef RUNNER_MEDIA_EXTRACTOR_CORE_H_
#define RUNNER_MEDIA_EXTRACTOR_CORE_H_

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace echo_media {

// Thread-safe cancellation registry shared by MediaExtractorPlugin workers.
//
// - Named requests (non-empty `extraction_id`) receive an isolated per-request
//   cancellation flag so `Cancel(id)` only aborts that request while leaving
//   other active requests and plugin lifetime intact.
// - Anonymous requests (empty `extraction_id`, e.g. legacy PCM callers) share
//   the plugin-lifetime `plugin_alive_` flag so `Shutdown()` cancels them
//   immediately instead of blocking `~MediaExtractorPlugin()` on `thread::join`.
class ExtractionCancellationRegistry {
 public:
  ExtractionCancellationRegistry()
      : plugin_alive_(std::make_shared<std::atomic<bool>>(true)) {}

  std::shared_ptr<std::atomic<bool>> plugin_alive() const {
    return plugin_alive_;
  }

  std::shared_ptr<std::atomic<bool>> Register(
      const std::string& extraction_id) {
    if (extraction_id.empty()) {
      return plugin_alive_;
    }
    auto task_alive = std::make_shared<std::atomic<bool>>(true);
    std::lock_guard<std::mutex> lock(mutex_);
    if (!plugin_alive_->load()) {
      task_alive->store(false);
      return task_alive;
    }
    if (cancelled_ids_.erase(extraction_id) > 0) {
      task_alive->store(false);
      return task_alive;
    }
    active_[extraction_id] = task_alive;
    return task_alive;
  }

  void Finish(const std::string& extraction_id) {
    if (extraction_id.empty()) return;
    std::lock_guard<std::mutex> lock(mutex_);
    active_.erase(extraction_id);
    cancelled_ids_.erase(extraction_id);
  }

  void Cancel(const std::string& extraction_id) {
    if (extraction_id.empty()) return;
    std::lock_guard<std::mutex> lock(mutex_);
    auto it = active_.find(extraction_id);
    if (it != active_.end()) {
      it->second->store(false);
    } else if (plugin_alive_->load()) {
      cancelled_ids_.insert(extraction_id);
    }
  }

  void Shutdown() {
    std::lock_guard<std::mutex> lock(mutex_);
    plugin_alive_->store(false);
    for (auto& kv : active_) {
      kv.second->store(false);
    }
    active_.clear();
    cancelled_ids_.clear();
  }

 private:
  std::shared_ptr<std::atomic<bool>> plugin_alive_;
  std::mutex mutex_;
  std::unordered_map<std::string, std::shared_ptr<std::atomic<bool>>> active_;
  std::unordered_set<std::string> cancelled_ids_;
};

struct ClipExtractionRequest {
  std::string source_path;
  std::string output_path;
  int64_t start_ms = 0;
  int64_t end_ms = 0;
  int64_t sample_rate_hz = 44100;
  int64_t channels = 1;
  int64_t target_bitrate_bps = 64000;
  std::string audio_track_id;
  int64_t delay_ms = 0;
  int64_t gain_db = 0;
  bool prevent_clipping = true;
  std::vector<std::pair<std::string, std::string>> http_headers;
  // Optional override path to libmpv-2.dll (empty uses default module lookup).
  std::wstring libmpv_path;
};

struct ClipExtractionResult {
  bool ok = false;
  int64_t actual_duration_ms = 0;
  bool peak_limited = false;
  int64_t open_ms = 0;
  int64_t seek_ms = 0;
  int64_t decode_ms = 0;
  int64_t encode_ms = 0;
  int64_t pcm_bytes = 0;
  std::string error_code;
  std::string error_message;
};

struct PcmExtractionRequest {
  std::string source_path;
  std::string output_path;
  int64_t sample_rate_hz = 16000;
  int64_t start_ms = 0;
  int64_t max_duration_ms = 0;
  bool coarse_seek = false;
  std::string audio_track_id;
  int64_t delay_ms = 0;
  int64_t gain_db = 0;
  bool prevent_clipping = true;
  std::vector<std::pair<std::string, std::string>> http_headers;
  std::wstring libmpv_path;
};

struct PcmExtractionResult {
  bool ok = false;
  int64_t byte_length = 0;
  int64_t actual_start_ms = 0;
  int64_t first_time_pos_ms = -1;
  int64_t audio_track_count = 0;
  int64_t open_ms = 0;
  int64_t decode_ms = 0;
  bool peak_limited = false;
  std::string error_code;
  std::string error_message;
};

std::wstring Utf8ToWide(const std::string& utf8);

// Decodes via libmpv (forwarding HTTP headers and track selection), applies
// exact sample-domain delay shifting, dB gain, and optional soft-knee
// anti-clipping limiting, then encodes AAC-LC M4A via Windows Media Foundation.
ClipExtractionResult ExtractClipViaLibmpvAndMf(
    const ClipExtractionRequest& req,
    const std::shared_ptr<std::atomic<bool>>& alive);

// Decodes mono s16le PCM via libmpv with HTTP headers, track selection,
// delay shifting, dB gain, and optional anti-clipping limiting.
PcmExtractionResult ExtractPcm16ViaLibmpv(
    const PcmExtractionRequest& req,
    const std::shared_ptr<std::atomic<bool>>& alive);

// Legacy Media Foundation fallback helpers retained for PCM callers without
// libmpv-only parameters and for the existing extractAudioEnvelope endpoint.
bool ExtractPcm16WithMf(const std::wstring& src_path,
                        const std::wstring& dst_path,
                        int64_t target_sample_rate,
                        int64_t max_duration_ms,
                        const std::shared_ptr<std::atomic<bool>>& alive,
                        int64_t* out_byte_length,
                        std::string* error_code,
                        std::string* error_message);

bool ExtractAudioEnvelopeWithMf(const std::wstring& src_path,
                                int64_t frame_ms,
                                int64_t max_duration_ms,
                                std::vector<uint8_t>* out_levels,
                                std::string* error_code,
                                std::string* error_message);

}  // namespace echo_media

#endif  // RUNNER_MEDIA_EXTRACTOR_CORE_H_
