# camtoggle: one command after Claude writes changes into C:\AndroidProjects\camtoggle.
# Commits everything (with Claude as co-author), pushes main to the private repo utalpt/camtoggle, finds the build
# of exactly this commit and hands it to ct-build.ps1 (follow, download the manager zip, install on the phone).
# Usage (through ct-send.bat):  ct-send.bat "what changed"   (add -NoInstall to build and download only, e.g. to test the update notice)
param([Parameter(Mandatory = $true)][string]$Msg, [switch]$NoInstall)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$repoDir = 'C:\AndroidProjects\camtoggle'
$repo    = 'utalpt/camtoggle'
$wf      = 'build.yml'
function Fail([string]$m) { Write-Host ''; Write-Host "Failed: $m" -ForegroundColor Red; exit 1 }

Set-Location $repoDir
git add -A
git diff --cached --quiet
if ($LASTEXITCODE) {
    git commit -q -m $Msg -m 'Co-Authored-By: Claude <noreply@anthropic.com>'
    if ($LASTEXITCODE) { Fail 'commit' }
} else { Write-Host 'Nothing new to commit.' -ForegroundColor Yellow }
git push -q origin main
if ($LASTEXITCODE) { Fail 'push' }
$sha = (git rev-parse HEAD).Trim()
Write-Host "main at $($sha.Substring(0, 8)): $((git log -1 --format=%s).Trim())" -ForegroundColor Cyan
Add-Content (Join-Path $PSScriptRoot 'builds.log') ("{0}  SENT       {1}  {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $sha.Substring(0, 8), $Msg) -Encoding UTF8

Write-Host 'Looking for the build of this commit...'
$run = $null
for ($try = 1; $try -le 36 -and -not $run; $try++) {
    $runs = @(gh run list --repo $repo --workflow $wf --branch main --limit 10 --json databaseId,headSha | ConvertFrom-Json | ForEach-Object { $_ })
    $hit = $runs | Where-Object { $_.headSha -eq $sha } | Select-Object -First 1
    if ($hit) { $run = [string]$hit.databaseId } else { Start-Sleep 5 }
}
if (-not $run) { Fail 'no build found for this commit (see Actions on GitHub)' }
& (Join-Path $PSScriptRoot 'ct-build.ps1') $run -NoInstall:$NoInstall
