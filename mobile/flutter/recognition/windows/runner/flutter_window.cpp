#include "flutter_window.h"

#include <optional>
#include <string>

#include <windows.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
// FaceSDK 2.0.4 on Windows needs an ASCII alias for non-ASCII file paths.
std::string SdkPath(const std::wstring& path) {
  std::wstring name = path;
  bool ascii = true;
  for (auto ch : name) if (ch > 127) ascii = false;
  if (!ascii) {
    const DWORD count = GetShortPathNameW(path.c_str(), nullptr, 0);
    if (count) {
      std::wstring alias(count, L'\0');
      const DWORD length = GetShortPathNameW(path.c_str(), alias.data(), count);
      if (length > 0 && length < count) name.assign(alias.data(), length);
    }
  }
  const int n = WideCharToMultiByte(CP_UTF8, 0, name.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (n <= 1) return {};
  std::string utf8(n, '\0');
  if (!WideCharToMultiByte(CP_UTF8, 0, name.c_str(), -1, utf8.data(), n, nullptr, nullptr)) return {};
  utf8.resize(n - 1);
  return utf8;
}

std::string ModelRoot() {
  std::wstring wide(32768, L'\0');
  const DWORD len = GetModuleFileNameW(nullptr, wide.data(), static_cast<DWORD>(wide.size()));
  if (!len || len >= wide.size()) return {};
  wide.resize(len);
  const auto slash = wide.find_last_of(L"\\/");
  if (slash != std::wstring::npos) {
    wide.resize(slash);
  }
  wide += L"\\identixia\\models";
  return SdkPath(wide);
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  runtime_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "identixia_runtime",
      &flutter::StandardMethodCodec::GetInstance());
  runtime_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "modelRoot") {
          result->Success(flutter::EncodableValue(ModelRoot()));
        } else if (call.method_name() == "sdkPath" && call.arguments()) {
          const auto* path = std::get_if<std::string>(call.arguments());
          if (!path || path->empty()) return result->Error("path", "Expected a file path");
          const int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path->c_str(), -1, nullptr, 0);
          if (!count) return result->Error("path", "Invalid file path");
          std::wstring wide(count, L'\0');
          MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path->c_str(), -1, wide.data(), count);
          wide.resize(count - 1);
          result->Success(flutter::EncodableValue(SdkPath(wide)));
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  runtime_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
