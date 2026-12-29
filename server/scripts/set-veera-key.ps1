# Asks for the Anthropic AI key, saves it in the .env file on THIS laptop only, and restarts the server so it is used.
# The key is typed hidden, never shown on screen and never written anywhere except .env. Used by Setup-Veera-AI.bat.
param(
  [string]$Path = '.env',
  [switch]$NoRestart
)
$ErrorActionPreference = 'Stop'

$secure = Read-Host 'Paste the key here and press Enter (nothing will show while you paste)' -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try { $key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
$key = ($key -replace '[\s"'']', '')

if ($key.Length -lt 30 -or $key -notmatch '^sk-ant-[A-Za-z0-9_\-]+$') {
  Write-Host ''
  Write-Host 'That does not look like an Anthropic key. It starts with sk-ant- and is long. Nothing was changed.'
  exit 1
}

$dir = Split-Path -Parent $Path
if (-not $dir) { $dir = '.' }
if (-not (Test-Path -LiteralPath $Path)) {
  $example = Join-Path $dir '.env.example'
  if (Test-Path -LiteralPath $example) { Copy-Item -LiteralPath $example -Destination $Path } else { New-Item -ItemType File -Path $Path | Out-Null }
}

$lines = @(Get-Content -LiteralPath $Path)
$found = $false
$out = foreach ($l in $lines) {
  if ($l -match '^ANTHROPIC_API_KEY=') { $found = $true; "ANTHROPIC_API_KEY=$key" } else { $l }
}
$out = @($out)
if (-not $found) { $out += "ANTHROPIC_API_KEY=$key" }
Set-Content -LiteralPath $Path -Value $out -Encoding ASCII
$key = $null

Write-Host ''
Write-Host '[OK] The key is saved on this laptop (in the .env file). It is not sent anywhere else.'

if ($NoRestart) { exit 0 }

# the server window restarts the server by itself a few seconds after it stops
$running = @(Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like '*server.mjs*' })
if ($running.Count -gt 0) {
  foreach ($p in $running) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
  Write-Host '[OK] The server is restarting by itself. Wait about 10 seconds.'
} else {
  Write-Host 'The server is not running now. Start it as usual and Veera will use the key.'
}
