; Harrbor.exe: starts Harrbor (the bundled engine with Harrbor's own profile) and the background updater.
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
  StrCpy $0 "$LOCALAPPDATA\Harrbor\profile"
  CreateDirectory "$0\chrome"
  CopyFiles /SILENT "$EXEDIR\shell\userChrome.css" "$0\chrome"
  ; kit 2.18.10: the window icon, also in the profile (the engine looks in both places)
  CreateDirectory "$0\chrome\icons\default"
  CopyFiles /SILENT "$EXEDIR\shell\harrbor.ico" "$0\chrome\icons\default\main-window.ico"
  CopyFiles /SILENT "$EXEDIR\shell\harrbor.ico" "$0\chrome\icons\default\default.ico"
  ; the dashboard address (the updater changes it if the server moves)
  StrCpy $1 "@DASH@"
  IfFileExists "$LOCALAPPDATA\Harrbor\dashboard.txt" 0 +4
    FileOpen $2 "$LOCALAPPDATA\Harrbor\dashboard.txt" r
    FileRead $2 $1
    FileClose $2
  ExecShell "" "$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$EXEDIR\shell\update.ps1"' SW_HIDE
  Exec '"$EXEDIR\core\firefox.exe" -profile "$0" "$1"'
SectionEnd
