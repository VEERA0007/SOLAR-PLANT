# Sets KEY=value in the .env file (adds the line if it is not there). Used by Setup-Solar-Server.bat.
param(
  [Parameter(Mandatory = $true)][string]$Key,
  [string]$Value = '',
  [string]$Path = '.env'
)
$lines = @()
if (Test-Path -LiteralPath $Path) { $lines = @(Get-Content -LiteralPath $Path) }
$found = $false
$out = foreach ($l in $lines) {
  if ($l -match ('^' + [regex]::Escape($Key) + '=')) { $found = $true; "$Key=$Value" } else { $l }
}
$out = @($out)
if (-not $found) { $out += "$Key=$Value" }
Set-Content -LiteralPath $Path -Value $out -Encoding ASCII
