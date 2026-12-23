# Stops everything DeskHub started (and nothing else).
$dir = $PSScriptRoot
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*$dir*" -and $_.CommandLine -notmatch '\\(stop|setup)\.ps1' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object CommandLine -like '*DeskHub\edge*' |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Get-CimInstance Win32_Process -Filter "Name='nvidia-smi.exe'" | Where-Object CommandLine -like '*-lms 1000*' |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
# the dock was stopped before it could bring the Windows taskbar back
Add-Type -Path (Join-Path $dir 'dock.cs')
[DockMotion]::Reset($false)   # Windows' own window animations back on
[Dock]::RestoreTaskbar()
