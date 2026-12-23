#include "flutter_window.h"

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
  ConnectWindowButtons();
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

void FlutterWindow::ConnectWindowButtons() {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(),
      "com.harrbor.harrbor_app/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const HWND window = GetHandle();
    const std::string& name = call.method_name();
    // Posted, not sent: moving and closing run their own loops.
    if (name == "minimise") {
      PostMessage(window, WM_SYSCOMMAND, SC_MINIMIZE, 0);
    } else if (name == "maximise") {
      PostMessage(window, WM_SYSCOMMAND,
                  IsZoomed(window) ? SC_RESTORE : SC_MAXIMIZE, 0);
    } else if (name == "close") {
      PostMessage(window, WM_CLOSE, 0, 0);
    } else if (name == "drag") {
      ReleaseCapture();
      PostMessage(window, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
    } else if (name == "resizeTop") {
      ReleaseCapture();
      PostMessage(window, WM_SYSCOMMAND, SC_SIZE | WMSZ_TOP, 0);
    } else if (name != "state") {
      result->NotImplemented();
      return;
    }
    result->Success(flutter::EncodableValue(IsZoomed(window) != 0));
  });
}

void FlutterWindow::OnDestroy() {
  channel_ = nullptr;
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
    case WM_SIZE:
      if (channel_ && wparam != SIZE_MINIMIZED &&
          maximised_ != (wparam == SIZE_MAXIMIZED)) {
        maximised_ = wparam == SIZE_MAXIMIZED;
        channel_->InvokeMethod(
            "maximised", std::make_unique<flutter::EncodableValue>(maximised_));
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
