# camtoggle: publishes a Release from the last installed build: tag = version in module.prop, the manager zip from
# _debug\zip (left there by ct-build) and the notes = that version's section of release\CHANGELOG.md
$ErrorActionPreference = 'Stop'
$root = 'C:\AndroidProjects\camtoggle'
$repo = 'utalpt/camtoggle'
$ver = ((Get-Content "$root\module\module.prop") | Where-Object { $_ -like 'version=*' } | Select-Object -First 1).Substring(8)
$zip = Get-ChildItem -Recurse -Path "$root\_debug\zip" -Filter "camtoggle-manager_$ver.zip" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $zip) { Write-Host "! no camtoggle-manager_$ver.zip in $root\_debug\zip - run ct-send / ct-build first" -ForegroundColor Red; exit 1 }
# the notes: from "## <ver>" (its title line left out) to the next "## "
$out = @(); $in = $false
foreach ($l in Get-Content "$root\release\CHANGELOG.md" -Encoding UTF8) {
  if ($l -match '^## ') { if ($in) { break }; if ($l -match "^## $([regex]::Escape($ver))\b") { $in = $true; continue } }
  if ($in) { $out += $l }
}
if (-not $out) { Write-Host "! no '## $ver' section in release\CHANGELOG.md" -ForegroundColor Red; exit 1 }
$notes = "$root\_debug\release_notes.md"
[IO.File]::WriteAllText($notes, (($out -join "`n").Trim() + "`n"), (New-Object Text.UTF8Encoding $false))
Write-Host "Release $ver - $($zip.Name) - notes:" -ForegroundColor Cyan
Get-Content $notes -Encoding UTF8
Write-Host ''
$a = Read-Host 'Publish this Release? (y = yes)'
if ($a -ne 'y') { Write-Host 'Cancelled.'; exit 0 }
gh release create $ver $zip.FullName --repo $repo --title "camtoggle $ver" --notes-file $notes
if ($LASTEXITCODE) { Write-Host '! the Release was not created' -ForegroundColor Red; exit 1 }
Add-Content "$root\_debug\builds.log" ("{0}  RELEASE    {1}  {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $ver, $zip.Name)
Write-Host "Done: https://github.com/$repo/releases/tag/$ver" -ForegroundColor Green
