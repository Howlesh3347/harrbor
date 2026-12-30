#include "gigapixel.h"

#include <exdisp.h>
#include <flutter/standard_method_codec.h>
#include <msi.h>
#include <shellapi.h>
#include <shldisp.h>
#include <shlobj.h>
#include <tlhelp32.h>
#include <uiautomation.h>
#include <wrl/client.h>

#include <cmath>
#include <set>
#include <vector>

using Microsoft::WRL::ComPtr;
using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

constexpr wchar_t kProgram[] = L"Topaz Gigapixel.exe";

std::string Narrow(const std::wstring& wide) {
  if (wide.empty()) return "";
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                                       static_cast<int>(wide.size()), nullptr,
                                       0, nullptr, nullptr);
  std::string text(size, 0);
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      text.data(), size, nullptr, nullptr);
  return text;
}

std::wstring Widen(const std::string& text) {
  if (text.empty()) return L"";
  const int size = MultiByteToWideChar(
      CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(size, 0);
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      wide.data(), size);
  return wide;
}

std::set<DWORD> Running() {
  std::set<DWORD> found;
  HANDLE all = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (all == INVALID_HANDLE_VALUE) return found;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  for (BOOL ok = Process32FirstW(all, &entry); ok;
       ok = Process32NextW(all, &entry)) {
    if (_wcsicmp(entry.szExeFile, kProgram) == 0) {
      found.insert(entry.th32ProcessID);
    }
  }
  CloseHandle(all);
  return found;
}

std::wstring PathOf(DWORD process) {
  HANDLE handle =
      OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, process);
  if (!handle) return L"";
  wchar_t path[MAX_PATH * 4];
  DWORD size = ARRAYSIZE(path);
  const BOOL ok = QueryFullProcessImageNameW(handle, 0, path, &size);
  CloseHandle(handle);
  return ok ? std::wstring(path, size) : L"";
}

std::wstring TextOf(HKEY key, const wchar_t* name) {
  wchar_t text[1024];
  DWORD size = sizeof(text);
  if (RegGetValueW(key, nullptr, name, RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ,
                   nullptr, text, &size) != ERROR_SUCCESS) {
    return L"";
  }
  return text;
}

bool IsFile(const std::wstring& path) {
  const DWORD kind = GetFileAttributesW(path.c_str());
  return kind != INVALID_FILE_ATTRIBUTES && !(kind & FILE_ATTRIBUTE_DIRECTORY);
}

// Where it is installed, from Windows' own list of programs.
std::wstring Installed() {
  for (HKEY root : {HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER}) {
    HKEY list;
    if (RegOpenKeyExW(
            root, L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall", 0,
            KEY_READ | KEY_WOW64_64KEY, &list) != ERROR_SUCCESS) {
      continue;
    }
    wchar_t name[256];
    for (DWORD i = 0;; i++) {
      DWORD size = ARRAYSIZE(name);
      if (RegEnumKeyExW(list, i, name, &size, nullptr, nullptr, nullptr,
                        nullptr) != ERROR_SUCCESS) {
        break;
      }
      HKEY program;
      if (RegOpenKeyExW(list, name, 0, KEY_READ | KEY_WOW64_64KEY, &program) !=
          ERROR_SUCCESS) {
        continue;
      }
      std::wstring folder;
      if (TextOf(program, L"DisplayName").rfind(L"Topaz Gigapixel", 0) == 0) {
        folder = TextOf(program, L"InstallLocation");
        if (folder.empty()) {
          folder = TextOf(program, L"DisplayIcon");
          const size_t cut = folder.find_last_of(L'\\');
          folder = cut == std::wstring::npos ? L"" : folder.substr(0, cut);
        }
      }
      RegCloseKey(program);
      if (folder.empty()) continue;
      if (folder.front() == L'"') folder.erase(0, 1);
      if (folder.back() != L'\\') folder += L'\\';
      if (IsFile(folder + kProgram)) {
        RegCloseKey(list);
        return folder + kProgram;
      }
    }
    RegCloseKey(list);
  }
  return L"";
}

bool IsProgram(const std::wstring& path) {
  const size_t cut = path.find_last_of(L'\\');
  return cut != std::wstring::npos &&
         _wcsicmp(path.c_str() + cut + 1, kProgram) == 0 && IsFile(path);
}

// What a shortcut starts. Installers often leave a kind that names their
// product instead of a file.
std::wstring TargetOf(const std::wstring& shortcut) {
  wchar_t product[39], feature[MAX_FEATURE_CHARS + 1], component[39];
  if (MsiGetShortcutTargetW(shortcut.c_str(), product, feature, component) ==
      ERROR_SUCCESS) {
    wchar_t path[MAX_PATH * 4];
    DWORD size = ARRAYSIZE(path);
    if (MsiGetComponentPathW(product, component, path, &size) ==
        INSTALLSTATE_LOCAL) {
      return path;
    }
  }
  ComPtr<IShellLinkW> link;
  ComPtr<IPersistFile> file;
  wchar_t path[MAX_PATH * 4] = L"";
  if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&link))) ||
      FAILED(link.As(&file)) ||
      FAILED(file->Load(shortcut.c_str(), STGM_READ)) ||
      FAILED(link->GetPath(path, ARRAYSIZE(path), nullptr, SLGP_RAWPATH))) {
    return L"";
  }
  wchar_t full[MAX_PATH * 4];
  const DWORD size = ExpandEnvironmentStringsW(path, full, ARRAYSIZE(full));
  return size > 0 && size <= ARRAYSIZE(full) ? full : path;
}

// Looks at shortcuts named after it, also in folders of the Start menu.
std::wstring FromShortcuts(const std::wstring& folder, int deeper) {
  WIN32_FIND_DATAW entry;
  HANDLE all = FindFirstFileW((folder + L"\\*").c_str(), &entry);
  if (all == INVALID_HANDLE_VALUE) return L"";
  std::wstring found;
  do {
    const std::wstring name = entry.cFileName;
    if (name == L"." || name == L"..") continue;
    const std::wstring path = folder + L"\\" + name;
    if (entry.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
      if (deeper > 0) found = FromShortcuts(path, deeper - 1);
    } else if (name.size() > 4 &&
               _wcsicmp(name.c_str() + name.size() - 4, L".lnk") == 0 &&
               name.find(L"Gigapixel") != std::wstring::npos) {
      const std::wstring target = TargetOf(path);
      if (IsProgram(target)) found = target;
    }
  } while (found.empty() && FindNextFileW(all, &entry));
  FindClose(all);
  return found;
}

std::wstring FromStartMenu() {
  for (const KNOWNFOLDERID& id :
       {FOLDERID_CommonPrograms, FOLDERID_Programs, FOLDERID_PublicDesktop,
        FOLDERID_Desktop}) {
    PWSTR folder = nullptr;
    std::wstring found;
    if (SUCCEEDED(SHGetKnownFolderPath(id, KF_FLAG_DEFAULT, nullptr, &folder))) {
      const bool menu = id == FOLDERID_CommonPrograms || id == FOLDERID_Programs;
      found = FromShortcuts(folder, menu ? 3 : 0);
    }
    CoTaskMemFree(folder);
    if (!found.empty()) return found;
  }
  return L"";
}

constexpr wchar_t kOurs[] = L"Software\\Harrbor";
constexpr wchar_t kPlace[] = L"Gigapixel";

// Where it was the last time, whatever the installer wrote down.
std::wstring Known() {
  HKEY key;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kOurs, 0, KEY_READ, &key) !=
      ERROR_SUCCESS) {
    return L"";
  }
  const std::wstring path = TextOf(key, kPlace);
  RegCloseKey(key);
  return IsProgram(path) ? path : L"";
}

std::wstring Program() {
  std::wstring path;
  for (DWORD process : Running()) {
    path = PathOf(process);
    if (!path.empty()) break;
  }
  const std::wstring known = Known();
  if (path.empty()) path = known;
  if (path.empty()) {
    // Not there a moment ago: no need to search again with every question.
    static ULONGLONG missed = 0;
    if (missed != 0 && GetTickCount64() - missed < 60000) return L"";
    path = Installed();
    if (path.empty()) path = FromStartMenu();
    missed = path.empty() ? GetTickCount64() : 0;
  }
  if (!path.empty() && path != known) {
    RegSetKeyValueW(HKEY_CURRENT_USER, kOurs, kPlace, REG_SZ, path.c_str(),
                    static_cast<DWORD>((path.size() + 1) * sizeof(wchar_t)));
  }
  return path;
}

bool InFront() {
  const HWND front = GetForegroundWindow();
  // Minimised with nothing else open, it keeps the name but is not in use.
  if (!front || IsIconic(front)) return false;
  DWORD process = 0;
  GetWindowThreadProcessId(front, &process);
  return Running().count(process) > 0;
}

// Gigapixel comes to the front when something is opened or pressed in it. Puts
// the window you were in back, for as long as |patience| (milliseconds).
class StayHere {
 public:
  StayHere() : before_(GetForegroundWindow()), was_theirs_(InFront()) {}

  void Keep(DWORD patience) {
    if (was_theirs_) return;
    const ULONGLONG end = GetTickCount64() + patience;
    do {
      if (InFront()) PutBack();
      Sleep(60);
    } while (GetTickCount64() < end);
  }

 private:
  void PutBack() {
    const HWND theirs = GetForegroundWindow();
    if (before_) {
      // Windows lets only the program in front give its place away. Joining it
      // needs a message queue, which this thread gets by asking for one.
      MSG none;
      PeekMessageW(&none, nullptr, WM_USER, WM_USER, PM_NOREMOVE);
      const DWORD thread = GetWindowThreadProcessId(theirs, nullptr);
      const DWORD ours = GetCurrentThreadId();
      const BOOL joined = AttachThreadInput(ours, thread, TRUE);
      SetForegroundWindow(before_);
      if (joined) AttachThreadInput(ours, thread, FALSE);
    }
    // Refused, or nothing was in front: it goes down to the taskbar, which
    // gives its place to the window below.
    if (InFront()) ShowWindowAsync(theirs, SW_SHOWMINNOACTIVE);
  }

  const HWND before_;
  const bool was_theirs_;
};

// Only touched by the working thread.
struct Eyes {
  ComPtr<IUIAutomation> windows;
  ComPtr<IUIAutomationCacheRequest> wanted;
  ComPtr<IUIAutomationCondition> everything;
  std::vector<ComPtr<IUIAutomationElement>> seen;
  // The window that each of them is in.
  std::vector<HWND> inside;

  bool Open() {
    if (windows) return true;
    if (FAILED(CoCreateInstance(__uuidof(CUIAutomation), nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&windows)))) {
      return false;
    }
    windows->CreateCacheRequest(&wanted);
    for (PROPERTYID id : {UIA_NamePropertyId, UIA_ControlTypePropertyId,
                          UIA_BoundingRectanglePropertyId,
                          UIA_IsEnabledPropertyId}) {
      wanted->AddProperty(id);
    }
    windows->CreateTrueCondition(&everything);
    return true;
  }
};

int Round(double value) {
  // Parts that are not drawn have no place.
  return std::isfinite(value) && std::abs(value) < 1e6 ? static_cast<int>(value)
                                                        : -1000000;
}

// Its main window when it is minimised, null otherwise.
HWND Minimised() {
  struct Search {
    std::set<DWORD> processes;
    HWND found;
  } search{Running(), nullptr};
  EnumWindows(
      [](HWND window, LPARAM data) -> BOOL {
        auto* s = reinterpret_cast<Search*>(data);
        DWORD process = 0;
        GetWindowThreadProcessId(window, &process);
        if (!s->processes.count(process) || !IsWindowVisible(window) ||
            !IsIconic(window) || GetWindow(window, GW_OWNER)) {
          return TRUE;
        }
        s->found = window;
        return FALSE;
      },
      reinterpret_cast<LPARAM>(&search));
  return search.found;
}

constexpr LONG_PTR kUnseen = WS_EX_LAYERED | WS_EX_TRANSPARENT;

// Harrbor was closed in the middle of |Arrange|: makes the window seen again.
void Mend(HWND window) {
  const LONG_PTR style = GetWindowLongPtrW(window, GWL_EXSTYLE);
  BYTE alpha = 255;
  DWORD kind = 0;
  if ((style & kUnseen) != kUnseen || GetWindow(window, GW_OWNER) ||
      !GetLayeredWindowAttributes(window, nullptr, &alpha, &kind) ||
      !(kind & LWA_ALPHA) || alpha != 0) {
    return;
  }
  SetLayeredWindowAttributes(window, 0, 255, LWA_ALPHA);
  SetWindowLongPtrW(window, GWL_EXSTYLE, style & ~kUnseen);
}

// While it is minimised, Gigapixel does not give new things their places: two
// buttons can be on the same spot. Brings its window up for a moment, unseen and
// below all others, and puts it back. False when it was not minimised.
EncodableValue Arrange() {
  const HWND window = Minimised();
  if (!window || IsHungAppWindow(window)) return EncodableValue(false);
  WINDOWPLACEMENT was{sizeof(was)};
  if (!GetWindowPlacement(window, &was)) return EncodableValue(false);
  StayHere here;
  const LONG_PTR style = GetWindowLongPtrW(window, GWL_EXSTYLE);
  SetWindowLongPtrW(window, GWL_EXSTYLE, style | kUnseen);
  const bool unseen = SetLayeredWindowAttributes(window, 0, 0, LWA_ALPHA);
  if (unseen) {
    WINDOWPLACEMENT up = was;
    up.showCmd = SW_SHOWNOACTIVATE;
    MONITORINFO screen{sizeof(screen)};
    if ((was.flags & WPF_RESTORETOMAXIMIZED) &&
        GetMonitorInfoW(MonitorFromRect(&was.rcNormalPosition,
                                        MONITOR_DEFAULTTONEAREST),
                        &screen)) {
      up.rcNormalPosition = {0, 0, screen.rcWork.right - screen.rcWork.left,
                             screen.rcWork.bottom - screen.rcWork.top};
    }
    SetWindowPlacement(window, &up);
    SetWindowPos(window, HWND_BOTTOM, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    here.Keep(1500);
    was.showCmd = SW_SHOWMINNOACTIVE;
    SetWindowPlacement(window, &was);
    // It shrinks towards the taskbar, which would be seen.
    here.Keep(400);
    SetLayeredWindowAttributes(window, 0, 255, LWA_ALPHA);
  }
  SetWindowLongPtrW(window, GWL_EXSTYLE, style);
  return EncodableValue(unseen);
}

EncodableValue Look(Eyes& eyes) {
  eyes.seen.clear();
  eyes.inside.clear();
  EncodableList parts;
  const std::set<DWORD> processes = Running();
  if (processes.empty() || !eyes.Open()) return EncodableValue(parts);
  struct Search {
    const std::set<DWORD>* processes;
    std::vector<HWND> found;
  } search{&processes, {}};
  EnumWindows(
      [](HWND window, LPARAM data) -> BOOL {
        auto* s = reinterpret_cast<Search*>(data);
        DWORD process = 0;
        GetWindowThreadProcessId(window, &process);
        if (IsWindowVisible(window) && s->processes->count(process)) {
          s->found.push_back(window);
        }
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&search));
  const auto add = [&](IUIAutomationElement* part, HWND window) {
    CONTROLTYPEID type = 0;
    BOOL on = FALSE;
    BSTR name = nullptr;
    RECT at{};
    part->get_CachedControlType(&type);
    part->get_CachedIsEnabled(&on);
    part->get_CachedName(&name);
    part->get_CachedBoundingRectangle(&at);
    const std::wstring text = name ? std::wstring(name, SysStringLen(name)) : L"";
    SysFreeString(name);
    parts.push_back(EncodableValue(EncodableList{
        EncodableValue(type == UIA_ButtonControlTypeId   ? "button"
                       : type == UIA_TextControlTypeId   ? "text"
                       : type == UIA_WindowControlTypeId ? "window"
                       : type == UIA_EditControlTypeId   ? "field"
                                                         : "other"),
        EncodableValue(Narrow(text)), EncodableValue(on != FALSE),
        EncodableValue(Round(at.left)), EncodableValue(Round(at.top)),
        EncodableValue(Round(at.right)), EncodableValue(Round(at.bottom))}));
    eyes.seen.push_back(part);
    eyes.inside.push_back(window);
  };
  for (HWND window : search.found) {
    Mend(window);
    ComPtr<IUIAutomationElement> root;
    if (FAILED(eyes.windows->ElementFromHandleBuildCache(
            window, eyes.wanted.Get(), &root)) ||
        !root) {
      continue;
    }
    add(root.Get(), window);
    ComPtr<IUIAutomationElementArray> all;
    if (FAILED(root->FindAllBuildCache(TreeScope_Descendants,
                                       eyes.everything.Get(), eyes.wanted.Get(),
                                       &all)) ||
        !all) {
      continue;
    }
    int count = 0;
    all->get_Length(&count);
    for (int i = 0; i < count; i++) {
      ComPtr<IUIAutomationElement> part;
      if (SUCCEEDED(all->GetElement(i, &part)) && part) {
        add(part.Get(), window);
      }
    }
  }
  return EncodableValue(parts);
}

// Where the middle of a part (or another place |across| it) is in its window.
bool SpotOf(Eyes& eyes, int index, double across, POINT* spot) {
  const HWND window = eyes.inside[index];
  RECT at{};
  if (!IsWindow(window) ||
      FAILED(eyes.seen[index]->get_CachedBoundingRectangle(&at)) ||
      at.right <= at.left || at.bottom <= at.top) {
    return false;
  }
  const POINT place{at.left + static_cast<LONG>((at.right - at.left) * across),
                    (at.top + at.bottom) / 2};
  const auto fits = [](const POINT& p) {
    return p.x >= 0 && p.y >= 0 && p.x < 16000 && p.y < 16000;
  };
  *spot = place;
  if (ScreenToClient(window, spot) && fits(*spot)) return true;
  // The window went up or down since the look. Its parts moved along with the
  // frame that holds them all: the widest one.
  RECT frame{};
  for (size_t i = 0; i < eyes.seen.size(); i++) {
    CONTROLTYPEID type = 0;
    RECT r{};
    if (eyes.inside[i] != window ||
        FAILED(eyes.seen[i]->get_CachedControlType(&type)) ||
        type == UIA_WindowControlTypeId ||
        FAILED(eyes.seen[i]->get_CachedBoundingRectangle(&r))) {
      continue;
    }
    if (r.right - r.left > frame.right - frame.left) frame = r;
  }
  *spot = {place.x - frame.left, place.y - frame.top};
  return fits(*spot);
}

// Clicks with messages to the window itself. Your mouse is not involved, and the
// window does not come to the front for it.
bool Click(HWND window, POINT spot) {
  const LPARAM place = MAKELPARAM(spot.x, spot.y);
  const bool ok = PostMessageW(window, WM_MOUSEMOVE, 0, place) &&
                  PostMessageW(window, WM_LBUTTONDOWN, MK_LBUTTON, place);
  Sleep(60);
  return PostMessageW(window, WM_LBUTTONUP, 0, place) && ok;
}

// Presses a part of the last look.
EncodableValue Press(Eyes& eyes, int index) {
  if (index < 0 || index >= static_cast<int>(eyes.seen.size())) {
    return EncodableValue(false);
  }
  StayHere here;
  POINT spot{};
  bool ok = SpotOf(eyes, index, .5, &spot) && Click(eyes.inside[index], spot);
  if (!ok) {
    // Not in view. This way it can come to the front for a moment.
    ComPtr<IUIAutomationInvokePattern> button;
    ok = SUCCEEDED(eyes.seen[index]->GetCurrentPatternAs(
             UIA_InvokePatternId, IID_PPV_ARGS(&button))) &&
         button && SUCCEEDED(button->Invoke());
  }
  here.Keep(ok ? 250 : 0);
  return EncodableValue(ok);
}

// Holds the mouse over a part, for buttons that only show then.
EncodableValue Hover(Eyes& eyes, int index) {
  POINT spot{};
  if (index < 0 || index >= static_cast<int>(eyes.seen.size()) ||
      !SpotOf(eyes, index, .5, &spot)) {
    return EncodableValue(false);
  }
  const HWND window = eyes.inside[index];
  bool ok = PostMessageW(window, WM_MOUSEMOVE, 0, MAKELPARAM(spot.x, spot.y));
  Sleep(150);
  ok = PostMessageW(window, WM_MOUSEMOVE, 0, MAKELPARAM(spot.x + 3, spot.y)) && ok;
  Sleep(400);
  return EncodableValue(ok);
}

// Writes into a field of the last look and presses Enter. False when the field
// did not get the cursor: the keys would be shortcuts then.
EncodableValue Write(Eyes& eyes, int index, const std::wstring& text) {
  POINT spot{};
  if (index < 0 || index >= static_cast<int>(eyes.seen.size()) ||
      !SpotOf(eyes, index, .75, &spot)) {
    return EncodableValue(false);
  }
  const HWND window = eyes.inside[index];
  StayHere here;
  // It ignores keys while it does not think it has the keyboard. It is only
  // told so: the keyboard stays with your window.
  bool ok = PostMessageW(window, WM_SETFOCUS, 0, 0) && Click(window, spot);
  BOOL cursor = FALSE;
  for (int i = 0; ok && !cursor && i < 20; i++) {
    here.Keep(50);
    eyes.seen[index]->get_CurrentHasKeyboardFocus(&cursor);
  }
  const auto key = [&](WORD code, bool extended) {
    const UINT scan = MapVirtualKeyW(code, MAPVK_VK_TO_VSC);
    const LPARAM down = 1 | (scan << 16) | (extended ? 1 << 24 : 0);
    const LPARAM up = down | static_cast<LPARAM>(0xC0000000u);
    ok = ok && PostMessageW(window, WM_KEYDOWN, code, down) &&
         PostMessageW(window, WM_KEYUP, code, up);
  };
  if (cursor) {
    key(VK_END, true);
    for (int i = 0; i < 12; i++) key(VK_BACK, false);
    here.Keep(100);
    for (const wchar_t c : text) {
      ok = ok && PostMessageW(window, WM_CHAR, c, 1);
    }
    here.Keep(100);
    key(VK_RETURN, false);
    here.Keep(300);
  }
  if (GetForegroundWindow() != window) PostMessageW(window, WM_KILLFOCUS, 0, 0);
  return EncodableValue(ok && cursor);
}

// Lets the desktop start it, as when you open a picture with it yourself.
// Started by a program it does not know, Gigapixel takes itself for a plug-in of
// that program: a window of its own for every picture, with "Export to ..." and
// without Cloud render.
bool StartFromDesktop(const std::wstring& program, const std::wstring& with) {
  ComPtr<IShellWindows> windows;
  if (FAILED(CoCreateInstance(CLSID_ShellWindows, nullptr, CLSCTX_LOCAL_SERVER,
                              IID_PPV_ARGS(&windows)))) {
    return false;
  }
  VARIANT desktop{}, none{};
  desktop.vt = VT_I4;
  desktop.lVal = CSIDL_DESKTOP;
  long window = 0;
  ComPtr<IDispatch> found;
  ComPtr<IServiceProvider> services;
  ComPtr<IShellBrowser> browser;
  ComPtr<IShellView> view;
  ComPtr<IDispatch> background;
  ComPtr<IShellFolderViewDual> folder;
  ComPtr<IDispatch> application;
  ComPtr<IShellDispatch2> shell;
  if (windows->FindWindowSW(&desktop, &none, SWC_DESKTOP, &window,
                            SWFO_NEEDDISPATCH, &found) != S_OK ||
      FAILED(found.As(&services)) ||
      FAILED(services->QueryService(SID_STopLevelBrowser,
                                    IID_PPV_ARGS(&browser))) ||
      FAILED(browser->QueryActiveShellView(&view)) ||
      FAILED(view->GetItemObject(SVGIO_BACKGROUND, IID_PPV_ARGS(&background))) ||
      FAILED(background.As(&folder)) ||
      FAILED(folder->get_Application(&application)) ||
      FAILED(application.As(&shell))) {
    return false;
  }
  const BSTR file = SysAllocString(program.c_str());
  VARIANT arguments{}, show{};
  arguments.vt = VT_BSTR;
  arguments.bstrVal = SysAllocString(with.c_str());
  show.vt = VT_I4;
  show.lVal = SW_SHOWMINNOACTIVE;
  const HRESULT done = shell->ShellExecute(file, arguments, none, none, show);
  SysFreeString(file);
  VariantClear(&arguments);
  return SUCCEEDED(done);
}

// Tells one run of Gigapixel from the next, empty while it is closed. What it
// had not finished is lost with it.
std::string Run() {
  for (const DWORD process : Running()) {
    const HANDLE handle =
        OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, process);
    if (!handle) continue;
    FILETIME made{}, ended{}, kernel{}, user{};
    const BOOL ok = GetProcessTimes(handle, &made, &ended, &kernel, &user);
    CloseHandle(handle);
    if (ok) {
      return std::to_string((static_cast<ULONGLONG>(made.dwHighDateTime) << 32) |
                            made.dwLowDateTime);
    }
  }
  return "";
}

// Seconds since you last touched the mouse or keyboard.
int Idle() {
  LASTINPUTINFO last{sizeof(last)};
  if (!GetLastInputInfo(&last)) return 0;
  return static_cast<int>((GetTickCount() - last.dwTime) / 1000);
}

EncodableValue Open(const std::wstring& file) {
  const std::wstring program = Program();
  if (program.empty() || !IsFile(file)) return EncodableValue(false);
  const std::wstring quoted = L"\"" + file + L"\"";
  StayHere here;
  const bool ok = StartFromDesktop(program, quoted);
  here.Keep(2500);
  return EncodableValue(ok);
}

}  // namespace

Gigapixel::Gigapixel(HWND window, flutter::BinaryMessenger* messenger)
    : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      messenger, "com.harrbor.harrbor_app/gigapixel",
      &flutter::StandardMethodCodec::GetInstance());
  // The thread starts with the first question, so without Gigapixel this costs
  // nothing.
  auto eyes = std::make_shared<Eyes>();
  channel_->SetMethodCallHandler([this, eyes](const auto& call, auto result) {
    const std::string& name = call.method_name();
    if (name == "program") {
      Later([] { return Value(Narrow(Program())); }, std::move(result));
    } else if (name == "inFront") {
      Later([] { return Value(InFront()); }, std::move(result));
    } else if (name == "look") {
      Later([eyes] { return Look(*eyes); }, std::move(result));
    } else if (name == "press") {
      const auto* index = std::get_if<int32_t>(call.arguments());
      const int at = index ? *index : -1;
      Later([eyes, at] { return Press(*eyes, at); }, std::move(result));
    } else if (name == "write") {
      int at = -1;
      std::wstring text;
      if (const auto* both = std::get_if<EncodableList>(call.arguments());
          both && both->size() == 2) {
        if (const auto* i = std::get_if<int32_t>(&(*both)[0])) at = *i;
        if (const auto* t = std::get_if<std::string>(&(*both)[1])) {
          text = Widen(*t);
        }
      }
      Later([eyes, at, text] { return Write(*eyes, at, text); },
            std::move(result));
    } else if (name == "hover") {
      const auto* index = std::get_if<int32_t>(call.arguments());
      const int at = index ? *index : -1;
      Later([eyes, at] { return Hover(*eyes, at); }, std::move(result));
    } else if (name == "run") {
      Later([] { return Value(Run()); }, std::move(result));
    } else if (name == "arrange") {
      Later([] { return Arrange(); }, std::move(result));
    } else if (name == "idle") {
      Later([] { return Value(Idle()); }, std::move(result));
    } else if (name == "open") {
      const auto* path = std::get_if<std::string>(call.arguments());
      const std::wstring file = path ? Widen(*path) : L"";
      Later([file] { return Open(file); }, std::move(result));
    } else {
      result->NotImplemented();
    }
  });
}

Gigapixel::~Gigapixel() {
  channel_->SetMethodCallHandler(nullptr);
  {
    std::lock_guard<std::mutex> hold(lock_);
    ending_ = true;
    todo_.clear();
  }
  more_.notify_all();
  if (thread_.joinable()) thread_.join();
}

void Gigapixel::Later(std::function<Value()> work,
                      std::unique_ptr<Result> result) {
  {
    std::lock_guard<std::mutex> hold(lock_);
    todo_.emplace_back(std::move(work), std::move(result));
  }
  if (!thread_.joinable()) thread_ = std::thread([this] { Work(); });
  more_.notify_one();
}

void Gigapixel::Work() {
  // Windows wants this away from the thread that draws.
  CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
  std::unique_lock<std::mutex> hold(lock_);
  while (true) {
    more_.wait(hold, [this] { return ending_ || !todo_.empty(); });
    if (ending_) break;
    auto next = std::move(todo_.front());
    todo_.pop_front();
    hold.unlock();
    Value answer = next.first();
    hold.lock();
    done_.emplace_back(std::move(answer), std::move(next.second));
    PostMessage(window_, kDone, 0, 0);
  }
}

void Gigapixel::GiveAnswers() {
  std::deque<std::pair<Value, std::unique_ptr<Result>>> ready;
  {
    std::lock_guard<std::mutex> hold(lock_);
    ready.swap(done_);
  }
  for (auto& answer : ready) answer.second->Success(answer.first);
}
