# Opens Harrbor again and again and checks that its picture fits the window each
# time. The picture is compared with the same window after it was minimised and
# brought back, which always draws it afresh.
param(
  [Parameter(Mandatory)][string]$Exe,
  [int]$Starts = 6
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Pic {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int how);
  // Share of sampled points that differ clearly between two 32-bit pictures.
  public static double Difference(byte[] a, byte[] b) {
    int bad = 0, all = 0;
    for (int i = 0; i + 3 < a.Length; i += 28) {
      all++;
      if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i+1] - b[i+1]) + Math.Abs(a[i+2] - b[i+2]) > 90) bad++;
    }
    return (double)bad / all;
  }
  public static double White(byte[] a) {
    int white = 0, all = 0;
    for (int i = 0; i + 3 < a.Length; i += 28) { all++; if (a[i] > 245 && a[i+1] > 245 && a[i+2] > 245) white++; }
    return (double)white / all;
  }
}
'@
$shots = New-Item (Join-Path $env:RUNNER_TEMP 'harrbor-shots') -ItemType Directory -Force
[System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point 5, 400
function Shot($name) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen(0, 0, 0, 0, $bmp.Size); $g.Dispose()
  $bmp.Save((Join-Path $shots "$name.png"))
  $area = New-Object System.Drawing.Rectangle 0, 0, $b.Width, $b.Height
  $data = $bmp.LockBits($area, 'ReadOnly', 'Format32bppArgb')
  $bytes = New-Object byte[] ($data.Stride * $b.Height)
  [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
  $bmp.UnlockBits($data); $bmp.Dispose()
  , $bytes
}
$wrong = 0
foreach ($n in 1..$Starts) {
  # As on a new PC: a filled screen, with a smaller size to go back to.
  Remove-Item 'HKCU:\Software\Harrbor' -Recurse -ErrorAction SilentlyContinue
  $p = Start-Process $Exe -WorkingDirectory (Split-Path $Exe) -PassThru
  Start-Sleep 6
  $p.Refresh()
  if ($p.HasExited -or $p.MainWindowHandle -eq 0) { throw "Start ${n}: no window" }
  $first = Shot "start-$n"
  [Pic]::ShowWindow($p.MainWindowHandle, 6) | Out-Null
  Start-Sleep 1
  [Pic]::ShowWindow($p.MainWindowHandle, 9) | Out-Null
  Start-Sleep 2
  $settled = Shot "start-$n-settled"
  $off = [Pic]::Difference($first, $settled)
  $white = [Pic]::White($first)
  Write-Host ('{0,2}: {1:p2} differs, {2:p1} white' -f $n, $off, $white)
  if ($off -gt 0.005 -or $white -gt 0.5) { $wrong++ } else { Remove-Item (Join-Path $shots "start-$n*.png") }
  $p | Stop-Process -Force
  Start-Sleep 1
}
if ($wrong) { throw "$wrong of $Starts starts showed a picture that does not fit the window" }
Write-Host "All $Starts starts showed the right picture."
