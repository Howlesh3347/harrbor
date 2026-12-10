# Harrbor for Windows (kit 2.18.21): keeps the engine's own shortcuts away.
# Since Firefox 154 the engine makes a "Firefox" shortcut in the Start menu by itself (it also takes over one that is
# there). That shortcut opens core\firefox.exe without Harrbor's profile, and because it carries Harrbor's taskbar id
# (Harrbor.App), Windows starts calling Harrbor "Firefox" on the taskbar. Harrbor's own shortcuts open Harrbor.exe.
#   shortcuts.ps1          removes every Start menu and desktop shortcut that opens something inside core\; a taskbar
#                          pin that does is made to open Harrbor.exe instead (so the pin stays where you put it)
#   shortcuts.ps1 -Watch   the same now and again 20 s, 1 min and 3 min later (the engine makes its shortcut a moment
#                          after it starts); started hidden by update.ps1 at every launch
# Shortcuts that open anything else (Harrbor.exe, a separately installed Firefox) are never touched.
# What it does is written to %LOCALAPPDATA%\Harrbor\shortcuts.log.
param([switch]$Watch)
$ErrorActionPreference = 'Stop'
$shell = Split-Path -Parent $MyInvocation.MyCommand.Path
$app = Split-Path -Parent $shell
$core = (Join-Path $app 'core').TrimEnd('\') + '\'
$launcher = Join-Path $app 'Harrbor.exe'
$data = Join-Path $env:LOCALAPPDATA 'Harrbor'
New-Item -ItemType Directory -Force -Path $data | Out-Null
$logFile = Join-Path $data 'shortcuts.log'
function Log($m) {
  try {
    if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 128KB) { Remove-Item $logFile }
    Add-Content $logFile ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' [' + $PID + '] ' + $m)
  } catch {}
}
function InCore([string]$t) {
  if (-not $t) { return $false }
  return $t.ToLowerInvariant().StartsWith($core.ToLowerInvariant())
}
$ws = New-Object -ComObject WScript.Shell

function Clean {
  $n = 0
  $places = @()
  $places += ,@((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'), $true)
  try { $places += ,@([Environment]::GetFolderPath('Desktop'), $false) } catch {}
  foreach ($p in $places) {
    $dir = $p[0]
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { continue }
    $links = @(Get-ChildItem -LiteralPath $dir -Filter '*.lnk' -File -Recurse:$p[1] -ErrorAction SilentlyContinue)
    foreach ($l in $links) {
      $t = ''
      try { $t = $ws.CreateShortcut($l.FullName).TargetPath } catch { continue }
      if (InCore $t) {
        try { Remove-Item -LiteralPath $l.FullName -Force; Log ('removed ' + $l.FullName + ' (it opened ' + $t + ')'); $n++ }
        catch { Log ('could not remove ' + $l.FullName + ': ' + $_.Exception.Message) }
      }
    }
  }
  $pins = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
  if ((Test-Path -LiteralPath $pins) -and (Test-Path -LiteralPath $launcher)) {
    foreach ($l in @(Get-ChildItem -LiteralPath $pins -Filter '*.lnk' -File -ErrorAction SilentlyContinue)) {
      try {
        $s = $ws.CreateShortcut($l.FullName)
        if (-not (InCore $s.TargetPath)) { continue }
        $was = $s.TargetPath
        $s.TargetPath = $launcher; $s.Arguments = ''; $s.WorkingDirectory = $app; $s.IconLocation = $launcher + ',0'
        $s.Save()
        try { & (Join-Path $shell 'aumid.ps1') $l.FullName } catch {}
        Log ('taskbar pin ' + $l.Name + ' opened ' + $was + '; it now opens Harrbor.exe'); $n++
      } catch { Log ('could not fix taskbar pin ' + $l.Name + ': ' + $_.Exception.Message) }
    }
  }
  return $n
}

function Refresh {
  # Explorer caches shortcut names and icons: tell it they changed, so the taskbar says "Harrbor" again
  try {
    Add-Type -Namespace HbShell -Name Notify -MemberDefinition '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int e, uint f, System.IntPtr a, System.IntPtr b);'
    [HbShell.Notify]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
  } catch {}
}

$total = 0
try { $total += Clean } catch { Log ('error: ' + $_.Exception.Message) }
if ($Watch) {
  foreach ($wait in 20, 40, 120) {
    Start-Sleep -Seconds $wait
    try { $total += Clean } catch { Log ('error: ' + $_.Exception.Message) }
  }
}
if ($total -gt 0) { Refresh }
