# Starts DeskHub: data service, top island and dock.
$dir = $PSScriptRoot
$ps = { param($file) Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$dir\$file`"" }   # quoted: a user name may hold a space
# at sign-in nothing else is running, so skip the slow lookup
$running = if (@(Get-Process powershell).Count -gt 1) { Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object CommandLine -like "*$dir*" }
if (-not ($running | Where-Object CommandLine -like '*desk.ps1*')) { & $ps 'desk.ps1' }   # island and dock, in one program
if (-not ($running | Where-Object CommandLine -like '*server.ps1*')) { & $ps 'server.ps1' }

# the dashboard is the screen saver now (the island opens it when the PC is idle); to see it any time: http://localhost:47821
