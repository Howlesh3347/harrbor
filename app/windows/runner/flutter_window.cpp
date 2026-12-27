#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <shellapi.h>

#include <algorithm>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kNoticeMessage = WM_APP + 1;
constexpr UINT kNoticeIcon = 1;

// Copies UTF-8 text into a fixed Windows field, cut to fit.
template <size_t N>
void CopyText(wchar_t (&field)[N], const std::string& text) {
  wchar_t wide[1024] = {};
  const int size = static_cast<int>((std::min)(text.size(), size_t{1000}));
  MultiByteToWideChar(CP_UTF8, 0, text.data(), size, wide, 1023);
  wcsncpy_s(field, wide, _TRUNCATE);
}

std::string TextIn(const flutter::EncodableValue* arguments, const char* key) {
  const auto* map = std::get_if<flutter::EncodableMap>(arguments);
  if (!map) return "";
  const auto found = map->find(flutter::EncodableValue(key));
  if (found == map->end()) return "";
  const auto* text = std::get_if<std::string>(&found->second);
  return text ? *text : "";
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
  ConnectWindowButtons();
  ConnectNotices();
  gigapixel_ = std::make_unique<Gigapixel>(
      GetHandle(), flutter_controller_->engine()->messenger());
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
    if (name == "holes") {
      CutHoles(call.arguments());
      result->Success();
      return;
    }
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

void FlutterWindow::CutHoles(const flutter::EncodableValue* arguments) {
  // Left, top, right, bottom and corner of each hole, in pixels.
  std::vector<int32_t> numbers;
  if (arguments) {
    if (const auto* list = std::get_if<std::vector<int32_t>>(arguments)) {
      numbers = *list;
    }
  }
  // The pages are inside Flutter's own window.
  const HWND flutter_view = flutter_controller_->view()->GetNativeWindow();
  for (HWND page = GetWindow(flutter_view, GW_CHILD); page;
       page = GetWindow(page, GW_HWNDNEXT)) {
    if (numbers.size() < 5) {
      SetWindowRgn(page, nullptr, TRUE);
      continue;
    }
    POINT at{0, 0};
    MapWindowPoints(page, flutter_view, &at, 1);
    // Far larger than any screen, so it stays right when the page grows.
    HRGN shape = CreateRectRgn(0, 0, 32000, 32000);
    for (size_t i = 0; i + 4 < numbers.size(); i += 5) {
      HRGN hole = CreateRoundRectRgn(
          numbers[i] - at.x, numbers[i + 1] - at.y, numbers[i + 2] - at.x + 1,
          numbers[i + 3] - at.y + 1, numbers[i + 4] * 2, numbers[i + 4] * 2);
      CombineRgn(shape, shape, hole, RGN_DIFF);
      DeleteObject(hole);
    }
    // Windows owns the shape from here.
    SetWindowRgn(page, shape, TRUE);
  }
}

void FlutterWindow::ConnectNotices() {
  notices_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(),
      "com.harrbor.harrbor_app/notices",
      &flutter::StandardMethodCodec::GetInstance());
  notices_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "show") {
      notice_app_ = TextIn(call.arguments(), "app");
      result->Success(flutter::EncodableValue(
          ShowNotice(TextIn(call.arguments(), "title"),
                     TextIn(call.arguments(), "message"))));
    } else if (call.method_name() == "takeOpened") {
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

bool FlutterWindow::ShowNotice(const std::string& title,
                               const std::string& message) {
  const HWND window = GetHandle();
  // In front, Harrbor shows the message itself.
  if (GetForegroundWindow() == window && !IsIconic(window)) return false;
  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = window;
  icon.uID = kNoticeIcon;
  icon.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
  icon.uCallbackMessage = kNoticeMessage;
  icon.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(icon.szTip, L"Harrbor");
  // The icon by the clock stays only as long as the notification.
  Shell_NotifyIconW(NIM_ADD, &icon);
  icon.uFlags |= NIF_INFO;
  icon.dwInfoFlags = NIIF_USER;
  icon.hBalloonIcon = icon.hIcon;
  CopyText(icon.szInfoTitle, title);
  CopyText(icon.szInfo, message);
  return Shell_NotifyIconW(NIM_MODIFY, &icon) != FALSE;
}

void FlutterWindow::RemoveNotice() {
  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = GetHandle();
  icon.uID = kNoticeIcon;
  Shell_NotifyIconW(NIM_DELETE, &icon);
}

void FlutterWindow::OnDestroy() {
  RemoveNotice();
  gigapixel_ = nullptr;
  notices_ = nullptr;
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
    case Gigapixel::kDone:
      if (gigapixel_) gigapixel_->GiveAnswers();
      return 0;
    case kNoticeMessage: {
      const UINT event = LOWORD(lparam);
      if (event == NIN_BALLOONUSERCLICK || event == WM_LBUTTONUP) {
        if (IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
        SetForegroundWindow(hwnd);
        if (notices_) {
          notices_->InvokeMethod(
              "opened", std::make_unique<flutter::EncodableValue>(notice_app_));
        }
      }
      if (event == NIN_BALLOONUSERCLICK || event == NIN_BALLOONTIMEOUT ||
          event == WM_LBUTTONUP) {
        RemoveNotice();
      }
      return 0;
    }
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
