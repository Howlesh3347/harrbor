#include "start_menu.h"

#include <windows.h>

#include <knownfolders.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <string>

using Microsoft::WRL::ComPtr;

namespace {

bool Exists(const wchar_t* path) {
  return ::GetFileAttributesW(path) != INVALID_FILE_ATTRIBUTES;
}

}  // namespace

void EnsureStartMenuShortcut() {
  wchar_t program[MAX_PATH] = {};
  const DWORD length = ::GetModuleFileNameW(nullptr, program, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return;

  PWSTR folder = nullptr;
  const HRESULT found =
      ::SHGetKnownFolderPath(FOLDERID_Programs, 0, nullptr, &folder);
  const std::wstring programs = SUCCEEDED(found) ? folder : L"";
  ::CoTaskMemFree(folder);
  if (programs.empty()) return;
  const std::wstring shortcut = programs + L"\\Harrbor.lnk";

  ComPtr<IShellLinkW> link;
  if (FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&link)))) {
    return;
  }
  ComPtr<IPersistFile> file;
  if (FAILED(link.As(&file))) return;

  // A shortcut to another copy that still exists is left alone; one whose
  // program was moved or deleted is repaired.
  if (Exists(shortcut.c_str()) &&
      SUCCEEDED(file->Load(shortcut.c_str(), STGM_READ))) {
    wchar_t target[MAX_PATH] = {};
    if (link->GetPath(target, MAX_PATH, nullptr, 0) == S_OK && Exists(target)) {
      return;
    }
  }

  const std::wstring path(program);
  link->SetPath(program);
  link->SetWorkingDirectory(path.substr(0, path.find_last_of(L'\\')).c_str());
  link->SetIconLocation(program, 0);
  link->SetDescription(L"Your personal dashboard");
  file->Save(shortcut.c_str(), TRUE);
}
