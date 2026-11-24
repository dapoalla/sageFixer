@echo off
REM Creates a "Sage Network Check" shortcut on this user's desktop. Run once per user.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$d=[Environment]::GetFolderPath('Desktop'); $s=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $d 'Sage Network Check.lnk')); $s.TargetPath='%~dp0Run-SageNetCheck.bat'; $s.WorkingDirectory='%~dp0'; $s.IconLocation='%SystemRoot%\System32\shell32.dll,18'; $s.Description='Check this PC connection to the Sage server'; $s.Save()"
if errorlevel 1 (echo Could not create the shortcut.) else (echo Shortcut "Sage Network Check" created on the desktop.)
pause
