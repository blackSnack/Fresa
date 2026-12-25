#ifndef RUNNER_MEDIA_EXTRACTOR_CORE_H_
#define RUNNER_MEDIA_EXTRACTOR_CORE_H_

#include <atomic>
#include <cstdint>
#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace echo_media {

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
  std::string error_code;
  std::string error_message;
};

struct PcmExtractionRequest {
  std::string source_path;
  std::string output_path;
  int64_t sample_rate_hz = 16000;
  int64_t max_duration_ms = 0;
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
