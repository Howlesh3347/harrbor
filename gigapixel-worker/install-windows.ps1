# Install Harrbor Gigapixel Worker on Windows (venv + Start Menu + Startup autostart)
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

# Create Start Menu + Startup shortcuts
$Wsh = New-Object -ComObject WScript.Shell
$StartupDir = [Environment]::GetFolderPath('Startup')
$StartMenuDir = Join-Path ([Environment]::GetFolderPath('Programs')) 'Harrbor Gigapixel Worker'
New-Item -ItemType Directory -Force -Path $StartMenuDir | Out-Null

foreach ($dir in @($StartupDir, $StartMenuDir)) {
  $sc = $Wsh.CreateShortcut((Join-Path $dir 'Harrbor Gigapixel Worker.lnk'))
  $sc.TargetPath = $PythonW
  $sc.Arguments = "`"$(Join-Path $AppRoot 'worker.py')`""
  $sc.WorkingDirectory = $AppRoot
  $sc.Description = 'Harrbor Gigapixel Cloud Upscale Worker'
  $sc.Save()
}

Write-Host "Installed Harrbor Gigapixel Worker to $AppRoot"
