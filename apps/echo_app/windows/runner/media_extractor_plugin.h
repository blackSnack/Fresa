#ifndef RUNNER_MEDIA_EXTRACTOR_PLUGIN_H_
#define RUNNER_MEDIA_EXTRACTOR_PLUGIN_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <atomic>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "media_extractor_core.h"

// Native Windows audio extractor (`libmpv` -> DSP -> MF AAC-LC M4A / PCM16)
// bound to MethodChannel "app.echospeak/media_extractor".
class MediaExtractorPlugin {
 public:
  using UiTaskPoster = std::function<void(std::function<void()>)>;

  MediaExtractorPlugin(flutter::BinaryMessenger* messenger,
                       UiTaskPoster ui_poster);
  ~MediaExtractorPlugin();

  MediaExtractorPlugin(const MediaExtractorPlugin&) = delete;
  MediaExtractorPlugin& operator=(const MediaExtractorPlugin&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  UiTaskPoster ui_poster_;
  echo_media::ExtractionCancellationRegistry cancellation_registry_;
  std::mutex workers_mutex_;
  std::vector<std::thread> workers_;
};

#endif  // RUNNER_MEDIA_EXTRACTOR_PLUGIN_H_
