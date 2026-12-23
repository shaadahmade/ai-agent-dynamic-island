# DeskHub island and dock in one program: each runs on its own thread with its own window loop, so one never waits for the other,
# while .NET, WPF and the native helpers are loaded once instead of twice (about 75 MB less). A part closed from its menu stays closed.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
. (Join-Path $PSScriptRoot 'lib.ps1')
$log = Join-Path $env:TEMP 'deskhub-desk.log'
trap { Add-Content $log "$(Get-Date -f s) stopped: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"; break }
Import-Native 'native'; Import-Native 'dock'   # built and loaded here once, before both parts start, so they never compile at the same time
$on = try { Get-Content (Join-Path $env:LOCALAPPDATA 'DeskHub\parts.json') -Raw | ConvertFrom-Json } catch { $null }   # switched in the DeskHub app
$parts = foreach ($name in @('island', 'dock' | Where-Object { -not $on -or $on.$_ -ne $false })) {
  $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()   # WPF needs STA
  $rs.SessionStateProxy.SetVariable('DeskHost', $true)   # Restart-Self restarts this whole program
  $ps = [PowerShell]::Create(); $ps.Runspace = $rs; [void]$ps.AddCommand((Join-Path $PSScriptRoot "$name.ps1"))
  [pscustomobject]@{ Name = $name; PS = $ps; Run = $ps.BeginInvoke() }
}
foreach ($p in $parts) {
  try { $p.PS.EndInvoke($p.Run) } catch { Add-Content $log "$(Get-Date -f s) $($p.Name) ended: $($_.Exception.Message)" }
}
