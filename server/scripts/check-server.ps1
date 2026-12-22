# Looks after the laptop server so nobody has to:
#  - if the server stopped or hangs, it starts it again;
#  - if the internet address (Tailscale Funnel) stopped answering, it switches it on again.
# A Windows scheduled task runs this every 5 minutes (Setup-Auto-Repair.bat makes the task).
# Safe to run by hand. -DryRun only says what it would do (used by the automatic test).
param(
  [int]$Port = 0,
  [string]$Tailscale = '',
  [string]$LogFile = '',
  [switch]$DryRun
)
$ErrorActionPreference = 'Continue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$serverDir = Split-Path -Parent $PSScriptRoot
if (-not $LogFile) { $LogFile = Join-Path $serverDir 'repair-log.txt' }

function Log([string]$m) {
  $line = '[' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '] ' + $m
  Write-Output $line
  try {
    Add-Content -Path $LogFile -Value $line
    $all = @(Get-Content -Path $LogFile -ErrorAction SilentlyContinue)
    if ($all.Count -gt 400) { $all | Select-Object -Last 200 | Set-Content -Path $LogFile }
  } catch { }
}

if ($Port -le 0) {
  $Port = 8000
  $envFile = Join-Path $serverDir '.env'
  if (Test-Path $envFile) {
    $m = Select-String -Path $envFile -Pattern '^\s*PORT\s*=\s*(\d+)\s*$' | Select-Object -First 1
    if ($m) { $Port = [int]$m.Matches[0].Groups[1].Value }
  }
}

function Healthy([string]$url) {
  try {
    $r = Invoke-RestMethod -Uri $url -TimeoutSec 15 -UseBasicParsing
    return [bool]$r.ok
  } catch { return $false }
}

# ---- 1. the server itself ----
$local = "http://localhost:$Port/api/health"
if (-not (Healthy $local)) {
  Log "The server did not answer on port $Port."
  # the black server window (start-solar-server.bat) starts the server again by itself when it stops
  $loop = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'cmd.exe' -and $_.CommandLine -like '*start-solar-server.bat*' })
  if ($DryRun) {
    Log '[dry run] would stop any stuck copy of the server and start it'
  } else {
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'node.exe' -and $_.CommandLine -like '*server.mjs*' } |
      ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    if ($loop.Count -eq 0) {
      Start-Sleep -Seconds 2
      Start-Process -FilePath (Join-Path $PSScriptRoot 'start-solar-server.bat') -WindowStyle Minimized
      Log 'Started the server.'
    } else {
      Log 'Stopped the stuck copy. The server window starts it again by itself.'
    }
    for ($i = 0; $i -lt 25 -and -not (Healthy $local); $i++) { Start-Sleep -Seconds 2 }
    if (Healthy $local) { Log 'The server is answering again.' }
    else { Log 'The server still does not answer. Open the black server window to see why.' }
  }
}

# ---- 2. the internet address ----
if (-not $Tailscale) {
  $cmd = Get-Command tailscale -ErrorAction SilentlyContinue
  if ($cmd) { $Tailscale = $cmd.Source }
  elseif (Test-Path (Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe')) { $Tailscale = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe' }
}
if (-not $Tailscale) { exit 0 }   # no internet address was ever set up, nothing to look after

# runs tailscale with a time limit so a waiting sign-in page can never hang this check
function Ts([string[]]$a, [int]$seconds, [bool]$change) {
  if ($DryRun -and $change) { Log ('[dry run] would run: tailscale ' + ($a -join ' ')) | Write-Host; return '' }
  $o = [System.IO.Path]::GetTempFileName()
  try {
    $p = Start-Process -FilePath $Tailscale -ArgumentList $a -WindowStyle Hidden -PassThru -RedirectStandardOutput $o -RedirectStandardError ($o + '.err')
    if (-not $p.WaitForExit($seconds * 1000)) {
      try { $p.Kill() } catch { }
      Log ('tailscale ' + ($a -join ' ') + ' took too long and was stopped.')
    }
    return ([string](Get-Content -Path $o -Raw -ErrorAction SilentlyContinue)) + ([string](Get-Content -Path ($o + '.err') -Raw -ErrorAction SilentlyContinue))
  } finally {
    Remove-Item -Path $o, ($o + '.err') -ErrorAction SilentlyContinue
  }
}

function PublicUrl {
  $s = Ts @('funnel', 'status') 30 $false
  $m = [regex]::Match($s, 'https://[A-Za-z0-9.-]+\.ts\.net')
  if ($m.Success) { return $m.Value } else { return '' }
}

$url = PublicUrl
if ($url -and (Healthy ($url + '/api/health'))) { exit 0 }

Log ('The internet address is not answering' + $(if ($url) { " ($url)" } else { ' (it is switched off)' }) + '. Looking after it.')
$st = Ts @('status') 30 $false
if ($st -match 'Logged out|NeedsLogin|Log in at') {
  Log 'Tailscale has been signed out. Please double-click Setup-Internet-Address.bat once to sign in again.'
  exit 0
}
if ($st -match 'stopped') { Ts @('up') 40 $true | Out-Null }
Ts @('funnel', '--bg', "$Port") 60 $true | Out-Null
if (-not $DryRun) {
  Start-Sleep -Seconds 5
  $url = PublicUrl
  if (-not ($url -and (Healthy ($url + '/api/health')))) {
    Log 'Still not answering. Restarting Tailscale.'
    try { Restart-Service -Name Tailscale -Force -ErrorAction Stop; Start-Sleep -Seconds 20 } catch { Log ('Could not restart Tailscale: ' + $_.Exception.Message) }
    Ts @('funnel', '--bg', "$Port") 60 $true | Out-Null
    Start-Sleep -Seconds 5
    $url = PublicUrl
  }
  if ($url -and (Healthy ($url + '/api/health'))) { Log ("The internet address is working again: $url") }
  else { Log 'The internet address still does not answer. Check that the laptop is online.' }
}
exit 0
