# Runs a real update on Windows: an "installed" Harrbor is open while the new
# build is told to replace it, exactly as the in-app updater does.
param(
  [Parameter(Mandatory)][string]$Release,
  [Parameter(Mandatory)][string]$Zip   # the file people download
)
$ErrorActionPreference = 'Stop'

$root = Join-Path $env:RUNNER_TEMP 'harrbor-update-e2e'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
$target = Join-Path $root 'installed copy'   # a space, like real folders have
$staging = Join-Path $root 'staging'
New-Item $target, $staging, (Join-Path $root 'logs') -ItemType Directory | Out-Null
Copy-Item (Join-Path $Release '*') $target -Recurse
$zipPath = (Resolve-Path $Zip).Path
Push-Location (Join-Path $PSScriptRoot '../app')
dart run tool/unpack.dart $zipPath $staging
$unpacked = $LASTEXITCODE
Pop-Location
if ($unpacked -ne 0) { throw 'The release zip could not be unpacked' }
$built = @(Get-ChildItem $Release -Recurse -File).Count
$got = @(Get-ChildItem $staging -Recurse -File).Count
if ($got -ne $built) { throw "The zip unpacked to $got files, the build has $built" }
Set-Content (Join-Path $target 'data\marker.txt') 'old'
Set-Content (Join-Path $staging 'data\marker.txt') 'new'

$result = Join-Path $root 'logs\result.json'
$jobFile = Join-Path $root 'job.json'
@{ version = '9.9.9'; staging_dir = $staging; target_dir = $target
   log_path = (Join-Path $root 'logs\update.log'); result_path = $result } |
  ConvertTo-Json | Set-Content $jobFile -Encoding utf8NoBOM

function Consoles { @(Get-Process cmd, conhost, tasklist, find, WindowsTerminal, OpenConsole -ErrorAction SilentlyContinue).Count }
function Marker { (Get-Content (Join-Path $target 'data\marker.txt') -ErrorAction SilentlyContinue) }
function Fail($why) {
  Get-Content (Join-Path $root 'logs\update.log') -ErrorAction SilentlyContinue
  Get-Process Harrbor -ErrorAction SilentlyContinue | Stop-Process -Force
  throw $why
}

$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Harrbor.lnk'
if (Test-Path $shortcut) { Remove-Item $shortcut }
function ShortcutTarget { (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut).TargetPath }

$old = Start-Process (Join-Path $target 'Harrbor.exe') -WorkingDirectory $target -PassThru
Start-Sleep 8
if ($old.HasExited) { Fail "Harrbor closed by itself with code $($old.ExitCode)" }
if (-not (Test-Path $shortcut)) { Fail 'Harrbor is not in the Start menu, so Windows search cannot find it' }
if ((ShortcutTarget) -ne (Join-Path $target 'Harrbor.exe')) { Fail "The Start menu opens $(ShortcutTarget)" }
$before = Consoles

$helper = Start-Process (Join-Path $staging 'Harrbor.exe') -ArgumentList '--apply-update', "`"$jobFile`"" -WorkingDirectory $staging -PassThru
$worst = $before
1..12 | ForEach-Object { Start-Sleep -Milliseconds 400; $worst = [Math]::Max($worst, (Consoles)) }
if ((Marker) -ne 'old') { Fail 'Files were replaced while Harrbor was still open' }
if ($helper.HasExited) { Fail 'The installer step did not wait for Harrbor to close' }
$helper.Refresh()
if ($helper.MainWindowHandle -ne 0) { Fail 'The installer step showed a window' }

$old.CloseMainWindow() | Out-Null
if (-not $old.WaitForExit(5000)) { $old.Kill() }

$deadline = (Get-Date).AddSeconds(45)
while (-not (Test-Path $result) -and (Get-Date) -lt $deadline) {
  Start-Sleep -Milliseconds 300; $worst = [Math]::Max($worst, (Consoles))
}
if (-not (Test-Path $result)) { Fail 'The update never finished' }
$outcome = Get-Content $result | ConvertFrom-Json
if (-not $outcome.ok) { Fail "The update failed: $($outcome.message)" }
if ((Marker) -ne 'new') { Fail 'The new files are not in place' }
Start-Sleep 5
$reopened = Get-Process Harrbor -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$target*" }
if (-not $reopened) { Fail 'Harrbor did not reopen after updating' }
if (-not $helper.HasExited) { Fail 'The installer step is still running' }
if ((ShortcutTarget) -ne (Join-Path $target 'Harrbor.exe')) { Fail 'The update changed the Start menu shortcut' }
Start-Sleep 12
if (Test-Path (Join-Path $target '.harrbor-rollback')) { Fail 'The previous version was not cleaned up' }
if ($worst -gt $before) { Fail "Console windows appeared during the update ($before before, $worst during)" }
$reopened | Stop-Process -Force
Write-Host 'Update OK: waited, replaced the files, reopened, no console windows.'
exit 0
