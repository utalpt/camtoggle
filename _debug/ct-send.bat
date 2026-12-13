@echo off
rem camtoggle: commit what Claude wrote into the project folder, push it to the private repo, follow the build and install it.
rem Usage: ct-send.bat "what changed"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ct-send.ps1" %*
