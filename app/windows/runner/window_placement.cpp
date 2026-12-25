#include "window_placement.h"

namespace {

constexpr wchar_t kKey[] = L"Software\\Harrbor";
constexpr wchar_t kValue[] = L"WindowPlacement";

// Large enough to use, and at least partly on a connected monitor.
bool IsUsable(const RECT& rect) {
  return rect.right - rect.left >= 300 && rect.bottom - rect.top >= 300 &&
         MonitorFromRect(&rect, MONITOR_DEFAULTTONULL) != nullptr;
}

}  // namespace

WINDOWPLACEMENT LoadWindowPlacement(HWND window) {
  WINDOWPLACEMENT result{};
  result.length = sizeof(result);
  GetWindowPlacement(window, &result);
  result.flags = 0;
  result.showCmd = SW_SHOWMAXIMIZED;

  WINDOWPLACEMENT saved{};
  DWORD size = sizeof(saved);
  if (RegGetValueW(HKEY_CURRENT_USER, kKey, kValue, RRF_RT_REG_BINARY, nullptr,
                   &saved, &size) != ERROR_SUCCESS ||
      size != sizeof(saved) || saved.length != sizeof(saved)) {
    return result;
  }
  if (IsUsable(saved.rcNormalPosition)) {
    result.rcNormalPosition = saved.rcNormalPosition;
    if (saved.showCmd != SW_SHOWMAXIMIZED) result.showCmd = SW_SHOWNORMAL;
  }
  return result;
}

void SaveWindowPlacement(HWND window) {
  WINDOWPLACEMENT now{};
  now.length = sizeof(now);
  if (!GetWindowPlacement(window, &now)) return;
  // A minimised window comes back as it was before.
  const bool maximised =
      now.showCmd == SW_SHOWMAXIMIZED ||
      (now.showCmd == SW_SHOWMINIMIZED && (now.flags & WPF_RESTORETOMAXIMIZED));
  now.showCmd = maximised ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  now.flags = 0;
  RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kValue, REG_BINARY, &now,
                  sizeof(now));
}
