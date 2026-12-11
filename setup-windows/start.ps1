# Harrbor Setup (kit 2.27): sets up a server from this PC. Runs inside Harrbor-Setup.exe (setup.nsi unpacks it with
# kit.b64, the Server Kit, then runs it). Windows PowerShell 5.1 and the OpenSSH client built into Windows 10/11.
#
# 1. asks for the server's IP address
# 2. one SSH window: you type the server's root password there (Windows' own ssh asks; this script never sees it);
#    the kit goes over that connection and the Setup wizard starts on the server, reachable only through it
# 3. opens the wizard in your browser at http://127.0.0.1:<port>/?k=<one-time key>
$ErrorActionPreference = "Stop"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Version = "2.37.1"
$Host.UI.RawUI.WindowTitle = "Harrbor Setup $Version"
Add-Type -AssemblyName Microsoft.VisualBasic
Add-Type -AssemblyName System.Windows.Forms

function Say($text, $color = "Gray") { Write-Host $text -ForegroundColor $color }
function Stop-Setup($text) {
  Say ""; Say $text "Yellow"; Say ""; Read-Host "Press Enter to close" | Out-Null; exit 1
}

Say ""
Say "  Harrbor Setup $Version" "White"
Say "  Sets up your Harrbor server: Umbrel, Studio, Cloudflare and the rest, from a page in your browser." "DarkGray"
Say ""

# --- the SSH client Windows has built in
$Ssh = Join-Path $env:SystemRoot "System32\OpenSSH\ssh.exe"
if (-not (Test-Path $Ssh)) { $c = Get-Command ssh.exe -ErrorAction SilentlyContinue; if ($c) { $Ssh = $c.Source } }
if (-not (Test-Path $Ssh)) {
  Stop-Setup ("Windows' SSH client is not installed. Turn it on in Settings > System > Optional features > " +
              "Add a feature > OpenSSH Client, then start Harrbor Setup again.")
}

# --- the server
$Ip = ""
while ($true) {
  $Ip = [Microsoft.VisualBasic.Interaction]::InputBox(
    "The IP address of the new server (shown in your Contabo panel, for example 203.0.113.10).`n`nIt must be a fresh Ubuntu server you can log in to as root.",
    "Harrbor Setup", $Ip).Trim()
  if ($Ip -eq "") { exit 0 }                                          # Cancel
  if ($Ip -match '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$' -and ($Matches[1..4] | Where-Object { [int]$_ -gt 255 }).Count -eq 0) { break }
  [System.Windows.Forms.MessageBox]::Show("""$Ip"" is not an IP address like 203.0.113.10.", "Harrbor Setup") | Out-Null
}

# --- a free port on this PC and the wizard's one-time key
function Test-PortFree($p) {
  try { $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $p); $l.Start(); $l.Stop(); return $true } catch { return $false }
}
$Port = 8799
while (-not (Test-PortFree $Port) -and $Port -lt 8899) { $Port++ }
$Bytes = New-Object byte[] 24
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($Bytes)
$Key = ([Convert]::ToBase64String($Bytes)).Replace("+", "-").Replace("/", "_").TrimEnd("=")
$Url = "http://127.0.0.1:$Port/?k=$Key"

# Harrbor Setup keeps its own list of servers it has met, so a reinstalled server doesn't clash with your other SSH use
$State = Join-Path $env:LOCALAPPDATA "HarrborSetup"
New-Item -ItemType Directory -Force -Path $State | Out-Null
$Known = Join-Path $State "known_hosts"
if (-not (Test-Path $Known)) { New-Item -ItemType File -Path $Known | Out-Null }
# ssh reads a space in this path as a second file name; the short (8.3) form of the path has none
if ($Known -match " ") { try { $Known = (New-Object -ComObject Scripting.FileSystemObject).GetFile($Known).ShortPath } catch {} }
$Known = $Known.Replace("\", "/")

# On the server: unpack the kit (the old copy, if any, is kept beside it), then run the wizard in this session.
$Remote = "set -e; d=/root/server-kit; if [ -d `$d ]; then mv `$d `$d.before-`$(date +%Y%m%d-%H%M%S); fi; " +
          "mkdir -p /root/harrbor-setup.tmp && base64 -d | tar -xz -C /root/harrbor-setup.tmp && mv /root/harrbor-setup.tmp/server-kit `$d && rm -rf /root/harrbor-setup.tmp; " +
          "echo; echo 'Kit copied. The Setup wizard is starting: it opens in your browser.'; " +
          "exec bash `$d/setup.sh wizard --port $Port --key $Key"

# Opens the browser as soon as the wizard answers (403 without the key is the sign it's up)
$Opener = Start-Job -ArgumentList $Port, $Url -ScriptBlock {
  param($Port, $Url)
  for ($i = 0; $i -lt 900; $i++) {
    Start-Sleep -Milliseconds 700
    try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 "http://127.0.0.1:$Port/" | Out-Null; Start-Process $Url; return }
    catch { if ($_.Exception.Response) { Start-Process $Url; return } }
  }
}

$SshArgs = @("-o", "StrictHostKeyChecking=accept-new", "-o", "UserKnownHostsFile=$Known", "-o", "ServerAliveInterval=30",
             "-o", "ExitOnForwardFailure=yes", "-L", "${Port}:127.0.0.1:$Port", "root@$Ip", $Remote)
$Kit = Join-Path $Here "kit.b64"
for ($try = 1; $try -le 2; $try++) {
  Say "  Connecting to $Ip ..." "White"
  Say "  Type the server's root password when asked (nothing shows while you type), then press Enter." "Cyan"
  Say "  Keep this window open until the wizard says it is closed." "DarkGray"
  Say ""
  # the kit goes in on ssh's input; the password prompt and all messages stay in this window
  $p = Start-Process -FilePath $Ssh -ArgumentList $SshArgs -NoNewWindow -Wait -PassThru -RedirectStandardInput $Kit
  if ($p.ExitCode -eq 0) { break }
  if ($p.ExitCode -eq 255 -and $try -eq 1) {
    $a = [System.Windows.Forms.MessageBox]::Show(
      "The connection to $Ip did not work (the reason is in the black window).`n`n" +
      "If it says REMOTE HOST IDENTIFICATION HAS CHANGED and this server was reinstalled, choose Yes: Harrbor Setup forgets the " +
      "old identity and connects again. If the server was not reinstalled, choose No (someone may be in between).`n`n" +
      "For a wrong password or an unreachable server, choose No and start again.", "Harrbor Setup", "YesNo", "Warning")
    if ($a -eq "Yes") { & (Join-Path (Split-Path $Ssh) "ssh-keygen.exe") -R $Ip -f $Known | Out-Null; continue }
  }
  Stop-Job $Opener -ErrorAction SilentlyContinue
  Stop-Setup "The connection ended (code $($p.ExitCode)); the reason is above. Check the IP and the root password, then start Harrbor Setup again."
}
Stop-Job $Opener -ErrorAction SilentlyContinue
Say ""
Say "  Done. The Setup wizard is closed; you can close this window." "Green"
Read-Host "  Press Enter to close" | Out-Null
