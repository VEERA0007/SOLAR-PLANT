# Puts a shortcut to the server start file in the Windows Startup folder, so the server starts
# by itself when the laptop starts (minimised). Used by Setup-Solar-Server.bat.
param(
  [Parameter(Mandatory = $true)][string]$Target,
  [string]$Folder = [Environment]::GetFolderPath('Startup')
)
New-Item -ItemType Directory -Force -Path $Folder | Out-Null
$shell = New-Object -ComObject WScript.Shell
$lnk = $shell.CreateShortcut((Join-Path $Folder 'Solar Plant server.lnk'))
$lnk.TargetPath = $Target
$lnk.WorkingDirectory = Split-Path -Parent $Target
$lnk.WindowStyle = 7
$lnk.Save()
Write-Output ("Shortcut created in " + $Folder)
