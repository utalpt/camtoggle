# camtoggle (one-off, before the repo is announced): squashes the whole history of main into one commit
# "camtoggle v6.5" (same files as now), moves the v6.5 tag to it, force-pushes both, then deletes every
# GitHub Actions run (logs and build zips). Changes not committed yet (v6.5.1) are left as they are.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$repoDir = 'C:\AndroidProjects\camtoggle'
$repo    = 'utalpt/camtoggle'
Set-Location $repoDir

$branch = (git rev-parse --abbrev-ref HEAD).Trim()
if ($branch -ne 'main') { Write-Host "! on branch '$branch', not main" -ForegroundColor Red; exit 1 }
git fetch -q origin
$head = (git rev-parse HEAD).Trim(); $remote = (git rev-parse origin/main).Trim()
if ($head -ne $remote) { Write-Host '! local main and GitHub main differ - stop and tell Claude' -ForegroundColor Red; exit 1 }
$tagAt = (git rev-list -n 1 v6.5).Trim()
Write-Host "main at $($head.Substring(0,8)), v6.5 at $($tagAt.Substring(0,8)), $((git rev-list --count HEAD).Trim()) commits"
Write-Host 'Other branches on GitHub:'; git ls-remote --heads origin | Where-Object { $_ -notmatch 'refs/heads/main$' }
Write-Host 'Tags on GitHub:'; git ls-remote --tags origin
$runs = @(gh run list --repo $repo --limit 1000 --json databaseId | ConvertFrom-Json | ForEach-Object { $_ })
Write-Host "Actions runs: $($runs.Count)"
$count = [int](git rev-list --count HEAD).Trim(); $squash = $count -gt 1
if ($squash) { $a = Read-Host 'Squash the history into one commit and delete every Actions run? (y = yes)' }
else { $a = Read-Host 'History already in one commit. Delete every Actions run? (y = yes)' }
if ($a -ne 'y') { Write-Host 'Cancelled.'; exit 0 }

# 1. one commit with the tree of the current main (the working folder and the index are not touched)
$new = $head
if ($squash) {
$tree = (git rev-parse 'HEAD^{tree}').Trim()
$new = (git commit-tree $tree -m 'camtoggle v6.5' -m 'Co-Authored-By: Claude <noreply@anthropic.com>').Trim()
git update-ref refs/heads/main $new $head
git tag -f v6.5 $new | Out-Null
git push --force origin main
if ($LASTEXITCODE) { Write-Host '! push of main failed' -ForegroundColor Red; exit 1 }
git push --force origin v6.5
if ($LASTEXITCODE) { Write-Host '! push of the v6.5 tag failed' -ForegroundColor Red; exit 1 }
Write-Host "main and v6.5 now at $($new.Substring(0,8)) (1 commit)" -ForegroundColor Green
}

# 2. the push starts a build: wait for it to show up, cancel it, then delete every run
if ($squash) { Write-Host 'Waiting for the build started by the push...'; Start-Sleep 15 }
for ($i = 0; $i -lt 12; $i++) {
    $busy = @(gh run list --repo $repo --limit 50 --json databaseId,status | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.status -ne 'completed' })
    if (-not $busy) { break }
    foreach ($r in $busy) { gh run cancel $r.databaseId --repo $repo 2>$null | Out-Null }
    Start-Sleep 10
}
$n = 0
do {
    $runs = @(gh run list --repo $repo --limit 200 --json databaseId,status | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.status -eq 'completed' })
    foreach ($r in $runs) { gh run delete $r.databaseId --repo $repo 2>$null | Out-Null; if (-not $LASTEXITCODE) { $n++ } }
} while ($runs.Count -gt 0 -and $n -lt 2000)
$left = @(gh run list --repo $repo --limit 50 --json databaseId | ConvertFrom-Json | ForEach-Object { $_ }).Count
Write-Host "Deleted $n Actions runs, $left left." -ForegroundColor Green
Add-Content "$repoDir\_debug\builds.log" ("{0}  CLEAN      history squashed into {1}, {2} Actions runs deleted" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $new.Substring(0,8), $n)
