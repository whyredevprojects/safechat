# Bring up the full SafeChat backend stack for local dev.
# Usage: powershell -ExecutionPolicy Bypass -File scripts\dev.ps1

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

Write-Output '[1/4] Starting containers (homeserver + LiveKit)...'
Set-Location (Join-Path $root 'infra')
docker compose up -d

Write-Output '[2/4] Waiting for homeserver...'
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
  try {
    Invoke-WebRequest -Uri http://localhost:8008/_matrix/client/versions -UseBasicParsing | Out-Null
    $ok = $true; break
  } catch { Start-Sleep -Seconds 2 }
}
if (-not $ok) { Write-Error 'Homeserver did not come up on :8008'; exit 1 }

Write-Output '[3/4] Bootstrapping homeserver (first-user, one-time)...'
powershell -ExecutionPolicy Bypass -File (Join-Path $root 'scripts\bootstrap-homeserver.ps1')

Write-Output '[4/4] Applying D1 migrations + starting auth-proxy on :8787...'
Set-Location (Join-Path $root 'apps\auth-proxy')
npx wrangler d1 migrations apply safechat-auth --local
npx wrangler dev --port 8787
