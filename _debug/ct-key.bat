@echo off
rem camtoggle: one time - puts the tiles app's signing key in the repository's secrets, for the GitHub build.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ct-key.ps1" %*
