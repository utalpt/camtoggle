@echo off
rem camtoggle test: send the tiles their state by hand, and save the launcher shortcuts list to _debug\shortcuts.txt
set ADB=%USERPROFILE%\Downloads\platform-tools\adb.exe
"%ADB%" push "%~dp0ct-tiletest.sh" /data/local/tmp/ct-tiletest.sh >nul
"%ADB%" shell su -c "sh /data/local/tmp/ct-tiletest.sh"
"%ADB%" shell dumpsys shortcut > "%~dp0shortcuts.txt"
echo Shortcuts saved to %~dp0shortcuts.txt
