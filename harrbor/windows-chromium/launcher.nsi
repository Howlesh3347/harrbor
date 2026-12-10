; Harrbor.exe (Chromium engine, kit 2.33): starts Harrbor (the bundled Chromium engine) and the background updater.
Unicode true
!define VERSION "@VERSION@"
Name "Harrbor"
OutFile "@OUT@"
Icon "harrbor.ico"
SilentInstall silent
RequestExecutionLevel user
VIProductVersion "@VI_VERSION@"
VIAddVersionKey "ProductName" "Harrbor"
VIAddVersionKey "FileDescription" "Harrbor"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "Harrbor"

Section
  ; the dashboard address (the updater changes it if the server moves); the engine reads it too
  StrCpy $1 "@DASH@"
  IfFileExists "$LOCALAPPDATA\Harrbor\dashboard.txt" 0 +4
    FileOpen $2 "$LOCALAPPDATA\Harrbor\dashboard.txt" r
    FileRead $2 $1
    FileClose $2
  ExecShell "" "$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$EXEDIR\shell\update.ps1"' SW_HIDE
  Exec '"$EXEDIR\core\harrbor-engine.exe" "$1"'
SectionEnd
