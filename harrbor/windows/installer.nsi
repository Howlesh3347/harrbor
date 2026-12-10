; Harrbor installer: installs for this Windows user only (no administrator needed, so updates install silently).
Unicode true
!define VERSION "@VERSION@"
!define UNINST "Software\Microsoft\Windows\CurrentVersion\Uninstall\Harrbor"
!define APPNAME "@NAME@"
Name "${APPNAME}"
OutFile "@OUT@"
Icon "harrbor.ico"
UninstallIcon "harrbor.ico"
InstallDir "$LOCALAPPDATA\Programs\Harrbor"
RequestExecutionLevel user
SetCompressor /SOLID lzma
ShowInstDetails nevershow
BrandingText "Harrbor ${VERSION}"
VIProductVersion "@VI_VERSION@"
VIAddVersionKey "ProductName" "Harrbor"
VIAddVersionKey "FileDescription" "Harrbor setup"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "Harrbor"
Page instfiles
UninstPage uninstConfirm
UninstPage instfiles

Section
  ; an update while Harrbor is open: the updater waits for it to close first; a manual install closes it
  nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "Get-Process firefox,harrbor-engine -ErrorAction SilentlyContinue | Where-Object { $$_.Path -like \"$INSTDIR\core\*\" } | Stop-Process -Force"'
  Sleep 800
  SetOutPath "$INSTDIR"
  RMDir /r "$INSTDIR\core"
  File /r "app\*.*"
  WriteUninstaller "$INSTDIR\Uninstall Harrbor.exe"
  ; kit 2.17: the shortcuts carry the name set in Studio > Apps; a renamed app replaces its old shortcuts
  ReadRegStr $1 HKCU "Software\Harrbor" "ShortcutName"
  StrCmp $1 "" 0 +2
    StrCpy $1 "Harrbor"                ; installs from before 2.17 always used this name
  StrCmp $1 "${APPNAME}" hbNoOld
  IfFileExists "$DESKTOP\$1.lnk" 0 +3
    Delete "$DESKTOP\$1.lnk"
    CreateShortCut "$DESKTOP\${APPNAME}.lnk" "$INSTDIR\Harrbor.exe" "" "$INSTDIR\Harrbor.exe" 0
  Delete "$SMPROGRAMS\$1.lnk"
  hbNoOld:
  WriteRegStr HKCU "Software\Harrbor" "ShortcutName" "${APPNAME}"
  CreateShortCut "$SMPROGRAMS\${APPNAME}.lnk" "$INSTDIR\Harrbor.exe" "" "$INSTDIR\Harrbor.exe" 0
  IfSilent +2
    CreateShortCut "$DESKTOP\${APPNAME}.lnk" "$INSTDIR\Harrbor.exe" "" "$INSTDIR\Harrbor.exe" 0
  ; the engine groups Harrbor's windows on the taskbar under their own entry, apart from any Firefox
  WriteRegStr HKCU "Software\Mozilla\Firefox\TaskBarIDs" "$INSTDIR\core" "Harrbor.App"
  ; kit 2.16.4: the shortcuts carry that id too, so the taskbar shows Harrbor's icon and name (not the engine's), and
  ; Windows notifications come from "Harrbor" with its icon
  nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$INSTDIR\shell\aumid.ps1" "$SMPROGRAMS\${APPNAME}.lnk" "$DESKTOP\${APPNAME}.lnk"'
  WriteRegStr HKCU "Software\Classes\AppUserModelId\Harrbor.App" "DisplayName" "${APPNAME}"
  WriteRegStr HKCU "Software\Classes\AppUserModelId\Harrbor.App" "IconUri" "$INSTDIR\shell\harrbor.png"
  ; kit 2.18.21: remove shortcuts the engine made by itself (a "Firefox" one in the Start menu that opens the engine
  ; without Harrbor's profile and makes Windows call Harrbor "Firefox"); a taskbar pin of it is made to open Harrbor.exe
  nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$INSTDIR\shell\shortcuts.ps1"'
  ; kit 2.18.13: the engine now carries Harrbor's icon; refresh Windows' icon cache so the taskbar shows it at once
  nsExec::Exec '"$SYSDIR\ie4uinit.exe" -show'
  ; the buttons on Harrbor's notifications (Download, Install, Ignore, Open) and the check every 30 minutes
  WriteRegStr HKCU "Software\Classes\harrbor-action" "" "URL:Harrbor notification action"
  WriteRegStr HKCU "Software\Classes\harrbor-action" "URL Protocol" ""
  WriteRegStr HKCU "Software\Classes\harrbor-action\DefaultIcon" "" "$INSTDIR\Harrbor.exe,0"
  WriteRegStr HKCU "Software\Classes\harrbor-action\shell\open\command" "" '"$SYSDIR\wscript.exe" "$INSTDIR\shell\hidden.vbs" action "%1"'
  nsExec::Exec '"$SYSDIR\schtasks.exe" /Create /F /TN "Harrbor notifications" /SC MINUTE /MO 30 /TR "\"$SYSDIR\wscript.exe\" \"$INSTDIR\shell\hidden.vbs\" check"'
  ; kit 2.18.14: Update pressed in Harrbor starts this task: it runs in your Windows session, apart from Harrbor, so the
  ; updater keeps going (and its window shows) while Harrbor closes. It never runs on a schedule (the date is past).
  nsExec::Exec '"$SYSDIR\schtasks.exe" /Create /F /TN "Harrbor update" /SC ONCE /SD 01/01/2020 /ST 00:00 /TR "\"$SYSDIR\wscript.exe\" \"$INSTDIR\shell\hidden.vbs\" update"'

  WriteRegStr HKCU "${UNINST}" "DisplayName" "${APPNAME}"
  WriteRegStr HKCU "${UNINST}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINST}" "Publisher" "Harrbor"
  WriteRegStr HKCU "${UNINST}" "DisplayIcon" "$INSTDIR\Harrbor.exe"
  WriteRegStr HKCU "${UNINST}" "UninstallString" '"$INSTDIR\Uninstall Harrbor.exe"'
  WriteRegDWORD HKCU "${UNINST}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST}" "NoRepair" 1
  IfSilent +2
    Exec '"$INSTDIR\Harrbor.exe"'
SectionEnd

Section "Uninstall"
  nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "Get-Process firefox,harrbor-engine -ErrorAction SilentlyContinue | Where-Object { $$_.Path -like \"$INSTDIR\core\*\" } | Stop-Process -Force"'
  Sleep 800
  ; kit 2.18.21: also any shortcut the engine made by itself (it would point at nothing once Harrbor is gone)
  nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$INSTDIR\shell\shortcuts.ps1"'
  Delete "$SMPROGRAMS\${APPNAME}.lnk"
  Delete "$DESKTOP\${APPNAME}.lnk"
  DeleteRegKey HKCU "Software\Harrbor"
  RMDir /r "$INSTDIR"
  DeleteRegKey HKCU "${UNINST}"
  DeleteRegValue HKCU "Software\Mozilla\Firefox\TaskBarIDs" "$INSTDIR\core"
  nsExec::Exec '"$SYSDIR\schtasks.exe" /Delete /F /TN "Harrbor notifications"'
  nsExec::Exec '"$SYSDIR\schtasks.exe" /Delete /F /TN "Harrbor update"'
  DeleteRegKey HKCU "Software\Classes\harrbor-action"
  DeleteRegKey HKCU "Software\Classes\AppUserModelId\Harrbor.App"
  MessageBox MB_YESNO "Also remove Harrbor's saved data (logins, saved copy, cached photos)?" IDNO +2
    RMDir /r "$LOCALAPPDATA\Harrbor"
SectionEnd
