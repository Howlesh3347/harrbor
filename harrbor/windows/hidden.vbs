' Harrbor for Windows (kit 2.16.4): runs notify.ps1 without a window flashing up.
'   hidden.vbs check                      the scheduled check (every 30 minutes while you are signed in)
'   hidden.vbs action harrbor-action:...  a button on one of Harrbor's notifications
'   hidden.vbs update                     kit 2.18.14: the "Harrbor update" task: Update pressed in Harrbor (update.ps1)
Set sh = CreateObject("WScript.Shell")
dir = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
args = ""
For Each a In WScript.Arguments
  args = args & " """ & Replace(a, """", "") & """"
Next
If WScript.Arguments.Count > 0 Then
  If WScript.Arguments(0) = "update" Then
    sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\update.ps1"" -Install -Detached", 0, False
    WScript.Quit
  End If
End If
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\notify.ps1""" & args, 0, False
