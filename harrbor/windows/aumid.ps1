# Harrbor for Windows (kit 2.16.4): gives Harrbor's shortcuts the app id its windows use (Harrbor.App), so the taskbar
# shows Harrbor's own icon and name instead of the engine's, and notifications come from "Harrbor".
#   aumid.ps1 <shortcut.lnk> [<shortcut.lnk> ...]      (run by the installer)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential, Pack = 4)] public struct HbPropKey { public Guid fmtid; public uint pid; }
[StructLayout(LayoutKind.Explicit, Size = 24)] public struct HbPropVar { [FieldOffset(0)] public ushort vt; [FieldOffset(8)] public IntPtr p; }
[ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface HbPropertyStore {
  void GetCount(out uint c); void GetAt(uint i, out HbPropKey k); void GetValue(ref HbPropKey k, out HbPropVar v);
  void SetValue(ref HbPropKey k, ref HbPropVar v); void Commit();
}
[ComImport, Guid("0000010b-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface HbPersistFile {
  void GetClassID(out Guid g); [PreserveSig] int IsDirty();
  void Load([MarshalAs(UnmanagedType.LPWStr)] string f, uint mode); void Save([MarshalAs(UnmanagedType.LPWStr)] string f, bool remember);
  void SaveCompleted([MarshalAs(UnmanagedType.LPWStr)] string f); void GetCurFile([MarshalAs(UnmanagedType.LPWStr)] out string f);
}
[ComImport, Guid("00021401-0000-0000-C000-000000000046")] public class HbShellLink { }
public static class HbAumid {
  public static void Set(string lnk, string id) {
    object o = new HbShellLink();
    HbPersistFile pf = (HbPersistFile)o;
    pf.Load(lnk, 2);
    HbPropKey k = new HbPropKey(); k.fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"); k.pid = 5;
    HbPropVar v = new HbPropVar(); v.vt = 31; v.p = Marshal.StringToCoTaskMemUni(id);
    try { HbPropertyStore ps = (HbPropertyStore)o; ps.SetValue(ref k, ref v); ps.Commit(); pf.Save(lnk, true); }
    finally { Marshal.FreeCoTaskMem(v.p); Marshal.ReleaseComObject(o); }
  }
}
'@
foreach ($l in $args) {
  if (Test-Path -LiteralPath $l) { try { [HbAumid]::Set($l, 'Harrbor.App') } catch { } }
}
