# camtoggle: stores the tiles app's keystore (base64) and its password as secrets of utalpt/camtoggle, so the
# GitHub build signs the app with the same key as the app already on the phone (an update installs over it).
# Usage (through ct-key.bat):  ct-key.bat                      uses C:\AndroidProjects\keys\.camtoggle-tiles.jks
#                              ct-key.bat C:\path\to\key.jks   another keystore (alias "ct", password "camtoggle")
param([string]$Key = 'C:\AndroidProjects\keys\.camtoggle-tiles.jks', [string]$Pass = 'camtoggle')
$repo = 'utalpt/camtoggle'
if (-not (Test-Path $Key)) {
    Write-Host "Keystore not found: $Key" -ForegroundColor Red
    Write-Host 'Copy it from Termux first: cp ~/.camtoggle-tiles.jks /sdcard/Download/  then to C:\AndroidProjects\keys\'
    exit 1
}
$b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($Key))
gh secret set CT_KEYSTORE_B64 --repo $repo --body $b64
if ($LASTEXITCODE) { Write-Host 'Failed: CT_KEYSTORE_B64' -ForegroundColor Red; exit 1 }
gh secret set CT_KS_PASS --repo $repo --body $Pass
if ($LASTEXITCODE) { Write-Host 'Failed: CT_KS_PASS' -ForegroundColor Red; exit 1 }
Write-Host "Secrets set on $repo (keystore $Key)" -ForegroundColor Green
