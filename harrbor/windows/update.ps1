# Harrbor for Windows: the updater.
#   update.ps1            started (hidden) by Harrbor.exe at every launch: reads the server's update feed (Studio > Apps),
#                         applies the storage limit and a moved dashboard address, and downloads a newer Harrbor in the
#                         background (checked, not installed), so pressing Update later is quick.
#   update.ps1 -Install   started when you press Update in Studio's "Harrbor update ready" notice. Kit 2.15.2: it first
#                         restarts itself outside Harrbor (so closing Harrbor cannot stop it), then shows an "Updating
#                         Harrbor" window with a progress bar while it downloads (if not already done), closes Harrbor,
#                         installs the new version over this one (no uninstall: logins, the saved copy and cached files
#                         are kept) and opens Harrbor again. Anything that goes wrong is shown in that window, with a
#                         link to download the installer by hand. Every step is written to %LOCALAPPDATA%\Harrbor\update.log.
#   update.ps1 -Install -Quiet -Detached
#                         kit 2.16.4: Install on a Windows notification (notify.ps1): the same, without the window;
#                         Harrbor is closed and opened again only if it was open. notify.ps1 says how it went.
#   kit 2.18.14: Update pressed in Harrbor starts the "Harrbor update" task (made by the installer), which runs this
#   in your Windows session apart from Harrbor; WMI is only the fallback. With -Token (made by the page) each step is
#   also sent to the server, so the page in Harrbor shows the real progress, and any error, until Harrbor closes.
param([switch]$Install, [switch]$Detached, [switch]$Quiet, [string]$Token = '')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'      # Windows PowerShell's progress display makes downloads many times slower
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
$shell = Split-Path -Parent $MyInvocation.MyCommand.Path
$app = Split-Path -Parent $shell
$data = Join-Path $env:LOCALAPPDATA 'Harrbor'
$dl = Join-Path $data 'update'
New-Item -ItemType Directory -Force -Path $data, $dl | Out-Null
$logFile = Join-Path $data 'update.log'
function Log($m) {
  try {
    if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 512KB) { Remove-Item $logFile }
    Add-Content $logFile ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' [' + $PID + '] ' + $m)
  } catch {}
}

$tokenFile = Join-Path $data 'update-token.txt'
if ($Token -notmatch '^[a-z0-9]{8,40}$') { $Token = '' }
if ($Install -and $Detached -and -not $Token -and (Test-Path $tokenFile) -and ((Get-Date) - (Get-Item $tokenFile).LastWriteTime).TotalMinutes -lt 10) {
  $Token = (Get-Content $tokenFile -Raw).Trim(); Remove-Item $tokenFile -ErrorAction SilentlyContinue
  if ($Token -notmatch '^[a-z0-9]{8,40}$') { $Token = '' }
}
$reportUrl = $null; $lastReport = [DateTime]::MinValue
function Report($step, $text, $part) {
  if (-not $Token) { return }
  if ($step -eq 'progress' -and ((Get-Date) - $script:lastReport).TotalMilliseconds -lt 700) { return }
  $script:lastReport = Get-Date
  try {
    if (-not $script:reportUrl) {
      $f = $null
      try { $f = (Get-Content (Join-Path $data 'feed.txt') -Raw).Trim() } catch {}
      if (-not $f) { $f = (Get-Content (Join-Path $shell 'harrbor.json') -Raw | ConvertFrom-Json).feed }
      $u = [Uri]$f; $script:reportUrl = $u.GetLeftPart([UriPartial]::Authority) + '/studio/harrbor/report'
    }
    $body = @{ token = $Token; step = $step; text = [string]$text; part = $(if ($part -ne $null) { $part } else { -1 }) } | ConvertTo-Json -Compress
    Invoke-RestMethod -Uri $script:reportUrl -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 5 | Out-Null
  } catch {}
}

# kit 2.18.21: at every launch, clear away the shortcuts the engine makes by itself (shortcuts.ps1), now and for the
# next few minutes, in its own hidden process so it does not hold up anything here
if (-not $Install) {
  try {
    $sc = Join-Path $shell 'shortcuts.ps1'
    if (Test-Path $sc) {
      Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -WindowStyle Hidden -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $sc + '"'), '-Watch')
    }
  } catch { Log ('shortcuts: ' + $_.Exception.Message) }
}

# Pressed Update: run again outside Harrbor's process tree, so that closing Harrbor during the install cannot take the
# updater down with it: through the "Harrbor update" task (kit 2.18.14), or WMI if the task is missing.
if ($Install -and -not $Detached) {
  Log 'Update pressed: starting the updater outside Harrbor'
  if ($Token) { Set-Content $tokenFile $Token -NoNewline }
  Report 'started' 'Starting the updater...' -1
  try {
    $q = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\schtasks.exe') -ArgumentList '/Run', '/TN', '"Harrbor update"' -WindowStyle Hidden -Wait -PassThru
    if ($q.ExitCode -eq 0) { Log 'started through the Harrbor update task'; exit }
    Log ('the Harrbor update task did not start (' + $q.ExitCode + '); trying WMI')
  } catch { Log ('task: ' + $_.Exception.Message) }
  try {
    $cmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $MyInvocation.MyCommand.Path + '" -Install -Detached' + $(if ($Token) { ' -Token ' + $Token } else { '' })
    $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd }
    if ($r.ReturnValue -eq 0) { exit }
    Log ('WMI could not start it (' + $r.ReturnValue + '); going on from here')
  } catch { Log ('WMI not available: ' + $_.Exception.Message + '; going on from here') }
}

$lock = Join-Path $data ($(if ($Install) { 'install.lock' } else { 'update.lock' }))
if ((Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 20) { Log ('already running (' + $lock + ')'); Report 'running' 'The updater is already running.' -1; exit }
Set-Content $lock (Get-Date)

# ---- the "Updating Harrbor" window (only for -Install)
$ui = $null
function Ui-Open($title) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  [System.Windows.Forms.Application]::EnableVisualStyles()
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'Updating Harrbor'; $f.Width = 460; $f.Height = 190; $f.StartPosition = 'CenterScreen'
  $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $true; $f.TopMost = $true
  try { $f.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon((Join-Path $app 'Harrbor.exe')) } catch {}
  $h = New-Object System.Windows.Forms.Label; $h.Left = 20; $h.Top = 16; $h.Width = 410; $h.Height = 22
  $h.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold); $h.Text = $title
  $t = New-Object System.Windows.Forms.Label; $t.Left = 20; $t.Top = 44; $t.Width = 410; $t.Height = 36
  $t.Font = New-Object System.Drawing.Font('Segoe UI', 9)
  $b = New-Object System.Windows.Forms.ProgressBar; $b.Left = 20; $b.Top = 86; $b.Width = 410; $b.Height = 18; $b.Maximum = 1000
  $k = New-Object System.Windows.Forms.LinkLabel; $k.Left = 20; $k.Top = 114; $k.Width = 300; $k.Height = 20; $k.Visible = $false
  $c = New-Object System.Windows.Forms.Button; $c.Left = 340; $c.Top = 112; $c.Width = 90; $c.Text = 'Close'; $c.Visible = $false
  $c.Add_Click({ $f.Close() }.GetNewClosure())
  $f.Controls.AddRange(@($h, $t, $b, $k, $c))
  $f.Show(); [System.Windows.Forms.Application]::DoEvents()
  return @{ form = $f; head = $h; text = $t; bar = $b; link = $k; close = $c }
}
function Ui-Say($text, $part, $marquee) {
  Report 'progress' $text $(if ($marquee) { -1 } else { $part })
  if (-not $ui) { return }
  $ui.text.Text = $text
  if ($marquee) { $ui.bar.Style = 'Marquee'; $ui.bar.MarqueeAnimationSpeed = 30 }
  else { $ui.bar.Style = 'Continuous'; if ($part -ge 0) { $ui.bar.Value = [math]::Min(1000, [int]($part * 1000)) } }
  [System.Windows.Forms.Application]::DoEvents()
}
function Ui-Fail($text, $url) {
  Log ('FAILED: ' + $text)
  Report 'failed' $text -1
  if (-not $ui) { return }
  $ui.head.Text = 'Harrbor did not update'
  $ui.text.Text = $text
  $ui.bar.Style = 'Continuous'; $ui.bar.Value = 0
  if ($url) {
    $ui.link.Text = 'Download the installer and run it'; $ui.link.Visible = $true
    $ui.link.Add_LinkClicked({ Start-Process $url }.GetNewClosure())
  }
  $ui.close.Visible = $true
  while ($ui.form.Visible) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
}

# a download that reports progress and does not crawl (1 MB reads), to a file of its own
function Fetch($url, $to, $label) {
  $req = [System.Net.HttpWebRequest]::Create($url)
  $req.Timeout = 30000; $req.ReadWriteTimeout = 60000
  $req.UserAgent = 'Harrbor/' + $me.version + ' (Windows updater)'
  $res = $req.GetResponse()
  $total = $res.ContentLength
  $in = $res.GetResponseStream()
  $out = [System.IO.File]::Create($to)
  try {
    $buf = New-Object byte[] 1048576
    $done = 0; $last = [DateTime]::MinValue
    while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
      $out.Write($buf, 0, $n); $done += $n
      if (($ui -or $Token) -and ((Get-Date) - $last).TotalMilliseconds -gt 150) {
        $last = Get-Date
        $mb = '{0:N0}' -f ($done / 1MB)
        if ($total -gt 0) { Ui-Say ($label + ': ' + $mb + ' of ' + ('{0:N0}' -f ($total / 1MB)) + ' MB') ($done / $total) $false }
        else { Ui-Say ($label + ': ' + $mb + ' MB') -1 $false }
      }
    }
  } finally { $out.Close(); $in.Close(); $res.Close() }
}

$w = $null
$wasOpen = $false
try {
  $me = Get-Content (Join-Path $shell 'harrbor.json') -Raw | ConvertFrom-Json
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  if ($Install -and -not $Quiet) { $ui = Ui-Open ('Updating Harrbor ' + $me.version); Ui-Say 'Asking the server for the new version...' 0 $true }
  $feedUrl = $me.feed
  $saved = Join-Path $data 'feed.txt'
  if (Test-Path $saved) { $feedUrl = (Get-Content $saved -Raw).Trim() }
  $feed = Invoke-RestMethod -Uri ($feedUrl + '?build=' + $me.build) -TimeoutSec 20 -Headers @{ 'Cache-Control' = 'no-cache' } -UserAgent ('Harrbor/' + $me.version + ' (Windows updater)')
  if ($feed.dashboard) { Set-Content (Join-Path $data 'dashboard.txt') $feed.dashboard -NoNewline }
  if ($feed.feed) { Set-Content $saved $feed.feed -NoNewline }
  if ($feed.storage_mb -and -not $Install) {
    # the engine's cache for photos and documents gets what the saved copy of program files does not need
    $kb = [math]::Max(262144, ([int64]$feed.storage_mb - 512) * 1024)
    $prof = Join-Path $data 'profile'
    New-Item -ItemType Directory -Force -Path $prof | Out-Null
    Set-Content (Join-Path $prof 'user.js') ("user_pref(`"browser.cache.disk.capacity`", $kb);`r`nuser_pref(`"browser.cache.disk.smart_size.enabled`", false);")
    Set-Content (Join-Path $data 'chromium-cache-kb.txt') $kb -NoNewline     # kit 2.33: the same limit for the Chromium engine
  }
  $w = $feed.windows
  if (-not $w -or [int]$w.build -le [int]$me.build) {
    Log ('nothing newer (this build ' + $me.build + ', server ' + $(if ($w) { $w.build } else { 'none' }) + ')')
    Report 'done' 'This Harrbor is already the newest version.' 1
    if ($ui) { Ui-Say 'This Harrbor is already the newest version.' 1 $false; Start-Sleep -Seconds 3 }
    exit
  }
  if ($ui) { $ui.head.Text = 'Updating Harrbor to ' + $w.version }
  $setup = Join-Path $dl ('Harrbor-Setup-' + $w.build + '.exe')
  if ((Test-Path $setup) -and (Get-FileHash $setup -Algorithm SHA256).Hash -eq $w.sha256.ToUpper()) {
    Log ('already downloaded: ' + $setup)
  } else {
    Get-ChildItem $dl -Filter 'Harrbor-Setup-*' | Where-Object { $_.FullName -ne $setup -and $_.LastWriteTime -lt (Get-Date).AddMinutes(-30) } | Remove-Item -ErrorAction SilentlyContinue
    $part = $setup + '.' + $PID + '.part'     # its own file: the background check and Update never write the same one
    Log ('downloading ' + $w.url)
    Fetch $w.url $part 'Downloading'
    if ($ui) { Ui-Say 'Checking the download...' 1 $false }
    if ((Get-FileHash $part -Algorithm SHA256).Hash -ne $w.sha256.ToUpper()) { Remove-Item $part; throw 'the download was damaged (it did not match the server''s copy). Try again.' }
    Move-Item -Force $part $setup
    Log 'downloaded and checked'
  }
  if (-not $Install) { exit }
  Report 'closing' ('Closing Harrbor to install ' + $w.version + '...') 1
  Ui-Say 'Closing Harrbor...' -1 $true
  $core = Join-Path $app 'core'
  $wasOpen = [bool](Get-Process firefox,harrbor-engine -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$core\*" })
  Get-Process firefox,harrbor-engine -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$core\*" } | Stop-Process -Force
  Start-Sleep -Seconds 2
  Ui-Say 'Installing (about a minute). Your logins and saved files stay.' -1 $true
  Log 'installing'
  $p = Start-Process -FilePath $setup -ArgumentList '/S' -PassThru
  $null = $p.Handle      # keeps the exit code readable once it ends
  while (-not $p.HasExited) { if ($ui) { [System.Windows.Forms.Application]::DoEvents() }; Start-Sleep -Milliseconds 100 }
  if ($p.ExitCode -and $p.ExitCode -ne 0) { throw ('the installer stopped with code ' + $p.ExitCode + '.') }
  Remove-Item $setup -ErrorAction SilentlyContinue
  Ui-Say 'Done. Opening Harrbor...' 1 $false
  Log ('installed ' + $w.version + $(if ($Quiet -and -not $wasOpen) { ' (Harrbor was closed: left closed)' } else { '; opening Harrbor' }))
  if (-not $Quiet -or $wasOpen) { Start-Process -FilePath (Join-Path $app 'Harrbor.exe') }
  if ($ui) { Start-Sleep -Seconds 3 }
} catch {
  $msg = $(if ($_.Exception -and $_.Exception.Message) { $_.Exception.Message } else { [string]$_ })
  Log ('error: ' + $msg)
  if (-not $ui) { Report 'failed' ('Something went wrong: ' + $msg) -1 }
  if ($Install -and ($ui -or $wasOpen)) {
    if (-not (Get-Process firefox,harrbor-engine -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$app\core\*" })) {
      try { Start-Process -FilePath (Join-Path $app 'Harrbor.exe') } catch {}     # Harrbor was closed: open it again
    }
    Ui-Fail ('Something went wrong: ' + $msg) $(if ($w) { $w.url } else { $null })
  }
} finally {
  if ($ui) { try { $ui.form.Close() } catch {} }
  Remove-Item $lock -ErrorAction SilentlyContinue
}
