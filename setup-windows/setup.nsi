; Harrbor Setup.exe (kit 2.27): one file that sets up a server from this PC. It carries the Server Kit (kit.b64) and
; start.ps1, unpacks both into a temporary folder and runs start.ps1 in a console window. Installs nothing.
; Built by setup-windows/build.sh (in the harrbor-builder image, which has NSIS).
Unicode true
!define VERSION "@VERSION@"
Name "Harrbor Setup"
OutFile "@OUT@"
Icon "harrbor.ico"
RequestExecutionLevel user
SetCompressor /SOLID lzma
SilentInstall silent
BrandingText "Harrbor Setup ${VERSION}"
VIProductVersion "@VI_VERSION@"
VIAddVersionKey "ProductName" "Harrbor Setup"
VIAddVersionKey "FileDescription" "Sets up a Harrbor server"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "Harrbor"

Section
  InitPluginsDir
  SetOutPath "$PLUGINSDIR\setup"
  File "start.ps1"
  File "kit.b64"
  ; a console window of its own: the SSH password prompt and the progress lines show there
  ExecWait '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PLUGINSDIR\setup\start.ps1"'
SectionEnd
