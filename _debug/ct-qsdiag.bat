@echo off
rem camtoggle test: quick settings grid, tiles list and log, saved to _debug\qs_diag.txt
set ADB=%USERPROFILE%\Downloads\platform-tools\adb.exe
"%ADB%" push "%~dp0ct-qsdiag.sh" /data/local/tmp/ct-qsdiag.sh >nul
"%ADB%" shell su -c "sh /data/local/tmp/ct-qsdiag.sh" > "%~dp0qs_diag.txt" 2>&1
echo Saved to %~dp0qs_diag.txt
