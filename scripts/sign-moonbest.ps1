# Sign a local Moonbest release with an existing user-owned key.
# Never create a replacement key automatically: it would break upgrades.
param(
    [string]$Sdk = "$env:LOCALAPPDATA\Android\Sdk",
    [string]$BuildTools = '36.0.0',
    [string]$KeyDirectory = "$env:USERPROFILE\.android\moonbest"
)
$ErrorActionPreference = 'Stop'
$tools = Join-Path $Sdk "build-tools\$BuildTools"
$dir = Join-Path $PSScriptRoot '..\build\app\outputs\flutter-apk'
$apk = Join-Path $dir 'app-mobile-release.apk'
$key = Join-Path $KeyDirectory 'moonbest.p12'
$password = Join-Path $KeyDirectory 'password.dpapi'
$info = & "$tools\aapt.exe" dump badging $apk
if ($LASTEXITCODE -ne 0 -or $info[0] -notmatch "^package: name='org\.moonfin\.androidtv\.moonbest' versionCode='(\d+)'") {
    throw 'Expected a mobile release built with MOONFIN_TEST_ID_SUFFIX=.moonbest'
}
$output = Join-Path $dir "Moonbest-$($Matches[1]).apk"
$secret = ConvertTo-SecureString (Get-Content $password -Raw).Trim()
try {
    $env:MOONBEST_SIGN_PASS = [Net.NetworkCredential]::new('', $secret).Password
    & "$tools\apksigner.bat" sign --ks $key --ks-key-alias moonbest --ks-pass env:MOONBEST_SIGN_PASS --out $output $apk
    if ($LASTEXITCODE -ne 0) { throw 'Signing failed' }
} finally {
    $env:MOONBEST_SIGN_PASS = $null
    $secret.Dispose()
}
& "$tools\apksigner.bat" verify --verbose --print-certs $output
if ($LASTEXITCODE -ne 0) { throw 'Signature verification failed' }
Write-Output (Resolve-Path $output).Path
