# install.ps1 - builds the manager zip on the PC and installs it on the phone over adb (no Termux needed).
# Run in PowerShell:  powershell -ExecutionPolicy Bypass -File "C:\AndroidProjects\camtoggle\install.ps1"
#   -NoInstall   only build the zip (out\camtoggle-manager_<version>.zip)
# The tiles app (tiles\camtoggle-tiles.apk) is only built in Termux. When it is not here, the one already
# installed on the phone is copied from the module, so the app is not reinstalled (that can drop quick settings tiles).
param([switch]$NoInstall)
$ErrorActionPreference = "Stop"
$Repo  = "C:\AndroidProjects\camtoggle"
$Adb   = "$env:USERPROFILE\Downloads\platform-tools\adb.exe"
$Out   = "$Repo\out"
$Stage = "$Out\stage"

$Ver = (Select-String -Path "$Repo\module\module.prop" -Pattern '^version=(.*)$').Matches[0].Groups[1].Value.Trim()
Write-Host "- camtoggle manager $Ver"

# stage: module\ + tiles.apk, scripts with Unix line endings (a CRLF script fails on Android)
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
New-Item -ItemType Directory -Force $Stage | Out-Null
Copy-Item "$Repo\module\*" $Stage -Recurse -Force
Get-ChildItem $Stage -Recurse -File | Where-Object { $_.Extension -in ".sh", ".prop", ".txt", ".html", ".conf" -or $_.Name -in "update-binary", "updater-script" } | ForEach-Object {
  $t = [IO.File]::ReadAllText($_.FullName)
  if ($t.Contains("`r`n")) { [IO.File]::WriteAllText($_.FullName, $t.Replace("`r`n", "`n")) }
}

$Apk = "$Repo\tiles\camtoggle-tiles.apk"
if (-not (Test-Path $Apk)) {
  Write-Host "- tiles app: copying the one installed on the phone"
  & $Adb shell "su -c 'cp /data/adb/modules/camtoggle-manager/tiles.apk /sdcard/Download/ct-tiles.apk'"
  & $Adb pull /sdcard/Download/ct-tiles.apk "$Out\ct-tiles.apk" | Out-Null
  $tv = (& $Adb shell "su -c 'cat /data/adb/modules/camtoggle-manager/tiles.ver 2>/dev/null'") | Out-String
  if ($tv.Trim()) { [IO.File]::WriteAllText("$Stage\tiles.ver", $tv.Trim()) }
  & $Adb shell "rm -f /sdcard/Download/ct-tiles.apk"
  if (-not (Test-Path "$Out\ct-tiles.apk")) { throw "could not get the tiles app from the phone" }
  $Apk = "$Out\ct-tiles.apk"
}
Copy-Item $Apk "$Stage\tiles.apk" -Force
if ($Apk -eq "$Repo\tiles\camtoggle-tiles.apk") { [IO.File]::WriteAllText("$Stage\tiles.ver", (Get-Content "$Repo\tiles\version.txt" -Raw).Trim()) }

# zip with Windows' tar (forward slashes in the names, unlike Compress-Archive)
$Zip = "$Out\camtoggle-manager_$Ver.zip"
if (Test-Path $Zip) { Remove-Item $Zip -Force }
$items = Get-ChildItem $Stage -Force | ForEach-Object { $_.Name }
Push-Location $Stage
& tar.exe -a -cf $Zip @items
Pop-Location
Remove-Item $Stage -Recurse -Force
Write-Host "- OK: $Zip"
if ($NoInstall) { exit 0 }

# install: copied to the phone's Download folder, then installed by the root manager's command line
$Name = Split-Path $Zip -Leaf
& $Adb push $Zip "/sdcard/Download/$Name" | Out-Null
Write-Host "- installing on the phone"
& $Adb shell "su -c 'if [ -x /data/adb/ksud ]; then /data/adb/ksud module install /sdcard/Download/$Name; else magisk --install-module /sdcard/Download/$Name; fi'"
