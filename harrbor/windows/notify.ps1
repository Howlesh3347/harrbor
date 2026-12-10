# Harrbor for Windows: notifications while Harrbor is closed (kit 2.16.4).
#   notify.ps1 check     run every 30 minutes by the "Harrbor notifications" scheduled task (through hidden.vbs, so
#                        no window flashes). Asks the server's update feed whether a newer Harrbor exists and shows a
#                        Windows notification with Download / Install / Ignore (once a day at most for one version), and,
#                        when switched on in Studio > Apps > This device, shows Studio's new notices. While Harrbor is
#                        open nothing pops up (the dashboard shows them itself); what is there just counts as seen.
#   notify.ps1 action harrbor-action:<what>
#                        a button on one of those notifications:
#                          download  downloads the update in the background, then offers Install
#                          install   downloads it if needed and installs it in the background (update.ps1 -Install
#                                    -Quiet: no window; Harrbor reopens only if it was open), then says it is done
#                          ignore    skips that version (the next one is offered again)
#                          open      opens Harrbor
# Settings come from Studio (notify.json: updates, notices and the notices key, which can only read the notices).
# Everything is written to %LOCALAPPDATA%\Harrbor\notify.log.
param([string]$Mode = 'check', [string]$Arg = '')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$shell = Split-Path -Parent $MyInvocation.MyCommand.Path
$app = Split-Path -Parent $shell
$data = Join-Path $env:LOCALAPPDATA 'Harrbor'
New-Item -ItemType Directory -Force -Path $data | Out-Null
$logFile = Join-Path $data 'notify.log'
function Log($m) {
  try {
    if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 256KB) { Remove-Item $logFile }
    Add-Content $logFile ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' [' + $PID + '] ' + $m)
  } catch {}
}
function ReadText($name) { $f = Join-Path $data $name; if (Test-Path $f) { return (Get-Content $f -Raw).Trim() } else { return '' } }
function WriteText($name, $text) { Set-Content (Join-Path $data $name) $text -NoNewline }

$me = Get-Content (Join-Path $shell 'harrbor.json') -Raw | ConvertFrom-Json
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ua = 'Harrbor/' + $me.version + ' (Windows notifications)'

$set = @{ updates = $true; notices = $false; key = '' }
try {
  $j = Get-Content (Join-Path $data 'notify.json') -Raw -ErrorAction Stop | ConvertFrom-Json
  if ($null -ne $j.updates) { $set.updates = [bool]$j.updates }
  if ($null -ne $j.notices) { $set.notices = [bool]$j.notices }
  if ($j.key) { $set.key = [string]$j.key }
} catch {}

function Esc($t) { return [Security.SecurityElement]::Escape([string]$t) }
# a Windows notification from "Harrbor". $acts: @(@('Label', 'harrbor-action:what'), ...); $busy: a moving bar
function Toast($tag, $title, $text, $acts, $busy) {
  $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
  $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
  $x = '<toast activationType="protocol" launch="harrbor-action:open"><visual><binding template="ToastGeneric"><text>' + (Esc $title) + '</text><text>' + (Esc $text) + '</text>'
  if ($busy) { $x += '<progress value="indeterminate" status="' + (Esc $busy) + '"/>' }
  $x += '</binding></visual>'
  if ($acts) {
    $x += '<actions>'
    foreach ($a in $acts) { $x += '<action content="' + (Esc $a[0]) + '" activationType="protocol" arguments="' + (Esc $a[1]) + '"/>' }
    $x += '</actions>'
  }
  if ($busy) { $x += '<audio silent="true"/>' }
  $x += '</toast>'
  $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
  $doc.LoadXml($x)
  $t = New-Object Windows.UI.Notifications.ToastNotification $doc
  $t.Tag = $tag; $t.Group = 'harrbor'
  [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('Harrbor.App').Show($t)
}
function Running { return [bool](Get-Process firefox,harrbor-engine -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$app\core\*" }) }
function Feed {
  $url = $me.feed
  $saved = ReadText 'feed.txt'
  if ($saved) { $url = $saved }
  $f = Invoke-RestMethod -Uri ($url + '?build=' + $me.build) -TimeoutSec 20 -Headers @{ 'Cache-Control' = 'no-cache' } -UserAgent $ua
  if ($f.dashboard) { WriteText 'dashboard.txt' $f.dashboard }
  if ($f.feed) { WriteText 'feed.txt' $f.feed }
  return $f
}
function Ready($w) { return Test-Path (Join-Path $data ('update\Harrbor-Setup-' + $w.build + '.exe')) }
function OfferUpdate($w) {
  if (Ready $w) {
    Toast 'update' ('Harrbor ' + $w.version + ' is ready to install') 'Downloaded and checked. Install puts it in place in the background; your logins and saved files stay.' @(
      @('Install', 'harrbor-action:install'), @('Ignore', ('harrbor-action:ignore?build=' + $w.build))) $null
  } else {
    Toast 'update' ('Harrbor ' + $w.version + ' is available') 'Download gets it in the background so it is ready; Install downloads and installs it. Your logins and saved files stay.' @(
      @('Download', 'harrbor-action:download'), @('Install', 'harrbor-action:install'), @('Ignore', ('harrbor-action:ignore?build=' + $w.build))) $null
  }
}
function Updater([string[]]$more) {
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $shell 'update.ps1') + '"')) + $more
  $p = Start-Process -FilePath $ps -ArgumentList $a -WindowStyle Hidden -PassThru -Wait
  return $p.ExitCode
}
function LastUpdateError {
  $f = Join-Path $data 'update.log'
  if (-not (Test-Path $f)) { return '' }
  $l = Get-Content $f -Tail 30 | Where-Object { $_ -match '(error|FAILED): ' } | Select-Object -Last 1
  if ($l) { return ($l -replace '^.*?(error|FAILED): ', '') } else { return '' }
}

# ---- a button on a notification
if ($Mode -eq 'action') {
  $what = ($Arg -replace '^harrbor-action:', '') -replace '/+$', ''
  $q = ''
  if ($what -match '^([a-z]+)\?(.*)$') { $what = $Matches[1]; $q = $Matches[2] }
  Log ('action: ' + $what + $(if ($q) { ' (' + $q + ')' } else { '' }))
  try {
    switch ($what) {
      'open' { Start-Process -FilePath (Join-Path $app 'Harrbor.exe') }
      'ignore' {
        if ($q -match 'build=(\d+)') { WriteText 'ignored.txt' $Matches[1] }
      }
      'download' {
        $w = (Feed).windows
        if (-not $w -or [int]$w.build -le [int]$me.build) { exit }
        Toast 'update' ('Downloading Harrbor ' + $w.version) 'In the background. You can carry on; a notification says when it is ready.' $null 'Downloading'
        $null = Updater @()
        $lock = Join-Path $data 'update.lock'      # Harrbor's own check was already downloading it: wait for that
        $t0 = Get-Date
        while (-not (Ready $w) -and (Test-Path $lock) -and ((Get-Date) - $t0).TotalMinutes -lt 15) { Start-Sleep -Seconds 5 }
        if (Ready $w) { OfferUpdate $w }
        else { Toast 'update' 'Harrbor update did not download' ('Try again later. ' + (LastUpdateError)) (,@('Try again', 'harrbor-action:download')) $null }
      }
      'install' {
        $w = (Feed).windows
        if (-not $w -or [int]$w.build -le [int]$me.build) { exit }
        Toast 'update' ('Updating Harrbor to ' + $w.version) 'Downloading and installing in the background. Harrbor closes for a minute if it is open, then opens again.' $null 'Installing'
        $null = Updater @('-Install', '-Quiet', '-Detached')
        $now = Get-Content (Join-Path $shell 'harrbor.json') -Raw | ConvertFrom-Json
        if ([int]$now.build -ge [int]$w.build) {
          Toast 'update' ('Harrbor updated to ' + $now.version) 'Your logins and saved files are kept.' (,@('Open Harrbor', 'harrbor-action:open')) $null
        } else {
          Toast 'update' 'Harrbor did not update' ('Something went wrong: ' + (LastUpdateError)) (,@('Try again', 'harrbor-action:install')) $null
        }
      }
    }
  } catch { Log ('error: ' + $_.Exception.Message) }
  exit
}

# ---- the check every 30 minutes
# kit 2.18.21: also clear away any shortcut the engine made by itself since (see shortcuts.ps1)
try { & (Join-Path $shell 'shortcuts.ps1') | Out-Null } catch { Log ('shortcuts: ' + $_.Exception.Message) }
$open = Running
if ($set.updates) {
  try {
    $w = (Feed).windows
    if ($w -and [int]$w.build -gt [int]$me.build -and (ReadText 'ignored.txt') -ne [string]$w.build -and -not $open) {
      $noted = (ReadText 'noted.txt') -split '\|'
      $long = $noted.Count -lt 2 -or $noted[0] -ne [string]$w.build -or ((Get-Date).ToUniversalTime().Ticks - [int64]$noted[1]) -gt [TimeSpan]::FromHours(24).Ticks
      if ($long) {
        OfferUpdate $w
        WriteText 'noted.txt' ([string]$w.build + '|' + (Get-Date).ToUniversalTime().Ticks)
        Log ('offered Harrbor ' + $w.version)
      }
    }
  } catch { Log ('update check: ' + $_.Exception.Message) }
}
if ($set.notices -and $set.key) {
  try {
    $dash = ReadText 'dashboard.txt'
    if (-not $dash) { $u = [Uri]$me.feed; $dash = $u.Scheme + '://' + $u.Authority + '/' }
    if (-not $dash.EndsWith('/')) { $dash += '/' }
    try {
      $r = Invoke-RestMethod -Uri ($dash + 'studio/api/notices/phone?key=' + [Uri]::EscapeDataString($set.key)) -TimeoutSec 20 -UserAgent $ua
    } catch {
      if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 403) {     # the key was dropped in Studio
        Log 'notices key no longer accepted; stopping notices'
        $set.notices = $false; $set.key = ''
        Set-Content (Join-Path $data 'notify.json') ($set | ConvertTo-Json -Compress) -NoNewline
      }
      throw
    }
    $seenFile = Join-Path $data 'notices-seen.txt'
    $first = -not (Test-Path $seenFile)
    $seen = @(); if (-not $first) { $seen = @(Get-Content $seenFile) }
    $ids = @()
    foreach ($n in @($r.notices)) {
      $ids += [string]$n.id
      if ($first -or $open -or $seen -contains [string]$n.id) { continue }
      if ([string]$n.id -like 'harrbor*') { continue }      # Harrbor's own update notice: the update notification covers it
      $tag = 'n' + ([Math]::Abs(([string]$n.id).GetHashCode()) % 100000000)
      Toast $tag $(if ($n.title) { $n.title } else { 'Harrbor' }) $n.text (,@('Open Harrbor', 'harrbor-action:open')) $null
      Log ('notice: ' + $n.id)
    }
    Set-Content $seenFile ($ids -join "`r`n")
  } catch { Log ('notices: ' + $_.Exception.Message) }
}
