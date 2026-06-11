# One-time bootstrap for a fresh continuwuity database.
# Continuwuity requires the FIRST account to be registered with a one-time token
# it prints to its logs; only after that does the configured registration_token
# (used by the auth-proxy) start working. This script automates that.

$ErrorActionPreference = 'Stop'

$raw = (cmd /c "docker logs safechat-homeserver 2>&1") | Out-String
# Strip ANSI color codes
$logs = $raw -replace "$([char]27)\[[0-9;]*m", ''

$match = [regex]::Match($logs, 'using the registration token\s+([A-Za-z0-9]+)\s')
if (-not $match.Success) {
  Write-Output "No bootstrap token found in logs - homeserver may already be bootstrapped."
  exit 0
}
$bootstrapToken = $match.Groups[1].Value
Write-Output "Found bootstrap token: $bootstrapToken"

function Invoke-JsonPost($uri, $bodyObj) {
  $json = $bodyObj | ConvertTo-Json -Depth 5
  try {
    $res = Invoke-WebRequest -Method Post -Uri $uri -ContentType 'application/json' -Body $json -UseBasicParsing
    return @{ status = [int]$res.StatusCode; body = ($res.Content | ConvertFrom-Json) }
  } catch [System.Net.WebException] {
    $stream = $_.Exception.Response.GetResponseStream()
    $reader = New-Object System.IO.StreamReader($stream)
    $content = $reader.ReadToEnd()
    return @{ status = [int]$_.Exception.Response.StatusCode; body = ($content | ConvertFrom-Json) }
  }
}

$register = 'http://localhost:8008/_matrix/client/v3/register'
$body = @{ username = 'safechat-admin'; password = 'safechat-admin-localdev'; initial_device_display_name = 'bootstrap' }

$r1 = Invoke-JsonPost $register $body
if ($r1.status -eq 200) { Write-Output "Registered without UIA: $($r1.body.user_id)"; exit 0 }
if (-not $r1.body.session) { Write-Error "Unexpected register response ($($r1.status)): $($r1.body | ConvertTo-Json -Compress)"; exit 1 }

$body['auth'] = @{ type = 'm.login.registration_token'; token = $bootstrapToken; session = $r1.body.session }
$r2 = Invoke-JsonPost $register $body
if ($r2.status -ne 200) {
  # The one-time token may already be consumed (container restarted, old logs).
  # If the admin account logs in, the homeserver is already bootstrapped.
  $login = Invoke-JsonPost 'http://localhost:8008/_matrix/client/v3/login' @{
    type = 'm.login.password'
    identifier = @{ type = 'm.id.user'; user = 'safechat-admin' }
    password = 'safechat-admin-localdev'
  }
  if ($login.status -eq 200) {
    Write-Output "Already bootstrapped (admin account exists). Nothing to do."
    exit 0
  }
  Write-Error "Bootstrap registration failed ($($r2.status)): $($r2.body | ConvertTo-Json -Compress)"; exit 1
}

Write-Output "Bootstrapped first user: $($r2.body.user_id)"
Write-Output "The configured registration_token is now active for the auth-proxy."
