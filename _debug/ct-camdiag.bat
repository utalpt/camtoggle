@echo off
rem camtoggle test (reads only): camera reopen - log, foreground apps, timings - saved to _debug\cam_diag.txt
set ADB=%USERPROFILE%\Downloads\platform-tools\adb.exe
"%ADB%" push "%~dp0ct-camdiag.sh" /data/local/tmp/ct-camdiag.sh >nul
"%ADB%" shell su -c "sh /data/local/tmp/ct-camdiag.sh" > "%~dp0cam_diag.txt" 2>&1
echo Saved to %~dp0cam_diag.txt
