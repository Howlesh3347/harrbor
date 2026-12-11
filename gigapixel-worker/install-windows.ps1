# Install Harrbor Gigapixel Worker on Windows (venv + Start Menu + Startup/URI registration)
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppRoot = Join-Path $env:LOCALAPPDATA 'HarrborGigapixelWorker'
$Venv = Join-Path $AppRoot 'venv'
New-Item -ItemType Directory -Force -Path $AppRoot | Out-Null

if (-not (Test-Path (Join-Path $Venv 'Scripts\python.exe'))) {
  if (Get-Command py -ErrorAction SilentlyContinue) {
    & py -3 -m venv $Venv
  } elseif (Get-Command python -ErrorAction SilentlyContinue) {
    & python -m venv $Venv
  } else {
    throw 'Python 3 is required. Install Python 3 from python.org and re-run.'
  }
}

$Pip = Join-Path $Venv 'Scripts\pip.exe'
$PythonW = Join-Path $Venv 'Scripts\pythonw.exe'
& $Pip install --upgrade pip
& $Pip install -r (Join-Path $Here 'requirements.txt')
Copy-Item -Force (Join-Path $Here 'worker.py') (Join-Path $AppRoot 'worker.py')

$WorkDir = 'D:\Harrbor-Upscale\work'
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

# Read current run_mode from config.json (default system_startup)
$CfgFile = Join-Path $env:APPDATA 'HarrborGigapixelWorker\config.json'
$RunMode = 'system_startup'
if (Test-Path $CfgFile) {
  try {
    $cfg = Get-Content -Raw -Path $CfgFile | ConvertFrom-Json
    if ($cfg.run_mode) { $RunMode = $cfg.run_mode }
  } catch {}
}

$WorkerPy = Join-Path $AppRoot 'worker.py'
$Wsh = New-Object -ComObject WScript.Shell
$StartupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Harrbor Gigapixel Worker.lnk'
if ($RunMode -eq 'system_startup') {
  $sc = $Wsh.CreateShortcut($StartupLnk)
  $sc.TargetPath = $PythonW
  $sc.Arguments = "`"$WorkerPy`" --if-queued"
  $sc.WorkingDirectory = $AppRoot
  $sc.Description = 'Harrbor Gigapixel Cloud Upscale Worker'
  $sc.Save()
} elseif (Test-Path $StartupLnk) {
  Remove-Item -Force $StartupLnk
}

$StartMenuDir = Join-Path ([Environment]::GetFolderPath('Programs')) 'Harrbor Gigapixel Worker'
New-Item -ItemType Directory -Force -Path $StartMenuDir | Out-Null
$smc = $Wsh.CreateShortcut((Join-Path $StartMenuDir 'Harrbor Gigapixel Worker.lnk'))
$smc.TargetPath = $PythonW
$smc.Arguments = "`"$WorkerPy`""
$smc.WorkingDirectory = $AppRoot
$smc.Description = 'Harrbor Gigapixel Cloud Upscale Worker'
$smc.Save()

# Register per-user harrbor-worker:// URI handler for Foto Scale "Start PC Worker"
$ProtoKey = 'HKCU:\Software\Classes\harrbor-worker'
New-Item -Path $ProtoKey -Force | Out-Null
Set-ItemProperty -Path $ProtoKey -Name '(Default)' -Value 'URL:Harrbor Gigapixel Worker Protocol'
Set-ItemProperty -Path $ProtoKey -Name 'URL Protocol' -Value ''
$CmdKey = Join-Path $ProtoKey 'shell\open\command'
New-Item -Path $CmdKey -Force | Out-Null
Set-ItemProperty -Path $CmdKey -Name '(Default)' -Value "`"$PythonW`" `"$WorkerPy`" --uri `"%1`""

Write-Host "Installed Harrbor Gigapixel Worker to $AppRoot (run_mode=$RunMode)"
