# camtoggle: follows a build of build.yml (one line per step), downloads the manager zip to _debug\zip and installs
# it on the phone over adb (KernelSU's ksud module install, or Magisk) - a hot install, no reboot.
# Usage (through ct-build.bat):  ct-build.bat          the running build, else the latest one
#                                ct-build.bat 123456   that run
#                                ct-build.bat new      start a new build of main
#                                -NoInstall            only download the zip to _debug\zip (no install on the phone)
param([string]$Run, [switch]$NoInstall)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$repo   = 'utalpt/camtoggle'
$wf     = 'build.yml'
$zipDir = 'C:\AndroidProjects\camtoggle\_debug\zip'
$log    = Join-Path $PSScriptRoot 'builds.log'
$adb    = Join-Path $env:USERPROFILE 'Downloads\platform-tools\adb.exe'
$total  = [Diagnostics.Stopwatch]::StartNew()
function Fmt([TimeSpan]$t) { if ($t.TotalSeconds -lt 0) { $t = [TimeSpan]::Zero }; $t.ToString('hh\:mm\:ss') }
function Utc($v) { ([datetime]$v).ToUniversalTime() }
function Fail([string]$m) {
    Write-Host ''; Write-Host "Failed: $m" -ForegroundColor Red
    if ($Run) { Write-Host "Run error: gh run view $Run --repo $repo --log-failed" }
    Add-Content $log ("{0}  FAILED     run {1}  {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $Run, $m) -Encoding UTF8
    exit 1
}

if ($Run -eq 'new') {
    gh workflow run $wf --repo $repo --ref main
    if ($LASTEXITCODE) { Fail 'could not start the build' }
    Start-Sleep 8; $Run = $null
    for ($try = 1; $try -le 10 -and -not $Run; $try++) {
        $Run = gh run list --repo $repo --workflow $wf --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId'
        if (-not $Run) { Start-Sleep 5 }
    }
} elseif (-not $Run) {
    $runs = @(gh run list --repo $repo --workflow $wf --limit 10 --json databaseId,status | ConvertFrom-Json | ForEach-Object { $_ })
    $pick = $runs | Where-Object { $_.status -ne 'completed' } | Select-Object -First 1
    if (-not $pick) { $pick = $runs | Select-Object -First 1 }
    if ($pick) { $Run = [string]$pick.databaseId }
}
if (-not $Run) { Fail 'no build found' }

$info = $null
for ($try = 1; $try -le 12 -and -not $info; $try++) {
    $info = gh run view $Run --repo $repo --json displayTitle,headSha 2>$null | ConvertFrom-Json
    if (-not $info) { Start-Sleep 5 }
}
if (-not $info) { Fail "run $Run not found" }
$head = "Run $Run  $($info.displayTitle)"
$esc = [char]27
Write-Host -NoNewline "$esc[2J"
$j = $null; $misses = 0
while ($true) {
    $j = gh run view $Run --repo $repo --json status,conclusion,createdAt,updatedAt,jobs 2>$null | ConvertFrom-Json
    if (-not $j) { $misses++; if ($misses -gt 40) { break }; Start-Sleep 10; continue }
    $misses = 0
    Write-Host -NoNewline "$esc[H"
    Write-Host $head -ForegroundColor Cyan
    Write-Host ''
    foreach ($job in @($j.jobs | ForEach-Object { $_ })) {
        Write-Host ("{0}  [{1}{2}]  total {3}$esc[K" -f $job.name, $job.status, $(if ($job.conclusion) { ': ' + $job.conclusion }), (Fmt ([datetime]::UtcNow - (Utc $j.createdAt)))) -ForegroundColor Cyan
        foreach ($st in @($job.steps | ForEach-Object { $_ })) {
            if ($st.name -like 'Post *') { continue }
            if ($st.status -eq 'completed') {
                switch ($st.conclusion) { 'success' { $m = '✓'; $c = 'Green' } 'skipped' { $m = '–'; $c = 'DarkGray' } default { $m = 'X'; $c = 'Red' } }
            } elseif ($st.status -eq 'in_progress') { $m = '…'; $c = 'Yellow' } else { $m = '·'; $c = 'DarkGray' }
            Write-Host ("  {0} {1}$esc[K" -f $m, $st.name) -ForegroundColor $c
        }
    }
    Write-Host -NoNewline "$esc[J"
    if ($j.status -eq 'completed') { break }
    Start-Sleep 5
}
if (-not $j -or $j.status -ne 'completed') { Fail 'could not read the build status' }
$build = (Utc $j.updatedAt) - (Utc $j.createdAt)
Write-Host ''
if ($j.conclusion -ne 'success') { Fail "build ended with '$($j.conclusion)' after $(Fmt $build)" }
Write-Host "Build OK in $(Fmt $build)" -ForegroundColor Green
Add-Content $log ("{0}  BUILT      run {1}  {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $Run, $info.displayTitle) -Encoding UTF8

if (Test-Path $zipDir) { Remove-Item -Recurse -Force $zipDir }
gh run download $Run --repo $repo -D $zipDir
if ($LASTEXITCODE) { Fail 'download of the manager zip' }
$zip = Get-ChildItem -Recurse -Path $zipDir -Filter 'camtoggle-manager_*.zip' | Select-Object -First 1
if (-not $zip) { Fail 'no manager zip in the build' }

if (-not $NoInstall -and -not ((& $adb devices) -match '\tdevice$')) {
    Write-Host 'No phone found - connect it by USB (USB debugging on); waiting...' -ForegroundColor Yellow
    & $adb wait-for-device
}
$name = $zip.Name
if ($NoInstall) {
    Add-Content $log ("{0}  BUILT-ONLY {1}  run {2}  {3}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $info.headSha.Substring(0, 8), $Run, $info.displayTitle) -Encoding UTF8
    Write-Host "Not installed (-NoInstall): $($zip.FullName)" -ForegroundColor Yellow
    exit 0
}
& $adb push $zip.FullName "/sdcard/Download/$name" | Out-Null
Write-Host "Installing $name"
$out = & $adb shell "su -c 'if [ -x /data/adb/ksud ]; then /data/adb/ksud module install /sdcard/Download/$name; else magisk --install-module /sdcard/Download/$name; fi'" 2>&1 | Out-String
Write-Host $out.Trim()
if ($out -notmatch 'success|Done') { Fail 'install on the phone' }
$sha8 = $info.headSha.Substring(0, 8)
Add-Content $log ("{0}  INSTALLED  {1}  run {2}  {3}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $sha8, $Run, $info.displayTitle) -Encoding UTF8
Write-Host "Installed: $sha8 $($info.displayTitle)" -ForegroundColor Green
Write-Host "Done. Build $(Fmt $build), total time $(Fmt $total.Elapsed)" -ForegroundColor Green
