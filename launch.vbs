
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
batFile = scriptDir & "\study-tracker.bat"

shell.Run """" & batFile & """", 0, False
