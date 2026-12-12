#include "private_pdf_preview.h"
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Data.Pdf.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Storage.Streams.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <stdexcept>
#include <vector>

namespace {
using flutter::EncodableMap;
using flutter::EncodableValue;
using namespace winrt::Windows::Data::Pdf;
using namespace winrt::Windows::Storage::Streams;
struct Apartment {
  Apartment() { winrt::init_apartment(winrt::apartment_type::multi_threaded); }
  ~Apartment() { winrt::uninit_apartment(); }
};

EncodableValue RenderPage(std::vector<uint8_t> bytes, int32_t page_index,
                          int32_t detail) {
  try {
    Apartment apartment;
    InMemoryRandomAccessStream input;
    DataWriter writer(input);
    writer.WriteBytes(bytes);
    writer.StoreAsync().get();
    writer.DetachStream();
    input.Seek(0);
    auto document = PdfDocument::LoadFromStreamAsync(input).get();
    const uint32_t count = document.PageCount();
    if (count == 0 || page_index < 0 ||
        static_cast<uint32_t>(page_index) >= count ||
        count > 10000) throw std::runtime_error("Invalid page");
    auto page = document.GetPage(static_cast<uint32_t>(page_index));
    auto size = page.Size();
    if (!std::isfinite(size.Width) || !std::isfinite(size.Height) ||
        size.Width <= 0 || size.Height <= 0)
      throw std::runtime_error("Invalid page size");
    const double scale = static_cast<double>(detail) /
                         std::max(size.Width, size.Height);
    PdfPageRenderOptions options;
    options.DestinationWidth(std::max(1u, static_cast<uint32_t>(std::round(size.Width * scale))));
    options.DestinationHeight(std::max(1u, static_cast<uint32_t>(std::round(size.Height * scale))));
    options.BitmapEncoderId(winrt::Windows::Graphics::Imaging::BitmapEncoder::PngEncoderId());
    InMemoryRandomAccessStream output;
    page.RenderToStreamAsync(output, options).get();
    if (output.Size() == 0 || output.Size() > 64u * 1024u * 1024u)
      throw std::runtime_error("Invalid image size");
    auto length = static_cast<uint32_t>(output.Size());
    DataReader reader(output.GetInputStreamAt(0));
    if (reader.LoadAsync(length).get() != length) throw std::runtime_error("Incomplete render");
    std::vector<uint8_t> image(length);
    reader.ReadBytes(image);
    page.Close();
    return EncodableValue(EncodableMap{
        {EncodableValue("image"), EncodableValue(std::move(image))},
        {EncodableValue("count"), EncodableValue(static_cast<int32_t>(count))}});
  } catch (...) {
    // Never include document contents or native exception strings in logs.
    return EncodableValue(EncodableMap{
        {EncodableValue("error"), EncodableValue("PDF render failed")}});
  }
}
}  // namespace

PrivatePdfPreviewChannel::PrivatePdfPreviewChannel(flutter::BinaryMessenger* messenger) {
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "almaskan_erp/private_pdf_preview",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "start") {
      try {
        if (pending_.valid()) {
          if (pending_.wait_for(std::chrono::seconds(0)) != std::future_status::ready) {
            result->Error("busy", "A previous preview is still rendering.");
            return;
          }
          pending_.get();
        }
        auto args = std::get<EncodableMap>(*call.arguments());
        auto bytes = std::get<std::vector<uint8_t>>(args.at(EncodableValue("bytes")));
        const auto page = std::get<int32_t>(args.at(EncodableValue("page")));
        const auto detail = std::get<int32_t>(args.at(EncodableValue("detail")));
        if (bytes.size() < 5 || bytes.size() > 6291456 ||
            bytes[0] != '%' || bytes[1] != 'P' || bytes[2] != 'D' ||
            bytes[3] != 'F' || bytes[4] != '-' ||
            page < 0 || (detail != 1200 && detail != 2400 && detail != 3600)) {
          result->Error("invalid", "Invalid preview parameters.");
          return;
        }
        request_id_ = request_id_ >= 2147483646 ? 1 : request_id_ + 1;
        pending_ = std::async(std::launch::async, RenderPage, std::move(bytes), page, detail);
        result->Success(EncodableValue(request_id_));
      } catch (...) { result->Error("invalid", "Could not start preview."); }
    } else if (call.method_name() == "poll") {
      const auto id = call.arguments() ? std::get_if<int32_t>(call.arguments()) : nullptr;
      if (!id || *id != request_id_ || !pending_.valid()) {
        result->Error("expired", "Preview is no longer available.");
      } else if (pending_.wait_for(std::chrono::seconds(0)) == std::future_status::ready) {
        result->Success(pending_.get());
      } else {
        result->Success();
      }
    } else {
      result->NotImplemented();
    }
  });
}
PrivatePdfPreviewChannel::~PrivatePdfPreviewChannel() {
  channel_->SetMethodCallHandler(nullptr);
}
