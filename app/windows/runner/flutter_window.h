#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

#include "gigapixel.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Harrbor's own window buttons, which stand in for the title bar.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool maximised_ = false;

  void ConnectWindowButtons();

  // Server apps are drawn by Windows on top of Harrbor. This opens holes in
  // them, where Harrbor's own controls show through and take the mouse.
  void CutHoles(const flutter::EncodableValue* arguments);

  // Windows notifications for messages from server apps.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> notices_;
  std::string notice_app_;

  void ConnectNotices();
  bool ShowNotice(const std::string& title, const std::string& message);
  void RemoveNotice();

  // Topaz Gigapixel, which upscales pictures for Automation.
  std::unique_ptr<Gigapixel> gigapixel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
