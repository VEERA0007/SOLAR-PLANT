# Makes the Windows scheduled task that runs check-server.ps1 when the person signs in and every 5 minutes.
# Used by Setup-Auto-Repair.bat. Needs Administrator permission (the .bat asks for it).
param(
  [Parameter(Mandatory = $true)][string]$Script,
  [string]$TaskName = 'Solar Plant server check'
)
$user = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $Script + '"'
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg
$atLogon = New-ScheduledTaskTrigger -AtLogOn -User $user
$every5 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 4)
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($atLogon, $every5) -Settings $settings -Principal $principal -Force | Out-Null
Write-Output ("Task '" + $TaskName + "' is set for " + $user)
