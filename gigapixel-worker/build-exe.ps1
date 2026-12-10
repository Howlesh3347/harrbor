# Build standalone Harrbor-Gigapixel-Worker-<version>.exe for GitHub Releases
param(
  [string]$Version = '2.37.0',
  [string]$OutDir = '.'
)
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppRoot = Join-Path $env:LOCALAPPDATA 'HarrborGigapixelWorker'
$Venv = Join-Path $AppRoot 'venv'
if (-not (Test-Path (Join-Path $Venv 'Scripts\python.exe'))) {
  & (Join-Path $Here 'install-windows.ps1')
}
$Pip = Join-Path $Venv 'Scripts\pip.exe'
$PyInstaller = Join-Path $Venv 'Scripts\pyinstaller.exe'
if (-not (Test-Path $PyInstaller)) {
  & $Pip install pyinstaller
}
$Dist = Join-Path $AppRoot 'dist'
$Build = Join-Path $AppRoot 'build'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
& $PyInstaller --noconfirm --onefile --windowed `
  --name "Harrbor-Gigapixel-Worker-$Version" `
  --distpath $Dist --workpath $Build --specpath $Build `
  (Join-Path $Here 'worker.py')

$Built = Join-Path $Dist "Harrbor-Gigapixel-Worker-$Version.exe"
$Dest = Join-Path $OutDir "Harrbor-Gigapixel-Worker-$Version.exe"
Copy-Item -Force $Built $Dest
Write-Host "Built: $Dest"
