# Run locally. Supply the two Jellyfin IDs at the prompts, never a password or token.
# Use -Save to reuse the binding with --dart-define-from-file on private builds.
[CmdletBinding()]
param([switch]$Save)

$ErrorActionPreference = 'Stop'
function Read-MoonbestIdentifier([string]$Label) {
  $id = (Read-Host $Label).Trim().Replace('-', '').ToLowerInvariant()
  if ($id -notmatch '^[0-9a-f]{32}$') {
    throw 'Expected a Jellyfin ID with 32 hexadecimal characters (optional GUID separators).'
  }
  return $id
}

$server = Read-MoonbestIdentifier 'Jellyfin Server-ID'
$user = Read-MoonbestIdentifier 'Jellyfin User-ID'
$hash = [System.Security.Cryptography.SHA256]::Create()
try {
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($server + ':' + $user)
  $digest = [System.BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-', '').ToLowerInvariant()
} finally {
  $hash.Dispose()
}

if (!$Save) {
  Write-Output "--dart-define=MOONBEST_TV_ADMIN_BINDING=$digest"
  return
}

$directory = Join-Path (Split-Path -Parent $PSScriptRoot) '.moonbest'
$path = Join-Path $directory 'tv-admin.json'
[void][System.IO.Directory]::CreateDirectory($directory)
$config = @{ MOONBEST_TV_ADMIN_BINDING = $digest } | ConvertTo-Json -Compress
[System.IO.File]::WriteAllText($path, $config, [System.Text.UTF8Encoding]::new($false))
Write-Output "--dart-define-from-file=$path"
