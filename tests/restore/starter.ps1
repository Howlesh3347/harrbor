# Runs the Windows starter with a stand-in for SSH and looks at what it would do.
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:RUNNER_TEMP 'starter with space'
$bin = Join-Path $root 'bin'
New-Item -ItemType Directory -Force $bin | Out-Null
$env:LOCALAPPDATA = Join-Path $root 'my data'
New-Item -ItemType Directory -Force $env:LOCALAPPDATA | Out-Null
$env:STAND_IN = Join-Path $root 'log.txt'
@'
using System; using System.IO;
class P { static int Main(string[] a) {
  string log = Environment.GetEnvironmentVariable("STAND_IN"), all = string.Join("|", a);
  string name = Path.GetFileNameWithoutExtension(System.Reflection.Assembly.GetExecutingAssembly().Location).ToLower();
  File.AppendAllText(log, name + "|" + all + "\n");
  if (name == "ssh-keygen") { File.WriteAllText("key", "private"); File.WriteAllText("key.pub", "ssh-ed25519 PUBLIC"); return 0; }
  bool known = File.ReadAllText(log).Contains("GOT ssh-ed25519 PUBLIC");
  if (all.Contains("BatchMode=yes")) return known ? 0 : 255;
  if (all.Contains("authorized_keys")) { File.AppendAllText(log, "GOT " + Console.In.ReadToEnd() + "\n"); return 0; }
  if (all.Contains("|-t|")) return 10;
  return 0;
} }
'@ | Set-Content (Join-Path $root 'p.cs')
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo "/out:$bin\ssh.exe" (Join-Path $root 'p.cs')
Copy-Item "$bin\ssh.exe" "$bin\ssh-keygen.exe"
$env:PATH = "$bin;$env:PATH"
# Restore, a wrong address, the right one, root, no key file.
"1`r`nmy server`r`n203.0.113.7`r`n`r`n`r`n`r`n" | Set-Content -NoNewline -Encoding ascii (Join-Path $root 'answers.txt')
$starter = Join-Path $PSScriptRoot '..\..\server\restore\Restore Harrbor.cmd' | Resolve-Path
"@call ""$starter"" < ""$root\answers.txt""" | Set-Content -Encoding ascii (Join-Path $root 'go.cmd')
$said = cmd /c "`"$root\go.cmd`"" | Out-String
$log = Get-Content $env:STAND_IN -Raw
Write-Host $said; Write-Host $log
foreach ($part in 'That does not look like an IP address', 'Connected.', 'http://localhost:8081') { if (-not $said.Contains($part)) { throw "It never said: $part" } }
foreach ($part in 'GOT ssh-ed25519 PUBLIC', 'root@203.0.113.7|curl -fsSL https://raw.githubusercontent.com/Howlesh3347/harrbor/main/server/restore/restore.sh -o harrbor-restore.sh && bash harrbor-restore.sh', '8081:127.0.0.1:8081', 'bash harrbor-restore.sh view') {
  if (-not $log.Contains($part)) { throw "It never did: $part" }
}
if ($said -match 'not recognized|unexpected at this time') { throw 'Windows did not understand a line' }
Write-Host 'Starter OK'
