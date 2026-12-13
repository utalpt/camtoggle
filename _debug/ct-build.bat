@echo off
rem camtoggle: follow a build (the running one, else the latest), download the manager zip and install it on the phone.
rem Usage: ct-build.bat            the running / latest build
rem        ct-build.bat 123456     that run
rem        ct-build.bat new        start a new build of main
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ct-build.ps1" %*
