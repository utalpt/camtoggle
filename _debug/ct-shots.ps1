# camtoggle: screenshots for the README. Enter = one more screenshot from the phone, typing anything (then Enter) ends.
# Saved as C:\AndroidProjects\camtoggle\docs\screenshots\shot_NN.png
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$adb = Join-Path $env:USERPROFILE 'Downloads\platform-tools\adb.exe'
$dir = 'C:\AndroidProjects\camtoggle\docs\screenshots'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Get-ChildItem $dir -Filter 'shot_*.png' -ErrorAction SilentlyContinue | Remove-Item   # a new set every run
$n = 0
Write-Host 'Put the phone on the screen you want, then press Enter here. Type anything + Enter to stop.' -ForegroundColor Cyan
while ($true) {
    $k = Read-Host "Screenshot $($n + 1)"
    if ($k) { break }
    $n++; $f = Join-Path $dir ('shot_{0:D2}.png' -f $n)
    # saved on the phone, then pulled: a PowerShell ">" re-encodes binary output as text (the first try came out broken)
    & $adb shell screencap -p /sdcard/Download/ct_shot.png
    & $adb pull /sdcard/Download/ct_shot.png $f | Out-Null
    & $adb shell rm /sdcard/Download/ct_shot.png
    if ((Test-Path $f) -and (Get-Item $f).Length -gt 10000) { Write-Host "  saved $f" -ForegroundColor Green } else { Write-Host '  failed (phone connected?)' -ForegroundColor Red; Remove-Item $f -ErrorAction SilentlyContinue; $n-- }
}
Write-Host "Done: $n screenshot(s) in $dir" -ForegroundColor Green
