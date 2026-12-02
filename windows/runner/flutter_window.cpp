#include "flutter_window.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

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
  // Convert Flutter's UTF-8 title directly for the Unicode Win32 API.
  flutter::MethodChannel<flutter::EncodableValue> window_channel(
      flutter_controller_->engine()->messenger(), "vlxd/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel.SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "setTitle") {
          result->NotImplemented();
          return;
        }
        const auto* title = call.arguments()
                                ? std::get_if<std::string>(call.arguments())
                                : nullptr;
        if (title == nullptr) {
          result->Error("invalid_title", "Expected a window title.");
          return;
        }
        const int length = ::MultiByteToWideChar(
            CP_UTF8, MB_ERR_INVALID_CHARS, title->c_str(), -1, nullptr, 0);
        if (length == 0) {
          result->Error("invalid_title", "Invalid UTF-8 window title.");
          return;
        }
        std::wstring wide_title(length, L'\0');
        if (::MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, title->c_str(),
                                  -1, wide_title.data(), length) == 0 ||
            !::SetWindowTextW(GetHandle(), wide_title.c_str())) {
          result->Error("set_title_failed", "Unable to set the window title.");
          return;
        }
        result->Success();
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
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Keep minimum sizing in the Unicode runner without subclassing the window.
  if (message == WM_GETMINMAXINFO) {
    auto* limits = reinterpret_cast<MINMAXINFO*>(lparam);
    const UINT window_dpi = ::GetDpiForWindow(hwnd);
    const int dpi = window_dpi == 0 ? USER_DEFAULT_SCREEN_DPI
                                    : static_cast<int>(window_dpi);
    limits->ptMinTrackSize.x = ::MulDiv(1000, dpi, USER_DEFAULT_SCREEN_DPI);
    limits->ptMinTrackSize.y = ::MulDiv(700, dpi, USER_DEFAULT_SCREEN_DPI);
    return 0;
  }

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
