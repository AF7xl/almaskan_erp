#ifndef RUNNER_PRIVATE_PDF_PREVIEW_H_
#define RUNNER_PRIVATE_PDF_PREVIEW_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <future>
#include <memory>

// A single bounded render task; polling keeps the UI thread responsive.
class PrivatePdfPreviewChannel {
 public:
  explicit PrivatePdfPreviewChannel(flutter::BinaryMessenger* messenger);
  ~PrivatePdfPreviewChannel();
 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::future<flutter::EncodableValue> pending_;
  int32_t request_id_ = 0;
};
#endif
